param(
  [string]$OutPath = (Join-Path $PSScriptRoot '..\demos\lazarus\Temp\demo_desktop.png'),
  [switch]$Show
)

# Demo helper: renders a neutral 1920x1080 mock desktop (drawn locally with
# GDI+; no third-party imagery) so screenshots never expose a real desktop.
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

$W = 1920; $H = 1080
$bmp = New-Object System.Drawing.Bitmap $W, $H
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = 'AntiAlias'
$g.TextRenderingHint = 'AntiAliasGridFit'
$rect = New-Object System.Drawing.Rectangle 0, 0, $W, $H
$grad = [System.Drawing.Drawing2D.LinearGradientBrush]::new($rect, [System.Drawing.Color]::FromArgb(11,18,32), [System.Drawing.Color]::FromArgb(26,40,66), [single]35)
$g.FillRectangle($grad, $rect)

function Brush([int]$r, [int]$gr, [int]$b, [int]$a = 255) {
  New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb($a, $r, $gr, $b))
}
function RoundPath([single]$x, [single]$y, [single]$w, [single]$h, [single]$rad) {
  $p = New-Object System.Drawing.Drawing2D.GraphicsPath
  if ($rad -lt 1) { $p.AddRectangle([System.Drawing.RectangleF]::new($x, $y, $w, $h)); return $p }
  $d = $rad * 2
  $p.AddArc($x, $y, $d, $d, 180, 90)
  $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
  $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
  $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
  $p.CloseFigure()
  return $p
}
function Card([single]$x, [single]$y, [single]$w, [single]$h, [int]$r, [int]$gr, [int]$b, [single]$rad = 18) {
  $p = RoundPath $x $y $w $h $rad
  $g.FillPath((Brush $r $gr $b), $p)
  $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(40, 255, 255, 255)), 1.5
  $g.DrawPath($pen, $p)
  $pen.Dispose(); $p.Dispose()
}
function Txt([string]$s, [single]$x, [single]$y, [single]$size, [int]$r, [int]$gr, [int]$b, [string]$style = 'Regular') {
  $f = New-Object System.Drawing.Font('Microsoft YaHei UI', $size, [System.Drawing.FontStyle]$style, [System.Drawing.GraphicsUnit]::Pixel)
  $g.DrawString($s, $f, (Brush $r $gr $b), $x, $y)
  $f.Dispose()
}

# ambient glow circles
$glow1 = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(36, 47, 111, 237))
$g.FillEllipse($glow1, -260, -320, 980, 980)
$glow2 = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(26, 111, 168, 255))
$g.FillEllipse($glow2, 1220, 560, 900, 900)

# top bar
Card 0 0 1920 72 14 22 38 0
Txt 'Z-Snap 演示桌面' 48 20 26 232 240 255 'Bold'
Txt '中性示例壁纸 · 仅用于截图演示' 300 27 17 138 158 190
Txt '09:41  2026-12-27' 1680 25 18 160 180 210

# -------- window 1: mock code editor --------
Card 90 140 760 480 17 26 44
$g.FillEllipse((Brush 255 95 86), 116, 162, 14, 14)
$g.FillEllipse((Brush 255 189 46), 140, 162, 14, 14)
$g.FillEllipse((Brush 39 201 63), 164, 162, 14, 14)
Txt 'snapshot.pas — Z-Snap' 196 156 18 150 170 200
$code = @(
  @('unit Demo.Snapshot;', 160, 170, 210),
  @('', 0, 0, 0),
  @('procedure TakeSnap;', 111, 168, 255),
  @('begin', 255, 189, 46),
  @('  Shot := Screen.Freeze;', 196, 210, 230),
  @('  Region := Select(Shot);', 196, 210, 230),
  @('  Annotate(Region);', 120, 220, 160),
  @('  Clipboard.Put(Region);', 120, 220, 160),
  @('end;', 255, 189, 46)
)
$cy = 208
foreach ($ln in $code) {
  if ($ln[0] -ne '') { Txt $ln[0] 128 $cy 21 $ln[1] $ln[2] $ln[3] }
  $cy += 40
}

