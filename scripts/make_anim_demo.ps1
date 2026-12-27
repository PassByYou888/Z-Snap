param(
  [string]$OutGif = (Join-Path $PSScriptRoot '..\demos\anim_demo.gif'),
  [string]$Exe = (Join-Path $PSScriptRoot '..\demos\lazarus\Binary\ZSnap.exe'),
  [string]$Cli = (Join-Path $PSScriptRoot '..\demos\lazarus\Binary\zsnap-cli.exe')
)

# Produces the public demo GIF: records the Z-Snap settings page while its
# animated-capture options are clicked live, using the real zsnap-cli --gif
# (DXGI) capture path.  The neutral demo backdrop is applied as the desktop
# wallpaper for the duration of the capture and the original wallpaper is
# restored afterwards (no extra topmost window, so DXGI sees the app cleanly).
$ErrorActionPreference = 'Stop'
Add-Type @"
using System; using System.Runtime.InteropServices;
public static class ZDemoWin {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L,T,R,B; }
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern bool SystemParametersInfoW(uint action, uint p1, string p2, uint p3);
  [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  public static IntPtr Main(uint pid) {
    IntPtr best=IntPtr.Zero; long ba=-1;
    EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==pid && IsWindowVisible(h)){ RECT r; GetWindowRect(h,out r); long a=(long)(r.R-r.L)*(r.B-r.T); if(a>ba){ba=a;best=h;} } return true; }, IntPtr.Zero);
    return best;
  }
  public static void Click(IntPtr h,int x,int y){ IntPtr lp=(IntPtr)((y<<16)|(x&0xFFFF)); SendMessage(h,0x0200,IntPtr.Zero,lp); System.Threading.Thread.Sleep(60); SendMessage(h,0x0201,(IntPtr)1,lp); System.Threading.Thread.Sleep(60); SendMessage(h,0x0202,IntPtr.Zero,lp); }
  public static void StartClicks(IntPtr h) {
    var th = new System.Threading.Thread(() => {
      int[,] seq = new int[,] { {573,668}, {712,668}, {512,712}, {510,668}, {780,668}, {646,712}, {376,668}, {384,712}, {440,668}, {780,668} };
      System.Threading.Thread.Sleep(700);
      for (int i = 0; i < seq.GetLength(0); i++) { Click(h, seq[i,0], seq[i,1]); System.Threading.Thread.Sleep(650); }
    });
    th.IsBackground = true; th.Start();
  }
}
"@

$tempDir = Join-Path $PSScriptRoot '..\demos\lazarus\Temp'
New-Item -ItemType Directory -Force $tempDir | Out-Null
$backdropPng = Join-Path $tempDir 'anim_demo_backdrop.png'
& pwsh -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'demo_backdrop.ps1') -OutPath $backdropPng | Out-Null
if (-not (Test-Path $backdropPng)) { throw 'backdrop render failed' }

$origWallpaper = (Get-ItemProperty 'HKCU:\Control Panel\Desktop').WallPaper
$wallpaperBackup = Join-Path $tempDir 'desktop_wallpaper_backup.png'
if ($origWallpaper -and (Test-Path $origWallpaper)) {
  if ([IO.Path]::GetFullPath($origWallpaper) -ne [IO.Path]::GetFullPath($wallpaperBackup)) {
    Copy-Item -LiteralPath $origWallpaper -Destination $wallpaperBackup -Force
  }
} else { $wallpaperBackup = '' }

$ini = Join-Path $env:APPDATA 'Z-Snap\settings.ini'
$bak = Join-Path $tempDir 'zsnap_settings_demo_bak.ini'
if (Test-Path $ini) { Copy-Item $ini $bak -Force } else { Remove-Item $bak -ErrorAction SilentlyContinue }

$p = $null
try {
  # apply the neutral backdrop as wallpaper
  [void][ZDemoWin]::SystemParametersInfoW(20, 0, $backdropPng, 3)
  Start-Sleep -Milliseconds 900

  $pre = @(Get-Process ZSnap -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
  cmd /c start "" "$Exe"
  for ($i = 0; $i -lt 30 -and -not $p; $i++) {
    Start-Sleep -Milliseconds 250
    $p = Get-Process ZSnap -ErrorAction SilentlyContinue | Where-Object { $pre -notcontains $_.Id } | Select-Object -First 1
  }
  if (-not $p) { throw 'ZSnap.exe did not start' }
  Start-Sleep -Milliseconds 1000
  $h = [ZDemoWin]::Main([uint32]$p.Id)
  if ($h -eq [IntPtr]::Zero) { throw 'main window not found' }
  [void][ZDemoWin]::ShowWindow($h, 9)
  [void][ZDemoWin]::SetWindowPos($h, [IntPtr](-1), 370, 160, 1180, 760, 0x0002)  # topmost, keep pos
  [void][ZDemoWin]::SetForegroundWindow($h)
  Start-Sleep -Milliseconds 300
  # open Settings page
  [ZDemoWin]::Click($h, 70, 163)
  Start-Sleep -Milliseconds 500

  [ZDemoWin]::StartClicks($h)
  Start-Sleep -Milliseconds 150

  $cliArgs = @('--gif', '--rect', '605,652,925,244', '--seconds', '7', '--fps', '12', '--colors', '256', '--backend', 'dxgi', '--out', $OutGif)
  & $Cli @cliArgs | ForEach-Object { Write-Output $_ }
  if (-not (Test-Path $OutGif)) { throw 'demo gif was not written' }
} finally {
  if ($p -and -not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
  if ($wallpaperBackup -and (Test-Path $wallpaperBackup)) {
    [void][ZDemoWin]::SystemParametersInfoW(20, 0, $wallpaperBackup, 3)
  }
  if (Test-Path $bak) { Copy-Item $bak $ini -Force; Remove-Item $bak -Force -ErrorAction SilentlyContinue }
  else { Remove-Item $ini -ErrorAction SilentlyContinue }
}