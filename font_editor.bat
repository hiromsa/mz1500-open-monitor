@echo off
setlocal
cd /d "%~dp0"
where python >nul 2>nul
if %ERRORLEVEL%==0 (
    python "%~dp0tools\font_editor\server.py" %*
) else (
    py -3 "%~dp0tools\font_editor\server.py" %*
)
if %ERRORLEVEL% neq 0 pause
