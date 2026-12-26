@echo off
rem Starts the game. Installs first if this folder holds a newer version.
setlocal DisableDelayedExpansion
cd /d "%~dp0"
call :versoes
if "%NOVA%"=="%TEM%" goto jogar
echo Installing version %NOVA% first. It takes a few minutes, only this once.
set "REMAKE_AUTO=1"
rem In a shell of its own: if it dies, this one goes on and says so.
cmd /d /c install.bat
call :versoes
if "%NOVA%"=="%TEM%" goto jogar
echo.
echo Version %NOVA% was not installed. The reason is above, in this window.
pause
exit /b 1

:jogar
if exist personagens xcopy /y /d /e /i /q personagens bof4-recomp\port\personagens >nul
cd bof4-recomp\port
start "" bof4.exe
exit /b 0

:versoes
set "NOVA="
set "TEM="
set /p NOVA=<versao.txt
if exist bof4-recomp\.remake-versao set /p TEM=<bof4-recomp\.remake-versao
exit /b 0
