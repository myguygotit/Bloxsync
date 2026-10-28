@echo off
title BloxSync - Roblox Studio Sync
color 0B
setlocal
cd /d "%~dp0"

echo =======================================================
echo              BloxSync - Studio Sync Engine
echo =======================================================
echo.

:: 1. Ensure Node.js is located
where node >nul 2>nul
if %errorlevel% neq 0 (
    if exist "%LOCALAPPDATA%\Programs\node\node-v20.18.0-win-x64\node.exe" (
        set "PATH=%LOCALAPPDATA%\Programs\node\node-v20.18.0-win-x64;%PATH%"
    ) else (
        echo [!] Node.js runtime not detected in standard path.
    )
)

:: 2. Create Desktop Shortcut for convenient access
node scripts\create-desktop-shortcut.js >nul 2>nul

:: 3. Launch browser dashboard after 1.5s in background
start "" /b cmd /c "timeout /t 2 /nobreak >nul && start http://localhost:38888"

:: 4. Start the BloxSync Server & Studio Sync Engine
echo [*] Starting Server & Synchronization Engine...
echo [*] Web Dashboard: http://localhost:38888
echo.
node src\server.js
pause
