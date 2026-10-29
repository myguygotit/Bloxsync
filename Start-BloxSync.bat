@echo off
setlocal
cd /d "%~dp0"

:: Create or refresh desktop shortcut
if exist "scripts\create-desktop-shortcut.js" (
    where node >nul 2>nul
    if %errorlevel% equ 0 (
        node scripts\create-desktop-shortcut.js >nul 2>nul
    ) else if exist "%LOCALAPPDATA%\Programs\node\node-v20.18.0-win-x64\node.exe" (
        "%LOCALAPPDATA%\Programs\node\node-v20.18.0-win-x64\node.exe" scripts\create-desktop-shortcut.js >nul 2>nul
    )
)

:: Launch the native desktop app
start "" "%~dp0BloxSyncGUI.exe"
exit /b 0
