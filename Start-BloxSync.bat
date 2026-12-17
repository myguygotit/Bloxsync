@echo off
setlocal
cd /d "%~dp0"

:: Create or refresh desktop shortcut
if exist "bloxsync.exe" (
    "%~dp0bloxsync.exe" shortcut >nul 2>nul
)

:: Launch the native desktop app
start "" "%~dp0BloxSyncGUI.exe"
exit /b 0
