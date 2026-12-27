# 更新日志（CHANGELOG）

本项目遵循语义化版本；版本号与 `src/Z.Snap.Types.pas` 的 `C_ZSnap_VERSION` 保持一致。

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
