# 更新日志（CHANGELOG）

本项目遵循语义化版本；版本号与 `src/Z.Snap.Types.pas` 的 `C_ZSnap_VERSION` 保持一致。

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