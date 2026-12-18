@echo off
rem Builds the Windows x64 libraries in lib\. Needs Visual Studio 2022 with the C++ tools and
rem MSYS2 with nasm and make (pacman -S --needed nasm make).
rem Set VCVARS or MSYS2_ROOT if they are not in the default locations.
setlocal

if not defined VCVARS set "VCVARS=C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat"
if not defined MSYS2_ROOT set "MSYS2_ROOT=C:\msys64"

if not exist "%VCVARS%" (
  echo vcvars64.bat not found: %VCVARS%
  exit /b 1
)
if not exist "%MSYS2_ROOT%\msys2_shell.cmd" (
  echo MSYS2 not found: %MSYS2_ROOT%
  exit /b 1
)

call "%VCVARS%" >nul
if errorlevel 1 exit /b 1

cd /d "%~dp0"
"%MSYS2_ROOT%\msys2_shell.cmd" -msys -defterm -no-start -use-full-path -here -c "./build_windows_x64.sh"
exit /b %ERRORLEVEL%
