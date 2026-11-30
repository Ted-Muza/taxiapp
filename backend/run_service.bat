@echo off
rem Fonoviy zapusk posrednika: bez okna, s perezapuskom i zhurnalom v papke logs.
rem Zapuskaetsya planirovshchikom Windows (sm. install_autostart.bat).
cd /d "%~dp0"
if not exist logs mkdir logs
if not exist venv (
  python -m venv venv
  call venv\Scripts\activate.bat
  python -m pip install --upgrade pip >> logs\backend.log 2>&1
  pip install -r requirements.txt >> logs\backend.log 2>&1
) else (
  call venv\Scripts\activate.bat
)
:loop
echo [%date% %time%] start >> logs\backend.log
python -m uvicorn app.main:app --host 0.0.0.0 --port 8080 >> logs\backend.log 2>&1
echo [%date% %time%] stopped, restart in 5 sec >> logs\backend.log
timeout /t 5 /nobreak > nul
goto loop
