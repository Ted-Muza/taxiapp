@echo off
rem Restarts the backend that runs in the background (task TarvuzTaxiBackend).
rem Run with RIGHT click - "Run as administrator".
net session > nul 2>&1
if errorlevel 1 (
  echo Administrator rights needed: right click - Run as administrator.
  pause
  exit /b 1
)
echo Stopping the backend...
schtasks /end /tn "TarvuzTaxiBackend" > nul 2>&1
for /f "tokens=5" %%p in ('netstat -ano ^| findstr ":8080" ^| findstr LISTENING') do taskkill /F /PID %%p > nul 2>&1
timeout /t 3 /nobreak > nul
echo Starting the backend...
schtasks /run /tn "TarvuzTaxiBackend"
echo Waiting 15 seconds...
timeout /t 15 /nobreak > nul
powershell -NoProfile -Command "try { $r = Invoke-WebRequest -UseBasicParsing -Method Head http://127.0.0.1:8080/maps/uzbekistan.pmtiles; Write-Host ('MAP OK, size ' + $r.Headers['Content-Length'] + ' bytes') -ForegroundColor Green } catch { Write-Host ('MAP NOT OK: ' + $_.Exception.Message) -ForegroundColor Red }"
echo.
pause
