# B02 check: the program writes exactly "Rattle Win64\r\n" to a redirected stdout and exits 0.
#
#   powershell -File tests/win64/run-hello.ps1 -Exe build/hello.exe
param(
    [Parameter(Mandatory = $true)][string]$Exe,
    [int]$TimeoutMs = 10000
)
$ErrorActionPreference = 'Stop'
$info = [Diagnostics.ProcessStartInfo]::new()
$info.FileName = (Resolve-Path $Exe).Path
$info.UseShellExecute = $false
$info.RedirectStandardOutput = $true
$p = [Diagnostics.Process]::Start($info)
$buffer = [IO.MemoryStream]::new()
$copy = $p.StandardOutput.BaseStream.CopyToAsync($buffer)
if (-not $p.WaitForExit($TimeoutMs)) { $p.Kill(); Write-Output "FAIL $Exe timeout"; exit 1 }
if (-not $copy.Wait(5000)) { Write-Output "FAIL $Exe stdout timeout"; exit 1 }
$got = [BitConverter]::ToString($buffer.ToArray())
$want = '52-61-74-74-6C-65-20-57-69-6E-36-34-0D-0A'
if ($p.ExitCode -ne 0 -or $got -ne $want) {
    Write-Output "FAIL $Exe exit=$($p.ExitCode) bytes=$got"
    exit 1
}
Write-Output "PASS $Exe exit=0 bytes=$got"
exit 0
