# 更新日志（CHANGELOG）

本项目遵循语义化版本；版本号与 `src/Z.Snap.Types.pas` 的 `C_ZSnap_VERSION` 保持一致。

## v2.5.0（2026-12-28）全量 UI 二次重构：主窗 / 悬浮层 / 贴图 / 录制 HUD / 视频时间线统一 Flux Workbench

### 重构

- **主窗 4 页全量重绘**：历史（空态 / 未选中 / 选中详情 / 长列表滚动）、设置（顶部至底部全部视频编码 / 封装 / 帧率 / 码率 / 声音与外部编辑器卡片）、MCP（运行 / 停止 / 复制配置）、关于全部按 Z-Studio 2.15 Flux Workbench 语义色板重新排版；仅亮色 / 暗色两套主题，无皮肤、无跟随系统。
- **悬浮层 / 录制 HUD / 置顶贴图 / 视频时间线编辑器重绘**：悬浮层工具栏改为圆角深色玻璃面板 + 渐变主按钮（动图 / 视频 / 复制 / 编辑）+ 激活工具高亮 + 颜色环 / 粗细档位 / 禁用态；录制 HUD 改为渐变顶线 + 脉冲红点 + DXGI 徽标 + 计时 / 帧信息 / 进度条；置顶贴图统一边框与悬停提示；视频时间线编辑器同步亮 / 暗双主题与圆角卡片布局，新增导出中进度条与导出完成状态。
- **渲染基础增强**：`Z.Snap.GDIText` 增加 Bold 字重与 `MeasureEx / DrawEx`；`Z.Snap.UI` 扩展 Z-Studio 2.15 语义色板、渐变 API、粗体文本 helper 与新矢量图标；`ZFillRR` 改为按行扫描线 `ZBox` 填充，修复圆角卡片在 `PushClip` 滚动裁剪区内溢出白边；装饰圆环全部收敛到卡片内部；顶栏主题按钮统一使用太阳图标，小尺寸渲染清晰。

### 修复

- **视频文件名 / 容器标签双点**：统一 `SnapVideoContainerExt` 自带前导点的用法，录制文件名与导出路径不再出现 `..mp4` / `..mkv`；HUD、视频编辑器与设置 Toast 的容器标签统一显示为 `MP4` / `MKV`（无前导点）。
- **视频导出与回载**：实测导出 MP4 成功，文件名规范、进度条与「导出完成」状态正确；PaintFE 深度编辑「完成并返回」链接验证正常。
- **测试收尾**：完成主窗亮 / 暗、空态 / 选中 / 长列表滚动、设置全控件、MCP 启停与配置复制、悬浮层框选 / 标注 / 文字输入、GIF 与视频录制 HUD、视频时间线裁剪与导出、置顶贴图、PaintFE 往返等全流程实机验证，详见 `docs/verification.md` 第 16 节。

## v2.4.1（2026-12-28）修复唤起截图后长时间黑屏：悬浮层显示前预渲染首帧

### 修复

- **点击截图 / 按热键后屏幕长时间黑屏**：根因是 `TZSnapOverlayForm` 以 `Color = clBlack` 全屏显示，但 `Prepare` 只搬运冻结帧、从未在 `ShowModal` 前绘制首帧；`Surface` 上只有构造时分配的空白位图，必须等到第一次鼠标移动触发 `Repaint` 才出现画面，导致整屏黑色停留数秒甚至更久。
- **修复方式**：抽出 `RenderFrame(AWidth, AHeight)`，在 `Prepare` 中先按虚拟桌面尺寸设置 `Surface` 并调用 `RenderInitial` 离屏渲染冻结帧；新增 `FormShow` 在窗口获得最终 DPI/客户区尺寸后复绘并同步刷新 `Surface`。悬浮层出现时就是暗化后的截图，鼠标未移动也不再黑屏。
- **实测**：1920×1080 单屏三轮热键触发，悬浮层可见耗时 232–263 ms；`Prepare` 离屏首帧 115–128 ms；悬浮层可见 120 ms 后全屏抽样 `avg=240–249 / max=255`（正常高亮截图，非黑色）；Esc 取消正常且从可见主窗发起时会恢复主窗。详见 `docs/verification.md` 第 15 节。

