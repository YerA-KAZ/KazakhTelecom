@echo off
node "%~dp0server\server.mjs"
if errorlevel 1 pause
