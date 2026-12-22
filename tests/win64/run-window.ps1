# B03 and B04 checks, from outside the program. B03: it opens a window titled "Rattle B03" whose
# client area is 800 x 600 and painted RGB(32, 96, 160). B04 (-Cube): "Rattle B04", 800 x 600,
# its corner the clear color RGB(0.1, 0.1, 0.15) and its center, on the cube, changing as it
# turns. Both end with exit code 0 on Esc and on close (WM_CLOSE, as the X button sends). Each way
# runs the program once.
#
#   powershell -File tests/win64/run-window.ps1 -Exe build/window.exe
#   powershell -File tests/win64/run-window.ps1 -Exe build/cube.exe -Cube
param(
    [Parameter(Mandatory = $true)][string]$Exe,
    [switch]$Cube,
    [string]$Title = '',
    [int]$TimeoutMs = 10000
)
$ErrorActionPreference = 'Stop'
$Class = if ($Cube) { 'B04' } else { 'B03' }
if (-not $Title) { $Title = "Rattle $Class" }
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class B03 {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll", CharSet = CharSet.Ansi)] public static extern IntPtr FindWindowA(string cls, string title);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr w, out RECT r);
    [DllImport("user32.dll")] public static extern bool PostMessageA(IntPtr w, uint m, IntPtr wp, IntPtr lp);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr w);
    [DllImport("user32.dll")] public static extern IntPtr GetDC(IntPtr w);
    [DllImport("user32.dll")] public static extern int ReleaseDC(IntPtr w, IntPtr dc);
    [DllImport("user32.dll")] public static extern bool RedrawWindow(IntPtr w, IntPtr r, IntPtr rgn, uint flags);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr w);
    [DllImport("gdi32.dll")] public static extern uint GetPixel(IntPtr dc, int x, int y);
}
'@

function Test-Way([string]$way) {
    $info = [Diagnostics.ProcessStartInfo]::new()
    $info.FileName = (Resolve-Path $Exe).Path
    $info.UseShellExecute = $false
    $p = [Diagnostics.Process]::Start($info)
    $window = [IntPtr]::Zero
    $deadline = [DateTime]::Now.AddMilliseconds($TimeoutMs)
    while ($window -eq [IntPtr]::Zero -and [DateTime]::Now -lt $deadline -and -not $p.HasExited) {
        Start-Sleep -Milliseconds 50
        $window = [B03]::FindWindowA($Class, $Title)
    }
    if ($window -eq [IntPtr]::Zero) {
        if (-not $p.HasExited) { $p.Kill() }
        return "FAIL $way no window (exited: $($p.HasExited))"
    }
    $rect = New-Object B03+RECT
    [void][B03]::GetClientRect($window, [ref]$rect)
    $size = "$($rect.Right - $rect.Left)x$($rect.Bottom - $rect.Top)"
    $visible = [B03]::IsWindowVisible($window)
    [void][B03]::SetForegroundWindow($window)
    # RDW_INVALIDATE | RDW_UPDATENOW: the program repaints before the pixels are read.
    [void][B03]::RedrawWindow($window, [IntPtr]::Zero, [IntPtr]::Zero, 0x0101)
    Start-Sleep -Milliseconds 300
    $dc = [B03]::GetDC($window)
    $center = [B03]::GetPixel($dc, 400, 300)
    $corner = [B03]::GetPixel($dc, 799, 599)
    $samples = @()
    if ($Cube) {
        # Three points on the cube over two seconds: the faces under them change as it turns.
        foreach ($i in 1..10) {
            Start-Sleep -Milliseconds 200
            $samples += '{0:X}/{1:X}/{2:X}' -f [B03]::GetPixel($dc, 400, 300),
                [B03]::GetPixel($dc, 360, 270), [B03]::GetPixel($dc, 440, 330)
        }
    }
    [void][B03]::ReleaseDC($window, $dc)
    $pixelsOk = $center -eq 0x00A06020 -and $corner -eq 0x00A06020
    if ($Cube) {
        # The clear color, as 8-bit channels may round it; the center is on the cube and turns.
        $r = $corner -band 0xFF; $g = ($corner -shr 8) -band 0xFF; $b = ($corner -shr 16) -band 0xFF
        $cornerOk = [Math]::Abs($r - 26) -le 1 -and [Math]::Abs($g - 26) -le 1 -and [Math]::Abs($b - 38) -le 1
        $turns = ($samples | Sort-Object -Unique).Count -gt 1
        $pixelsOk = $cornerOk -and $turns -and $center -ne $corner
    }
    if ($way -eq 'esc') {
        # WM_KEYDOWN, VK_ESCAPE
        [void][B03]::PostMessageA($window, 0x0100, [IntPtr]0x1B, [IntPtr]0x00010001)
    } else {
        # WM_CLOSE, as the X button sends
        [void][B03]::PostMessageA($window, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
    }
    if (-not $p.WaitForExit($TimeoutMs)) { $p.Kill(); return "FAIL $way did not exit" }
    $ok = $p.ExitCode -eq 0 -and $size -eq '800x600' -and $visible -and $pixelsOk
    $word = if ($ok) { 'PASS' } else { 'FAIL' }
    return ("$word $way exit=$($p.ExitCode) client=$size visible=$visible center=0x{0:X6} corner=0x{1:X6}" -f $center, $corner)
}

$failed = 0
foreach ($way in 'esc', 'close') {
    $line = Test-Way $way
    Write-Output $line
    if ($line.StartsWith('FAIL')) { $failed++ }
}
if ($failed) { exit 1 }
exit 0