## v2.4.0（2026-12-28）统一 Z-Studio 2.15 Flux Workbench UI 体系：亮 / 暗双主题

### 新增 / 变更

- **整窗 UI 重设计（对齐 Z 系 Tools 统一 UI 步调）**：
  - 主窗升级为 1220×780 Flux Workbench 主壳：76px 图标导航轨（历史 / 设置 / MCP / 关于 + 底部截图主操作瓦片）、64px 顶部命令栏（38px 品牌瓦片、能力 ticker、MCP 状态胶囊、主题切换 / 最小化 / 关闭）、28px 状态栏（热键状态 / 当前主题 / MCP 端口与版本）。
  - 历史页由三列卡片网格改为**主从工作区**：左侧 372px 列表卡按 62px 行高排列（80×44 缩略图、尺寸标题、时间 / 体积、MCP 徽标、懒加载与滚动），右侧 708px Hero 详情卡显示原图 fit 预览、4 列 Inspector（格式 / 尺寸 / 体积 / 创建时间）与 66px 图标动作栏（编辑 / 复制 / 固定 / 另存为 / 位置 / 删除，6 个等宽 40px 按钮）。
  - 设置页、MCP 页、关于页同步迁移到新视觉令牌与更大的排版层级；关于页特性列表改为左对齐；MCP JSON 代码块行距与卡片高度调整，避免大字号挤压。
- **仅保留亮色 / 暗色两套主题**：移除「跟随系统」第三态与旧皮肤概念；`TSnapThemeOpt` 收敛为 `(tmLight, tmDark)`，默认亮色；`settings.ini` 的旧 `ThemeOpt=system` 在读取时自动迁为 `light`，写回仅输出 `light|dark`。设置页仅保留「亮色 / 暗色」两个等宽分段按钮并标注不设皮肤。
- **视觉令牌对齐 2.15 Flux Workbench**：深色午夜蓝 `#0B1120 / #111A2E / #17233C` + 强调 `#818CF8`；浅色雾白 `#F3F6FC` + 白卡 + 靛蓝 `#4F46E5` + 青绿 `#0F9D7A`；圆角 14/12/10px、描边 1px、无重投影。
- **字体体系对齐最新基线**：主窗字号整体上调（页/Hero 标题 22px、区块 14px、正文 / 按钮 13–13.5px、说明 11.5–12.5px）；`TGDITextRenderer` 改用 `CLEARTYPE_NATURAL_QUALITY` 自然抗锯齿并将 RGB 子像素覆盖平均折叠为 alpha，保持平面色字形无彩边；主窗 `.lfm` 补齐 `Font.Quality = fqCleartypeNatural`、`Microsoft YaHei UI`、`Font.Height = -13`。
- **版本**：`C_ZSnap_VERSION` 升至 `2.4.0`；公开截图（主窗 4 页 × 亮/暗等 10 张）全部按 1220×780 新 UI 重新截取并校验。
- **工程文件**：控制台伴生工程文件统一命名为 `zsnap_cli.lpi/.lpr`（与 `program zsnap_cli` 一致，输出仍为 `zsnap-cli.exe`），便于 UI/DPI 门禁按同名 GUI 工程配对审计；`pmmake.pms`、`scripts/build_release.ps1` 与 README 同步。

## v2.3.0（2026-12-28）整窗截图：悬停高亮窗口、单击截取被遮挡窗口

### 新增

