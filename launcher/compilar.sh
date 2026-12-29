#!/bin/sh
# Compila o launcher com o mono (no Windows: compilar.bat, com o csc do proprio Windows).
# REF aponta para as referencias do .NET Framework 4.5. Sem elas o mono aceita
# funcoes que o Windows nao tem, e o programa para na hora de usar uma.
cd "$(dirname "$0")"
R="-r:System.Windows.Forms -r:System.Drawing -r:System.IO.Compression -r:System.IO.Compression.FileSystem"
REF="${REF:-../ref45}"
if [ -f "$REF/mscorlib.dll" ]; then
	R="-nostdlib -noconfig"
	for f in mscorlib System System.Core System.Windows.Forms System.Drawing System.IO.Compression System.IO.Compression.FileSystem; do R="$R -r:$REF/$f.dll"; done
else
	echo "aviso: sem as referencias do .NET 4.5"
fi
S=""
for f in fundo.jpg logo.png foulu.png icone.ico overlock-latin-400-normal.ttf overlock-latin-700-normal.ttf overlock-latin-900-normal.ttf; do S="$S -resource:$f,$f"; done
mcs -langversion:5 -target:winexe -platform:anycpu -optimize+ -win32icon:icone.ico $R $S "$@" -out:"${SAIDA:-Breath of Embers.exe}" Motor.cs Ajustes.cs Artes.cs Janela.cs
