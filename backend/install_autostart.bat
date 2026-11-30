@echo off
rem Vklyuchaet avtozapusk posrednika pri starte Windows.
rem Zapuskat PRAVOY knopkoy - "Zapusk ot imeni administratora".
net session > nul 2>&1
if errorlevel 1 (
  echo Nuzhny prava administratora: pravaya knopka - Zapusk ot imeni administratora.
  pause
  exit /b 1
)
schtasks /create /tn "TarvuzTaxiBackend" /tr "\"%~dp0run_service.bat\"" /sc onstart /delay 0001:00 /ru SYSTEM /rl highest /f
if errorlevel 1 (
  echo Ne udalos sozdat zadachu.
  pause
  exit /b 1
)
schtasks /run /tn "TarvuzTaxiBackend"
echo.
echo Gotovo. Posrednik zapushchen v fone i budet startovat vmeste s Windows.
echo Zhurnal: %~dp0logs\backend.log
pause
