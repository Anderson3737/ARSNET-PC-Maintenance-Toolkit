@echo off
setlocal EnableExtensions
title ARSNET PC Maintenance Toolkit
cd /d "%~dp0"

if not exist "%~dp0arsnet.ps1" goto :notextracted
if not exist "%~dp0lib\Common.ps1" goto :notextracted

set "ARS_PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%ARS_PS%" set "ARS_PS=powershell.exe"

"%ARS_PS%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0arsnet.ps1" %*
set "ARS_RC=%ERRORLEVEL%"
if not "%ARS_RC%"=="0" (
  echo.
  echo   ARSNET termino con codigo %ARS_RC%.
  echo   Diagnostico del entorno:  START-ARSNET.bat -SelfTest
  echo   Guia de problemas:        README.md, seccion "Solucion de problemas"
  echo.
  pause
)
exit /b %ARS_RC%

:notextracted
echo.
echo   [ERROR] No se encuentran los archivos de ARSNET junto a este .bat.
echo.
echo   Si abriste el ZIP con doble clic, Windows solo extrajo este archivo.
echo   1. Cierra esta ventana.
echo   2. Clic derecho sobre el ZIP y elige "Extraer todo...".
echo   3. Ejecuta START-ARSNET.bat desde la carpeta extraida.
echo.
pause
exit /b 1
