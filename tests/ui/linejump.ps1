# Focus-free check of the line-jump switches: /L:<line> and -g/--goto file:line.
# Usage: pwsh tests/ui/linejump.ps1 [-Exe target\release\RENotepad.exe]
param([string]$Exe = (Join-Path $PSScriptRoot '..\..\target\debug\RENotepad.exe'))
. "$PSScriptRoot\lib.ps1"

# A space in the path, so a quoted target is exercised too.
$File = Join-Path $env:TEMP 'renotepad linejump.txt'
$Lines = 60
# No trailing newline: the control then has exactly $Lines lines, so the clamp
# case has one expected offset. (With one, the empty line after it is last.)
[IO.File]::WriteAllText($File, ((1..$Lines | ForEach-Object { "line $_" }) -join "`r`n"))

# A non-ASCII name, for the UTF-16 command line.
$Utf = Join-Path $env:TEMP 'renotepad 跳行.txt'
[IO.File]::WriteAllText($Utf, @('第一行', '第二行', '第三行', '第四行', '第五行') -join "`n")

# Byte offset where each 1-based line starts; the caret should land there.
function Offsets($path) {
  $t = [IO.File]::ReadAllText($path); $o = @(0); $i = 0
  while ($i -lt $t.Length) {
    $c = $t[$i]
    if ($c -eq "`r") { if ($i + 1 -lt $t.Length -and $t[$i + 1] -eq "`n") { $i++ }; $o += ($i + 1) }
    elseif ($c -eq "`n") { $o += ($i + 1) }
    $i++
  }
  $o
}
$Offsets = Offsets $File
$UtfOffsets = Offsets $Utf

$script:failed = $false
function Wait-Edit($main) {
  for ($i = 0; $i -lt 100; $i++) {
    $e = [Q]::VisibleEdit($main)
    if ($e -ne [IntPtr]::Zero) { return $e }
    Start-Sleep -Milliseconds 100
  }
  [IntPtr]::Zero
}
function Start-App($arg) {
  $p = Start-Process $Exe -ArgumentList $arg -WindowStyle Hidden -PassThru
  $main = Wait-Top $p.Id 'RENotepad' ([NullString]::Value)
  $edit = Wait-Edit $main
  Start-Sleep -Milliseconds 400
  @{ P = $p; Main = $main; Edit = $edit }
}
function Stop-App($a) {
  [Q]::PostMessageW($a.Main, $WM_CLOSE, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null
  if (-not $a.P.WaitForExit(4000)) { Stop-Process -Id $a.P.Id -Force }
}

try {

$a = Start-App ('/L:7 "' + $File + '"')
Check '/L:7 puts the caret on line 7' (Sel $a.Edit) "$($Offsets[6])-$($Offsets[6])"
Stop-App $a

$b = Start-App ('/L:1 "' + $File + '"')
Check '/L:1 stays on the first line' (Sel $b.Edit) '0-0'
Stop-App $b

$c = Start-App ('-g "' + $File + ':42"')
Check '-g file:42 puts the caret on line 42' (Sel $c.Edit) "$($Offsets[41])-$($Offsets[41])"
Stop-App $c

$d = Start-App ('--goto "' + $File + ':60"')
Check '--goto on the last line' (Sel $d.Edit) "$($Offsets[59])-$($Offsets[59])"
Stop-App $d

# Unquoted, with a space in the path: the whole rest is one file name, as Notepad takes it.
$e = Start-App ('--goto ' + $File + ':3')
Check '--goto, unquoted path and :3' (Sel $e.Edit) "$($Offsets[2])-$($Offsets[2])"
Stop-App $e

# Past the end clamps to the text, like Go to line.
$f = Start-App ('/L:9999 "' + $File + '"')
Check 'a line past the end clamps to the last line' (Sel $f.Edit) "$($Offsets[-1])-$($Offsets[-1])"
Stop-App $f

$g = Start-App ('/L:0 "' + $File + '"')
Check '/L:0 clamps to the first line' (Sel $g.Edit) '0-0'
Stop-App $g

# /A and /L combine: the forced encoding must not eat the line switch.
$h = Start-App ('/A /L:5 "' + $File + '"')
Check '/A then /L:5' (Sel $h.Edit) "$($Offsets[4])-$($Offsets[4])"
Stop-App $h

# A UTF-16 command line with a non-ASCII file name.
$i = Start-App ('-g "' + $Utf + ':4"')
Check 'a non-ASCII path with :4' (Sel $i.Edit) "$($UtfOffsets[3])-$($UtfOffsets[3])"
Stop-App $i

# -g with no line opens at the top.
$j = Start-App ('-g "' + $File + '"')
Check '-g with no :line stays on line 1' (Sel $j.Edit) '0-0'
Stop-App $j

# No switch at all: unchanged behavior.
$k = Start-App ('"' + $File + '"')
Check 'a plain open stays on line 1' (Sel $k.Edit) '0-0'
Check 'the title names the file' (Title $k.Main) 'renotepad linejump.txt - RENotepad'
Stop-App $k

} finally {
  Remove-Item $File, $Utf -ErrorAction SilentlyContinue
  Remove-Item $TestKey -Recurse -ErrorAction SilentlyContinue
}
if ($script:failed) { exit 1 }