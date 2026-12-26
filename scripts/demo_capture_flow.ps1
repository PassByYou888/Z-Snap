param(
  [string]$ProcessId = '',
  [string]$OutDir = (Join-Path $PSScriptRoot '..\demos\screenshots')
)

# Demo driver: walks the real Z-Snap capture flow on top of the neutral mock
# desktop (see demo_backdrop.ps1) so published screenshots never expose a real
# desktop. Requires a 1920x1080 primary display. Steps:
#   1. global hotkey Alt+A -> full-screen frozen overlay (captured)
#   2. drag selection (480,380)-(1120,780) -> toolbar appears (captured)
#   3. rectangle / ellipse / arrow / mosaic / pen / text annotations (captured)
#   4. Enter commits text, Enter copies -> history card + clipboard + toast
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type @"
using System; using System.Runtime.InteropServices;
public static class ZDemo {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L,T,R,B; }
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr parent, EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint data, UIntPtr extra);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte sc, uint f, UIntPtr e);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  public static void AltA() { keybd_event(0x12,0,0,UIntPtr.Zero); System.Threading.Thread.Sleep(80); keybd_event(0x41,0,0,UIntPtr.Zero); System.Threading.Thread.Sleep(80); keybd_event(0x41,0,2,UIntPtr.Zero); keybd_event(0x12,0,2,UIntPtr.Zero); }
  public static void Key(byte vk) { keybd_event(vk,0,0,UIntPtr.Zero); System.Threading.Thread.Sleep(70); keybd_event(vk,0,2,UIntPtr.Zero); }
  public static void Click(int x, int y) { SetCursorPos(x,y); System.Threading.Thread.Sleep(140); mouse_event(2,0,0,0,UIntPtr.Zero); System.Threading.Thread.Sleep(70); mouse_event(4,0,0,0,UIntPtr.Zero); }
  public static void Drag(int x1,int y1,int x2,int y2,int steps) { SetCursorPos(x1,y1); System.Threading.Thread.Sleep(160); mouse_event(2,0,0,0,UIntPtr.Zero); System.Threading.Thread.Sleep(160); for(int i=1;i<=steps;i++){ int x=x1+(x2-x1)*i/steps, y=y1+(y2-y1)*i/steps; SetCursorPos(x,y); System.Threading.Thread.Sleep(24); } System.Threading.Thread.Sleep(180); mouse_event(4,0,0,0,UIntPtr.Zero); }
  public static IntPtr FindFull(uint pid){ IntPtr best=IntPtr.Zero; EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==pid&&IsWindowVisible(h)){ RECT r; GetWindowRect(h,out r); if(r.R-r.L>=1900 && r.B-r.T>=1000) best=h; } return true; }, IntPtr.Zero); return best; }
  public static IntPtr FindChildEdit(uint pid){ IntPtr ov=FindFull(pid); IntPtr found=IntPtr.Zero; EnumChildWindows(ov,(h,l)=>{ if(IsWindowVisible(h)){ found=h; return false; } return true; },IntPtr.Zero); return found; }
  public static void TypeToChild(uint pid, string s){ IntPtr h=FindChildEdit(pid); if(h==IntPtr.Zero) throw new Exception("inline edit not visible"); foreach(char ch in s){ PostMessage(h,0x0102,(IntPtr)ch,(IntPtr)1); System.Threading.Thread.Sleep(40); } }
}
"@
$cli = Join-Path $PSScriptRoot '..\demos\lazarus\Binary\zsnap-cli.exe'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
if ($ProcessId -eq '') { $ProcessId = [string]((Get-Process ZSnap | Select-Object -First 1).Id) }
$pidNum = [uint32]$ProcessId

function Shot([string]$name) {
  $out = Join-Path $OutDir $name
  & $cli --capture-rect '0,0,1920,1080' --out $out --no-history | Out-Null
  Write-Output "shot: $name"
}

# 1) hotkey -> overlay
[ZDemo]::AltA()
Start-Sleep -Milliseconds 1500
$ov = [ZDemo]::FindFull($pidNum)
if ($ov -eq [IntPtr]::Zero) { throw 'overlay did not open from hotkey' }
Start-Sleep -Milliseconds 500
Shot 'overlay_empty.png'

# 2) drag-select
[ZDemo]::Drag(480, 380, 1120, 780, 24)
Start-Sleep -Milliseconds 700
Shot 'overlay_selection.png'

# 3) annotation pass (fixed toolbar geometry from the fixed selection)
[ZDemo]::Click(412, 816); Start-Sleep -Milliseconds 250
[ZDemo]::Drag(620, 480, 840, 600, 14); Start-Sleep -Milliseconds 350
[ZDemo]::Click(849, 816); Start-Sleep -Milliseconds 200
[ZDemo]::Click(450, 816); Start-Sleep -Milliseconds 200
[ZDemo]::Drag(900, 460, 1060, 590, 14); Start-Sleep -Milliseconds 350
[ZDemo]::Click(823, 816); Start-Sleep -Milliseconds 200
[ZDemo]::Click(488, 816); Start-Sleep -Milliseconds 200
[ZDemo]::Drag(1060, 640, 880, 520, 12); Start-Sleep -Milliseconds 350
[ZDemo]::Click(602, 816); Start-Sleep -Milliseconds 200
[ZDemo]::Drag(760, 640, 900, 700, 12); Start-Sleep -Milliseconds 350
[ZDemo]::Click(875, 816); Start-Sleep -Milliseconds 200
[ZDemo]::Click(526, 816); Start-Sleep -Milliseconds 200
[ZDemo]::Drag(600, 690, 760, 690, 30); Start-Sleep -Milliseconds 350
[ZDemo]::Click(771, 816); Start-Sleep -Milliseconds 200
[ZDemo]::Click(640, 816); Start-Sleep -Milliseconds 200
[ZDemo]::Click(640, 620); Start-Sleep -Milliseconds 350
[ZDemo]::TypeToChild($pidNum, 'Z-Snap 1.0'); Start-Sleep -Milliseconds 400
Shot 'overlay_text_editing.png'
[ZDemo]::Key(0x0D); Start-Sleep -Milliseconds 700
Shot 'overlay_annotated.png'

# 4) Enter -> copy
[ZDemo]::Key(0x0D)
Start-Sleep -Milliseconds 1800
$r = New-Object ZDemo+RECT
$ovAfter = [ZDemo]::FindFull($pidNum)
if ($ovAfter -ne [IntPtr]::Zero) { throw 'overlay did not close after copy' }
Write-Output ('clipboard has image: ' + [System.Windows.Forms.Clipboard]::ContainsImage())
Shot 'main_after_capture.png'
$histDir = Join-Path $env:APPDATA 'Z-Snap\history'
$newest = Get-ChildItem $histDir -Filter 'ZSnap_*.png' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ($newest) {
  Copy-Item $newest.FullName (Join-Path $OutDir 'annotated_result.png') -Force
  Write-Output ('result: ' + $newest.Name)
}