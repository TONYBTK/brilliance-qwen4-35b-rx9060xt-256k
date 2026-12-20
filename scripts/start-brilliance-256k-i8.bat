@echo off
chcp 65001 > nul
title Brilliance Server - Qwen4-35B-A3B UNCENSORED IQ4R-V4 256K i8 (AMD RX 9060 XT gfx1200)

set "BRL_ROOT=<BRILLIANCE_DIR>"
set "BRL_SERVE=%BRL_ROOT%\serve.ps1"
set "BRL_PY=%BRL_ROOT%\runtime\python\python.exe"
set "BRL_DASH=%BRL_ROOT%\dashboard\dashboard.py"
set "BRL_PROFILE=qwen4-uncensored-256k-turbo"
set "BRL_YAML=%BRL_ROOT%\user\profiles\%BRL_PROFILE%.yaml"
set "RADIANCE_HC_QUANT_E4M3=1"

echo ======================================================================
echo  Brilliance HIP GPU Server - v2026.12.18-r2 (Radiance v2.10.1 / gfx1200)
echo  Profile:   %BRL_YAML%
echo  Model:     Qwen4-35B-A3B-Uncensored IQ4R-V4 + DFlash2 (PLE Disk, Vision RAM)
echo  Context:   256K / 262144, KV i8, kv-streaming 49152, host-pool 7040 MiB, headroom 960 MiB, ckpt 8
echo  Opt:       RADIANCE_HC_QUANT_E4M3=1, draft-coupling=on, draft-depth=adaptive (0.8), lawless=3
echo  Device:    AMD Radeon RX 9060 XT 16GB (PCI Bus 3, RDNA4 gfx1200)
echo  Web UI:    http://127.0.0.1:8338/  (Dashboard ready; browser NOT auto-opened)
echo  Health:    http://127.0.0.1:8082/health
echo  OpenAI:    http://127.0.0.1:8082/v1/chat/completions
echo  Anthropic: http://127.0.0.1:8082/v1/messages
echo  Exit:      Close this window [X] or press Ctrl+C to stop gracefully
echo ======================================================================
echo.

if not exist "%BRL_SERVE%" goto missing_serve
if not exist "%BRL_YAML%" goto missing_yaml

cd /d "%BRL_ROOT%"

if exist "%BRL_PY%" if exist "%BRL_DASH%" (
    start /b "" "%BRL_PY%" -E -s -B "%BRL_DASH%" --port 8338 --observe 8082
)

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%BRL_SERVE%" %BRL_PROFILE% -Bus 3 -NoPrompt
set "BRL_RC=%errorlevel%"

powershell.exe -NoProfile -Command "Get-CimInstance Win32_Process | Where-Object { $_.Name -eq 'python.exe' -and $_.CommandLine -like '*dashboard.py*--port 8338*--observe 8082*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -ErrorAction SilentlyContinue }" >nul 2>&1

if not "%BRL_RC%"=="0" goto server_failed
goto :eof

:missing_serve
echo [ERROR] Brilliance launcher not found: "%BRL_SERVE%"
pause
exit /b 1

:missing_yaml
echo [ERROR] Profile not found: "%BRL_YAML%"
pause
exit /b 1

:server_failed
echo.
echo [ERROR] Brilliance server exited with an error (code %BRL_RC%).
pause
exit /b 1
