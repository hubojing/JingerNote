@echo off
REM Flutter console script

set FLUTTER_HOME=%~dp0
set PATH=%FLUTTER_HOME%bin;%PATH%

echo Flutter console initialized
echo Type 'flutter help' for available commands
cmd /k
