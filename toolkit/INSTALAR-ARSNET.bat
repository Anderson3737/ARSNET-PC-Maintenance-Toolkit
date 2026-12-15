@echo off
setlocal EnableExtensions
title Instalar ARSNET PC Maintenance Toolkit
cd /d "%~dp0"

if not exist "%~dp0Install-ARSNET.ps1" goto :notextracted

set "ARS_PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%ARS_PS%" set "ARS_PS=powershell.exe"

rem Instalacion opcional: ARSNET tambien funciona sin instalar (START-ARSNET.bat).
rem Copia ARSNET a %LOCALAPPDATA%\ARSNET (sin administrador) y crea los accesos directos.
rem Opciones: -Destination "D:\ARSNET"  -NoDesktopShortcut  -NoUninstallEntry  -IncludeTools
"%ARS_PS%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install-ARSNET.ps1" %*
set "ARS_RC=%ERRORLEVEL%"
echo.
if not "%ARS_RC%"=="0" echo   El instalador termino con codigo %ARS_RC%. Consulta README.md, seccion "Instalacion".
pause
exit /b %ARS_RC%

:notextracted
echo.
echo   [ERROR] No se encuentran los archivos de ARSNET junto a este .bat.
echo   Extrae el ZIP completo (clic derecho, "Extraer todo...") y ejecuta desde la carpeta extraida.
echo.
pause
exit /b 1
