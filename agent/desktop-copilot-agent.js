#!/usr/bin/env node
/**
 * Developer Desktop Copilot Agent — Standalone & CLI Entry Point
 * Folder: /agent/desktop-copilot-agent.js
 *
 * Usage:
 *   node agent/desktop-copilot-agent.js "Debug slow Oracle SQL query and ping dba@company.com on Teams"
 *   node agent/desktop-copilot-agent.js --arrange ide-focus
 *   node agent/desktop-copilot-agent.js --open-hub
 */

const { spawn } = require('child_process');
const path = require('path');
const { runDesktopAction, routeTaskToApps } = require('../server/agent-core');

async function main() {
  const args = process.argv.slice(2);

  if (args.includes('--open-hub') || args.length === 0) {
    const serverPath = path.join(__dirname, '..', 'server', 'local-desktop-server.js');
    spawn('node', [serverPath, '--open-app'], { stdio: 'inherit' });
    return;
  }

  if (args[0] === '--arrange') {
    const layout = args[1] || 'ide-focus';
    const res = await runDesktopAction('arrange-windows', { layout, taskbarAlign: 'center' });
    console.log(JSON.stringify(res, null, 2));
    return;
  }

  if (args[0] === '--status') {
    const res = await runDesktopAction('status', {});
    console.log(JSON.stringify(res, null, 2));
    return;
  }

  const taskText = args.join(' ');
  const dryRun = args.includes('--plan-only');
  const cleanTask = taskText.replace('--plan-only', '').trim();

  console.log(`\n[@desktopagent] Analyzing task: "${cleanTask}"...\n`);
  const result = await routeTaskToApps(cleanTask, !dryRun);

  console.log(`Summary: ${result.summary}`);
  console.log(`Recommended Screen Layout: ${result.recommendedLayout}\n`);
  console.log('Selected Apps:');
  for (const app of result.pickedApps) {
    console.log(`  - ${app.name} -> ${app.reason}`);
  }

  if (result.executionResults && result.executionResults.length > 0) {
    console.log('\nExecution Results:');
    for (const step of result.executionResults) {
      console.log(`  [OK] ${step.step}: ${step.result && step.result.message}`);
    }
  }
}

main().catch((err) => {
  console.error('[@desktopagent] Error:', err.message);
  process.exit(1);
});
