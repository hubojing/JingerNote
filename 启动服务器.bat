@echo off
chcp 65001 >nul
echo ==========================================
echo    JingerNote Web Server
echo ==========================================
echo.

cd /d "%~dp0"

echo Checking Python...
python --version >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Python not found!
    echo Please install Python 3 from: https://www.python.org/downloads/
    pause
    exit /b 1
)

echo Python found!
echo Starting server...
echo.
echo ==========================================
echo  Server will start at: http://localhost:8080
echo  Press Ctrl+C to stop
echo ==========================================
echo.

python server.py

if errorlevel 1 (
    echo.
    echo [ERROR] Server failed to start!
    pause
)