- **QQ / OBS 式整窗截图**：
  - 新增纯 Pascal 单元 `src/Z.Snap.WinCapture.pas`：`SnapWindowAtPoint` 按 Z 序拾取光标下顶层窗口（跳过自身进程、最小化、不可见、透明点击穿透、DWM Cloaked、桌面 Progman/WorkerW），用 DWM 扩展边框计算窗口可见矩形。
  - `SnapCaptureWindow` 三级回退：**Windows Graphics Capture（WGC）** 优先（Windows 10 2004+，D3D11 + WinRT 动态 COM 调用，可抓取被其他窗口遮挡的完整窗口内容）→ **PrintWindow(PW_RENDERFULLCONTENT)** → **BitBlt**；全失败时返回分段诊断；最小化与 Cloaked 窗口给出明确提示。
  - 悬停悬浮层时实时高亮光标下窗口（暗化其余区域、显示标题与尺寸胶囊）；单击直接捕获整窗并将其画面贴入冻结帧、自动成为选区，保留原有标注 / 复制 / 保存 / 动图 / 视频 / PaintFE / Z-Shotcut-LF 全流程；拖动超过 3px 仍按原矩形框选处理。
  - 捕获后覆盖层保持全屏，标注工具条在小尺寸窗口下也能完整显示；捕获结果粘贴在窗口原屏幕位置，保留桌面上下文。
  - 多显示器虚拟桌面坐标与混合 DPI 感知；`C_ZSnap_VERSION` / MCP 版本升至 `2.3.0`。
- **CLI**：`zsnap-cli --list-windows` 列出可见顶层窗口（hwnd / pid / 可见矩形 / 最小化 / Cloaked / 类名 / 标题）；`zsnap-cli --capture-window <hwnd|0xhex> [--out file] [--no-history]` 输出 `backend=WGC|PrintWindow|BitBlt` 与诊断信息。
- **公开截图与验证**：新增 `demos/screenshots/window_capture_hover.png`、`window_capture_after.png`；`docs/verification.md` 增补第 13 节实测记录（遮挡窗口中心像素校验、GUI 悬停/单击/Enter 复制剪贴板）。

## v2.2.0（2026-12-28）Z-Shotcut-LF 视频编辑器接入：高级编辑并载回

### 新增

