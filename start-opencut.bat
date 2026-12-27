@echo off
rem Starts OpenCut AI on this Windows PC. Double-click this file. Needs Docker Desktop.
setlocal
cd /d "%~dp0"
title OpenCut AI

docker info >nul 2>&1
if errorlevel 1 (
  echo Docker Desktop is not running.
  echo Start Docker Desktop, wait until it says it is running, then double-click this file again.
  pause
  exit /b 1
)

rem Use the address of the network adapter that carries the default route (the LAN address).
for /f "delims=" %%I in ('powershell -NoProfile -Command "$r = Get-NetRoute -DestinationPrefix '0.0.0.0/0' | Sort-Object RouteMetric | Select-Object -First 1; (Get-NetIPAddress -InterfaceIndex $r.InterfaceIndex -AddressFamily IPv4).IPAddress"') do set "HOST_IP=%%I"

if "%HOST_IP%"=="" (
  echo Could not find this computer's network address.
  pause
  exit /b 1
)

echo This computer's address: %HOST_IP%
> .env echo HOST_IP=%HOST_IP%

docker compose -p opencut-ai -f opencut-ai.yml up -d
if errorlevel 1 (
  echo Startup failed. Read the messages above.
  pause
  exit /b 1
)

echo.
echo Opening the certificate page. Install the certificate once, then open https://%HOST_IP%:3443
start "" "http://%HOST_IP%:8080/install-certificate"
echo.
echo OpenCut AI is starting. The first start can take several minutes while the AI model downloads.
echo Later, open https://%HOST_IP%:3443 in Chrome.
pause
