@echo off
rem Vyklyuchaet avtozapusk posrednika i ostanavlivaet ego.
net session > nul 2>&1
if errorlevel 1 (
  echo Nuzhny prava administratora: pravaya knopka - Zapusk ot imeni administratora.
  pause
  exit /b 1
)
schtasks /end /tn "TarvuzTaxiBackend" > nul 2>&1
schtasks /delete /tn "TarvuzTaxiBackend" /f
echo Avtozapusk vyklyuchen.
pause
