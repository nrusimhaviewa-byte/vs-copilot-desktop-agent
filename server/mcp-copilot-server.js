#!/usr/bin/env node
const { runDesktopAction, routeTaskToApps } = require('./agent-core');

const TOOLS = [
  {
    name: 'route_task_to_best_app',
    description: 'Intelligent Task-to-App Router: Based on the developer task description, automatically selects the best desktop/software app(s) (Visual Studio, Oracle SQL Developer, Outlook Calendar/Mail, Microsoft Teams, Postman, Docker, Window Organizer), recommends screen layout, and optionally executes the workflow.',
    inputSchema: {
      type: 'object',
      properties: {
        task: { type: 'string', description: 'Natural language description of what the developer wants to do.' },
        autoExecute: { type: 'boolean', description: 'Set true to immediately launch/execute the selected app workflow.', default: true }
      },
      required: ['task']
    }
  },
  {
    name: 'arrange_desktop_and_taskbar',
    description: 'Arranges all open Windows desktop app windows into one unified screen layout (grid, ide-focus 70/30 split, or columns) and centers/groups the Windows taskbar.',
    inputSchema: {
      type: 'object',
      properties: {
        layout: {
          type: 'string',
          enum: ['ide-focus', 'grid', 'columns'],
          description: 'ide-focus = 68% IDE left + 32% stacked comms right; grid = even tile grid; columns = 3 vertical columns.'
        },
        taskbarAlign: {
          type: 'string',
          enum: ['center', 'left'],
          description: 'Aligns and groups Windows 11 taskbar icons in one place.'
        }
      }
    }
  },
  {
    name: 'list_all_desktop_and_software_apps',
    description: 'Discovers all currently open Windows desktop windows AND installed developer software apps (Visual Studio, VS Code, SQL Developer, SSMS, Teams, Outlook, Docker, Postman, Terminal) in one place.',
    inputSchema: { type: 'object', properties: {} }
  },
  {
    name: 'send_calendar_invite',
    description: 'Zero-setup Outlook Calendar meeting invite creator (uses local Outlook COM or .ics fallback).',
    inputSchema: {
      type: 'object',
      properties: {
        subject: { type: 'string', description: 'Meeting title / subject' },
        attendees: { type: 'string', description: 'Semicolon or comma-separated attendee emails' },
        startTime: { type: 'string', description: 'ISO local start datetime YYYY-MM-DDTHH:mm' },
        duration: { type: 'number', description: 'Duration in minutes (e.g. 30)', default: 30 },
        location: { type: 'string', description: 'Meeting location, e.g. Microsoft Teams Meeting' },
        body: { type: 'string', description: 'Meeting agenda / description' },
        autoSend: { type: 'boolean', description: 'True to send immediately, false to open ready-to-review invite window', default: false }
      },
      required: ['subject']
    }
  },
  {
    name: 'send_developer_email',
    description: 'Zero-setup Outlook Email sender/composer (uses local Outlook COM or mailto: fallback).',
    inputSchema: {
      type: 'object',
      properties: {
        to: { type: 'string', description: 'Recipient email(s)' },
        cc: { type: 'string', description: 'CC email(s)' },
        subject: { type: 'string', description: 'Email subject line' },
        body: { type: 'string', description: 'Email body text' },
        importance: { type: 'string', enum: ['low', 'normal', 'high'], default: 'normal' },
        autoSend: { type: 'boolean', default: false }
      },
      required: ['subject', 'body']
    }
  },
  {
    name: 'send_teams_chat_or_call',
    description: 'Zero-setup Microsoft Teams direct chat or call launcher via msteams: desktop deep link.',
    inputSchema: {
      type: 'object',
      properties: {
        users: { type: 'string', description: 'Comma-separated user email addresses in Teams' },
        message: { type: 'string', description: 'Pre-filled chat message text' },
        topic: { type: 'string', description: 'Optional group chat topic name' },
        mode: { type: 'string', enum: ['chat', 'call'], default: 'chat' }
      }
    }
  },
  {
    name: 'open_oracle_sql_developer',
    description: 'Opens Oracle SQL Developer desktop app, optionally creating and opening a .sql query file directly.',
    inputSchema: {
      type: 'object',
      properties: {
        sqlQuery: { type: 'string', description: 'Optional SQL query script to open directly in SQL Developer' },
        exePath: { type: 'string', description: 'Optional custom path to sqldeveloper.exe to save in config' }
      }
    }
  },
  {
    name: 'visual_studio_time_saver',
    description: 'Developer productivity & time-saver actions for Microsoft Visual Studio: launch IDE/solution, clean bin/obj build caches, or kill stuck localhost ports.',
    inputSchema: {
      type: 'object',
      properties: {
        subAction: {
          type: 'string',
          enum: ['open-vs', 'open-vscode', 'clean-build-cache', 'kill-port'],
          default: 'open-vs'
        },
        targetPath: { type: 'string', description: 'Optional .sln file or project folder path' },
        port: { type: 'number', description: 'Localhost TCP port to free when subAction is kill-port' }
      }
    }
  }
];

