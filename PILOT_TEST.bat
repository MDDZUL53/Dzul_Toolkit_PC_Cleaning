@echo off
setlocal
title DZUL TOOLKIT - PC CLEANING V2.3 - PILOT TEST
cd /d "%~dp0"

if not exist "%~dp0PC_Cleaning_V2.ps1" (
  echo ERROR: PC_Cleaning_V2.ps1 tidak ditemui.
  pause
  exit /b 2
)

echo ==========================================================
echo          DZUL TOOLKIT - PILOT / SELF TEST
echo ==========================================================
echo.
echo Ujian ini hanya semak compatibility, permission dan command Windows.
echo Ia TIDAK memadam TEMP, tidak scan, tidak repair dan tidak optimize drive.
echo.
echo Selepas UAC, keputusan sebenar akan dipaparkan dalam window Administrator.
echo.

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0PC_Cleaning_V2.ps1" -SelfTest
exit /b
