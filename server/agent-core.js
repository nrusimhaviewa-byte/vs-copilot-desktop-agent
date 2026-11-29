const { execFile } = require('child_process');
const path = require('path');

const PS_SCRIPT = path.join(__dirname, '..', 'scripts', 'desktop-actions.ps1');

function runDesktopAction(action, payload = {}) {
  return new Promise((resolve) => {
    const base64Payload = Buffer.from(JSON.stringify(payload || {}), 'utf8').toString('base64');
    const args = [
      '-NoProfile',
      '-ExecutionPolicy',
      'Bypass',
      '-File',
      PS_SCRIPT,
      '-Action',
      action,
      '-PayloadBase64',
      base64Payload
    ];

    execFile('powershell.exe', args, { windowsHide: true, timeout: 25000, maxBuffer: 4 * 1024 * 1024 }, (err, stdout, stderr) => {
      const raw = (stdout || '').trim();
      if (raw) {
        try {
          const lines = raw.split(/\r?\n/).filter(Boolean);
          const parsed = JSON.parse(lines[lines.length - 1]);
          return resolve(parsed);
        } catch (parseErr) {
          return resolve({ ok: false, message: `JSON parse error: ${raw}`, stderr });
        }
      }
      if (err) {
        return resolve({ ok: false, message: err.message, stderr });
      }
      return resolve({ ok: true, message: 'Completed.' });
    });
  });
}

function extractEntities(text) {
  const emailRegex = /[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}/g;
  const emails = Array.from(new Set(text.match(emailRegex) || []));

  const portMatch = text.match(/\bport\s+(\d{2,5})\b/i) || text.match(/:(\d{4,5})\b/);
  const port = portMatch ? parseInt(portMatch[1], 10) : null;

  const durationMatch = text.match(/\b(\d{1,3})\s*(min|mins|minute|minutes)\b/i);
  const duration = durationMatch ? parseInt(durationMatch[1], 10) : 30;

  const now = new Date();
  let startTime = new Date(now.getTime() + 30 * 60000);
  if (/\btomorrow\b/i.test(text)) {
    startTime = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1, 10, 0, 0);
  }
  const timeMatch = text.match(/\b(\d{1,2})(?::(\d{2}))?\s*(am|pm)\b/i);
  if (timeMatch) {
    let hr = parseInt(timeMatch[1], 10);
    const min = timeMatch[2] ? parseInt(timeMatch[2], 10) : 0;
    const mer = timeMatch[3].toLowerCase();
    if (mer === 'pm' && hr < 12) hr += 12;
    if (mer === 'am' && hr === 12) hr = 0;
    startTime.setHours(hr, min, 0, 0);
  }

  const pad = (n) => String(n).padStart(2, '0');
  const localStartIso = `${startTime.getFullYear()}-${pad(startTime.getMonth() + 1)}-${pad(startTime.getDate())}T${pad(startTime.getHours())}:${pad(startTime.getMinutes())}`;

  return {
    emails,
    emailCsv: emails.join('; '),
    port,
    duration,
    localStartIso
  };
}

