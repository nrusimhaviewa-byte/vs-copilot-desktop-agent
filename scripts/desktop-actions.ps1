param(
    [Parameter(Mandatory = $true)]
    [string]$Action,

    [Parameter(Mandatory = $false)]
    [string]$PayloadBase64 = ""
)

$ErrorActionPreference = "Continue"

# Parse JSON payload safely from Base64 UTF-8
$Payload = @{}
if ($PayloadBase64 -and $PayloadBase64.Trim() -ne "") {
    $jsonText = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($PayloadBase64))
    if ($jsonText.Trim() -ne "") {
        $Payload = $jsonText | ConvertFrom-Json
    }
}

$ConfigPath = Join-Path (Split-Path -Parent $PSScriptRoot) "agent-config.json"
function Get-AgentConfig {
    if (Test-Path $ConfigPath) {
        try { return Get-Content $ConfigPath -Raw | ConvertFrom-Json } catch {}
    }
    return [PSCustomObject]@{
        sqlDeveloperPath = ""
        visualStudioPath = ""
        customApps       = @()
        timeSavedMinutes = 0
    }
}

function Save-AgentConfig($cfg) {
    $cfg | ConvertTo-Json -Depth 6 | Set-Content -Path $ConfigPath -Encoding UTF8
}

function Add-TimeSaved([int]$mins) {
    try {
        $cfg = Get-AgentConfig
        if (-not $cfg.PSObject.Properties['timeSavedMinutes']) {
            $cfg | Add-Member -NotePropertyName 'timeSavedMinutes' -NotePropertyValue 0 -Force
        }
        $cfg.timeSavedMinutes = [int]$cfg.timeSavedMinutes + $mins
        Save-AgentConfig $cfg
        return $cfg.timeSavedMinutes
    } catch {
        return $mins
    }
}

# Load Win32 Window Management P/Invoke helper
$Win32Code = @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public class WinInfo {
    public long Handle { get; set; }
    public uint Pid { get; set; }
    public string Title { get; set; }
}

public static class DesktopWin32 {
    public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

