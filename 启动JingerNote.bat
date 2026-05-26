@echo off
chcp 65001 >nul
echo ==========================================
echo    JingerNote 日记应用
echo ==========================================
echo.
echo 正在启动 Web 版...
echo.
cd /d "%~dp0"
start "" "build\web\index.html"
echo.
echo 如果浏览器没有自动打开，请手动访问：
echo %~dp0build\web\index.html
echo.
echo 按任意键关闭此窗口...
pause >nul
