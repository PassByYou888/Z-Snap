# Z-Snap 平台兼容性（PLATFORM_COMPATIBILITY）

## 1. 结论

- 平台：Windows 11；架构：x64；状态：已验证；说明：开发与全部端到端验证环境；主屏 1920 × 1080，100% 缩放
- 平台：Windows 10；架构：x64；状态：目标支持；说明：仅使用 Windows 10 起可用的稳定 API（GDI+、RegisterHotKey、PrintWindow 仅测试脚本使用）
- 平台：Windows 7 / 8；架构：x64；状态：不承诺；说明：未测试；部分 API 与 DPI 行为可能不同
- 平台：Windows ARM64；架构：arm64；状态：未测试；说明：需 FPC 交叉编译与 LCL arm64 支持，理论可行
- 平台：macOS / Linux / LoongArch；架构：—；状态：不支持；说明：1.1.x 仅提供 Windows 实现；渲染层 Z 系跨平台，但抓屏、热键、悬浮层、DXGI 桌面复制与剪贴板均为 Win32 实现
- 平台：Delphi；架构：—；状态：未测试；说明：源码为 Object Pascal，使用了 Lazarus/FPC 条件编译；仅承诺 FPC 3.2.2 构建


## 2. 已验证环境

- 编译器：Lazarus 4.8，FPC 3.2.2，`lazbuild` 构建 GUI 与控制台两个工程。
- 系统：Windows 11 x64。
- 显示：单显示器 1920 × 1080 @ 100% 缩放（端到端脚本以该分辨率为坐标基准）。

## 3. 功能在不同 Windows 版本上的预期

- 能力：全屏抓帧（含虚拟桌面）；Windows 11 x64：已验证；Windows 10 x64：预期可用；依据：GDI BitBlt / GetDC(0) 兼容层
- 能力：动图 GIF 录制（DXGI Desktop Duplication 优先 / GDI 回退 / 多屏合成 / 内置纯 Pascal GIF 编码）；Windows 11 x64：已验证（DXGI 实测 active，GDI 回退与自动切换通过；单显示器环境，跨多屏仅代码路径与枚举自检）；Windows 10 x64：预期可用（DXGI 桌面复制自 Win8 起提供，WDA_EXCLUDEFROMCAPTURE 在 Win10 2004+ 生效，更老版本回退 WDA_MONITOR）；依据：动态加载 dxgi.dll / d3d11.dll + IDXGIOutput1.DuplicateOutput，GDI 走 SnapCaptureRect
- 能力：全局热键（RegisterHotKey）；Windows 11 x64：已验证；Windows 10 x64：预期可用；依据：Win32 基础 API
- 能力：全屏冻结悬浮层（分层置顶窗）；Windows 11 x64：已验证；Windows 10 x64：预期可用；依据：LCL 窗体 + DrawEngine 自绘
- 能力：原生内联文字编辑（IME）；Windows 11 x64：已验证（英文键入；中文由 TEdit 原生支持）；Windows 10 x64：预期可用；依据：系统 TEdit
- 能力：剪贴板图像；Windows 11 x64：已验证；Windows 10 x64：预期可用；依据：Windows 剪贴板位图格式
- 能力：托盘图标与菜单；Windows 11 x64：已验证；Windows 10 x64：预期可用；依据：LCL TrayIcon
- 能力：MCP HTTP / stdio；Windows 11 x64：已验证；Windows 10 x64：预期可用；依据：套接字 + 纯 Pascal JSON-RPC
- 能力：置顶贴图窗；Windows 11 x64：已实现（未单独实拍）；Windows 10 x64：预期可用；依据：LCL 无边框置顶窗体


## 4. 已知限制与未验证项

- **多显示器**：`zsnap_list_displays` 支持枚举全部显示器，`mode=monitor` 可抓取指定显示器；动图录制引擎 `Z.Snap.Anim` 会枚举全部适配器 / 输出并对与选区相交的输出分别建立 Duplication 后逐帧合成，`zsnap-cli --monitors` 可列出显示器与坐标；但当前验证环境仅 1 台 1920 × 1080 显示器，真实跨多屏录制与混合 DPI 多屏尚未实机验证（自检明确 SKIP 跨屏用例）。
- **DPI 缩放**：1.1.0 起已在 GUI / CLI 启动时调用 `SnapEnableDPIAwareness`（Win10 1703+ 使用 Per-Monitor V2，旧系统逐级回退 Per-Monitor / System Aware），保证选区坐标与 DXGI 物理像素一致；但仍未在 125% / 150% 缩放下逐项实机验证。
- **中文输入法**：文字标注使用原生 `TEdit`，输入法组合态由系统承担；自动化端到端使用了 `PostMessage` 注入英文文本 `Z-Snap 1.0`，真实中文候选选词未纳入自动脚本，建议人工试用确认。
- **置顶贴图窗**：`ZSnapPinForm` 已编译并在 `Ctrl + Shift + Enter` 路径接入，但未产出实机截图。
- **设置页每项交互**：历史页选中 / 主题双套截图、设置页渲染、MCP 页与关于页已实拍验证；设置项逐项点击（切换格式、改保存目录、切主题）未全部纳入自动脚本。
- **系统主题**：`ThemeOpt=system` 按 Windows 应用主题判断深 / 浅；Windows 10 的「浅色应用模式」判定路径未单独验证。
- **安装包**：`installer/zsnap.iss` 已用 Inno Setup 6.7.3 编译出 `release/ZSnap-Setup-2.3.0.exe`，并完成静默安装 / 卸载实测（见 `docs/verification.md`）；使用官方 issrc 简体中文语言文件 `installer/ChineseSimplified.isl`。便携 zip 仍由 `scripts/build_release.ps1` 生成。
- **单实例**：2.3.0 已实现会话级命名互斥量 + 命名激活事件：重复启动 GUI 会唤醒已有主窗口并退出，不再产生多托盘或多热键冲突；命令行模式独立运行。已在单机实测隐藏窗口唤醒、最小化还原与退出后可重新启动。
- **Windows Defender / SmartScreen**：便携包未做代码签名，首次运行可能出现 SmartScreen 提示；需用户选择「仍要运行」。

## 5. 性能基线（定性）

- 启动即驻留托盘，无浏览器内核与脚本运行时；主窗打开为单进程内页面切换。
- 悬浮层直接消费已冻结的位图与形状列表，拖拽期间不重复抓屏。
- 历史缩略图按可见区域懒加载，历史默认上限 120 条（可设 20–500）。