- **Z-Shotcut-LF 宿主编辑器对接**：
  - 新增宿主桥接单元 `src/Shotcut.Video.Host.pas`：按设置路径 → `ZSNAP_SHOTCUT_EXE` → `ZSnap.exe` 同目录 `Shotcut\` / 兄弟目录 `Z-Shotcut-LF-Portable\app\` 等顺序解析 `shotcut.exe`；以独立 `--lf-service --lf-endpoint ipc:shotcut_zsnap_<pid>_<tick>` 与隔离 `--appdata` 启动 Z-Shotcut-LF，轮询等待编辑器就绪（容忍服务先于主窗注册）后调用 LingoFuse `edit`；确认导出后返回输出路径，取消返回 `cancelled`，结束自动 `shutdown` 并回收进程。
  - 随仓库加入 Z 系公开的 Pascal 客户端单元 `Z.Shotcut.LF.Client.pas`、`lingofuse_import.pas`、`lingofuse_helper.pas`，运行时随包分发 `LingoFuse64.dll`、`z_ipc_64.dll`、`mimalloc64.dll`、`mimalloc-redirect.dll`。
  - 视频/时间线编辑器底部新增「高级编辑…」按钮（非忙碌及导出完成状态均可用）：打开 Z-Shotcut-LF 嵌入式编辑器；点「完成并导出并返回」或 `Ctrl+Enter` 后导出 `*_shotcut_<时间>.mp4` 并自动载回 Z-Snap 时间线（标题、时长、预览与导出参数全部刷新）；取消则保留原视频并在提示区显示「已取消 Z-Shotcut-LF 编辑，保留原视频」；失败给出截断后的错误提示。
  - 设置页新增「视频编辑器」卡片：显示自动解析到的 `shotcut.exe` 路径，支持手动选择与自动探测；`TSnapSettings.ShotcutExe` 读写到 `settings.ini`。
  - `ZSnap.exe --edit-video <file>` 启动路径同步读取 `ShotcutExe` 设置。
- **打包**：便携包与安装包加入 4 个 LingoFuse 运行库；`scripts/build_release.ps1` 对新依赖做存在性校验并写入 QUICKSTART。

## v2.1.0（2026-12-28）矢量对象编辑 + PaintFE-LF 深度编辑一键返回

### 新增

- **标注矢量对象成熟编辑**：移动工具下可点选任意已有标注（矩形 / 椭圆 / 箭头 / 直线 / 画笔 / 荧光笔 / 马赛克 / 文字）：
  - 箭头、直线、荧光笔显示两个端点圆柄，拖动可改长度、方向与端点；矩形、椭圆、文字、马赛克、画笔显示包围盒与 8 个方形手柄，拖动可改大小与位置。
  - 拖动对象内部整体移动，`Delete` / `Backspace` 删除选中对象；点颜色或粗细按钮时若已选中对象则直接修改该对象样式（文字改字号）。
  - 新增「直线」标注工具（`skLine`），工具栏扩展为 9 个标注/选择工具。
  - 撤销 / 重做改为全量快照栈（上限 50），覆盖新增、删除、移动、缩放 / 端点拖动、改色、改粗细等全部编辑操作。
  - 修复隐藏内联文字编辑器与窗体 `KeyPreview` 同时分发按键导致 `Ctrl + Z / Ctrl + Y` 单次触发两次的问题。
- **PaintFE-LF 宿主编辑器对接**：
  - 新增宿主协议单元 `src/PaintFE.Editor.Host.pas`（支持异步 `Launch` + `CheckCompleted` 轮询与同步 `RunAndWait`）。
  - 框选工具栏新增紫色「编辑」胶囊按钮，历史页底部新增「编辑」主按钮，支持 `Ctrl + E` 快捷触发。
  - 截完图点「编辑」：原截图直接交给 PaintFE 编辑，编辑完成后的结果作为 `paintfe` 来源入库置顶、复制到剪贴板并按自动保存设置落盘；取消或失败则回退保留原截图。
  - 历史图点「编辑」：在 PaintFE 中点「完成并返回」（`Ctrl + Enter`）后用 `SnapHistoryReplace` 原子替换原历史图片，刷新卡片与缩略图并 Toast 提示。
  - 设置页新增「PaintFE 外部编辑器」卡片：显示当前路径、手动选择路径、自动探测；按 设置路径 → 环境变量 `ZSNAP_PAINTFE_EXE` → ZSnap 同目录 `PaintFE\PaintFE.exe` 等顺序解析。
- **Windows 改版 PaintFE 构建**：基于上游提交并应用 `paintfe-gui-host-return.patch`；补强宿主模式退出逻辑，导出 / 取消写出 meta 后直接 `process::exit(0)`，避免 Windows 上 wgpu/eframe 关闭阶段挂起导致宿主一直等待。
- **自动化测试**：新增 `tests/annotation_selfcheck.lpr`，覆盖形状边界、命中检测、端点 / 8 手柄控制点布局与直线渲染像素验证。

## v2.0.0（2026-12-27）屏幕视频录制与时间线编辑

### 新增

- 屏幕区域视频录制（`Z.Snap.Video`）：录制为 MP4 / MKV，视频编码可选 H.264 或 H.265（`Z.h264` / `Z.h265` 纯 Pascal 编码器 + `Z.MediaKit` 封装），支持 10/15/20/30 fps、2M/5M/8M/12M/20M 码率、多显示器选区、DXGI 桌面复制优先 / GDI 回退；录制中通过 `MiniAudio` WASAPI loopback 实时采集系统声音并与画面按时间戳对齐，封装 AAC 音轨；无音频设备时自动降级为无声视频并在 HUD 提示。
- 框选工具栏新增「视频」按钮与 `Ctrl + Shift + G` 热键；录制浮窗新增视频模式（编码/封装/fps/尺寸/帧数/声音状态、停止/取消）；设置页新增可滚动的「视频录制」卡片（编码、封装、帧率、码率、系统声音、最长时长）。
- 视频时间线编辑器（`ZSnapVideoEditForm`，成对 `.lfm/.pas`）：录完自动打开或 `ZSnap.exe --edit-video <文件>` 打开；左预览（定位/旋转/缩放）、右输出参数（H.264/H.265、MP4/MKV、0/90/180/270° 旋转、原始/75%/50% 尺寸、2M–20M 码率、音轨开关），底部时间线支持拖动起止手柄裁剪、点击定位。
- 视频编辑引擎（`Z.Snap.VideoEdit`）：探测源信息、按时间线裁剪、旋转、缩放、H.264/H.265 重编码（ABR 目标码率）、MP4/MKV 封装切换、AAC 音轨裁剪重编码、预览帧提取。
- `zsnap-cli` 新增 `--video`（区域视频录制）与 `--edit`（视频探测/时间线编辑/转码）子命令。
- MiniAudio WASAPI 后端新增系统声音 loopback 采集与静音包补零；版本号、MCP 版本、安装包与打包脚本统一升至 2.0.0。
## v1.1.1（2026-12-27）单实例互斥

### 新增

- GUI 单实例：新增会话级命名互斥量与命名激活事件（`ZSnapSingleInstanceCheck` + 主窗体 200 ms 事件定时器）。重复启动 `ZSnap.exe` 时不创建第二个托盘图标或热键冲突，而是唤醒已有主窗口（隐藏则显示、最小化则还原、置前）并立即退出。
- `--capture` / `--stdio` / `--version` 等命令行模式在单实例检查之前处理，不占用 GUI 互斥量，可与 GUI 并存运行。
- 版本号、MCP 服务版本、安装包与打包脚本统一升至 1.1.1。

## v1.1.0（2026-12-27）动图 GIF 录制

### 新增

- 屏幕区域动画截取（动图 GIF 录制）：
  - 框选工具条新增「动图」按钮与 `Ctrl + G` 快捷键；主窗右键菜单、MCP 交互请求同步支持 `srAnim` 结果类型。
  - 动图抓取引擎 `Z.Snap.Anim`：优先动态加载 DXGI 1.2 Desktop Duplication（`IDXGIOutput1.DuplicateOutput`，GPU 资源取帧），Windows 7 / 远程会话 / 受限驱动自动回退 GDI BitBlt；多显示器枚举全部适配器 / 输出并按虚拟桌面坐标求交、逐帧合成跨屏选区。
  - 设置新增「动图录制」：帧率 8 / 12 / 15 / 20 fps、调色板 64 / 128 / 256 色、最长 30 秒（`GifFps` / `GifMaxSeconds` / `GifColors`）与捕获引擎 自动 / DXGI 桌面复制 / GDI 兼容（`GifBackend`），即时生效并持久化到 `settings.ini`。
  - 录制浮窗 `ZSnapRecForm`（460 × 158 无边框置顶，Z.DrawEngine 自绘）：脉冲红点、计时、fps / 色数 / 尺寸 / 帧数、后端徽标、时长进度条、停止并保存（`Enter` / `Space` / 点击）与取消（`Esc`）；通过 `WDA_EXCLUDEFROMCAPTURE` 默认不录入录制器自身；到时自动停止保存。
  - 内置纯 Pascal GIF 编解码 `Z.GIF.*`（`Types` / `LZW` / `Decoder` / `Encoder` / 门面，共 5 单元）：GIF89a 流式逐帧编码、全局 / 局部调色板、LZW 压缩、透明阈值、延迟累积按实测采集间隔写入；无任何外部 GIF 库依赖。
  - `zsnap-cli` 新增 `--gif [N]`、`--rect x,y,w,h`、`--seconds`、`--fps`、`--colors`、`--backend auto|dxgi|gdi`、`--out`、`--monitors`；输出 `gif / frames / backend / size / bytes / elapsed_ms`；GUI 与 CLI 启动统一调用 `SnapEnableDPIAwareness`。
  - 新增自检程序 `tests/anim_selfcheck.lpr`（12 项通过 / 1 项单屏 SKIP）与 GUI 端到端脚本 `scripts/e2e_anim_test.ps1`。
  - 新增实机演示 `demos/anim_demo.gif`（设置页实时切换动图选项，925 × 244、85 帧）与 3 张截图：`overlay_anim_button.png`、`recording_hud.png`、`anim_saved.png`；重拍设置页深 / 浅截图。
  - 版本号、MCP 服务版本与安装 / 打包脚本统一升至 1.1.0。
  - 构建标准化：新增 `pmmake.pms`（显式双工程：`ZSnap` GUI + `zsnap_cli` 控制台），控制台工程文件统一为 `zsnap-cli.lpr/.lpi`；`pmmake pmmake.pms --build --mode=Release` 一条命令生成 / 校验双 `.lpi` 并构建两个可执行文件。
  - 安装包：`installer/zsnap.iss` 内置官方 issrc 简体中文语言文件 `installer/ChineseSimplified.isl`，已用 Inno Setup 6.7.3 实际编译出 `ZSnap-Setup-1.1.0.exe`，并完成静默安装 / 卸载实测。

### 已知限制

- 动图录制不写入只支持光栅图片的历史库，保存为独立 GIF 文件并以 Toast / 托盘提示路径。
- 当前验证环境仅 1 台 1920 × 1080 显示器；跨多屏录制仅有代码路径与枚举自检，未实机验证；混合 DPI 同样未实测。
- 显式选择 DXGI 但当前输出不支持复制时会直接报错，`auto` 才自动回退 GDI。

## v1.0.0（2026-12-27）首个公开发布

### 新增

- 全局热键唤起全屏冻结截图（4 组预设：`Ctrl + Alt + A`、`Alt + A`、`Ctrl + Shift + A`、`Ctrl + Alt + S`；冲突自动回退并写回设置）。
- 框选交互：拖拽选区、8 向手柄缩放、选区移动、选区外重选、实时尺寸角标、像素放大镜（坐标 + `#RRGGBB` 色值）。
- 七类标注：矩形、椭圆、箭头、自由画笔、荧光笔、马赛克、文字（原生 `TEdit` 内联编辑器，完整输入法支持）。
- 6 色 × 3 档线宽、`Ctrl + Z` / `Ctrl + Y` / `Ctrl + Shift + Z` 撤销重做。
- 输出动作：`Enter` / `Ctrl + C` 复制并写历史、`Ctrl + S` 另存为（PNG / JPEG / WebP）、`Ctrl + Shift + Enter` 置顶贴图、双击复制。
- 主工作台：历史卡片网格与操作条（复制 / 固定 / 另存 / 打开位置 / 删除 / 清空）、设置页、MCP 页、关于页、托盘图标。
- 双主题（跟随系统 / 浅色 / 深色）与 33 个程序化矢量图标，界面全部由 Z.DrawEngine 自绘。
- 内置 MCP 服务 `zsnap-mcp` 1.0.0（协议 `2025-06-18`，HTTP `127.0.0.1:19893/mcp` + stdio），6 个工具：`zsnap_capture`、`zsnap_list_displays`、`zsnap_history_list`、`zsnap_history_get`、`zsnap_history_delete`、`zsnap_capabilities`。
- 控制台伴生 `zsnap-cli.exe`：`--stdio`、`--capture`、`--capture-rect`、`--out`、`--no-history`、`--version`、`--help`。
- 图标 `assets/zsnap.ico`（256 PNG-in-ICO）与 `zsnap_256.png`，程序启动自 exe 同目录加载。
- 项目文档全套：产品定义、系统设计、UI 设计系统、双轨评审记录、架构、MCP API、验证记录、许可说明、兼容性矩阵、中英文 README 与 `llms.txt`。
- 发布工程：`scripts/build_release.ps1` 便携 zip + SHA-256；`installer/zsnap.iss` Inno Setup 脚本。

### 修复（开发期回改）

- 文字标注由自绘输入框改为原生 `TEdit`，修复中文输入法合成态吞键。
- 提交文字后隐藏编辑框吞掉第二次 `Enter`：非编辑态按键转发给悬浮层，提交 / 取消后归还焦点。
- 文字提交路径误留 `ApplyTool(stMove)` 导致的 `Paint → Repaint` 递归卡死。
- MCP HTTP 端口解析在无 `:port` 时被置 0 导致绑定随机端口：改为局部变量接收后写回。
- 热键自动回退后设置页芯片与实际热键不一致：回退时同步 `HotkeyIndex` 并落盘。
- 设置页路径显示真实用户名：`AbbrevPath` 缩写为 `%USERPROFILE%` / `%APPDATA%`。
- 调试日志默认静默（`ZSNAP_DEBUG` 门控）。

### 已知限制

- 仅 Windows x64；多显示器与高 DPI 未完整验证。
- 未实现单实例互斥；便携包未做代码签名。
- 置顶贴图窗、托盘菜单、设置项逐项交互未纳入自动验证。
- 序号标注、贴图缩放、OCR、长截图等列入 1.1 / 1.2 路线图。
