@echo off
setlocal
cd /d %~dp0..\example\docs\site

echo Starting VoidLang showcase site on http://localhost:3000
where python >nul 2>nul
if %errorlevel%==0 (
    start "VoidLang Site" cmd /k "cd /d %cd% && python -m http.server 3000"
    exit /b 0
)

where py >nul 2>nul
if %errorlevel%==0 (
    start "VoidLang Site" cmd /k "cd /d %cd% && py -m http.server 3000"
    exit /b 0
)

echo Python was not found. Please install Python or replace this launcher with a Node/PowerShell host.
exit /b 1
