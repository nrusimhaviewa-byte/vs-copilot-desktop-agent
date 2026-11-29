import * as vscode from 'vscode';
import * as fs from 'fs';
import * as path from 'path';
import { spawn, ChildProcess } from 'child_process';

// eslint-disable-next-line @typescript-eslint/no-var-requires
const agentCore = require('../server/agent-core');

let serverProcess: ChildProcess | undefined;

function ensureLocalBridgeServer(extensionPath: string): void {
  if (serverProcess && !serverProcess.killed) {
    return;
  }
  const serverScript = path.join(extensionPath, 'server', 'local-desktop-server.js');
  if (fs.existsSync(serverScript)) {
    serverProcess = spawn('node', [serverScript], {
      cwd: extensionPath,
      detached: false,
      stdio: 'ignore',
      windowsHide: true
    });
  }
}

export function activate(context: vscode.ExtensionContext) {
  ensureLocalBridgeServer(context.extensionPath);

  const openHubCmd = vscode.commands.registerCommand('desktopagent.openDashboard', () => {
    const panel = vscode.window.createWebviewPanel(
      'desktopAgentHub',
      'Desktop Copilot Command Center',
      vscode.ViewColumn.One,
      {
        enableScripts: true,
        retainContextWhenHidden: true
      }
    );

    const htmlPath = path.join(context.extensionPath, 'Desktop-Command-Center.html');
    if (fs.existsSync(htmlPath)) {
      panel.webview.html = fs.readFileSync(htmlPath, 'utf8');
    } else {
      panel.webview.html = '<h2>Desktop-Command-Center.html not found</h2>';
    }
  });

  const arrangeCmd = vscode.commands.registerCommand('desktopagent.arrangeIdeSplit', async () => {
    const res = await agentCore.runDesktopAction('arrange-windows', {
      layout: 'ide-focus',
      taskbarAlign: 'center'
    });
    vscode.window.showInformationMessage(res.message || 'Windows arranged!');
  });

  if (vscode.lm && typeof vscode.lm.registerTool === 'function') {
    const lmTool = vscode.lm.registerTool('desktopagent_route_task', {
      async invoke(options: vscode.LanguageModelToolInvocationOptions<{ task: string; autoExecute?: boolean }>) {
        const input = options.input || { task: 'arrange apps' };
        const res = await agentCore.routeTaskToApps(input.task, input.autoExecute !== false);
        return new vscode.LanguageModelToolResult([
          new vscode.LanguageModelTextPart(JSON.stringify(res, null, 2))
        ]);
      }
    });
    context.subscriptions.push(lmTool);
  }

  const participant = vscode.chat.createChatParticipant(
    'desktopagent.copilot',
    async (
      request: vscode.ChatRequest,
      _chatContext: vscode.ChatContext,
      stream: vscode.ChatResponseStream,
      _token: vscode.CancellationToken
    ) => {
      const prompt = request.prompt.trim();
      const cmd = request.command;

      if (cmd === 'hub') {
        await vscode.commands.executeCommand('desktopagent.openDashboard');
        stream.markdown('Opened the **Single HTML Desktop Command Center** right inside your IDE! You can also launch it standalone via `Launch-Desktop-Tool.bat`.');
        return;
      }

      if (cmd === 'arrange') {
        const layout = /grid/i.test(prompt) ? 'grid' : /col/i.test(prompt) ? 'columns' : 'ide-focus';
        stream.progress(`Arranging open Windows desktop apps into '${layout}' layout...`);
        const res = await agentCore.runDesktopAction('arrange-windows', { layout, taskbarAlign: 'center' });
        stream.markdown(`### Desktop & Taskbar Organized\n- **Status:** ${res.message}\n- **Taskbar Alignment:** \`${res.taskbarAlignment}\`\n- **Total Developer Time Saved:** **${res.timeSavedMinutes} mins**`);
        return;
      }

      if (cmd === 'sql') {
        stream.progress('Launching Oracle SQL Developer...');
        const res = await agentCore.runDesktopAction('open-sqldeveloper', { sqlQuery: prompt });
        stream.markdown(`### Oracle SQL Developer\n${res.message}`);
        return;
      }

      if (cmd === 'vs') {
        const isClean = /clean/i.test(prompt);
        const portMatch = prompt.match(/(\d{3,5})/);
        const payload = isClean
          ? { subAction: 'clean-build-cache' }
          : portMatch && /kill|port|free/i.test(prompt)
            ? { subAction: 'kill-port', port: parseInt(portMatch[1], 10) }
            : { subAction: 'open-vs', targetPath: prompt };
        stream.progress('Running Visual Studio Time-Saver action...');
        const res = await agentCore.runDesktopAction('visualstudio-tools', payload);
        stream.markdown(`### Visual Studio Time-Saver\n${res.message}`);
        return;
      }

      if (cmd === 'teams') {
        const routed = await agentCore.routeTaskToApps(`teams chat ${prompt}`, true);
        stream.markdown(`### Microsoft Teams\n${routed.summary}`);
        return;
      }

      if (cmd === 'invite') {
        const routed = await agentCore.routeTaskToApps(`schedule calendar invite ${prompt}`, true);
        stream.markdown(`### Outlook Calendar Invite\n${routed.summary}`);
        return;
      }

      if (cmd === 'mail') {
        const routed = await agentCore.routeTaskToApps(`send email ${prompt}`, true);
        stream.markdown(`### Developer Mail\n${routed.summary}`);
        return;
      }

      stream.progress('Analyzing your task and picking the best desktop app(s)...');
      const result = await agentCore.routeTaskToApps(prompt || 'Arrange my open desktop apps', true);

      stream.markdown(`### Task-to-App Copilot Router\n**${result.summary}**\n\n`);
      for (const app of result.pickedApps) {
        stream.markdown(`- **${app.name}** — _${app.reason}_\n`);
      }
      if (result.executionResults && result.executionResults.length > 0) {
        stream.markdown(`\n#### Executed Desktop Actions\n`);
        for (const step of result.executionResults) {
          stream.markdown(`- **${step.step}**: ${step.result?.message || 'Done'}\n`);
        }
      }
      stream.button({
        command: 'desktopagent.openDashboard',
        title: 'Open Single HTML Desktop Hub'
      });
    }
  );

  context.subscriptions.push(openHubCmd, arrangeCmd, participant);
}

export function deactivate() {
  if (serverProcess && !serverProcess.killed) {
    serverProcess.kill();
  }
}
