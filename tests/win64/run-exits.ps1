# Runs executables and checks their exit codes, each with a time limit.
#
#   powershell -File tests/win64/run-exits.ps1 -Dir build/m0 -Cases 'm0-exit0.exe=0,m0-exit42.exe=42'
#
# A wanted code may be decimal or 0x-hex (e.g. 0x80000003 for STATUS_BREAKPOINT).
# A wanted code ending in '?' marks a known failure: a mismatch prints XFAIL and a match XPASS,
# and neither fails the run.
# Exits 0 only if every case passes. Prints one line per case.
#
# Process.Start(ProcessStartInfo) owns the process handle from creation, so the exit code
# survives however quickly the process ends. Start-Process -PassThru loses it in a race.
param(
    [Parameter(Mandatory = $true)][string]$Dir,
    [Parameter(Mandatory = $true)][string]$Cases,
    [int]$TimeoutMs = 10000
)
$ErrorActionPreference = 'Stop'
$failed = 0
foreach ($case in $Cases.Split(',')) {
    $name, $want = $case.Split('=')
    $known = $want.EndsWith('?')
    if ($known) { $want = $want.TrimEnd('?') }
    $wantCode = [int64]$want
    if ($want.StartsWith('0x')) { $wantCode = [Convert]::ToInt64($want.Substring(2), 16) }
    $info = [Diagnostics.ProcessStartInfo]::new()
    $info.FileName = (Resolve-Path (Join-Path $Dir $name)).Path
    $info.UseShellExecute = $false
    $p = [Diagnostics.Process]::Start($info)
    if (-not $p.WaitForExit($TimeoutMs)) {
        $p.Kill()
        if ($known) { Write-Output "XFAIL $name timeout" } else { Write-Output "FAIL $name timeout"; $failed++ }
        continue
    }
    # ExitCode is a signed 32-bit value; NTSTATUS codes come back negative.
    $code = [int64]([uint32]([BitConverter]::ToUInt32([BitConverter]::GetBytes([int32]$p.ExitCode), 0)))
    if ($code -eq $wantCode) {
        $word = 'PASS'; if ($known) { $word = 'XPASS' }
        Write-Output ("$word $name exit=$code (0x{0:X8})" -f $code)
    } elseif ($known) {
        Write-Output ("XFAIL $name exit=$code (0x{0:X8}) want=$want" -f $code)
    } else {
        Write-Output ("FAIL $name exit=$code (0x{0:X8}) want=$want" -f $code)
        $failed++
    }
}
if ($failed) { exit 1 }
exit 0
