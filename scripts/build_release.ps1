# Z-Snap 发布打包脚本：便携 zip + SHA256SUMS
# 用法：
#   powershell -ExecutionPolicy Bypass -File scripts\build_release.ps1
#   powershell -ExecutionPolicy Bypass -File scripts\build_release.ps1 -SkipBuild
param(
  [switch]$SkipBuild,
  [string]$Version = '2.4.0',
  [string]$Lazbuild = $env:ZSNAP_LAZBUILD
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$bin  = Join-Path $repo 'demos\lazarus\Binary'
$proj = Join-Path $repo 'demos\lazarus\_350_ZSnap'
$rel  = Join-Path $repo 'release'
$stage = Join-Path $rel 'stage'

if (-not $SkipBuild) {
  if (-not $Lazbuild) {
    $cmd = Get-Command lazbuild -ErrorAction SilentlyContinue
    if ($cmd) { $Lazbuild = $cmd.Source }
  }
  if (-not $Lazbuild) { throw 'lazbuild not found: pass -Lazbuild <path> or set ZSNAP_LAZBUILD' }
  Get-Process ZSnap -ErrorAction SilentlyContinue | Stop-Process -Force
  Start-Sleep -Milliseconds 500
  Push-Location $proj
  try {
    foreach ($lpi in @('ZSnap.lpi', 'zsnap_cli.lpi')) {
      Write-Host "[build] lazbuild $lpi"
      & $Lazbuild $lpi | Out-Null
      if ($LASTEXITCODE -ne 0) { throw "lazbuild failed: $lpi" }
    }
  } finally { Pop-Location }
}

foreach ($f in @('ZSnap.exe', 'zsnap-cli.exe', 'zsnap.ico', 'LingoFuse64.dll', 'z_ipc_64.dll', 'mimalloc64.dll', 'mimalloc-redirect.dll')) {
  $p = Join-Path $bin $f
  if (-not (Test-Path -LiteralPath $p)) { throw "missing build output: $p" }
}
Copy-Item -LiteralPath (Join-Path $repo 'assets\zsnap.ico') -Destination (Join-Path $bin 'zsnap.ico') -Force

if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
New-Item -ItemType Directory -Path $stage -Force | Out-Null
$stageDocs = Join-Path $stage 'docs'
New-Item -ItemType Directory -Path $stageDocs -Force | Out-Null
$stageLic = Join-Path $stage 'LICENSES'
New-Item -ItemType Directory -Path $stageLic -Force | Out-Null
$stageShots = Join-Path $stage 'screenshots'
New-Item -ItemType Directory -Path $stageShots -Force | Out-Null

foreach ($f in @('ZSnap.exe', 'zsnap-cli.exe', 'zsnap.ico', 'LingoFuse64.dll', 'z_ipc_64.dll', 'mimalloc64.dll', 'mimalloc-redirect.dll')) {
  Copy-Item -LiteralPath (Join-Path $bin $f) -Destination (Join-Path $stage $f) -Force
}
if (Test-Path -LiteralPath (Join-Path $bin 'PaintFE\PaintFE.exe')) {
  $stagePaintFE = Join-Path $stage 'PaintFE'
  New-Item -ItemType Directory -Path $stagePaintFE -Force | Out-Null
  Copy-Item -LiteralPath (Join-Path $bin 'PaintFE\PaintFE.exe') -Destination (Join-Path $stagePaintFE 'PaintFE.exe') -Force
}
foreach ($f in @('README.md', 'README_en.md', 'LICENSE', 'LICENSE_OVERVIEW.md', 'THIRD_PARTY_NOTICES.md', 'PLATFORM_COMPATIBILITY.md', 'CHANGELOG.md')) {
  $src = Join-Path $repo $f
  if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination (Join-Path $stage $f) -Force }
}
foreach ($f in @('PRODUCT.md', 'DESIGN.md', 'UI_DESIGN.md', 'UI_PRODUCT_DESIGN.md', 'ARCHITECTURE.md', 'MCP_API.md', 'verification.md')) {
  $src = Join-Path $repo "docs\$f"
  if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination (Join-Path $stageDocs $f) -Force }
}
if (Test-Path -LiteralPath (Join-Path $repo 'LICENSES')) {
  Copy-Item -Path (Join-Path $repo 'LICENSES\*') -Destination $stageLic -Force
}
if (Test-Path -LiteralPath (Join-Path $repo 'demos\screenshots')) {
  Copy-Item -Path (Join-Path $repo 'demos\screenshots\*') -Destination $stageShots -Force
}

