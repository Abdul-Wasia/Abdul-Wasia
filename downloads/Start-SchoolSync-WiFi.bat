@echo off
setlocal
set "PROJECT_DIR=%~dp0.."
pushd "%PROJECT_DIR%"

if not exist ".venv\Scripts\python.exe" (
    echo SchoolSync Python environment was not found.
    echo Open the project folder and create its .venv first.
    pause
    exit /b 1
)

for /f "delims=" %%I in ('powershell.exe -NoProfile -Command "$a = Get-NetIPAddress -AddressFamily IPv4 -InterfaceAlias 'Wi-Fi' -ErrorAction SilentlyContinue ^| Where-Object { $_.IPAddress -notlike '169.254.*' } ^| Select-Object -First 1 -ExpandProperty IPAddress; if ($a) { $a }"') do set "SCHOOLSYNC_LAN_HOST=%%I"

if not defined SCHOOLSYNC_LAN_HOST (
    echo Could not find an IPv4 address for the Wi-Fi adapter.
    echo Connect this computer to Wi-Fi, then run this file again.
    pause
    exit /b 1
)

for /f "delims=" %%P in ('powershell.exe -NoProfile -Command "(Get-NetConnectionProfile -InterfaceAlias 'Wi-Fi' -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty NetworkCategory)"') do set "WIFI_PROFILE=%%P"

if /I "%WIFI_PROFILE%"=="Public" (
    echo Windows marks this Wi-Fi as Public. Incoming phone connections may be blocked.
    echo Only on a trusted home or school Wi-Fi, set its Windows network profile to Private.
    echo Do not change this on public Wi-Fi.
    echo.
)

set "DEBUG=false"
set "SCHOOLSYNC_LAN_MODE=true"
for /f %%K in ('".venv\Scripts\python.exe" -c "import secrets; print(secrets.token_hex(32))"') do set "SECRET_KEY=%%K"

if not defined SECRET_KEY (
    echo Could not create a temporary secure session key.
    pause
    exit /b 1
)

echo Starting SchoolSync for devices on this Wi-Fi...
echo On your phone, connect to: http://%SCHOOLSYNC_LAN_HOST%:5000
echo Keep this window open while using the app.
echo Press Ctrl+C here to stop the server.
echo.
".venv\Scripts\python.exe" app.py
echo.
echo SchoolSync server stopped.
pause
popd
