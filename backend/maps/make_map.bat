@echo off
rem Makes the map file for the app: uzbekistan.pmtiles (next to this file).
rem Double click to run. Internet is needed. Takes a few minutes.
cd /d "%~dp0"

echo.
echo 1) Open https://maps.protomaps.com/builds in the browser
echo 2) Copy the address of the NEWEST build (it ends with .pmtiles),
echo    for example https://build.protomaps.com/20261130.pmtiles
echo.
set /p SRC=Paste the address here and press Enter: 
if "%SRC%"=="" (
  echo No address entered.
  pause
  exit /b 1
)

if not exist pmtiles.exe (
  echo Downloading the pmtiles program...
  powershell -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $r=Invoke-RestMethod https://api.github.com/repos/protomaps/go-pmtiles/releases/latest; $a=$r.assets | Where-Object { $_.name -match '(?i)windows.*(x86_64|amd64).*\.zip$' } | Select-Object -First 1; Invoke-WebRequest $a.browser_download_url -OutFile pm.zip; Expand-Archive pm.zip -DestinationPath . -Force; Remove-Item pm.zip"
)
if not exist pmtiles.exe (
  echo Could not download pmtiles. Download it by hand from
  echo https://github.com/protomaps/go-pmtiles/releases  - Windows x86_64 -
  echo and put pmtiles.exe next to this file.
  pause
  exit /b 1
)

echo Cutting out Uzbekistan up to zoom 14. Please wait...
pmtiles.exe extract "%SRC%" uzbekistan.pmtiles --bbox=55.9,37.1,73.2,45.6 --maxzoom=14
if errorlevel 1 (
  echo Failed. Check the build address and the internet, then run this file again.
  pause
  exit /b 1
)

echo.
echo Done: uzbekistan.pmtiles is next to this file.
echo No need to restart the backend.
pause
