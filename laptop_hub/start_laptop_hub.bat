@echo off
setlocal EnableExtensions
rem ============================================================================
rem  AgriMind Laptop Hub - Windows launcher
rem  Double-click this file (or run it from cmd) to start the hub on Windows.
rem  It creates a Python virtualenv, installs dependencies, generates a secret
rem  token on first run, and starts the server. No admin rights required.
rem
rem  NOTE: USB camera (V4L2) and PipeWire/Bluetooth speaker output are Linux
rem  features. On Windows the hub runs with --no-camera; use a Raspberry Pi or
rem  WSL2 for live camera + deterrent audio. Dashboard, WhatsApp, ESP32 pump /
rem  soil, and AI chat all work natively on Windows.
rem ============================================================================

cd /d "%~dp0"
set "HUB_DIR=%CD%"
for %%I in ("%HUB_DIR%\..") do set "PROJECT_ROOT=%%~fI"
set "VENV_PY=%PROJECT_ROOT%\.venv-laptop\Scripts\python.exe"
set "ENV_FILE=%HUB_DIR%\.env.laptop"

rem --- Locate Python (prefer the 'py' launcher, then 'python') ---------------
set "PY_CMD="
where py >nul 2>nul && set "PY_CMD=py -3"
if not defined PY_CMD (
  where python >nul 2>nul && set "PY_CMD=python"
)
if not defined PY_CMD (
  echo [ERROR] Python 3 not found. Install it from https://www.python.org/downloads/
  echo         and tick "Add python.exe to PATH" during setup, then re-run.
  pause
  exit /b 1
)

rem --- Bootstrap the virtualenv on first run ---------------------------------
if not exist "%VENV_PY%" (
  echo [INIT] Creating Python virtualenv at "%PROJECT_ROOT%\.venv-laptop" ...
  %PY_CMD% -m venv "%PROJECT_ROOT%\.venv-laptop"
  if errorlevel 1 (
    echo [ERROR] Could not create the virtualenv.
    pause
    exit /b 1
  )
  "%VENV_PY%" -m pip install --upgrade pip >nul
  "%VENV_PY%" -m pip install -r "%HUB_DIR%\requirements.txt"
  if errorlevel 1 (
    echo [ERROR] Dependency install failed. Check your internet connection.
    pause
    exit /b 1
  )
)

rem --- Create a secure .env.laptop with a random token on first run ----------
if not exist "%ENV_FILE%" (
  echo [INIT] Creating "%ENV_FILE%" with a random secret token ...
  "%VENV_PY%" "%HUB_DIR%\bootstrap_env.py" "%ENV_FILE%" windows-hub-01
  echo [INIT] Done. Your access token is inside .env.laptop (keep it secret).
)

echo.
echo [SERVER] Dashboard:  http://127.0.0.1:8080
echo [SERVER] Phone app:  http://YOUR-PC-LAN-IP:8080  (find it with: ipconfig)
echo [SERVER] Access token is in laptop_hub\.env.laptop  (AGRIMIND_PI_TOKEN)
echo [SERVER] Camera/audio are Linux-only; running with --no-camera on Windows.
echo.
"%VENV_PY%" -u "%HUB_DIR%\laptop_server.py" --host 0.0.0.0 --port 8080 --no-camera

echo.
echo [SERVER] Hub stopped.
pause
endlocal