# -------- window 2: chart card --------
Card 900 140 930 480 20 30 50
Txt '本周截图统计' 940 172 26 232 240 255 'Bold'
Txt '复制 / 保存 / 固定 使用次数' 940 212 17 138 158 190
$bars = @(120, 190, 150, 260, 220, 310, 270)
$colors = @(@(47,111,237), @(111,168,255), @(48,164,108), @(247,107,21), @(229,72,77), @(0,144,255), @(255,214,10))
for ($i = 0; $i -lt 7; $i++) {
  $bh = $bars[$i]
  $bx = 960 + $i * 118
  $c = $colors[$i]
  $bp = RoundPath $bx (560 - $bh) 66 $bh 10
  $g.FillPath((Brush $c[0] $c[1] $c[2] 230), $bp)
  $bp.Dispose()
  Txt ('周' + ('一二三四五六日'[$i])) ($bx + 12) 576 16 138 158 190
}

# -------- window 3: design palette --------
Card 90 660 760 300 20 30 50
Txt '配色与排版' 130 690 24 232 240 255 'Bold'
$sw = @(@(47,111,237), @(111,168,255), @(48,164,108), @(247,107,21), @(229,72,77), @(255,214,10))
for ($i = 0; $i -lt 6; $i++) {
  $c = $sw[$i]
  $g.FillEllipse((Brush $c[0] $c[1] $c[2]), 132 + $i * 62, 740, 44, 44)
}
Txt '微软雅黑 · 正文 12pt 起' 130 820 22 210 222 240
Txt '屏前一键框选，标注、复制、固定一气呵成。' 130 862 18 150 170 200
Txt '快捷键：Alt+A 唤起 · Enter 复制 · Ctrl+S 保存' 130 902 16 130 150 180

# -------- window 4: hint card --------
Card 900 660 930 300 30 58 112
Txt 'Z-Snap 截图工作台' 950 700 34 240 246 255 'Bold'
Txt '全 Z 系自研 · Windows 原生 · 开源（GPL-3.0-or-later）' 950 756 18 178 198 228
$steps = @('1  全局热键唤起全屏冻结', '2  拖拽框选，像素级放大镜取色', '3  矩形 / 椭圆 / 箭头 / 画笔 / 马赛克 / 文字', '4  Enter 复制、Ctrl+S 保存、Ctrl+Shift+Enter 钉在桌面')
$sy = 800
foreach ($s in $steps) { Txt $s 950 $sy 19 208 222 242; $sy += 34 }

# taskbar
Card 0 1020 1920 60 12 18 32 0
Txt '开始' 36 1036 19 210 222 240
$g.FillEllipse((Brush 47 111 237), 620, 1034, 32, 32)
Txt 'Z' 630 1036 18 255 255 255 'Bold'
Txt '09:41' 1800 1036 18 210 222 240

$g.Dispose()
$dir = Split-Path -Parent $OutPath
if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
if (Test-Path $OutPath) { Remove-Item $OutPath -Force }
$bmp.Save($OutPath, [System.Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()
Write-Output "backdrop saved: $OutPath"

if ($Show) {
  $form = New-Object System.Windows.Forms.Form
  $form.FormBorderStyle = 'None'
  $form.StartPosition = 'Manual'
  $form.Location = New-Object System.Drawing.Point 0, 0
  $form.Size = New-Object System.Drawing.Size $W, $H
  $form.FormBorderStyle = 'None'
  $form.BackgroundImage = [System.Drawing.Image]::FromFile($OutPath)
  $form.BackgroundImageLayout = 'Stretch'
  $form.TopMost = $true
  $form.ShowInTaskbar = $false
  $form.Text = 'Z-Snap 演示桌面'
  [System.Windows.Forms.Application]::Run($form)
}