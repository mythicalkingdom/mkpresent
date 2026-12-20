@echo off
rem Build the Windows installer on Windows: installer\Output\mkpresent-<version>-setup.exe   (see installer\README.md)
rem Needs a 64 bit Lazarus (lazbuild on the PATH, with BGRABitmap and BGRAControls) and Inno Setup 6 (iscc on the PATH).
setlocal
cd /d "%~dp0\.."
for /f "tokens=2 delims='" %%v in ('findstr /b /c:"  VERSION = " src\uVersion.pas') do set VERSION=%%v
if not exist build mkdir build
if not exist build\gui-units mkdir build\gui-units
lazbuild --ws=win32 gui\mkpresent.lpi
if errorlevel 1 exit /b 1
where iscc >nul 2>nul
if errorlevel 1 (
  echo iscc.exe from Inno Setup 6 was not found on the PATH.  Install it with: winget install JRSoftware.InnoSetup
  exit /b 1
)
iscc /DMyVersion=%VERSION% installer\mkpresent.iss
endlocal
