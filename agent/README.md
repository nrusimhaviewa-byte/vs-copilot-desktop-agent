# `@desktopagent` — Agent Directory

This folder contains the **Developer Desktop Copilot Agent** entry point and profile:

- **[`desktop-copilot-agent.js`](./desktop-copilot-agent.js)** — Direct CLI & Task-to-App Agent runner:
  ```bash
  # Let the agent analyze your task, pick the best desktop app(s), and launch them:
  node agent/desktop-copilot-agent.js "Debug slow Oracle SQL query and message dba@company.com on Teams"

  # Arrange all open taskbar & desktop apps into 70/30 IDE Focus Split:
  node agent/desktop-copilot-agent.js --arrange ide-focus

  # Launch the Single HTML Desktop Command Center window:
  node agent/desktop-copilot-agent.js --open-hub
  ```
- **[`../.github/agents/desktopagent.agent.md`](../.github/agents/desktopagent.agent.md)** — Official GitHub Copilot Custom Agent definition (`@desktopagent`) recognized automatically in GitHub Copilot Agents, Visual Studio, and VS Code.
- **[`../server/mcp-copilot-server.js`](../server/mcp-copilot-server.js)** — MCP Server exposing all 8 Windows desktop tools to Visual Studio Copilot Agent Mode.