    [DllImport("user32.dll")]
    public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern int GetWindowText(IntPtr hWnd, StringBuilder strText, int maxCount);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern int GetWindowTextLength(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    [DllImport("user32.dll")]
    public static extern bool MoveWindow(IntPtr hWnd, int X, int Y, int nWidth, int nHeight, bool bRepaint);

    [DllImport("user32.dll")]
    public static extern bool SetForegroundWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool IsIconic(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool IsWindowVisible(IntPtr hWnd);

    public const int SW_HIDE = 0;
    public const int SW_SHOWNORMAL = 1;
    public const int SW_SHOWMINIMIZED = 2;
    public const int SW_SHOWMAXIMIZED = 3;
    public const int SW_RESTORE = 9;

    public static List<WinInfo> GetTopWindows() {
        var list = new List<WinInfo>();
        EnumWindows((hWnd, lParam) => {
            if (!IsWindowVisible(hWnd)) return true;
            int len = GetWindowTextLength(hWnd);
            if (len <= 0) return true;
            var sb = new StringBuilder(len + 1);
            GetWindowText(hWnd, sb, sb.Capacity);
            string title = sb.ToString().Trim();
            if (string.IsNullOrEmpty(title) || title == "Program Manager" || title == "Windows Input Experience") return true;
            uint pid;
            GetWindowThreadProcessId(hWnd, out pid);
            list.Add(new WinInfo { Handle = hWnd.ToInt64(), Pid = pid, Title = title });
            return true;
        }, IntPtr.Zero);
        return list;
    }
}
"@

function Ensure-Win32 {
    if (-not ("DesktopWin32" -as [type])) {
        Add-Type -TypeDefinition $Win32Code -Language CSharp
    }
    Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
}

function Find-VisualStudioPath {
    $cfg = Get-AgentConfig
    if ($cfg.visualStudioPath -and (Test-Path $cfg.visualStudioPath)) {
        return $cfg.visualStudioPath
    }
    $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    if (Test-Path $vswhere) {
        try {
            $found = & $vswhere -latest -property productPath 2>$null
            if ($found -and (Test-Path $found)) { return ($found | Select-Object -First 1).Trim() }
        } catch {}
    }
    $candidates = @(
        "$env:ProgramFiles\Microsoft Visual Studio\2026\Enterprise\Common7\IDE\devenv.exe",
        "$env:ProgramFiles\Microsoft Visual Studio\2026\Professional\Common7\IDE\devenv.exe",
        "$env:ProgramFiles\Microsoft Visual Studio\2026\Community\Common7\IDE\devenv.exe",
        "$env:ProgramFiles\Microsoft Visual Studio\2022\Enterprise\Common7\IDE\devenv.exe",
        "$env:ProgramFiles\Microsoft Visual Studio\2022\Professional\Common7\IDE\devenv.exe",
        "$env:ProgramFiles\Microsoft Visual Studio\2022\Community\Common7\IDE\devenv.exe",
        "${env:ProgramFiles(x86)}\Microsoft Visual Studio\2019\Community\Common7\IDE\devenv.exe"
    )
    foreach ($c in $candidates) {
        if (Test-Path $c) { return $c }
    }
    return ""
}

function Find-VSCodePath {
    $cmd = Get-Command code -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $candidates = @(
        "$env:LOCALAPPDATA\Programs\Microsoft VS Code\Code.exe",
        "$env:ProgramFiles\Microsoft VS Code\Code.exe"
    )
    foreach ($c in $candidates) {
        if (Test-Path $c) { return $c }
    }
    return ""
}

function Find-SqlDeveloperPath {
    $cfg = Get-AgentConfig
    if ($cfg.sqlDeveloperPath -and (Test-Path $cfg.sqlDeveloperPath)) {
        return $cfg.sqlDeveloperPath
    }
    $cmd = Get-Command sqldeveloper -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }

    $directCandidates = @(
        "C:\sqldeveloper\sqldeveloper.exe",
        "C:\Oracle\sqldeveloper\sqldeveloper.exe",
        "$env:ProgramFiles\sqldeveloper\sqldeveloper.exe",
        "$env:ProgramFiles\Oracle\sqldeveloper\sqldeveloper.exe",
        "$env:USERPROFILE\Desktop\sqldeveloper\sqldeveloper.exe",
        "$env:USERPROFILE\Downloads\sqldeveloper\sqldeveloper.exe"
    )
    foreach ($c in $directCandidates) {
        if (Test-Path $c) { return $c }
    }
    $wild = Get-Item "C:\sqldeveloper*\sqldeveloper.exe", "$env:USERPROFILE\Downloads\sqldeveloper*\sqldeveloper.exe" -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($wild) { return $wild.FullName }
    return ""
}

function Get-RunningDesktopWindows {
    $excluded = @("TextInputHost", "ShellExperienceHost", "SearchHost", "StartMenuExperienceHost", "LockApp", "SystemSettings", "Widgets")
    $list = @()
    try {
        Ensure-Win32
        $topWins = [DesktopWin32]::GetTopWindows()
        $seenHandles = @{}
        foreach ($w in $topWins) {
            if ($seenHandles.ContainsKey($w.Handle)) { continue }
            $seenHandles[$w.Handle] = $true
            $procName = "app"
            $exePath = ""
            try {
                $p = Get-Process -Id ([int]$w.Pid) -ErrorAction SilentlyContinue
                if ($p) {
                    $procName = [string]$p.ProcessName
                    try { $exePath = [string]$p.Path } catch {}
                }
            } catch {}
            if ($excluded -contains $procName) { continue }
            $list += [PSCustomObject]@{
                pid         = [int]$w.Pid
                processName = $procName
                title       = [string]$w.Title
                handle      = [int64]$w.Handle
                path        = $exePath
            }
        }
        return $list
    } catch {
        $allProcs = @(Get-Process -ErrorAction SilentlyContinue)
        foreach ($p in $allProcs) {
            try {
                $h = [int64]$p.MainWindowHandle
                $t = [string]$p.MainWindowTitle
                $n = [string]$p.ProcessName
                if ($h -ne 0 -and $t -ne "" -and ($excluded -notcontains $n)) {
                    $list += [PSCustomObject]@{ pid = $p.Id; processName = $n; title = $t; handle = $h; path = "" }
                }
            } catch {}
        }
        return $list
    }
}

function Get-SoftwareCatalog {
    $vsPath = Find-VisualStudioPath
    $codePath = Find-VSCodePath
    $sqlPath = Find-SqlDeveloperPath

    $outlookPath = ""
    $olCmd = Get-Command OUTLOOK.EXE -ErrorAction SilentlyContinue
    if ($olCmd) { $outlookPath = $olCmd.Source }
    else {
        $olCandidates = @(
            "$env:ProgramFiles\Microsoft Office\root\Office16\OUTLOOK.EXE",
            "${env:ProgramFiles(x86)}\Microsoft Office\root\Office16\OUTLOOK.EXE",
            "$env:LOCALAPPDATA\Microsoft\WindowsApps\olk.exe"
        )
        foreach ($c in $olCandidates) { if (Test-Path $c) { $outlookPath = $c; break } }
    }

    $teamsPath = ""
    $teamsCandidates = @(
        "$env:LOCALAPPDATA\Microsoft\WindowsApps\ms-teams.exe",
        "$env:LOCALAPPDATA\Microsoft\Teams\current\Teams.exe"
    )
    foreach ($c in $teamsCandidates) { if (Test-Path $c) { $teamsPath = $c; break } }

    $ssmsCandidates = @(
        "${env:ProgramFiles(x86)}\Microsoft SQL Server Management Studio 20\Common7\IDE\Ssms.exe",
        "${env:ProgramFiles(x86)}\Microsoft SQL Server Management Studio 19\Common7\IDE\Ssms.exe",
        "${env:ProgramFiles(x86)}\Microsoft SQL Server Management Studio 18\Common7\IDE\Ssms.exe"
    )
    $ssmsPath = ""
    foreach ($c in $ssmsCandidates) { if (Test-Path $c) { $ssmsPath = $c; break } }

    $wtPath = if (Test-Path "$env:LOCALAPPDATA\Microsoft\WindowsApps\wt.exe") { "$env:LOCALAPPDATA\Microsoft\WindowsApps\wt.exe" } else { "powershell.exe" }
    $postmanPath = if (Test-Path "$env:LOCALAPPDATA\Postman\Postman.exe") { "$env:LOCALAPPDATA\Postman\Postman.exe" } else { "" }
    $dockerPath = if (Test-Path "$env:ProgramFiles\Docker\Docker\Docker Desktop.exe") { "$env:ProgramFiles\Docker\Docker\Docker Desktop.exe" } else { "" }
    $edgePath = if (Test-Path "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe") { "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe" } else { "" }

    $runningNames = @(Get-Process -ErrorAction SilentlyContinue | Select-Object -ExpandProperty ProcessName -Unique)

    $catalog = @(
        [PSCustomObject]@{ id = "visualstudio"; name = "Visual Studio"; category = "IDE"; installed = [bool]$vsPath; running = ($runningNames -contains "devenv"); path = $vsPath; icon = "vs" },
        [PSCustomObject]@{ id = "vscode"; name = "VS Code"; category = "IDE"; installed = [bool]$codePath; running = ($runningNames -contains "Code"); path = $codePath; icon = "code" },
        [PSCustomObject]@{ id = "sqldeveloper"; name = "Oracle SQL Developer"; category = "Database"; installed = [bool]$sqlPath; running = (($runningNames -contains "sqldeveloper") -or ($runningNames -contains "sqldeveloper64W")); path = $sqlPath; icon = "sql" },
        [PSCustomObject]@{ id = "ssms"; name = "SQL Server Mgmt Studio"; category = "Database"; installed = [bool]$ssmsPath; running = ($runningNames -contains "Ssms"); path = $ssmsPath; icon = "db" },
        [PSCustomObject]@{ id = "outlook"; name = "Microsoft Outlook"; category = "Comms"; installed = ($outlookPath -ne "" -or $true); running = (($runningNames -contains "OUTLOOK") -or ($runningNames -contains "olk")); path = $outlookPath; icon = "mail" },
        [PSCustomObject]@{ id = "teams"; name = "Microsoft Teams"; category = "Comms"; installed = ($teamsPath -ne "" -or $true); running = (($runningNames -contains "ms-teams") -or ($runningNames -contains "Teams")); path = $teamsPath; icon = "teams" },
        [PSCustomObject]@{ id = "terminal"; name = "Windows Terminal"; category = "DevOps"; installed = $true; running = ($runningNames -contains "WindowsTerminal"); path = $wtPath; icon = "term" },
        [PSCustomObject]@{ id = "postman"; name = "Postman API"; category = "API"; installed = [bool]$postmanPath; running = ($runningNames -contains "Postman"); path = $postmanPath; icon = "api" },
        [PSCustomObject]@{ id = "docker"; name = "Docker Desktop"; category = "DevOps"; installed = [bool]$dockerPath; running = ($runningNames -contains "Docker Desktop"); path = $dockerPath; icon = "docker" },
        [PSCustomObject]@{ id = "edge"; name = "Microsoft Edge"; category = "Browser"; installed = [bool]$edgePath; running = ($runningNames -contains "msedge"); path = $edgePath; icon = "web" }
    )

    $cfg = Get-AgentConfig
    if ($cfg.customApps) {
        foreach ($ca in $cfg.customApps) {
            $catalog += [PSCustomObject]@{
                id        = $ca.id
                name      = $ca.name
                category  = "Custom"
                installed = (Test-Path $ca.path)
                running   = $false
                path      = $ca.path
                icon      = "app"
            }
        }
    }
    return $catalog
}

function Get-TaskbarAlignment {
    try {
        $val = Get-ItemPropertyValue -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" -Name "TaskbarAl" -ErrorAction SilentlyContinue
        if ($val -eq 0) { return "left" }
        return "center"
    } catch {
        return "center"
    }
}

try {
    switch ($Action) {
        "status" {
            $windows = @(Get-RunningDesktopWindows)
            $catalog = @(Get-SoftwareCatalog)
            $cfg = Get-AgentConfig
            $out = [PSCustomObject]@{
                ok               = $true
                runningWindows   = $windows
                softwareCatalog  = $catalog
                taskbarAlignment = (Get-TaskbarAlignment)
                timeSavedMinutes = if ($cfg.PSObject.Properties['timeSavedMinutes']) { [int]$cfg.timeSavedMinutes } else { 0 }
                config           = $cfg
            }
            $out | ConvertTo-Json -Depth 6 -Compress
        }

        "arrange-windows" {
            Ensure-Win32
            $layout = if ($Payload.layout) { [string]$Payload.layout } else { "grid" }
            $taskbarAlign = if ($Payload.taskbarAlign) { [string]$Payload.taskbarAlign } else { "" }

            if ($taskbarAlign -eq "center" -or $taskbarAlign -eq "left") {
                $regVal = if ($taskbarAlign -eq "center") { 1 } else { 0 }
                Set-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" -Name "TaskbarAl" -Value $regVal -Type DWord -ErrorAction SilentlyContinue
                Set-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" -Name "TaskbarGlomLevel" -Value 0 -Type DWord -ErrorAction SilentlyContinue
            }

            $screen = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
            $sx = [int]$screen.X
            $sy = [int]$screen.Y
            $sw = [int]$screen.Width
            $sh = [int]$screen.Height

            $wins = @(Get-RunningDesktopWindows | Where-Object { $_.processName -ne "explorer" })
            $count = $wins.Count
            $arranged = 0

            if ($count -gt 0) {
                if ($layout -eq "ide-focus") {
                    $ideNames = @("devenv", "Code", "sqldeveloper", "sqldeveloper64W", "Ssms")
                    $primaryWin = $wins | Where-Object { $ideNames -contains $_.processName } | Select-Object -First 1
                    if (-not $primaryWin) { $primaryWin = $wins[0] }
                    $others = @($wins | Where-Object { $_.pid -ne $primaryWin.pid } | Select-Object -First 3)

                    $leftW = if ($others.Count -gt 0) { [int]([math]::Floor($sw * 0.68)) } else { $sw }
                    [DesktopWin32]::ShowWindow([IntPtr]$primaryWin.handle, [DesktopWin32]::SW_RESTORE) | Out-Null
                    [DesktopWin32]::MoveWindow([IntPtr]$primaryWin.handle, $sx, $sy, $leftW, $sh, $true) | Out-Null
                    $arranged++

                    if ($others.Count -gt 0) {
                        $rightW = $sw - $leftW
                        $slotH = [int]([math]::Floor($sh / $others.Count))
                        for ($i = 0; $i -lt $others.Count; $i++) {
                            $w = $others[$i]
                            [DesktopWin32]::ShowWindow([IntPtr]$w.handle, [DesktopWin32]::SW_RESTORE) | Out-Null
                            [DesktopWin32]::MoveWindow([IntPtr]$w.handle, ($sx + $leftW), ($sy + ($i * $slotH)), $rightW, $slotH, $true) | Out-Null
                            $arranged++
                        }
                    }
                }
                elseif ($layout -eq "columns") {
                    $topWins = @($wins | Select-Object -First 3)
                    $colCount = $topWins.Count
                    $colW = [int]([math]::Floor($sw / $colCount))
                    for ($i = 0; $i -lt $colCount; $i++) {
                        $w = $topWins[$i]
                        [DesktopWin32]::ShowWindow([IntPtr]$w.handle, [DesktopWin32]::SW_RESTORE) | Out-Null
                        [DesktopWin32]::MoveWindow([IntPtr]$w.handle, ($sx + ($i * $colW)), $sy, $colW, $sh, $true) | Out-Null
                        $arranged++
                    }
                }
                else {
                    $topWins = @($wins | Select-Object -First 6)
                    $n = $topWins.Count
                    $cols = [int][math]::Ceiling([math]::Sqrt($n))
                    $rows = [int][math]::Ceiling($n / [double]$cols)
                    $cellW = [int]([math]::Floor($sw / $cols))
                    $cellH = [int]([math]::Floor($sh / $rows))

                    for ($i = 0; $i -lt $n; $i++) {
                        $r = [int][math]::Floor($i / $cols)
                        $c = $i % $cols
                        $w = $topWins[$i]
                        [DesktopWin32]::ShowWindow([IntPtr]$w.handle, [DesktopWin32]::SW_RESTORE) | Out-Null
                        [DesktopWin32]::MoveWindow([IntPtr]$w.handle, ($sx + ($c * $cellW)), ($sy + ($r * $cellH)), $cellW, $cellH, $true) | Out-Null
                        $arranged++
                    }
                }
            }

            $saved = Add-TimeSaved 3
            [PSCustomObject]@{
                ok               = $true
                message          = "Arranged $arranged open desktop app windows into '$layout' layout on primary monitor."
                arrangedCount    = $arranged
                layout           = $layout
                taskbarAlignment = (Get-TaskbarAlignment)
                timeSavedMinutes = $saved
            } | ConvertTo-Json -Compress
        }

        "window-control" {
            Ensure-Win32
            $handle = [int64]$Payload.handle
            $op = [string]$Payload.operation
            $screen = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
            $sx = [int]$screen.X; $sy = [int]$screen.Y; $sw = [int]$screen.Width; $sh = [int]$screen.Height

            if ($op -eq "focus") {
                [DesktopWin32]::ShowWindow([IntPtr]$handle, [DesktopWin32]::SW_RESTORE) | Out-Null
                [DesktopWin32]::SetForegroundWindow([IntPtr]$handle) | Out-Null
            } elseif ($op -eq "snap-left") {
                [DesktopWin32]::ShowWindow([IntPtr]$handle, [DesktopWin32]::SW_RESTORE) | Out-Null
                [DesktopWin32]::MoveWindow([IntPtr]$handle, $sx, $sy, [int]($sw / 2), $sh, $true) | Out-Null
                [DesktopWin32]::SetForegroundWindow([IntPtr]$handle) | Out-Null
            } elseif ($op -eq "snap-right") {
                [DesktopWin32]::ShowWindow([IntPtr]$handle, [DesktopWin32]::SW_RESTORE) | Out-Null
                [DesktopWin32]::MoveWindow([IntPtr]$handle, ($sx + [int]($sw / 2)), $sy, [int]($sw / 2), $sh, $true) | Out-Null
                [DesktopWin32]::SetForegroundWindow([IntPtr]$handle) | Out-Null
            } elseif ($op -eq "maximize") {
                [DesktopWin32]::ShowWindow([IntPtr]$handle, [DesktopWin32]::SW_SHOWMAXIMIZED) | Out-Null
                [DesktopWin32]::SetForegroundWindow([IntPtr]$handle) | Out-Null
            } elseif ($op -eq "minimize") {
                [DesktopWin32]::ShowWindow([IntPtr]$handle, [DesktopWin32]::SW_SHOWMINIMIZED) | Out-Null
            }

            [PSCustomObject]@{ ok = $true; message = "Window action '$op' applied." } | ConvertTo-Json -Compress
        }

        "calendar-invite" {
            $subject = if ($Payload.subject) { [string]$Payload.subject } else { "Developer Sync" }
            $attendees = if ($Payload.attendees) { [string]$Payload.attendees } else { "" }
            $startIso = if ($Payload.startTime) { [string]$Payload.startTime } else { (Get-Date).AddHours(1).ToString("yyyy-MM-ddTHH:00:00") }
            $durationMins = if ($Payload.duration) { [int]$Payload.duration } else { 30 }
            $location = if ($Payload.location) { [string]$Payload.location } else { "Microsoft Teams Meeting" }
            $body = if ($Payload.body) { [string]$Payload.body } else { "Agenda:`n- Quick technical alignment" }
            $autoSend = [bool]$Payload.autoSend

            $startDt = [datetime]::Parse($startIso)
            $endDt = $startDt.AddMinutes($durationMins)
            $usedMethod = ""

            try {
                $outlook = New-Object -ComObject Outlook.Application
                $appt = $outlook.CreateItem(1)
                $appt.MeetingStatus = 1
                $appt.Subject = $subject
                $appt.Start = $startDt
                $appt.Duration = $durationMins
                $appt.Location = $location
                $appt.Body = $body

                if ($attendees.Trim() -ne "") {
                    $emails = $attendees -split "[;,]" | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" }
                    foreach ($em in $emails) {
                        $recip = $appt.Recipients.Add($em)
                        $recip.Type = 1
                    }
                    $appt.Recipients.ResolveAll() | Out-Null
                }

                if ($autoSend -and $attendees.Trim() -ne "") {
                    $appt.Send()
                    $usedMethod = "Outlook Desktop COM (Sent)"
                } else {
                    $appt.Display()
                    $usedMethod = "Outlook Desktop COM (Opened Ready-to-Send Invite)"
                }
            } catch {
                $uid = [guid]::NewGuid().ToString()
                $dtStamp = (Get-Date).ToUniversalTime().ToString("yyyyMMddTHHmmssZ")
                $dtStart = $startDt.ToUniversalTime().ToString("yyyyMMddTHHmmssZ")
                $dtEnd = $endDt.ToUniversalTime().ToString("yyyyMMddTHHmmssZ")
                $attLines = ""
                if ($attendees.Trim() -ne "") {
                    $emails = $attendees -split "[;,]" | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" }
                    foreach ($em in $emails) {
                        $attLines += "ATTENDEE;CN=$em;RSVP=TRUE:mailto:$em`r`n"
                    }
                }
                $cleanBody = ($body -replace "`r?`n", "\n")
                $ics = "BEGIN:VCALENDAR`r`nVERSION:2.0`r`nPRODID:-//DevCopilotAgent//EN`r`nMETHOD:REQUEST`r`nBEGIN:VEVENT`r`nUID:$uid`r`nDTSTAMP:$dtStamp`r`nDTSTART:$dtStart`r`nDTEND:$dtEnd`r`nSUMMARY:$subject`r`nLOCATION:$location`r`nDESCRIPTION:$cleanBody`r`n$attLines`END:VEVENT`r`nEND:VCALENDAR"
                $icsPath = Join-Path $env:TEMP "dev-invite-$([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()).ics"
                Set-Content -Path $icsPath -Value $ics -Encoding UTF8
                Start-Process $icsPath | Out-Null
                $usedMethod = "Calendar .ics Invite Launched ($icsPath)"
            }

            $saved = Add-TimeSaved 4
            [PSCustomObject]@{
                ok               = $true
                message          = "Calendar invite '$subject' prepared via $usedMethod."
                method           = $usedMethod
                timeSavedMinutes = $saved
            } | ConvertTo-Json -Compress
        }

        "send-mail" {
            $to = if ($Payload.to) { [string]$Payload.to } else { "" }
            $cc = if ($Payload.cc) { [string]$Payload.cc } else { "" }
            $subject = if ($Payload.subject) { [string]$Payload.subject } else { "Developer Update" }
            $body = if ($Payload.body) { [string]$Payload.body } else { "" }
            $importance = if ($Payload.importance) { [string]$Payload.importance } else { "normal" }
            $autoSend = [bool]$Payload.autoSend
            $usedMethod = ""

            try {
                $outlook = New-Object -ComObject Outlook.Application
                $mail = $outlook.CreateItem(0)
                $mail.To = $to
                if ($cc -ne "") { $mail.CC = $cc }
                $mail.Subject = $subject
                $mail.Body = $body
                if ($importance -eq "high") { $mail.Importance = 2 }
                elseif ($importance -eq "low") { $mail.Importance = 0 }
                else { $mail.Importance = 1 }

                if ($autoSend -and $to.Trim() -ne "") {
                    $mail.Send()
                    $usedMethod = "Outlook Desktop COM (Sent)"
                } else {
                    $mail.Display()
                    $usedMethod = "Outlook Desktop COM (Compose Window Opened)"
                }
            } catch {
                $uriSubject = [uri]::EscapeDataString($subject)
                $uriBody = [uri]::EscapeDataString($body)
                $uriCc = [uri]::EscapeDataString($cc)
                $mailto = "mailto:$to`?subject=$uriSubject&cc=$uriCc&body=$uriBody"
                Start-Process $mailto | Out-Null
                $usedMethod = "Windows Default Mail App (mailto: Deep Link)"
            }

            $saved = Add-TimeSaved 3
            [PSCustomObject]@{
                ok               = $true
                message          = "Email '$subject' handled via $usedMethod."
                method           = $usedMethod
                timeSavedMinutes = $saved
            } | ConvertTo-Json -Compress
        }

        "teams-chat" {
            $users = if ($Payload.users) { ([string]$Payload.users).Trim() } else { "" }
            $message = if ($Payload.message) { [string]$Payload.message } else { "" }
            $topic = if ($Payload.topic) { [string]$Payload.topic } else { "" }
            $mode = if ($Payload.mode) { [string]$Payload.mode } else { "chat" }

            $encMsg = [uri]::EscapeDataString($message)
            $encTopic = [uri]::EscapeDataString($topic)
            $encUsers = [uri]::EscapeDataString($users)

            if ($mode -eq "call" -and $users -ne "") {
                $uri = "msteams:/l/call/0/0?users=$encUsers"
            } else {
                $qs = @()
                if ($users -ne "") { $qs += "users=$encUsers" }
                if ($topic -ne "") { $qs += "topicName=$encTopic" }
                if ($message -ne "") { $qs += "message=$encMsg" }
                $queryStr = $qs -join "&"
                $uri = if ($queryStr -ne "") { "msteams:/l/chat/0/0?$queryStr" } else { "msteams:/" }
            }

            try {
                Start-Process $uri | Out-Null
                $usedMethod = "Microsoft Teams Desktop Protocol"
            } catch {
                $webUri = $uri -replace "^msteams:", "https://teams.microsoft.com"
                Start-Process $webUri | Out-Null
                $usedMethod = "Microsoft Teams Web Deep Link"
            }

            $saved = Add-TimeSaved 2
            [PSCustomObject]@{
                ok               = $true
                message          = "Opened Microsoft Teams ($mode) via $usedMethod."
                method           = $usedMethod
                timeSavedMinutes = $saved
            } | ConvertTo-Json -Compress
        }

        "open-sqldeveloper" {
            $customPath = if ($Payload.exePath) { ([string]$Payload.exePath).Trim() } else { "" }
            $sqlScript = if ($Payload.sqlQuery) { [string]$Payload.sqlQuery } else { "" }

            if ($customPath -ne "" -and (Test-Path $customPath)) {
                $cfg = Get-AgentConfig
                $cfg.sqlDeveloperPath = $customPath
                Save-AgentConfig $cfg
            }

            $sqlExe = Find-SqlDeveloperPath
            if (-not $sqlExe -or -not (Test-Path $sqlExe)) {
                [PSCustomObject]@{
                    ok        = $false
                    needsPath = $true
                    message   = "Oracle SQL Developer executable not auto-detected yet. Paste your sqldeveloper.exe path once in the SQL Developer widget and it will be remembered!"
                } | ConvertTo-Json -Compress
                exit 0
            }

            if ($sqlScript.Trim() -ne "") {
                $workspaceDir = Split-Path -Parent $PSScriptRoot
                $queriesDir = Join-Path $workspaceDir "sql-scratchpad"
                if (-not (Test-Path $queriesDir)) { New-Item -ItemType Directory -Path $queriesDir -Force | Out-Null }
                $sqlFile = Join-Path $queriesDir "query_$(Get-Date -Format 'yyyyMMdd_HHmmss').sql"
                Set-Content -Path $sqlFile -Value $sqlScript -Encoding UTF8
                Start-Process -FilePath $sqlExe -ArgumentList "`"$sqlFile`"" | Out-Null
                $msg = "Launched Oracle SQL Developer with query file: $sqlFile"
            } else {
                Start-Process -FilePath $sqlExe | Out-Null
                $msg = "Launched Oracle SQL Developer ($sqlExe)"
            }

            $saved = Add-TimeSaved 3
            [PSCustomObject]@{
                ok               = $true
                message          = $msg
                exePath          = $sqlExe
                timeSavedMinutes = $saved
            } | ConvertTo-Json -Compress
        }

        "visualstudio-tools" {
            $subAction = if ($Payload.subAction) { [string]$Payload.subAction } else { "open-vs" }
            $targetPath = if ($Payload.targetPath) { ([string]$Payload.targetPath).Trim() } else { "" }
            $customVs = if ($Payload.exePath) { ([string]$Payload.exePath).Trim() } else { "" }

            if ($customVs -ne "" -and (Test-Path $customVs)) {
                $cfg = Get-AgentConfig
                $cfg.visualStudioPath = $customVs
                Save-AgentConfig $cfg
            }

            if ($subAction -eq "clean-build-cache") {
                $dirToClean = if ($targetPath -ne "" -and (Test-Path $targetPath)) { $targetPath } else { (Split-Path -Parent $PSScriptRoot) }
                if (Test-Path $dirToClean -PathType Leaf) { $dirToClean = Split-Path -Parent $dirToClean }
                $folders = @(Get-ChildItem -Path $dirToClean -Include "bin", "obj" -Directory -Recurse -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notmatch "node_modules" })
                $removed = 0
                foreach ($f in $folders) {
                    try { Remove-Item -Path $f.FullName -Recurse -Force -ErrorAction Stop; $removed++ } catch {}
                }
                $saved = Add-TimeSaved 5
                [PSCustomObject]@{
                    ok               = $true
                    message          = "Cleaned $removed bin/obj cache folders in '$dirToClean'."
                    timeSavedMinutes = $saved
                } | ConvertTo-Json -Compress
                exit 0
            }

            if ($subAction -eq "kill-port") {
                $port = [int]$Payload.port
                $conns = @(Get-NetTCPConnection -LocalPort $port -ErrorAction SilentlyContinue | Select-Object -ExpandProperty OwningProcess -Unique)
                $killed = 0
                foreach ($pidToKill in $conns) {
                    if ($pidToKill -gt 4) {
                        Stop-Process -Id $pidToKill -Force -ErrorAction SilentlyContinue
                        $killed++
                    }
                }
                $saved = Add-TimeSaved 4
                [PSCustomObject]@{
                    ok               = $true
                    message          = if ($killed -gt 0) { "Freed port $port (terminated $killed stuck process)." } else { "Port $port is already clean and free!" }
                    timeSavedMinutes = $saved
                } | ConvertTo-Json -Compress
                exit 0
            }

            if ($subAction -eq "open-vscode") {
                $codeExe = Find-VSCodePath
                if (-not $codeExe) {
                    [PSCustomObject]@{ ok = $false; message = "VS Code not found on PATH." } | ConvertTo-Json -Compress
                    exit 0
                }
                if ($targetPath -ne "") { Start-Process -FilePath $codeExe -ArgumentList "`"$targetPath`"" | Out-Null }
                else { Start-Process -FilePath $codeExe | Out-Null }
                $saved = Add-TimeSaved 2
                [PSCustomObject]@{ ok = $true; message = "Opened Visual Studio Code."; timeSavedMinutes = $saved } | ConvertTo-Json -Compress
                exit 0
            }

            $vsExe = Find-VisualStudioPath
            if ($vsExe -and (Test-Path $vsExe)) {
                if ($targetPath -ne "") {
                    Start-Process -FilePath $vsExe -ArgumentList "`"$targetPath`"" | Out-Null
                } else {
                    Start-Process -FilePath $vsExe | Out-Null
                }
                $saved = Add-TimeSaved 4
                [PSCustomObject]@{
                    ok               = $true
                    message          = "Launched Microsoft Visual Studio ($vsExe)."
                    exePath          = $vsExe
                    timeSavedMinutes = $saved
                } | ConvertTo-Json -Compress
            } else {
                $codeExe = Find-VSCodePath
                if ($codeExe) {
                    if ($targetPath -ne "") { Start-Process -FilePath $codeExe -ArgumentList "`"$targetPath`"" | Out-Null }
                    else { Start-Process -FilePath $codeExe | Out-Null }
                    $saved = Add-TimeSaved 3
                    [PSCustomObject]@{
                        ok               = $true
                        message          = "Visual Studio IDE (devenv.exe) not detected; opened VS Code instead ($codeExe). You can set a custom devenv.exe path anytime."
                        exePath          = $codeExe
                        timeSavedMinutes = $saved
                    } | ConvertTo-Json -Compress
                } else {
                    [PSCustomObject]@{
                        ok        = $false
                        needsPath = $true
                        message   = "Microsoft Visual Studio (devenv.exe) was not found in standard paths. Set your custom path in the Visual Studio widget."
                    } | ConvertTo-Json -Compress
                }
            }
        }

        "launch-app" {
            $appId = [string]$Payload.appId
            $customExe = if ($Payload.path) { [string]$Payload.path } else { "" }
            $catalog = @(Get-SoftwareCatalog)
            $item = $catalog | Where-Object { $_.id -eq $appId } | Select-Object -First 1

            if ($appId -eq "teams") {
                Start-Process "msteams:/" | Out-Null
            } elseif ($appId -eq "outlook") {
                if ($item -and $item.path -and (Test-Path $item.path)) { Start-Process $item.path | Out-Null }
                else { Start-Process "mailto:" | Out-Null }
            } elseif ($customExe -ne "" -and (Test-Path $customExe)) {
                Start-Process -FilePath $customExe | Out-Null
            } elseif ($item -and $item.path -and (Test-Path $item.path)) {
                Start-Process -FilePath $item.path | Out-Null
            } else {
                [PSCustomObject]@{ ok = $false; message = "Executable path not found for '$appId'." } | ConvertTo-Json -Compress
                exit 0
            }

            $saved = Add-TimeSaved 2
            [PSCustomObject]@{
                ok               = $true
                message          = "Launched $($item.name)."
                timeSavedMinutes = $saved
            } | ConvertTo-Json -Compress
        }

        "add-custom-app" {
            $name = ([string]$Payload.name).Trim()
            $exePath = ([string]$Payload.path).Trim()
            if (-not (Test-Path $exePath)) {
                [PSCustomObject]@{ ok = $false; message = "File not found: $exePath" } | ConvertTo-Json -Compress
                exit 0
            }
            $cfg = Get-AgentConfig
            $newList = @()
            if ($cfg.customApps) { $newList += $cfg.customApps }
            $newList += [PSCustomObject]@{
                id   = "custom_" + [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
                name = $name
                path = $exePath
            }
            $cfg.customApps = $newList
            Save-AgentConfig $cfg
            [PSCustomObject]@{ ok = $true; message = "Added '$name' to Unified App Dock!" } | ConvertTo-Json -Compress
        }

        "launch-workspace" {
            $appsToLaunch = @("visualstudio", "sqldeveloper", "teams", "outlook")
            if ($Payload.apps) { $appsToLaunch = @($Payload.apps) }
            $catalog = @(Get-SoftwareCatalog)
            $launched = @()

            foreach ($id in $appsToLaunch) {
                $item = $catalog | Where-Object { $_.id -eq $id } | Select-Object -First 1
                try {
                    if ($id -eq "teams" -and -not $item.running) { Start-Process "msteams:/" | Out-Null; $launched += "Teams" }
                    elseif ($item -and -not $item.running -and $item.path -and (Test-Path $item.path)) {
                        Start-Process -FilePath $item.path | Out-Null
                        $launched += $item.name
                    }
                } catch {}
            }

            Start-Sleep -Milliseconds 1200
            Ensure-Win32
            $wins = @(Get-RunningDesktopWindows | Where-Object { $_.processName -ne "explorer" })
            if ($wins.Count -gt 0) {
                $screen = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
                $leftW = [int]([math]::Floor($screen.Width * 0.68))
                $primary = $wins[0]
                [DesktopWin32]::ShowWindow([IntPtr]$primary.handle, [DesktopWin32]::SW_RESTORE) | Out-Null
                [DesktopWin32]::MoveWindow([IntPtr]$primary.handle, $screen.X, $screen.Y, $leftW, $screen.Height, $true) | Out-Null
            }

            $saved = Add-TimeSaved 8
            [PSCustomObject]@{
                ok               = $true
                message          = "Dev Workspace ready! Checked/launched apps and arranged windows."
                launched         = $launched
                timeSavedMinutes = $saved
            } | ConvertTo-Json -Compress
        }

        default {
            [PSCustomObject]@{ ok = $false; message = "Unknown action: $Action" } | ConvertTo-Json -Compress
        }
    }
} catch {
    [PSCustomObject]@{
        ok      = $false
        message = $_.Exception.Message
    } | ConvertTo-Json -Compress
}
