@echo off
rem Baixa o bof4-recomp na versao certa, aplica as mudancas e compila.
rem Primeira vez: arraste o .bin do jogo para cima deste arquivo.
rem Para atualizar: o jogar.bat chama este arquivo sozinho quando ha versao nova.
setlocal DisableDelayedExpansion
cd /d "%~dp0"
set "BIN=%~f1"
set "BASE=8906ac0181269f2f9845b8f4d2cd9e44de643fc4"
if not defined BIN for %%f in ("disco\*.bin") do if not defined BIN set "BIN=%%~ff"
if exist "bof4-recomp\Breath of Fire IV (Track 1).bin" goto temimagem
if not defined BIN (echo ERRO: arraste o arquivo .bin do jogo para cima do instalar.bat. & goto falhou)
if not exist "%BIN%" (echo ERRO: nao achei o .bin do jogo. & goto falhou)
:temimagem

where git >nul 2>nul || (echo ERRO: falta o Git: https://git-scm.com & goto falhou)
where odin >nul 2>nul && goto temodin
for /d %%d in ("%~dp0odin*") do if exist "%%~fd\odin.exe" set "PATH=%%~fd;%PATH%"
for /d %%d in ("%~dp0odin*") do for /d %%e in ("%%~fd\*") do if exist "%%~fe\odin.exe" set "PATH=%%~fe;%PATH%"
where odin >nul 2>nul || (echo ERRO: falta o Odin. Baixe o zip de Windows em & echo https://github.com/odin-lang/Odin/releases/tag/dev-2026-10 & echo e extraia numa pasta chamada odin aqui dentro. & goto falhou)
:temodin

if defined VSCMD_VER goto temvs
set "VSW=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
if not exist "%VSW%" goto semvs
set "VSDIR="
for /f "usebackq delims=" %%v in (`"%VSW%" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do set "VSDIR=%%v"
if not defined VSDIR goto semvs
call "%VSDIR%\VC\Auxiliary\Build\vcvars64.bat" >nul
if errorlevel 1 goto semvs
:temvs

if exist bof4-recomp\.remake-ok goto atualizar
if exist bof4-recomp (echo ERRO: a pasta bof4-recomp ficou de uma tentativa incompleta. Apague-a e rode de novo. & goto falhou)
git clone -c core.autocrlf=false https://github.com/plaught-armor/bof4-recomp.git || goto falhou
git -C bof4-recomp checkout -q %BASE% || goto falhou
git -C bof4-recomp submodule update --init || goto falhou
goto aplicar

:atualizar
rem Volta o codigo ao original e aplica as mudancas desta versao. Saves, fotos,
rem ajustes e a imagem do jogo ficam como estao.
echo Atualizando o que ja esta instalado...
git -C bof4-recomp checkout -q -f %BASE% -- . || goto falhou
git -C bof4-recomp clean -fdq port/src/qol port/src/scene || goto falhou
git -C bof4-recomp\ps-recomp checkout -q -f HEAD -- . || goto falhou
git -C bof4-recomp\ps-recomp clean -fdq psx || goto falhou
:aplicar
git -C bof4-recomp apply --ignore-whitespace "%~dp0patches\jogo.patch" || goto falhou
git -C bof4-recomp\ps-recomp apply --ignore-whitespace "%~dp0patches\ps-recomp.patch" || goto falhou
echo ok> bof4-recomp\.remake-ok

:disco
rem A imagem inteira entra como uma faixa so, com um .cue proprio.
if exist "bof4-recomp\Breath of Fire IV (Track 1).bin" goto cue
echo Copiando a imagem do jogo...
copy /y "%BIN%" "bof4-recomp\Breath of Fire IV (Track 1).bin" >nul || goto falhou
:cue
> "bof4-recomp\Breath of Fire IV.cue" echo FILE "Breath of Fire IV (Track 1).bin" BINARY
>> "bof4-recomp\Breath of Fire IV.cue" echo   TRACK 01 MODE2/2352
>> "bof4-recomp\Breath of Fire IV.cue" echo     INDEX 01 00:00:00
if not exist bof4-recomp\port\bof4.ini copy bof4.ini bof4-recomp\port\bof4.ini >nul
if not exist bof4-recomp\port\hd mkdir bof4-recomp\port\hd
copy /y hd\ui.hd bof4-recomp\port\hd\ui.hd >nul || goto falhou
if not exist hd\filme.1 goto semfilme
copy /y hd\filme.* bof4-recomp\port\hd\ >nul || goto falhou
:semfilme
if exist hd\titulo.hd copy /y hd\titulo.* bof4-recomp\port\hd\ >nul
if exist hd\mundi.hd copy /y hd\mundi.hd bof4-recomp\port\hd\ >nul
if exist hd\luta.hd copy /y hd\luta.hd bof4-recomp\port\hd\ >nul
if exist hd\mapas.1 del /q bof4-recomp\port\hd\mapas.* 2>nul
if exist hd\mapas.1 copy /y hd\mapas.* bof4-recomp\port\hd\ >nul
if not exist bof4-recomp\port\bof4.exe goto livre
2>nul (>>"bof4-recomp\port\bof4.exe" (call )) || goto aberto
:livre
echo Compilando. Pode demorar varios minutos e usar uns 10 GB de RAM.
cd bof4-recomp
call setup.bat
if errorlevel 1 (echo ERRO: a compilacao parou. Copie as ultimas linhas acima e me mande. & goto falhou)
cd /d "%~dp0"
rem A SDL oficial 2.32.10 (libsdl.org): a que vem com o Odin e antiga e nao sincroniza com o monitor.
if exist SDL2.dll copy /y SDL2.dll bof4-recomp\port\SDL2.dll >nul || goto falhou
copy /y versao.txt bof4-recomp\.remake-versao >nul
if defined REMAKE_AUTO exit /b 0
echo.
echo Pronto. Para jogar, abra o jogar.bat.
pause
exit /b 0

:aberto
echo ERRO: o jogo esta aberto. Feche e tente de novo.
goto falhou

:semvs
echo ERRO: falta o Visual Studio Build Tools com "Desenvolvimento para desktop com C++":
echo https://visualstudio.microsoft.com/visual-cpp-build-tools/
:falhou
echo.
pause
exit /b 1
