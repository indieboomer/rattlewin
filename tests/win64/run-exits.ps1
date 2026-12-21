# Runs executables and checks their exit codes, each with a time limit.
#
#   powershell -File tests/win64/run-exits.ps1 -Dir build/m0 -Cases 'm0-exit0.exe=0,m0-exit42.exe=42'
#
# Exits 0 only if every case passes. Prints one line per case.
param(
    [Parameter(Mandatory = $true)][string]$Dir,
    [Parameter(Mandatory = $true)][string]$Cases,
    [int]$TimeoutMs = 10000
)
$ErrorActionPreference = 'Stop'
$failed = 0
foreach ($case in $Cases.Split(',')) {
    $name, $want = $case.Split('=')
    $exe = (Resolve-Path (Join-Path $Dir $name)).Path
    $p = Start-Process -FilePath $exe -PassThru -NoNewWindow
    # Without caching the handle now, ExitCode is empty after a timed wait.
    $null = $p.Handle
    if (-not $p.WaitForExit($TimeoutMs)) {
        $p.Kill()
        Write-Output "FAIL $name timeout"
        $failed++
        continue
    }
    $code = $p.ExitCode
    if ($code -eq [int]$want) {
        Write-Output "PASS $name exit=$code"
    } else {
        Write-Output ("FAIL $name exit=$code (0x{0:X8}) want=$want" -f $code)
        $failed++
    }
}
if ($failed) { exit 1 }
exit 0
