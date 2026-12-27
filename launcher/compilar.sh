#!/bin/sh
# Compila o launcher com o mono (no Windows: compilar.bat, com o csc do proprio Windows).
cd "$(dirname "$0")"
R="-r:System.Windows.Forms -r:System.Drawing -r:System.IO.Compression -r:System.IO.Compression.FileSystem"
for f in fundo.jpg logo.png foulu.png icone.ico overlock-latin-400-normal.ttf overlock-latin-700-normal.ttf overlock-latin-900-normal.ttf; do S="$S -resource:$f,$f"; done
mcs -langversion:5 -target:winexe -platform:anycpu -optimize+ -win32icon:icone.ico $R $S "$@" -out:"${SAIDA:-Breath of Embers.exe}" Motor.cs Ajustes.cs Janela.cs
