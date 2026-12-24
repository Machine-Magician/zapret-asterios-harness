@echo off
setlocal EnableExtensions
setlocal DisableDelayedExpansion

set "Path=%SystemRoot%\System32;%SystemRoot%\System32\WindowsPowerShell\v1.0\;%~dp0bin"

if "%~1"=="run" goto :MAIN

set ps_args="""%~f0""" run
set ps_args=%ps_args:'=''%

setlocal EnableDelayedExpansion
"powershell.exe" -NoProfile -Command "Start-Process -FilePath 'cmd.exe' -ArgumentList '/c \"!ps_args!\"' -Verb RunAs"
exit /b

:MAIN
if exist "%~dp0.unblocked" goto :RUN_MENU

for /R "%~dp0" %%i in (*) do @echo. > "%%i:Zone.Identifier" 2>nul
echo. > "%~dp0.unblocked"

:RUN_MENU
"%~dp0bin\bash.exe" --login -i "%~dp0bin\menu.sh"
