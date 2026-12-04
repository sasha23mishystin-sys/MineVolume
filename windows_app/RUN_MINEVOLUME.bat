@echo off
chcp 65001 >nul
setlocal
cd /d "%~dp0"
echo ==========================================
echo             MineVolume
echo ==========================================
where py >nul 2>nul
if errorlevel 1 (echo Установите Python 3.11 или 3.12 x64 с python.org & pause & exit /b 1)
if not exist ".venv\Scripts\python.exe" (
  py -3.12 -m venv .venv
  if errorlevel 1 py -3.11 -m venv .venv
  if errorlevel 1 (echo Не удалось создать виртуальную среду & pause & exit /b 1)
)
if not exist ".venv\.ready" (
  ".venv\Scripts\python.exe" -m pip install --upgrade pip
  if errorlevel 1 goto error
  ".venv\Scripts\python.exe" -m pip install -r requirements.txt
  if errorlevel 1 goto error
  echo ready>".venv\.ready"
)
".venv\Scripts\python.exe" -m streamlit run app.py --server.address 127.0.0.1 --server.port 8501
pause
exit /b 0
:error
echo Ошибка установки зависимостей. Проверьте интернет.
pause
exit /b 1
