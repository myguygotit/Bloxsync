@echo off
setlocal
cd /d "%~dp0"

where node >nul 2>nul
if %errorlevel% neq 0 (
    if exist "%LOCALAPPDATA%\Programs\node\node-v20.18.0-win-x64\node.exe" (
        set "PATH=%LOCALAPPDATA%\Programs\node\node-v20.18.0-win-x64;%PATH%"
    )
)

node bin\bloxsync.js %*
