@echo off
cd /d %~dp0
set HEADLESS=false
node server.js