let useContentLengthFraming = false;

function sendJsonRpc(msgObj) {
  const json = JSON.stringify(msgObj);
  if (useContentLengthFraming) {
    const byteLen = Buffer.byteLength(json, 'utf8');
    process.stdout.write(`Content-Length: ${byteLen}\r\n\r\n${json}`);
  } else {
    process.stdout.write(`${json}\n`);
  }
}

async function handleRequest(req) {
  if (!req || typeof req !== 'object') return;
  const { id, method, params } = req;

  try {
    if (method === 'initialize') {
      return sendJsonRpc({
        jsonrpc: '2.0',
        id,
        result: {
          protocolVersion: (params && params.protocolVersion) || '2024-11-05',
          capabilities: { tools: {} },
          serverInfo: {
            name: 'vs-copilot-desktop-agent',
            version: '1.0.0'
          }
        }
      });
    }

    if (method === 'notifications/initialized') return;
    if (method === 'ping') return sendJsonRpc({ jsonrpc: '2.0', id, result: {} });
    if (method === 'tools/list') return sendJsonRpc({ jsonrpc: '2.0', id, result: { tools: TOOLS } });

    if (method === 'tools/call') {
      const toolName = params && params.name;
      const args = (params && params.arguments) || {};
      let output;

      switch (toolName) {
        case 'route_task_to_best_app':
          output = await routeTaskToApps(args.task || '', args.autoExecute !== false);
          break;
        case 'arrange_desktop_and_taskbar':
          output = await runDesktopAction('arrange-windows', args);
          break;
        case 'list_all_desktop_and_software_apps':
          output = await runDesktopAction('status', {});
          break;
        case 'send_calendar_invite':
          output = await runDesktopAction('calendar-invite', args);
          break;
        case 'send_developer_email':
          output = await runDesktopAction('send-mail', args);
          break;
        case 'send_teams_chat_or_call':
          output = await runDesktopAction('teams-chat', args);
          break;
        case 'open_oracle_sql_developer':
          output = await runDesktopAction('open-sqldeveloper', args);
          break;
        case 'visual_studio_time_saver':
          output = await runDesktopAction('visualstudio-tools', args);
          break;
        default:
          output = { ok: false, message: `Unknown tool: ${toolName}` };
      }

      return sendJsonRpc({
        jsonrpc: '2.0',
        id,
        result: {
          content: [{ type: 'text', text: JSON.stringify(output, null, 2) }],
          isError: output && output.ok === false
        }
      });
    }

    if (id !== undefined) {
      sendJsonRpc({ jsonrpc: '2.0', id, error: { code: -32601, message: `Method not found: ${method}` } });
    }
  } catch (err) {
    if (id !== undefined) {
      sendJsonRpc({ jsonrpc: '2.0', id, error: { code: -32603, message: err.message } });
    }
  }
}

let buffer = Buffer.alloc(0);
process.stdin.on('data', (chunk) => {
  buffer = Buffer.concat([buffer, chunk]);
  while (buffer.length > 0) {
    const str = buffer.toString('utf8');
    if (str.startsWith('Content-Length:')) {
      useContentLengthFraming = true;
      const headerEnd = buffer.indexOf('\r\n\r\n');
      if (headerEnd === -1) break;
      const headerText = buffer.slice(0, headerEnd).toString('utf8');
      const match = headerText.match(/Content-Length:\s*(\d+)/i);
      if (!match) {
        buffer = buffer.slice(headerEnd + 4);
        continue;
      }
      const len = parseInt(match[1], 10);
      const totalNeeded = headerEnd + 4 + len;
      if (buffer.length < totalNeeded) break;
      const body = buffer.slice(headerEnd + 4, totalNeeded).toString('utf8');
      buffer = buffer.slice(totalNeeded);
      try { handleRequest(JSON.parse(body)); } catch {}
    } else {
      const nlIndex = buffer.indexOf('\n');
      if (nlIndex === -1) break;
      const line = buffer.slice(0, nlIndex).toString('utf8').trim();
      buffer = buffer.slice(nlIndex + 1);
      if (!line) continue;
      try { handleRequest(JSON.parse(line)); } catch {}
    }
  }
});
