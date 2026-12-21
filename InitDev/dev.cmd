@echo off
setlocal
set "PSModulePath="
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0core\initdev.ps1" %*
exit /b %ERRORLEVEL%
