# Developer Copilot Desktop Agent (`@desktopagent`) + Single HTML Hub

One unified productivity toolkit for **Microsoft Visual Studio Copilot Agent**, **VS Code Copilot Chat (`@desktopagent`)**, and a **Zero-Setup Single Desktop Tool**.

---

## Key Capabilities

1. **Smart Task-to-App Agent Router (`route_task_to_best_app`)**
   - Describe your task in plain English (e.g., *"Debug slow Oracle SQL query and ping DBA on Teams"* or *"Schedule Sprint Code Review tomorrow 11am with dev@company.com"*).
   - The agent automatically picks the right desktop/software app(s), pre-fills the matching UI widgets, arranges your screen layout, and launches your workflow.
2. **Arrange All Desktop + Software Apps in One Place**
   - Win32 `user32.dll` window snapping engine (`IDE 70/30 Split`, `Quad Tile Grid`, `3-Column Cockpit`), Windows 11 Taskbar Center/Group control, live running window focus/snap buttons, plus a **Unified Software Dock** with custom `.exe` pinning.
3. **Single HTML Command Center (`Desktop-Command-Center.html`) — 6 Bespoke App Widgets**
   - **Widget 1:** Taskbar & Window Snap Studio
   - **Widget 2:** Outlook Calendar Invite Studio (Outlook COM + `.ics` fallback — zero Azure AD setup)
   - **Widget 3:** Developer Mail Studio (PR Review, Release Notes, SQL Sign-off templates via Outlook COM + `mailto:`)
   - **Widget 4:** Microsoft Teams Direct Chat & Instant Huddle (`msteams:` protocol)
   - **Widget 5:** Oracle SQL Developer Studio (auto-detects `sqldeveloper.exe` + launches `.sql` scratchpad worksheets directly)
   - **Widget 6:** Microsoft Visual Studio Time-Saver (`devenv.exe` / VS Code launcher, 1-click `bin/obj` build cache cleaner, stuck localhost port killer, and live **Minutes Saved** counter)

---

## 3 Ways to Use It Immediately

### 1. Single Desktop Tool (Fastest — Double-Click!)
Double-click **`Launch-Desktop-Tool.bat`** (you can right-click and **Pin to Taskbar**!).
- Starts the zero-dependency local Node.js Win32/PowerShell bridge (`127.0.0.1:4789`) and opens `Desktop-Command-Center.html` in a frameless native desktop app window.

### 2. Microsoft Visual Studio 2022 (17.13+) / Visual Studio 2026 Copilot Agent Mode
1. Open your project or this folder in **Microsoft Visual Studio**.
2. Keep [`.mcp.json`](./.mcp.json) in your solution root (or `%USERPROFILE%\.mcp.json` to make it global across all solutions!).
3. Switch **GitHub Copilot Chat** to **Agent** mode and ask:
   - *"Arrange all my open desktop apps in IDE split and open SQL Developer"*
   - *"Send a calendar invite to team@company.com at 4pm for API Design Review"*
   - *"Clean stuck bin/obj folders and free port 5000"*

### 3. VS Code Copilot Chat Extension (`@desktopagent`)
1. Open this folder in VS Code.
2. Run `npm install && npm run compile` and press **`F5`** (*Run Extension*).
3. In Copilot Chat, type:
   - `@desktopagent /task Debug customer order SQL query and message qa@company.com on Teams`
   - `@desktopagent /arrange ide-focus`
   - `@desktopagent /hub` (opens the Single HTML Command Center right inside an IDE tab!)
