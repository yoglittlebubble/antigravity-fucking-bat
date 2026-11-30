@echo off
chcp 65001 >nul
setlocal
set "PORT=%~1"
if "%PORT%"=="" set "PORT=7892"

echo [1] proxy port %PORT%
powershell -NoProfile -Command "if (Test-NetConnection -ComputerName 127.0.0.1 -Port %PORT% -InformationLevel Quiet) { '  listening' } else { '  NOT listening' }"

echo [2] egress through proxy
curl.exe -s --max-time 15 --socks5-hostname 127.0.0.1:%PORT% https://www.cloudflare.com/cdn-cgi/trace 2>nul | findstr /b /c:"ip=" /c:"loc=" /c:"colo="

echo [3] egress direct
curl.exe -s --max-time 15 --noproxy "*" https://www.cloudflare.com/cdn-cgi/trace 2>nul | findstr /b /c:"ip=" /c:"loc=" /c:"colo="

echo.
echo loc must be US/JP/SG - HK and CN are rejected by Google.
endlocal
pause
