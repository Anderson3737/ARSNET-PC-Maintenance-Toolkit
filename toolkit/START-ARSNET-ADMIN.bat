@echo off
setlocal EnableExtensions
title ARSNET PC Maintenance Toolkit (Administrador)
cd /d "%~dp0"

if not exist "%~dp0arsnet.ps1" goto :notextracted

set "ARS_PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%ARS_PS%" set "ARS_PS=powershell.exe"

rem -Elevate: si no es administrador, ARSNET se relanza con UAC en una ventana nueva.
"%ARS_PS%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0arsnet.ps1" -Elevate %*
set "ARS_RC=%ERRORLEVEL%"
if not "%ARS_RC%"=="0" (
  echo.
  echo   ARSNET termino con codigo %ARS_RC%. Consulta README.md, seccion "Solucion de problemas".
  echo.
  pause
)
exit /b %ARS_RC%

:notextracted
echo.
echo   [ERROR] No se encuentran los archivos de ARSNET junto a este .bat.
echo   Extrae el ZIP completo (clic derecho, "Extraer todo...") y ejecuta desde la carpeta extraida.
echo.
pause
exit /b 1
