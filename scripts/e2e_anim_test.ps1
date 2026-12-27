param(
  [string]$OutDir = (Join-Path $PSScriptRoot '..\demos\lazarus\Temp'),
  [string]$Exe = (Join-Path $PSScriptRoot '..\demos\lazarus\Binary\ZSnap.exe'),
  [int]$RecordMs = 2600
)

# Drives ZSnap.exe through the real animated-capture flow:
#   click capture -> overlay -> select region -> click "动图" ->
#   HUD opens -> record several frames -> Enter to stop & save -> GIF written.
# Evidence frames are captured to $OutDir with zsnap-cli; the HUD itself is
# made visible to screen capture for this QA run only via
# ZSNAP_QA_NO_AFFINITY=1 (production runs always exclude the HUD).

Add-Type @"
using System; using System.Text; using System.Collections.Generic; using System.Runtime.InteropServices;
public static class ZAnimDrive {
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
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder sb, int max);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
  public static string Text(IntPtr h) {
    var sb = new StringBuilder(256); GetWindowTextW(h, sb, 256); return sb.ToString();
  }
  public static IntPtr[] Windows(uint pid) {
    var list = new List<IntPtr>();
    EnumWindows((h, l) => {
      uint p; GetWindowThreadProcessId(h, out p);
      if (p == pid && IsWindowVisible(h)) list.Add(h);
      return true;
    }, IntPtr.Zero);
    return list.ToArray();
  }
  public static IntPtr Largest(uint pid) {
    IntPtr best = IntPtr.Zero; long ba = -1;
    foreach (var h in Windows(pid)) {
      RECT r; GetWindowRect(h, out r);
      long a = (long)(r.R - r.L) * (r.B - r.T);
      if (a > ba) { ba = a; best = h; }
    }
    return best;
  }
  public static IntPtr FindTitle(uint pid, string part) {
    foreach (var h in Windows(pid)) {
      if (Text(h).IndexOf(part, StringComparison.OrdinalIgnoreCase) >= 0) return h;
    }
    return IntPtr.Zero;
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
}
"@
[void][ZAnimDrive]::SetProcessDPIAware()
New-Item -ItemType Directory -Force $OutDir | Out-Null
$cli = Join-Path $PSScriptRoot '..\demos\lazarus\Binary\zsnap-cli.exe'
$saveDir = Join-Path $env:USERPROFILE 'Pictures\Z-Snap'

function Shot-Full([string]$name) {
  $out = Join-Path $OutDir $name
  & $cli --capture-rect '0,0,1920,1080' --out $out --no-history | Out-Null
  Write-Output "frame: $name"
}

$before = @(Get-ChildItem $saveDir -Filter 'ZSnap_Anim_*.gif' -ErrorAction SilentlyContinue)
$oldEnv = $env:ZSNAP_QA_NO_AFFINITY
$env:ZSNAP_QA_NO_AFFINITY = '1'
$preIds = @(Get-Process ZSnap -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
# Start-Process is intercepted by some sandboxed shells; cmd start uses the
# plain ShellExecute path and keeps the process detached.
cmd /c start "" "$Exe"
$p = $null
for ($i = 0; $i -lt 30 -and -not $p; $i++) {
  Start-Sleep -Milliseconds 250
  $p = Get-Process ZSnap -ErrorAction SilentlyContinue | Where-Object { $preIds -notcontains $_.Id } | Select-Object -First 1
}
if (-not $p) { throw 'ZSnap.exe did not start' }
$pidU = [uint32]$p.Id
try {
  Start-Sleep -Milliseconds 1600
  $h = [ZAnimDrive]::Largest($pidU)
  if ($h -eq [IntPtr]::Zero) { throw 'main window not found' }
  $r = New-Object ZAnimDrive+RECT
  [void][ZAnimDrive]::GetWindowRect($h, [ref]$r)
  $w = $r.R - $r.L; $hh = $r.B - $r.T
  Write-Output "main hwnd=$h rect=$($r.L),$($r.T),$($r.R),$($r.B)"
  [void][ZAnimDrive]::ShowWindow($h, 6); Start-Sleep -Milliseconds 250
  [void][ZAnimDrive]::ShowWindow($h, 9); Start-Sleep -Milliseconds 250
  [void][ZAnimDrive]::SetWindowPos($h, [IntPtr](-1), 0, 0, 0, 0, 0x0053)
  [void][ZAnimDrive]::SetForegroundWindow($h)
  Start-Sleep -Milliseconds 600

  $bx = $r.L + 16 + 88
  $by = $r.T + $hh - 24 - 22
  Write-Output "click capture at $bx,$by"
  [ZAnimDrive]::Click($bx, $by)
  Start-Sleep -Milliseconds 1700

  # select a fixed region; toolbar is centred under it (geometry from BuildBar)
  [ZAnimDrive]::Drag(480, 380, 1120, 780, 24)
  Start-Sleep -Milliseconds 700
  Shot-Full 'anim_overlay_bar.png'

  # "动图" button centre for this selection on 1920x1080: (1057, 814)
  [ZAnimDrive]::Move(1057, 814); Start-Sleep -Milliseconds 250
  Shot-Full 'anim_overlay_hover.png'
  [ZAnimDrive]::Click(1057, 814)
  Start-Sleep -Milliseconds 1200

  $hud = [ZAnimDrive]::FindTitle($pidU, 'Z-Snap Recording')
  if ($hud -eq [IntPtr]::Zero) { throw 'recording HUD not found' }
  $hr = New-Object ZAnimDrive+RECT
  [void][ZAnimDrive]::GetWindowRect($hud, [ref]$hr)
  Write-Output "hud hwnd=$hud rect=$($hr.L),$($hr.T),$($hr.R),$($hr.B)"
  Shot-Full 'anim_hud_recording.png'
  Start-Sleep -Milliseconds $RecordMs
  Shot-Full 'anim_hud_progress.png'

  # click the HUD Stop button (Enter also works when the HUD has focus)
  [void][ZAnimDrive]::SetForegroundWindow($hud)
  Start-Sleep -Milliseconds 150
  [ZAnimDrive]::Click($hr.L + 366, $hr.T + 128)
  Start-Sleep -Milliseconds 1800
  Shot-Full 'anim_after_save.png'

  $after = @(Get-ChildItem $saveDir -Filter 'ZSnap_Anim_*.gif' -ErrorAction SilentlyContinue)
  Write-Output "gif files: before=$($before.Count) after=$($after.Count)"
  if ($after.Count -gt $before.Count) {
    $newest = $after | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    Copy-Item $newest.FullName (Join-Path $OutDir 'anim_result.gif') -Force
    Write-Output "saved gif: $($newest.Name) bytes=$($newest.Length)"
  } else {
    Write-Output 'NO GIF SAVED'
    $script:failed = $true
  }
} finally {
  if ($p -and -not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
  if ($null -eq $oldEnv) { Remove-Item Env:ZSNAP_QA_NO_AFFINITY -ErrorAction SilentlyContinue }
  else { $env:ZSNAP_QA_NO_AFFINITY = $oldEnv }
}
if ($script:failed) { exit 1 }