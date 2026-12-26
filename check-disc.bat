@echo off
rem Checks a Breath of Fire IV image. It only reads the .bin, and writes a folder "bof4-check" beside it.
setlocal DisableDelayedExpansion
if "%~1"=="" (echo Drag the .bin file onto this file. & pause & exit /b 1)
set "BOF4_BIN=%~f1"
set "BOF4_SELF=%~f0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$t=[IO.File]::ReadAllText($env:BOF4_SELF); iex $t.Substring($t.LastIndexOf('#'+'INICIO'))"
pause
exit /b
#INICIO
$ErrorActionPreference = 'Stop'
$bin = $env:BOF4_BIN
$out = [IO.Path]::Combine([IO.Path]::GetDirectoryName($bin), 'bof4-check')
$fs = New-Object IO.FileStream($bin, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
$log = New-Object Collections.ArrayList
function Say($t) { Write-Host $t; [void]$log.Add($t) }
function Raw([long]$lba) {
  $b = New-Object byte[] 2352
  [void]$fs.Seek($lba * 2352, [IO.SeekOrigin]::Begin)
  $n = 0
  while ($n -lt 2352) { $k = $fs.Read($b, $n, 2352 - $n); if ($k -le 0) { throw "sector $lba is past the end of the file" }; $n += $k }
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
  Say "File: $([IO.Path]::GetFileName($bin))"
  Say "Size: $($fs.Length) bytes, $($fs.Length / 2352) sectors of 2352"
  $pvd = Raw 16
  if ([Text.Encoding]::ASCII.GetString($pvd, 25, 5) -ne 'CD001') { throw 'not a 2352-byte image with ISO 9660' }
  Walk ([BitConverter]::ToUInt32($pvd, 24 + 158)) ([BitConverter]::ToUInt32($pvd, 24 + 166)) ''
  Say "Files on the disc: $($files.Count)"
  [void][IO.Directory]::CreateDirectory($out)
  foreach ($k in @($files.Keys | Where-Object { $_ -match '^(S[CL][A-Z]{2}_\d{3}\.\d{2}|SYSTEM\.CNF)$' })) {
    $f = $files[$k]; $data = Extent $f[0] $f[1]
    [IO.File]::WriteAllBytes([IO.Path]::Combine($out, $k), $data)
    $h = ([BitConverter]::ToString([Security.Cryptography.SHA1]::Create().ComputeHash($data)) -replace '-', '').ToLower()
    Say "$k sector $($f[0]) size $($f[1]) sha1 $h"
    if ($k -eq 'SLUS_013.24') {
      if ($h -eq '4a658dca8775b569ae876ceecf5742b46eecff58') { Say 'EXECUTABLE: the original US one' } else { Say 'EXECUTABLE: US, but MODIFIED' }
    }
  }
  if (-not $files.ContainsKey('SLUS_013.24')) { Say 'EXECUTABLE: SLUS_013.24 is not here, this is not the US version' }
  $movie = $files['BIN/XA/ZBOF4.STR']
  if ($movie) {
    $bad = 0
    foreach ($i in 0, 1, 7, 100, 5000, 13000) { $s = Raw ($movie[0] + $i); if ($s[0] -ne 0 -or $s[1] -ne 255 -or $s[11] -ne 0 -or $s[15] -ne 2) { $bad++ } }
    Say "MOVIE: sector $($movie[0]), $bad of 6 sectors bad"
  } else { Say 'MOVIE: ZBOF4.STR not found' }
  [string[]]$list = $files.Keys | Sort-Object | ForEach-Object { "{0}`t{1}`t{2}" -f $files[$_][0], $files[$_][1], $_ }
  [IO.File]::WriteAllLines([IO.Path]::Combine($out, 'files.tsv'), $list)
} catch { Say "ERROR: $_" } finally { $fs.Close() }
[void][IO.Directory]::CreateDirectory($out)
[IO.File]::WriteAllLines([IO.Path]::Combine($out, 'result.txt'), [string[]]$log.ToArray([string]))
Write-Host ''
Write-Host "Done. Result in: $out"
