# Times the speed kernels on Windows: each variant's .exe runs -Runs times; the median wall time
# counts, and every run's exit code must be the kernel's checksum & 255.
#   .\bench\speed\run.ps1 -Root build\speed [-Runs 5] [-Csv bench\speed\results.csv]
param(
    [Parameter(Mandatory = $true)][string]$Root,
    [int]$Runs = 5,
    [string]$Csv = ''
)
$expected = [ordered]@{ empty = 0; fib = 203; sieve = 44; collatz = 118; heapsort = 149; fnv = 181; matmul = 141 }
$rows = @()
foreach ($variant in Get-ChildItem -Directory $Root | Sort-Object Name) {
    foreach ($kernel in $expected.Keys) {
        $exe = Join-Path $variant.FullName "$kernel.exe"
        if (-not (Test-Path $exe)) { continue }
        $times = @(); $codes = @()
        for ($i = 0; $i -lt $Runs; $i++) {
            # Start-Process -Wait polls about once a second, so it can't time anything shorter.
            $info = New-Object Diagnostics.ProcessStartInfo $exe
            $info.UseShellExecute = $false
            $watch = [Diagnostics.Stopwatch]::StartNew()
            $process = [Diagnostics.Process]::Start($info)
            $process.WaitForExit()
            $watch.Stop()
            $times += $watch.Elapsed.TotalMilliseconds
            $codes += $process.ExitCode
        }
        $sorted = $times | Sort-Object
        $median = $sorted[[int][Math]::Floor($Runs / 2)]
        $ok = ($codes | Where-Object { $_ -ne $expected[$kernel] }).Count -eq 0
        $status = if ($ok) { 'PASS' } else { "FAIL exit=$($codes -join ',')" }
        $size = (Get-Item $exe).Length
        $rows += [pscustomobject]@{ variant = $variant.Name; kernel = $kernel; median_ms = [Math]::Round($median, 1);
            min_ms = [Math]::Round($sorted[0], 1); bytes = $size; status = $status }
    }
}
$rows | Format-Table -AutoSize | Out-String -Width 200
if ($Csv) { $rows | Export-Csv -NoTypeInformation -Path $Csv }