$quick = @'
Z-Snap 截图 便携版 2.4.0（Windows 10 / 11 x64；Z-Studio 2.15 Flux Workbench 统一界面，亮 / 暗双主题）

1. 双击 ZSnap.exe 启动，常驻托盘；首次运行默认热键为 Alt + A（若被占用会自动切换为可用预设）。
2. 按热键冻结全屏 → 拖拽框选 → 用悬浮工具栏标注 → Enter 复制 / Ctrl+S 另存 / Ctrl+Shift+Enter 固定贴图。
   不拖拽时移动鼠标会高亮光标下的顶层窗口，单击即可截取整个窗口（被其他窗口遮挡也能完整还原，Win10 2004+ 优先 WGC，旧系统自动回退）。
3. 动图录制：框选后点悬浮条「动图」或按 Ctrl+G → 录制 HUD 停止并保存为 GIF；设置页可选 8/12/15/20 fps、64/128/256 色、最长 30 秒与自动 / DXGI / GDI 后端。
4. 深度编辑：截图/历史卡片点「编辑」或 Ctrl+E，交给同目录 PaintFE\PaintFE.exe 打开，点「完成并返回」或 Ctrl+Enter 自动写回。
5. 视频高级编辑：录完视频进入时间线编辑器后点「高级编辑…」或为设置页「视频编辑器」指定 Z-Shotcut-LF 便携版的 shotcut.exe（也可设环境变量 ZSNAP_SHOTCUT_EXE），在 Z-Shotcut-LF 点「完成并导出并返回」或 Ctrl+Enter 后导出视频自动载回 Z-Snap。
6. zsnap-cli.exe 为控制台伴生工具：--stdio 提供 MCP stdio 服务，--capture / --capture-rect 支持脚本抓屏，--list-windows / --capture-window 列出并截取顶层窗口，--gif 支持区域动图录制，--video 支持 MP4/MKV 屏幕录制（H.264/H.265 + 系统声音），--edit 支持视频时间线编辑，--monitors 列出显示器。
7. MCP 服务默认随主程序启动：http://127.0.0.1:19893/mcp（仅本机可访问）。
8. 设置与历史只保存在本机 %APPDATA%\Z-Snap，默认保存目录 %USERPROFILE%\Pictures\Z-Snap。
9. 许可协议 GPL-3.0-or-later，详见 LICENSE 与 docs\MCP_API.md、screenshots\ 实机截图。
'@
Set-Content -LiteralPath (Join-Path $stage 'QUICKSTART.txt') -Value $quick -Encoding UTF8

$zip = Join-Path $rel "ZSnap-$Version-win64-portable.zip"
if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $zip -CompressionLevel Optimal
Remove-Item -LiteralPath $stage -Recurse -Force

$sums = @()
$sums += ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLower() + '  ' + (Split-Path -Leaf $zip))
$setup = Join-Path $rel "ZSnap-Setup-$Version.exe"
if (Test-Path -LiteralPath $setup) {
  $sums += ((Get-FileHash -LiteralPath $setup -Algorithm SHA256).Hash.ToLower() + '  ' + (Split-Path -Leaf $setup))
}
Set-Content -LiteralPath (Join-Path $rel 'SHA256SUMS.txt') -Value $sums -Encoding ASCII
Write-Host "[release] $zip"
$sums | ForEach-Object { Write-Host "[sha256] $_" }