async function routeTaskToApps(taskText, autoExecute = false) {
  const text = (taskText || '').trim();
  const lower = text.toLowerCase();
  const entities = extractEntities(text);

  const pickedApps = [];
  const plannedSteps = [];
  let primaryWidget = 'widget-organizer';
  let recommendedLayout = 'ide-focus';

  const isFullSetup = /\b(morning|start my day|workspace|full stack|all apps|setup my desk)\b/i.test(lower);
  const wantsArrange = /\b(arrange|tile|grid|snap|organize|clean desktop|taskbar|one place|split screen|focus mode)\b/i.test(lower);
  const isDatabaseTask = /\b(sql|oracle|database|db|query|table|schema|pl\/sql|stored proc|procedure|select\s+|join\s+|migration)\b/i.test(lower);
  const isVisualStudioTask = /\b(visual studio|devenv|c#|\.net|sln|solution|compile|debug|code|bug|hotfix|api|build|clean bin|clean cache|kill port)\b/i.test(lower);
  const isCalendarTask = /\b(calendar|invite|meeting|schedule|sync|standup|demo|retro|call at|book slot|1:1)\b/i.test(lower);
  const isMailTask = /\b(mail|email|outlook|release notes|status update|send report|sign-off|approval|notify team)\b/i.test(lower);
  const isTeamsTask = /\b(teams|chat|ping|message|dm|quick question|jump on call|huddle|let .* know)\b/i.test(lower);
  const isApiTask = /\b(postman|rest api|endpoint|swagger|payload)\b/i.test(lower);
  const isDockerTask = /\b(docker|container|kubernetes|pod)\b/i.test(lower);

  if (isFullSetup) {
    pickedApps.push(
      { id: 'visualstudio', name: 'Microsoft Visual Studio', reason: 'Primary IDE for active coding & Copilot workflows', widgetId: 'widget-vs' },
      { id: 'sqldeveloper', name: 'Oracle SQL Developer', reason: 'Database query & schema companion', widgetId: 'widget-sql' },
      { id: 'teams', name: 'Microsoft Teams', reason: 'Real-time team standup & developer chat', widgetId: 'widget-teams' },
      { id: 'outlook', name: 'Microsoft Outlook', reason: 'Calendar schedule & sprint emails', widgetId: 'widget-calendar' }
    );
    recommendedLayout = 'ide-focus';
    primaryWidget = 'widget-organizer';
    plannedSteps.push({
      action: 'launch-workspace',
      label: 'Launch Dev Stack & Arrange Windows (70/30 IDE Split)',
      payload: { apps: ['visualstudio', 'sqldeveloper', 'teams', 'outlook'] }
    });
  } else {
    if (isDatabaseTask) {
      let starterSql = `-- Task: ${text}\nSELECT * FROM user_tables FETCH FIRST 25 ROWS ONLY;\n`;
      const selectMatch = text.match(/(select\s+.+)/i);
      if (selectMatch) starterSql = selectMatch[1].endsWith(';') ? selectMatch[1] : `${selectMatch[1]};`;

      pickedApps.push({
        id: 'sqldeveloper',
        name: 'Oracle SQL Developer',
        reason: 'Task involves SQL queries, schema inspection, or Oracle DB work',
        widgetId: 'widget-sql',
        prefill: { sqlQuery: starterSql }
      });
      primaryWidget = 'widget-sql';
      plannedSteps.push({
        action: 'open-sqldeveloper',
        label: 'Open Oracle SQL Developer with Task SQL Scratchpad',
        payload: { sqlQuery: starterSql }
      });
    }

    if (isVisualStudioTask) {
      const wantsClean = /\b(clean|bin|obj|stuck build|cache)\b/i.test(lower);
      const wantsKillPort = Boolean(entities.port && /\b(kill|free|stuck|port)\b/i.test(lower));

      pickedApps.push({
        id: 'visualstudio',
        name: 'Microsoft Visual Studio',
        reason: wantsClean
          ? 'Clean bin/obj build caches to unblock Visual Studio compilation'
          : wantsKillPort
            ? `Free stuck localhost port ${entities.port} for debugging`
            : 'Task requires coding, debugging, or solution management in Visual Studio',
        widgetId: 'widget-vs',
        prefill: { port: entities.port || 5000 }
      });
      if (primaryWidget === 'widget-organizer') primaryWidget = 'widget-vs';

      if (wantsKillPort) {
        plannedSteps.push({
          action: 'visualstudio-tools',
          label: `Free Stuck Port ${entities.port}`,
          payload: { subAction: 'kill-port', port: entities.port }
        });
      } else if (wantsClean) {
        plannedSteps.push({
          action: 'visualstudio-tools',
          label: 'Clean bin/ & obj/ Build Caches',
          payload: { subAction: 'clean-build-cache' }
        });
      } else {
        plannedSteps.push({
          action: 'visualstudio-tools',
          label: 'Launch Microsoft Visual Studio',
          payload: { subAction: 'open-vs' }
        });
      }
    }

    if (isCalendarTask) {
      const cleanTitle = text.replace(/^(schedule|send|create|book)\s+(a\s+)?(calendar\s+)?(invite|meeting)\s*(for|about|to)?\s*/i, '').trim() || 'Developer Technical Sync';
      const prefill = {
        subject: cleanTitle.slice(0, 80),
        attendees: entities.emailCsv,
        startTime: entities.localStartIso,
        duration: entities.duration,
        location: 'Microsoft Teams Meeting',
        body: `Hi Team,\n\nScheduling time for: ${text}\n\nAgenda:\n1. Context & walkthrough\n2. Action items & next steps`
      };
      pickedApps.push({
        id: 'outlook-calendar',
        name: 'Outlook Calendar',
        reason: 'Task involves scheduling a meeting, demo, or calendar invite',
        widgetId: 'widget-calendar',
        prefill
      });
      if (primaryWidget === 'widget-organizer') primaryWidget = 'widget-calendar';
      plannedSteps.push({
        action: 'calendar-invite',
        label: `Prepare Calendar Invite: "${prefill.subject}"`,
        payload: prefill
      });
    }

    if (isMailTask) {
      const subject = `Dev Update: ${text.slice(0, 65)}`;
      const prefill = {
        to: entities.emailCsv,
        subject,
        importance: /\b(urgent|critical|prod|hotfix|high)\b/i.test(lower) ? 'high' : 'normal',
        body: `Hi Team,\n\nQuick update regarding: ${text}\n\nKey Details:\n- Status: In progress / Ready for review\n- Next Steps: Please verify and share feedback.\n\nThanks,`
      };
      pickedApps.push({
        id: 'outlook-mail',
        name: 'Outlook Mail',
        reason: 'Task involves sending structured release notes, status update, or formal email',
        widgetId: 'widget-mail',
        prefill
      });
      if (primaryWidget === 'widget-organizer') primaryWidget = 'widget-mail';
      plannedSteps.push({
        action: 'send-mail',
        label: `Compose Outlook Email: "${subject}"`,
        payload: prefill
      });
    }

    if (isTeamsTask) {
      const prefill = {
        users: entities.emailCsv,
        topic: 'Dev Sync',
        message: `Hey! Quick note: ${text}`
      };
      pickedApps.push({
        id: 'teams',
        name: 'Microsoft Teams',
        reason: 'Task needs fast real-time chat, ping, or quick call with teammates',
        widgetId: 'widget-teams',
        prefill
      });
      if (primaryWidget === 'widget-organizer') primaryWidget = 'widget-teams';
      plannedSteps.push({
        action: 'teams-chat',
        label: 'Open Microsoft Teams Direct Chat',
        payload: prefill
      });
    }

    if (isApiTask) {
      pickedApps.push({
        id: 'postman',
        name: 'Postman',
        reason: 'Task mentions REST API / endpoint testing',
        widgetId: 'widget-organizer'
      });
      plannedSteps.push({ action: 'launch-app', label: 'Launch Postman', payload: { appId: 'postman' } });
    }

    if (isDockerTask) {
      pickedApps.push({
        id: 'docker',
        name: 'Docker Desktop',
        reason: 'Task mentions containers / Docker runtime',
        widgetId: 'widget-organizer'
      });
      plannedSteps.push({ action: 'launch-app', label: 'Launch Docker Desktop', payload: { appId: 'docker' } });
    }

    if (wantsArrange || pickedApps.length === 0) {
      const chosenLayout = /\b(grid|tile|quad|all)\b/i.test(lower)
        ? 'grid'
        : /\b(column|three|3)\b/i.test(lower)
          ? 'columns'
          : 'ide-focus';
      recommendedLayout = chosenLayout;
      pickedApps.push({
        id: 'window-organizer',
        name: 'Windows Taskbar & Desktop Organizer',
        reason: pickedApps.length === 0
          ? 'Organizes all open taskbar & software apps into one unified workspace'
          : `Snaps active windows into '${chosenLayout}' layout so your picked apps sit side-by-side`,
        widgetId: 'widget-organizer',
        prefill: { layout: chosenLayout }
      });
      plannedSteps.push({
        action: 'arrange-windows',
        label: `Arrange Open Windows (${chosenLayout}) & Center Taskbar`,
        payload: { layout: chosenLayout, taskbarAlign: 'center' }
      });
    }
  }

  const executionResults = [];
  if (autoExecute) {
    for (const step of plannedSteps) {
      const res = await runDesktopAction(step.action, step.payload);
      executionResults.push({ step: step.label, result: res });
    }
  }

  return {
    ok: true,
    task: text,
    autoExecuted: autoExecute,
    primaryWidget,
    recommendedLayout,
    pickedApps,
    plannedSteps,
    executionResults,
    summary: `Agent analyzed your task and selected ${pickedApps.map((a) => a.name).join(' + ')}.`
  };
}

module.exports = {
  runDesktopAction,
  routeTaskToApps
};
