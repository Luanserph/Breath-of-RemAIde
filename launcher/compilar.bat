@echo off
rem Compila o launcher com o csc que ja vem no Windows.
cd /d "%~dp0"
set "CSC=%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
"%CSC%" /nologo /target:winexe /optimize+ /win32icon:icone.ico /r:System.Windows.Forms.dll /r:System.Drawing.dll /r:System.IO.Compression.dll /r:System.IO.Compression.FileSystem.dll /resource:fundo.jpg /resource:logo.png /resource:foulu.png /resource:icone.ico /resource:overlock-latin-400-normal.ttf /resource:overlock-latin-700-normal.ttf /resource:overlock-latin-900-normal.ttf /out:"..\Breath of Embers.exe" Motor.cs Ajustes.cs Artes.cs Janela.cs
pause
