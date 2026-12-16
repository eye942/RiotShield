@echo off
setlocal
set "dest=%LOCALAPPDATA%\IntentionalLauncher\bin\Launch.ps1"
if not exist "%dest%" (
  echo No existing installation found. Run Install.cmd instead.
  pause
  exit /b 1
)
echo Close all Intentional Launcher windows before updating.
pause
copy /y "%dest%" "%dest%.previous" >nul || goto failed
copy /y "%~dp0Launch.ps1" "%dest%" >nul || goto failed
echo Updated. Existing shortcuts and settings are unchanged.
pause
exit /b 0
:failed
echo Update failed. Check the destination and permissions.
pause
exit /b 1
