@echo off
title VS Copilot Desktop Agent - Single Desktop Hub
cd /d "%~dp0"
echo Starting Developer Copilot Desktop Agent Hub...
node "%~dp0server\local-desktop-server.js" --open-app
