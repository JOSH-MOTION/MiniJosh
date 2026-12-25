@echo off
setlocal
set "MINIJOSH_UPDATE="
if "%~1"=="/update" set "MINIJOSH_UPDATE=1"
title Mini Josh
cd /d "%~dp0"
if not exist "Sources\Program.cs" goto unzip

set "CSC=%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if not exist "%CSC%" set "CSC=%WINDIR%\Microsoft.NET\Framework\v4.0.30319\csc.exe"
if not exist "%CSC%" goto nonet

set "DEST=%LOCALAPPDATA%\MiniJosh"
set "NEW=%TEMP%\MiniJosh-new.exe"
if exist "%NEW%" del /q "%NEW%"

echo Building Mini Josh...
"%CSC%" /nologo /optimize /target:winexe /win32icon:app.ico /win32manifest:app.manifest /r:System.dll /r:System.Core.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll /r:System.Management.dll "/out:%NEW%" Sources\Core.cs Sources\Native.cs Sources\Pet.cs Sources\Play.cs Sources\Talk.cs Sources\Update.cs Sources\Program.cs > build.log 2>&1
if not exist "%NEW%" goto failed

if defined MINIJOSH_UPDATE goto swap
taskkill /im MiniJosh.exe /f >nul 2>&1
ping -n 2 127.0.0.1 >nul
:swap
if not exist "%DEST%\Resources" mkdir "%DEST%\Resources"
copy /y "Resources\*.png" "%DEST%\Resources\" >nul
rem A running program can be renamed but not overwritten.
if exist "%DEST%\MiniJosh.old" del /q "%DEST%\MiniJosh.old" >nul 2>&1
if exist "%DEST%\MiniJosh.exe" move /y "%DEST%\MiniJosh.exe" "%DEST%\MiniJosh.old" >nul
copy /y "%NEW%" "%DEST%\MiniJosh.exe" >nul
if errorlevel 1 goto undo
del /q "%NEW%"
if defined MINIJOSH_UPDATE exit /b 0

powershell -NoProfile -Command "$s=(New-Object -ComObject WScript.Shell).CreateShortcut([Environment]::GetFolderPath('Programs')+'\Mini Josh.lnk');$s.TargetPath=$env:LOCALAPPDATA+'\MiniJosh\MiniJosh.exe';$s.Save()" >nul 2>&1

start "" "%DEST%\MiniJosh.exe"
echo Done! Look at the bottom right of your screen.
echo Next time, open "Mini Josh" from the Start menu.
ping -n 6 127.0.0.1 >nul
exit /b 0

:unzip
echo Please unzip first: right-click the zip file, choose "Extract All",
echo then open the new folder and double-click install.bat again.
pause
exit /b 1

:nonet
echo This PC needs Microsoft .NET Framework 4.8, a free download from Microsoft.
echo Install it, then run this again.
pause
exit /b 1

:undo
if exist "%DEST%\MiniJosh.old" move /y "%DEST%\MiniJosh.old" "%DEST%\MiniJosh.exe" >nul
:failed
if defined MINIJOSH_UPDATE exit /b 1
echo.
type build.log
echo.
echo The build failed. Send Claude the file build.log from this folder.
pause
exit /b 1
