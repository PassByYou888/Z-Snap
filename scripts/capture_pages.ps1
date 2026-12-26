param(
  [Parameter(Mandatory = $true)][int]$ProcessId,
  [Parameter(Mandatory = $true)][string]$Suffix,
  [string]$OutDir = (Join-Path $PSScriptRoot '..\demos\screenshots')
)

# Dev driver: switches the main window pages by posting real mouse messages to
# the Z-Snap main window (client coordinates) and grabs each page with
# PrintWindow (see capture_window_pw.ps1). Works regardless of z-order/focus.
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class ZSnapPager {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  public static IntPtr FindMain(uint pid) {
    IntPtr best = IntPtr.Zero; long bestArea = -1;
    EnumWindows((h, l) => {
      uint p; GetWindowThreadProcessId(h, out p);
      if (p == pid && IsWindowVisible(h)) {
        RECT r; GetWindowRect(h, out r);
        int w = r.Right - r.Left, hh = r.Bottom - r.Top;
        if (w > 400 && hh > 300 && hh < 1050) { long a = (long)w * hh; if (a > bestArea) { bestArea = a; best = h; } }
      }
      return true;
    }, IntPtr.Zero);
    return best;
  }
  public static void Click(IntPtr h, int x, int y) {
    IntPtr lp = (IntPtr)((y << 16) | (x & 0xFFFF));
    SendMessage(h, 0x0200, IntPtr.Zero, lp); System.Threading.Thread.Sleep(90);
    SendMessage(h, 0x0201, (IntPtr)1, lp); System.Threading.Thread.Sleep(100);
    SendMessage(h, 0x0202, IntPtr.Zero, lp); System.Threading.Thread.Sleep(480);
  }
}
"@
$h = [ZSnapPager]::FindMain([uint32]$ProcessId)
if ($h -eq [IntPtr]::Zero) { Write-Output 'main window not found'; exit 2 }
$pw = Join-Path $PSScriptRoot 'capture_window_pw.ps1'
function Cap([string]$name) { & $pw -ProcessId $ProcessId -OutPath (Join-Path $OutDir $name) | Out-Null; Write-Output "page: $name" }
[ZSnapPager]::Click($h, 70, 163); Cap "page_settings_$Suffix.png"
[ZSnapPager]::Click($h, 70, 200); Cap "page_mcp_$Suffix.png"
[ZSnapPager]::Click($h, 70, 250); Cap "page_about_$Suffix.png"
[ZSnapPager]::Click($h, 70, 98); Cap "main_history_$Suffix.png"
[ZSnapPager]::Click($h, 380, 225); Cap "main_history_selected_$Suffix.png"