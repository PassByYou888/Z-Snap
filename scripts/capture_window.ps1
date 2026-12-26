param(
  [Parameter(Mandatory = $true)][int]$ProcessId,
  [Parameter(Mandatory = $true)][string]$OutPath,
  [switch]$NoActivate
)

# Dev helper: capture ONLY the target application window (never the whole
# desktop) by bringing its largest visible top-level window to the foreground
# and grabbing that window's own bounds with zsnap-cli --capture-rect.
Add-Type @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class ZSnapWin {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  public static IntPtr FindMain(uint pid) {
    IntPtr best = IntPtr.Zero; long bestArea = -1;
    EnumWindows((h, l) => {
      uint p; GetWindowThreadProcessId(h, out p);
      if (p == pid && IsWindowVisible(h)) {
        RECT r; GetWindowRect(h, out r);
        long a = (long)(r.Right - r.Left) * (r.Bottom - r.Top);
        if (a > bestArea) { bestArea = a; best = h; }
      }
      return true;
    }, IntPtr.Zero);
    return best;
  }
}
"@
[void][ZSnapWin]::SetProcessDPIAware()
$h = [ZSnapWin]::FindMain([uint32]$ProcessId)
if ($h -eq [IntPtr]::Zero) { Write-Output "no visible window"; exit 2 }
if (-not $NoActivate) {
  [void][ZSnapWin]::ShowWindow($h, 9)
  # raise to topmost so no other window can occlude the capture region
  [void][ZSnapWin]::SetWindowPos($h, [IntPtr](-1), 0, 0, 0, 0, 0x0053)
  [void][ZSnapWin]::SetForegroundWindow($h)
  Start-Sleep -Milliseconds 500
}
$r = New-Object ZSnapWin+RECT
[void][ZSnapWin]::GetWindowRect($h, [ref]$r)
$w = $r.Right - $r.Left
$hh = $r.Bottom - $r.Top
$cli = Join-Path $PSScriptRoot '..\demos\lazarus\Binary\zsnap-cli.exe'
Write-Output ("rect=" + $r.Left + "," + $r.Top + "," + $w + "," + $hh)
& $cli --capture-rect ($r.Left.ToString() + "," + $r.Top.ToString() + "," + $w.ToString() + "," + $hh.ToString()) --out $OutPath --no-history
if (-not $NoActivate) {
  [void][ZSnapWin]::SetWindowPos($h, [IntPtr](-2), 0, 0, 0, 0, 0x0053)
}