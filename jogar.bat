@echo off
rem Abre o jogo. Se houver versao nova do projeto nesta pasta, instala antes.
setlocal DisableDelayedExpansion
cd /d "%~dp0"
call :versoes
if "%NOVA%"=="%TEM%" goto jogar
echo Instalando a versao %NOVA% antes de abrir. Leva alguns minutos, so desta vez.
set "REMAKE_AUTO=1"
rem Numa janela interna: se ela morrer, esta continua e avisa.
cmd /d /c instalar.bat
call :versoes
if "%NOVA%"=="%TEM%" goto jogar
echo.
echo A versao %NOVA% nao foi instalada. O motivo esta acima, nesta janela.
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
