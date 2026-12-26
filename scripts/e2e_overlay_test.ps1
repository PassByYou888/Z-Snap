param(
  [Parameter(Mandatory = $true)][int]$ProcessId,
  [string]$OutDir = (Join-Path $PSScriptRoot '..\demos\lazarus\Temp'),
  [switch]$WithAnnot
)

# Drives the already-running ZSnap.exe through the real overlay flow:
# click "立即截图" -> overlay opens -> drag-select -> optional annotation ->
# Enter copies to clipboard -> verify history + clipboard. Evidence frames are
# grabbed from the screen while the topmost Z-Snap overlay is in front.

Add-Type @"
using System; using System.Text; using System.Runtime.InteropServices;
public static class ZDrive {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L,T,R,B; }
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint data, UIntPtr extra);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  public static IntPtr Largest(uint pid) {
    IntPtr best = IntPtr.Zero; long ba = -1;
    EnumWindows((h, l) => {
      uint p; GetWindowThreadProcessId(h, out p);
      if (p == pid && IsWindowVisible(h)) {
        RECT r; GetWindowRect(h, out r);
        long a = (long)(r.R - r.L) * (r.B - r.T);
        if (a > ba) { ba = a; best = h; }
      }
      return true;
    }, IntPtr.Zero);
    return best;
  }
  public static void Click(int x, int y) {
    SetCursorPos(x, y); System.Threading.Thread.Sleep(140);
    mouse_event(2, 0, 0, 0, UIntPtr.Zero); System.Threading.Thread.Sleep(70);
    mouse_event(4, 0, 0, 0, UIntPtr.Zero);
  }
  public static void Drag(int x1, int y1, int x2, int y2, int steps) {
    SetCursorPos(x1, y1); System.Threading.Thread.Sleep(160);
    mouse_event(2, 0, 0, 0, UIntPtr.Zero); System.Threading.Thread.Sleep(160);
    for (int i = 1; i <= steps; i++) {
      int x = x1 + (x2 - x1) * i / steps, y = y1 + (y2 - y1) * i / steps;
      SetCursorPos(x, y); System.Threading.Thread.Sleep(24);
    }
    System.Threading.Thread.Sleep(180);
    mouse_event(4, 0, 0, 0, UIntPtr.Zero);
  }
  public static void Move(int x, int y) { SetCursorPos(x, y); }
  public static void Key(byte vk) {
    keybd_event(vk, 0, 0, UIntPtr.Zero); System.Threading.Thread.Sleep(60);
    keybd_event(vk, 0, 2, UIntPtr.Zero);
  }
  public static void Chord(byte mod, byte vk) {
    keybd_event(mod, 0, 0, UIntPtr.Zero); System.Threading.Thread.Sleep(50);
    keybd_event(vk, 0, 0, UIntPtr.Zero); System.Threading.Thread.Sleep(60);
    keybd_event(vk, 0, 2, UIntPtr.Zero);
    keybd_event(mod, 0, 2, UIntPtr.Zero);
  }
  [DllImport("user32.dll")] public static extern short VkKeyScanW(char ch);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr parent, EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  public static IntPtr FindChild(uint pid) {
    IntPtr overlay = Largest(pid);
    IntPtr found = IntPtr.Zero;
    EnumChildWindows(overlay, (h, l) => { if (IsWindowVisible(h)) { found = h; return false; } return true; }, IntPtr.Zero);
    return found;
  }
  // Type into the native inline TEdit via WM_CHAR so the system IME cannot
  // intercept the synthetic keystrokes during automated verification.
  public static void TypeToChild(uint pid, string s) {
    IntPtr h = FindChild(pid);
    if (h == IntPtr.Zero) throw new Exception("inline edit child not found");
    foreach (char ch in s) {
      PostMessage(h, 0x0102, (IntPtr)ch, (IntPtr)1);
      System.Threading.Thread.Sleep(35);
    }
  }
  public static void TypeText(string s) {
    foreach (char ch in s) {
      short v = VkKeyScanW(ch);
      byte vk = (byte)(v & 0xFF);
      bool sh = (v & 0x100) != 0;
      if (sh) keybd_event(0x10, 0, 0, UIntPtr.Zero);
      keybd_event(vk, 0, 0, UIntPtr.Zero); System.Threading.Thread.Sleep(35);
      keybd_event(vk, 0, 2, UIntPtr.Zero);
      if (sh) keybd_event(0x10, 0, 2, UIntPtr.Zero);
      System.Threading.Thread.Sleep(45);
    }
  }
}
"@
[void][ZDrive]::SetProcessDPIAware()
$cli = Join-Path $PSScriptRoot '..\demos\lazarus\Binary\zsnap-cli.exe'
$histDir = Join-Path $env:APPDATA 'Z-Snap\history'

function Shot-Full([string]$name) {
  $out = Join-Path $OutDir $name
  & $cli --capture-rect "0,0,1920,1080" --out $out --no-history | Out-Null
  Write-Output "frame: $name"
}

function WinInfo([int]$pid2, [string]$tag) {
  $h = [ZDrive]::Largest([uint32]$pid2)
  $r = New-Object ZDrive+RECT
  [void][ZDrive]::GetWindowRect($h, [ref]$r)
  Write-Output "$tag hwnd=$h rect=$($r.L),$($r.T),$($r.R),$($r.B)"
  return $r
}

