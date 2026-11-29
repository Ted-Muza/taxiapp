@echo off
rem Запуск посредника на сервере с Такси-Мастером.
cd /d "%~dp0"
if not exist .env (
  echo Net fayla .env. Skopiruyte .env.example v .env i zapolnite.
  pause
  exit /b 1
)
if not exist venv (
  python -m venv venv
  call venv\Scripts\activate.bat
  python -m pip install --upgrade pip
  pip install -r requirements.txt
) else (
  call venv\Scripts\activate.bat
)
python -m uvicorn app.main:app --host 0.0.0.0 --port 8080
pause
