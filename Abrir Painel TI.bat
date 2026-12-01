@echo off
rem Abre o Painel de Suporte da TI como administrador.
rem O PainelTI.ps1 precisa estar na mesma pasta deste arquivo.
if not exist "%~dp0PainelTI.ps1" (
  echo Nao achei o PainelTI.ps1 nesta pasta. Extraia o .zip inteiro antes de abrir.
  pause
  exit /b 1
)
where powershell.exe >nul 2>&1
if errorlevel 1 (
  echo O Windows nao encontrou o PowerShell.
  pause
  exit /b 1
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath 'powershell.exe' -Verb RunAs -Wait -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-NoExit','-File','""%~dp0PainelTI.ps1""'"