$p = Get-Process -Id $ProcessId -ErrorAction Stop
$r = WinInfo $ProcessId 'main'
$w = $r.R - $r.L; $hh = $r.B - $r.T
$before = @(Get-ChildItem $histDir -Filter 'ZSnap_*.png' -ErrorAction SilentlyContinue).Count

# raise main window (minimize+restore defeats the foreground lock when another app is active)
$h = [ZDrive]::Largest([uint32]$ProcessId)
[void][ZDrive]::ShowWindow($h, 6); Start-Sleep -Milliseconds 250
[void][ZDrive]::ShowWindow($h, 9); Start-Sleep -Milliseconds 250
[void][ZDrive]::SetWindowPos($h, [IntPtr](-1), 0, 0, 0, 0, 0x0053)
[void][ZDrive]::SetForegroundWindow($h)
Start-Sleep -Milliseconds 600

# 1) click primary capture button
$bx = $r.L + 16 + 88
$by = $r.T + $hh - 24 - 22
Write-Output "click capture at $bx,$by"
[ZDrive]::Click($bx, $by)
Start-Sleep -Milliseconds 1800
$r2 = WinInfo $ProcessId 'overlay'
Shot-Full 'shot_overlay_empty.png'

# 2) drag-select (fixed region so the centred toolbar lands on known pixels)
[ZDrive]::Drag(480, 380, 1120, 780, 24)
Start-Sleep -Milliseconds 700
Shot-Full 'shot_overlay_sel.png'

# 3) annotation pass (toolbar is centred under the selection; coordinates are
#    absolute screen pixels on a 1920x1080 desktop for the fixed 52px bar)
if ($WithAnnot) {
  # Toolbar button centres for a selection at (480,380)-(1120,780) on a
  # 1920x1080 desktop (bar geometry is deterministic, see BuildBar):
  #   tools: move 374 | rect 412 | ellipse 450 | arrow 488 | pen 526 | marker 564 | mosaic 602 | text 640
  #   colours: red 771 | orange 797 | yellow 823 | green 849 | blue 875 | white 901
  #   sizes: 915 | 943 | 971 ; cancel 1016 | copy 1081 | save 1146 | pin 1184 ; row y = 816
  # rectangle tool + red, drag a box
  [ZDrive]::Click(412, 816); Start-Sleep -Milliseconds 250
  [ZDrive]::Drag(560, 450, 720, 570, 14); Start-Sleep -Milliseconds 350
  # switch colour to green, ellipse
  [ZDrive]::Click(849, 816); Start-Sleep -Milliseconds 200
  [ZDrive]::Click(450, 816); Start-Sleep -Milliseconds 200
  [ZDrive]::Drag(780, 460, 900, 560, 14); Start-Sleep -Milliseconds 350
  # switch colour to yellow, arrow
  [ZDrive]::Click(823, 816); Start-Sleep -Milliseconds 200
  [ZDrive]::Click(488, 816); Start-Sleep -Milliseconds 200
  [ZDrive]::Drag(1050, 470, 930, 560, 12); Start-Sleep -Milliseconds 350
  # mosaic tool, drag over a region
  [ZDrive]::Click(602, 816); Start-Sleep -Milliseconds 200
  [ZDrive]::Drag(560, 610, 760, 690, 12); Start-Sleep -Milliseconds 350
  # pen freehand stroke (blue)
  [ZDrive]::Click(875, 816); Start-Sleep -Milliseconds 200
  [ZDrive]::Click(526, 816); Start-Sleep -Milliseconds 200
  [ZDrive]::Drag(800, 700, 1000, 700, 30); Start-Sleep -Milliseconds 350
  # text tool: click, type, Enter commits
  [ZDrive]::Click(771, 816); Start-Sleep -Milliseconds 200
  [ZDrive]::Click(640, 816); Start-Sleep -Milliseconds 200
  [ZDrive]::Click(800, 630); Start-Sleep -Milliseconds 350
  [ZDrive]::TypeToChild([uint32]$ProcessId, 'Z-Snap 1.0'); Start-Sleep -Milliseconds 400
  Shot-Full 'shot_overlay_text_editing.png'
  [ZDrive]::Key(0x0D); Start-Sleep -Milliseconds 600
  Shot-Full 'shot_overlay_annot.png'
}

# 4) Enter -> copy
[ZDrive]::Key(0x0D)
Start-Sleep -Milliseconds 1800
$r3 = WinInfo $ProcessId 'afterEnter'
$after = @(Get-ChildItem $histDir -Filter 'ZSnap_*.png' -ErrorAction SilentlyContinue).Count
Write-Output "history files: before=$before after=$after"
Add-Type -AssemblyName System.Windows.Forms
Write-Output ("clipboard has image: " + [System.Windows.Forms.Clipboard]::ContainsImage())
Shot-Full 'shot_main_after_capture.png'
if ($WithAnnot -and $after -gt $before) {
  $newest = Get-ChildItem $histDir -Filter 'ZSnap_*.png' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
  Copy-Item $newest.FullName (Join-Path $OutDir 'annot_result.png') -Force
  Write-Output ("annotated result copied: " + $newest.Name)
}