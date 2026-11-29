const http = require('http');
const fs = require('fs');
const path = require('path');
const { spawn } = require('child_process');
const { runDesktopAction, routeTaskToApps } = require('./agent-core');

const PORT = process.env.DESKTOP_AGENT_PORT ? parseInt(process.env.DESKTOP_AGENT_PORT, 10) : 4789;
const HTML_PATH = path.join(__dirname, '..', 'Desktop-Command-Center.html');

function readBody(req) {
  return new Promise((resolve, reject) => {
    let data = '';
    req.on('data', (chunk) => {
      data += chunk;
      if (data.length > 2 * 1024 * 1024) req.destroy();
    });
    req.on('end', () => {
      if (!data) return resolve({});
      try {
        resolve(JSON.parse(data));
      } catch (e) {
        reject(e);
      }
    });
    req.on('error', reject);
  });
}

function sendJson(res, statusCode, obj) {
  const payload = JSON.stringify(obj);
  res.writeHead(statusCode, {
    'Content-Type': 'application/json; charset=utf-8',
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type'
  });
  res.end(payload);
}

const server = http.createServer(async (req, res) => {
  if (req.method === 'OPTIONS') {
    res.writeHead(204, {
      'Access-Control-Allow-Origin': '*',
      'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
      'Access-Control-Allow-Headers': 'Content-Type'
    });
    return res.end();
  }

  const urlObj = new URL(req.url, `http://127.0.0.1:${PORT}`);
  const pathname = urlObj.pathname;

  if (req.method === 'GET' && (pathname === '/' || pathname === '/index.html' || pathname === '/Desktop-Command-Center.html')) {
    try {
      const html = fs.readFileSync(HTML_PATH, 'utf8');
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-cache' });
      return res.end(html);
    } catch (err) {
      res.writeHead(500, { 'Content-Type': 'text/plain' });
      return res.end(`Error reading Desktop-Command-Center.html: ${err.message}`);
    }
  }

  if (req.method === 'GET' && pathname === '/api/ping') {
    return sendJson(res, 200, { ok: true, mode: 'connected-desktop-agent', port: PORT });
  }

  if (req.method === 'GET' && pathname === '/api/status') {
    const status = await runDesktopAction('status', {});
    return sendJson(res, 200, status);
  }

  if (req.method === 'POST' && pathname === '/api/route-task') {
    try {
      const body = await readBody(req);
      const out = await routeTaskToApps(body.task || '', Boolean(body.autoExecute));
      return sendJson(res, 200, out);
    } catch (err) {
      return sendJson(res, 400, { ok: false, message: err.message });
    }
  }

  if (req.method === 'POST' && pathname === '/api/action') {
    try {
      const body = await readBody(req);
      const out = await runDesktopAction(body.action, body.payload || {});
      return sendJson(res, 200, out);
    } catch (err) {
      return sendJson(res, 400, { ok: false, message: err.message });
    }
  }

  sendJson(res, 404, { ok: false, message: 'Not found' });
});

function launchNativeDesktopWindow(targetUrl) {
  const edgeCandidates = [
    'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe',
    'C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe'
  ];
  for (const exe of edgeCandidates) {
    if (fs.existsSync(exe)) {
      spawn(exe, [`--app=${targetUrl}`, '--window-size=1380,880'], { detached: true, stdio: 'ignore' }).unref();
      return;
    }
  }
  spawn('cmd.exe', ['/c', 'start', '', targetUrl], { detached: true, stdio: 'ignore' }).unref();
}

server.on('error', (err) => {
  if (err.code === 'EADDRINUSE') {
    console.log(`Desktop Agent Server is already running on http://127.0.0.1:${PORT}`);
    if (process.argv.includes('--open-app')) {
      launchNativeDesktopWindow(`http://127.0.0.1:${PORT}`);
    }
    process.exit(0);
  }
  console.error('Server error:', err);
});

server.listen(PORT, '127.0.0.1', () => {
  const url = `http://127.0.0.1:${PORT}`;
  console.log(`=========================================================`);
  console.log(` Visual Studio Copilot Desktop Agent Hub is LIVE!`);
  console.log(` URL: ${url}`);
  console.log(`=========================================================`);
  if (process.argv.includes('--open-app')) {
    launchNativeDesktopWindow(url);
  }
});
