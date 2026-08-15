@echo off
setlocal
title DZUL TOOLKIT - PC CLEANING V2.3
cd /d "%~dp0"

if not exist "%~dp0PC_Cleaning_V2.ps1" (
  echo ERROR: PC_Cleaning_V2.ps1 tidak ditemui.
  echo Pastikan semua fail toolkit berada dalam folder yang sama.
  pause
  exit /b 2
)

echo ==========================================================
echo       DZUL TOOLKIT - PC CLEANING V2.3
echo ==========================================================
echo.
echo Dzul Toolkit akan meminta Administrator melalui UAC.
echo Jika keluar UAC, tekan Yes.
echo.

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0PC_Cleaning_V2.ps1"
set "RC=%ERRORLEVEL%"

if not "%RC%"=="0" (
  echo.
  echo Toolkit tamat dengan kod: %RC%
  pause
)
exit /b %RC%
