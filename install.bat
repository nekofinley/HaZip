@echo off
setlocal
chcp 65001 >nul

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
set "EXIT_CODE=%ERRORLEVEL%"

echo %CMDCMDLINE% | find /i "/c" >nul
if not errorlevel 1 (
    echo.
    pause
)

exit /b %EXIT_CODE%
