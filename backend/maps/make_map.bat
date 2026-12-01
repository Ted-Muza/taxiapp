@echo off
chcp 65001 > nul
rem Делает файл карты Узбекистана для приложения: uzbekistan.pmtiles (рядом с этим файлом).
rem Запускать двойным щелчком. Нужен интернет. Занимает несколько минут.
cd /d "%~dp0"

echo.
echo 1) Откройте в браузере https://maps.protomaps.com/builds
echo 2) Скопируйте адрес САМОЙ СВЕЖЕЙ сборки (заканчивается на .pmtiles),
echo    например https://build.protomaps.com/20261130.pmtiles
echo.
set /p SRC=Вставьте адрес сюда и нажмите Enter: 
if "%SRC%"=="" (
  echo Адрес не введён.
  pause
  exit /b 1
)

if not exist pmtiles.exe (
  echo Скачиваю программу pmtiles...
  powershell -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $r=Invoke-RestMethod https://api.github.com/repos/protomaps/go-pmtiles/releases/latest; $a=$r.assets | Where-Object { $_.name -match '(?i)windows.*(x86_64|amd64).*\.zip$' } | Select-Object -First 1; Invoke-WebRequest $a.browser_download_url -OutFile pm.zip; Expand-Archive pm.zip -DestinationPath . -Force; Remove-Item pm.zip"
  if not exist pmtiles.exe (
    echo Не удалось скачать pmtiles. Скачайте вручную со страницы
    echo https://github.com/protomaps/go-pmtiles/releases  (Windows x86_64^) и положите pmtiles.exe рядом с этим файлом.
    pause
    exit /b 1
  )
)

echo Вырезаю Узбекистан (до 14 уровня масштаба^)...
pmtiles.exe extract "%SRC%" uzbekistan.pmtiles --bbox=55.9,37.1,73.2,45.6 --maxzoom=14
if errorlevel 1 (
  echo Не получилось. Проверьте адрес сборки и интернет, затем запустите файл ещё раз.
  pause
  exit /b 1
)

echo.
echo Готово: uzbekistan.pmtiles лежит рядом с этим файлом.
echo Перезапускать бэкенд не нужно.
pause
