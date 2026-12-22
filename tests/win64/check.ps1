# Checks a folder of built Win64 test images, one subfolder per profile (base, ozb, oz, o3):
# exit codes, hello's exact output, PE structure (pecheck), unwind coverage (pdata_cover),
# the B03 window and the B04 OpenGL cube (run-window.ps1), the B05 maze played to the end twice
# (run-maze.py), and the -Oz size limits for B01-B05.
#
#   powershell -File tests/win64/check.ps1 -Root tests/win64/prebuilt [-SkipGui]
#
# -SkipGui leaves out running the window, the cube and the maze, for a machine with no desktop to draw on;
# their PE checks and sizes still count.
#
# Exits 0 only if every check passes. Known failures (XFAIL) don't fail the run.
param(
    [Parameter(Mandatory = $true)][string]$Root,
    [string]$Python = 'python',
    [switch]$SkipGui
)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$tools = Join-Path (Split-Path -Parent (Split-Path -Parent $here)) 'tools/pe'
$failed = 0

# Exit codes by profile. 'compute' at -Oz/-O3 hits an upstream O3 miscompile (WIN64_STATUS.md),
# so it is a known failure there. O3 turns overflow.rt's recursion into a loop, so it exits 0.
$baseline = 'exit0.exe=0,exit42.exe=42,exit255.exe=255,compute.exe=56,overflow.exe=0x80000003,generic.exe=77,frames.exe=61,deep.exe=0x80000003'
$optimized = 'exit0.exe=0,exit42.exe=42,exit255.exe=255,compute.exe=56?,overflow.exe=0,generic.exe=77,frames.exe=61,deep.exe=0x80000003'
$cases = @{ base = $baseline; ozb = $baseline; oz = $optimized; o3 = $optimized }

# Largest accepted size in bytes at -Oz: B01 and B02 in two file blocks; B03-B05 the spec's limits.
$limits = @{ 'exit42.exe' = 1024; 'hello.exe' = 1024; 'window.exe' = 10240; 'cube.exe' = 16384; 'maze.exe' = 65536 }

$profiles = Get-ChildItem -Directory $Root | Where-Object { $cases.ContainsKey($_.Name) }
if (-not $profiles) { Write-Output "FAIL no profile folders (base, ozb, oz, o3) in $Root"; exit 1 }
foreach ($profile in $profiles) {
    $dir = $profile.FullName
    Write-Output "== $($profile.Name)"
    & powershell -NoProfile -File (Join-Path $here 'run-exits.ps1') -Dir $dir -Cases $cases[$profile.Name]
    if ($LASTEXITCODE) { $failed++ }
    foreach ($hello in 'hello.exe', 'hello_raw.exe') {
        & powershell -NoProfile -File (Join-Path $here 'run-hello.ps1') -Exe (Join-Path $dir $hello)
        if ($LASTEXITCODE) { $failed++ }
    }
    if (-not $SkipGui) {
        foreach ($gui in @(@('window.exe', @()), @('cube.exe', @('-Cube')))) {
            $exe = Join-Path $dir $gui[0]
            if (-not (Test-Path $exe)) { Write-Output "FAIL missing $($gui[0])"; $failed++; continue }
            $extra = $gui[1]
            & powershell -NoProfile -File (Join-Path $here 'run-window.ps1') -Exe $exe @extra
            if ($LASTEXITCODE) { $failed++ }
        }
        $maze = Join-Path $dir 'maze.exe'
        if (-not (Test-Path $maze)) { Write-Output 'FAIL missing maze.exe'; $failed++ }
        else {
            & $Python (Join-Path $here 'run-maze.py') $maze
            if ($LASTEXITCODE) { $failed++ }
        }
    }
    $images = @(Get-ChildItem (Join-Path $dir '*.exe') | ForEach-Object { $_.FullName })
    & $Python (Join-Path $tools 'pecheck.py') @images | Select-Object -Last 1
    if ($LASTEXITCODE) { Write-Output 'FAIL pecheck'; $failed++ } else { Write-Output 'PASS pecheck' }
    # pdata_cover reads each image's linker map (NAME.exe.map) to find framed items.
    $uncovered = 0
    foreach ($image in $images) {
        $line = & $Python (Join-Path $tools 'pdata_cover.py') $image
        if ($LASTEXITCODE) { $line | Write-Output; $uncovered++ }
    }
    if ($uncovered) { Write-Output "FAIL pdata_cover: $uncovered image(s)"; $failed++ } else { Write-Output "PASS pdata_cover ($($images.Count) images)" }
    if ($profile.Name -eq 'oz') {
        foreach ($name in $limits.Keys) {
            $size = (Get-Item (Join-Path $dir $name)).Length
            if ($size -le $limits[$name]) { Write-Output "PASS size $name $size B (limit $($limits[$name]))" }
            else { Write-Output "FAIL size $name $size B (limit $($limits[$name]))"; $failed++ }
        }
    }
}
if ($failed) { Write-Output "FAILED: $failed check(s)"; exit 1 }
Write-Output 'ALL PASS'
exit 0
