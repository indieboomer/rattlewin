# Runs the porting tests built for Windows and compares each one's stdout with rustc's.
#   .\bench\ports\run.ps1 -Root build\ports\out -Expected build\ports\expected
param(
    [Parameter(Mandatory = $true)][string]$Root,
    [Parameter(Mandatory = $true)][string]$Expected
)
$rows = @()
foreach ($dir in Get-ChildItem -Directory $Root -Filter 'win64-*' | Sort-Object Name) {
    foreach ($exe in Get-ChildItem $dir.FullName -Filter '*.exe' | Sort-Object Name) {
        $name = $exe.BaseName
        $info = New-Object Diagnostics.ProcessStartInfo $exe.FullName
        $info.UseShellExecute = $false
        $info.RedirectStandardOutput = $true
        $process = [Diagnostics.Process]::Start($info)
        $output = $process.StandardOutput.ReadToEnd()
        $process.WaitForExit()
        $want = (Get-Content -Raw (Join-Path $Expected "$name.txt")) -replace "`r", ''
        $got = $output -replace "`r", ''
        $status = if ($process.ExitCode -ne 0) { "FAIL exit=0x{0:X8}" -f $process.ExitCode }
                  elseif ($got -eq $want) { 'MATCH' } else { 'DIFF' }
        $rows += [pscustomobject]@{ profile = $dir.Name; crate = $name; bytes = $exe.Length; status = $status }
    }
}
$rows | Format-Table -AutoSize | Out-String -Width 160
