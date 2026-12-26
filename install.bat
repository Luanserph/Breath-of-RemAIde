@echo off
rem Fetches the right version of bof4-recomp, applies the changes and builds.
rem First time: drag the game's .bin onto this file.
rem To update: play.bat calls this file by itself when there is a new version.
setlocal DisableDelayedExpansion
cd /d "%~dp0"
set "BIN=%~f1"
set "BASE=8906ac0181269f2f9845b8f4d2cd9e44de643fc4"
if not defined BIN for %%f in ("disco\*.bin") do if not defined BIN set "BIN=%%~ff"
if exist "bof4-recomp\Breath of Fire IV (Track 1).bin" goto temimagem
if not defined BIN (echo ERROR: drag the game's .bin file onto install.bat. & goto falhou)
if not exist "%BIN%" (echo ERROR: the game's .bin was not found. & goto falhou)
:temimagem

where git >nul 2>nul || (echo ERROR: Git is missing: https://git-scm.com & goto falhou)
where odin >nul 2>nul && goto temodin
for /d %%d in ("%~dp0odin*") do if exist "%%~fd\odin.exe" set "PATH=%%~fd;%PATH%"
for /d %%d in ("%~dp0odin*") do for /d %%e in ("%%~fd\*") do if exist "%%~fe\odin.exe" set "PATH=%%~fe;%PATH%"
where odin >nul 2>nul || (echo ERROR: Odin is missing. Get the Windows zip at & echo https://github.com/odin-lang/Odin/releases/tag/dev-2026-10 & echo and extract it to a folder named odin in here. & goto falhou)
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
if exist bof4-recomp (echo ERROR: the bof4-recomp folder is left from an unfinished try. Delete it and run this again. & goto falhou)
git clone -c core.autocrlf=false https://github.com/plaught-armor/bof4-recomp.git || goto falhou
git -C bof4-recomp checkout -q %BASE% || goto falhou
git -C bof4-recomp submodule update --init || goto falhou
goto aplicar

:atualizar
rem Puts the code back as it was and applies this version's changes. Saves, photos,
rem settings and the disc image stay as they are.
echo Updating what is installed...
git -C bof4-recomp checkout -q -f %BASE% -- . || goto falhou
git -C bof4-recomp clean -fdq port/src/qol port/src/scene || goto falhou
git -C bof4-recomp\ps-recomp checkout -q -f HEAD -- . || goto falhou
git -C bof4-recomp\ps-recomp clean -fdq psx || goto falhou
:aplicar
git -C bof4-recomp apply --ignore-whitespace "%~dp0patches\jogo.patch" || goto falhou
git -C bof4-recomp\ps-recomp apply --ignore-whitespace "%~dp0patches\ps-recomp.patch" || goto falhou
echo ok> bof4-recomp\.remake-ok

:disco
rem The whole image goes in as one track, with a .cue of its own.
if exist "bof4-recomp\Breath of Fire IV (Track 1).bin" goto cue
echo Copying the disc image...
copy /y "%BIN%" "bof4-recomp\Breath of Fire IV (Track 1).bin" >nul || goto falhou
:cue
> "bof4-recomp\Breath of Fire IV.cue" echo FILE "Breath of Fire IV (Track 1).bin" BINARY
>> "bof4-recomp\Breath of Fire IV.cue" echo   TRACK 01 MODE2/2352
>> "bof4-recomp\Breath of Fire IV.cue" echo     INDEX 01 00:00:00
if not exist bof4-recomp\port\bof4.ini copy bof4.ini bof4-recomp\port\bof4.ini >nul
if not exist bof4-recomp\port\hd mkdir bof4-recomp\port\hd
rem The HD packs are optional and are not in the repository.
if exist hd\ui.hd copy /y hd\ui.hd bof4-recomp\port\hd\ui.hd >nul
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
echo Building. It can take several minutes and some 10 GB of RAM.
cd bof4-recomp
call setup.bat
if errorlevel 1 (echo ERROR: the build stopped. The last lines above say why. & goto falhou)
cd /d "%~dp0"
copy /y versao.txt bof4-recomp\.remake-versao >nul
if defined REMAKE_AUTO exit /b 0
echo.
echo Done. To play, open play.bat.
pause
exit /b 0

:aberto
echo ERROR: the game is open. Close it and try again.
goto falhou

:semvs
echo ERROR: Visual Studio Build Tools with "Desktop development with C++" are missing:
echo https://visualstudio.microsoft.com/visual-cpp-build-tools/
:falhou
echo.
pause
exit /b 1
