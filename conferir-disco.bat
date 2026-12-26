@echo off
rem Confere a imagem do Breath of Fire IV. So le o .bin; escreve a pasta "diagnostico-bof4" ao lado dele.
setlocal DisableDelayedExpansion
if "%~1"=="" (echo Arraste o arquivo .bin para cima deste arquivo. & pause & exit /b 1)
set "BOF4_BIN=%~f1"
set "BOF4_SELF=%~f0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$t=[IO.File]::ReadAllText($env:BOF4_SELF); iex $t.Substring($t.LastIndexOf('#'+'INICIO'))"
pause
exit /b
#INICIO
$ErrorActionPreference = 'Stop'
$bin = $env:BOF4_BIN
$out = [IO.Path]::Combine([IO.Path]::GetDirectoryName($bin), 'diagnostico-bof4')
$fs = New-Object IO.FileStream($bin, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
$log = New-Object Collections.ArrayList
function Say($t) { Write-Host $t; [void]$log.Add($t) }
function Raw([long]$lba) {
  $b = New-Object byte[] 2352
  [void]$fs.Seek($lba * 2352, [IO.SeekOrigin]::Begin)
  $n = 0
  while ($n -lt 2352) { $k = $fs.Read($b, $n, 2352 - $n); if ($k -le 0) { throw "setor $lba passa do fim do arquivo" }; $n += $k }
  return ,$b
}
function Extent([long]$lba, [int]$size) {
  $d = New-Object byte[] $size
  for ($p = 0; $p -lt $size; $p += 2048) {
    $s = Raw ($lba + $p / 2048)
    [Array]::Copy($s, 24, $d, $p, [Math]::Min(2048, $size - $p))
  }
  return ,$d
}
$files = @{}
function Walk([long]$lba, [int]$size, [string]$path) {
  $d = Extent $lba $size
  $p = 0
  while ($p -lt $size) {
    $l = $d[$p]
    if ($l -eq 0) { $p = ([Math]::Floor($p / 2048) + 1) * 2048; continue }
    $n = $d[$p + 32]
    $name = [Text.Encoding]::ASCII.GetString($d, $p + 33, $n)
    $a = [BitConverter]::ToUInt32($d, $p + 2); $z = [BitConverter]::ToUInt32($d, $p + 10)
    if ($n -gt 1 -or $d[$p + 33] -gt 1) {
      $full = $path + ($name -replace ';.*$', '')
      if ($d[$p + 25] -band 2) { Walk $a $z ($full + '/') } else { $files[$full] = @($a, $z) }
    }
    $p += $l
  }
}
try {
  Say "Arquivo: $([IO.Path]::GetFileName($bin))"
  Say "Tamanho: $($fs.Length) bytes, $($fs.Length / 2352) setores de 2352"
  $pvd = Raw 16
  if ([Text.Encoding]::ASCII.GetString($pvd, 25, 5) -ne 'CD001') { throw 'nao e uma imagem de 2352 bytes com ISO 9660' }
  Walk ([BitConverter]::ToUInt32($pvd, 24 + 158)) ([BitConverter]::ToUInt32($pvd, 24 + 166)) ''
  Say "Arquivos no disco: $($files.Count)"
  [void][IO.Directory]::CreateDirectory($out)
  foreach ($k in @($files.Keys | Where-Object { $_ -match '^(S[CL][A-Z]{2}_\d{3}\.\d{2}|SYSTEM\.CNF)$' })) {
    $f = $files[$k]; $data = Extent $f[0] $f[1]
    [IO.File]::WriteAllBytes([IO.Path]::Combine($out, $k), $data)
    $h = ([BitConverter]::ToString([Security.Cryptography.SHA1]::Create().ComputeHash($data)) -replace '-', '').ToLower()
    Say "$k setor $($f[0]) tamanho $($f[1]) sha1 $h"
    if ($k -eq 'SLUS_013.24') {
      if ($h -eq '4a658dca8775b569ae876ceecf5742b46eecff58') { Say 'EXECUTAVEL: igual ao americano original' } else { Say 'EXECUTAVEL: americano, mas MODIFICADO' }
    }
  }
  if (-not $files.ContainsKey('SLUS_013.24')) { Say 'EXECUTAVEL: SLUS_013.24 nao esta aqui, nao e a versao americana' }
  $movie = $files['BIN/XA/ZBOF4.STR']
  if ($movie) {
    $bad = 0
    foreach ($i in 0, 1, 7, 100, 5000, 13000) { $s = Raw ($movie[0] + $i); if ($s[0] -ne 0 -or $s[1] -ne 255 -or $s[11] -ne 0 -or $s[15] -ne 2) { $bad++ } }
    Say "VIDEO: setor $($movie[0]), $bad de 6 setores ruins"
  } else { Say 'VIDEO: ZBOF4.STR nao encontrado' }
  [string[]]$list = $files.Keys | Sort-Object | ForEach-Object { "{0}`t{1}`t{2}" -f $files[$_][0], $files[$_][1], $_ }
  [IO.File]::WriteAllLines([IO.Path]::Combine($out, 'arquivos.tsv'), $list)
} catch { Say "ERRO: $_" } finally { $fs.Close() }
[void][IO.Directory]::CreateDirectory($out)
[IO.File]::WriteAllLines([IO.Path]::Combine($out, 'resultado.txt'), [string[]]$log.ToArray([string]))
Write-Host ''
Write-Host "Pronto. Resultado em: $out"
