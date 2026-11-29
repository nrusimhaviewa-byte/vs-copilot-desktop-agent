# Copilot Repository Instructions (`vs-copilot-desktop-agent`)

This repository contains the **Developer Desktop Copilot Agent (`@desktopagent`)** and the **Single HTML Desktop Command Center (`Desktop-Command-Center.html`)**.

- **Custom Agent Profile:** `.github/agents/desktopagent.agent.md` (and `agent/`)
- **Direct CLI Agent Runner:** `node agent/desktop-copilot-agent.js "<task>"`
- **MCP Server for Visual Studio & VS Code:** `server/mcp-copilot-server.js` (configured in `.mcp.json` and `.vscode/mcp.json`)
- **Single Desktop Tool Launcher:** `Launch-Desktop-Tool.bat` (serves `Desktop-Command-Center.html` on `http://127.0.0.1:4789`)
- **Windows Win32 & Outlook/Teams/SQL/VS Automation Engine:** `scripts/desktop-actions.ps1`
