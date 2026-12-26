# Z-Snap 验证记录（verification）

> 验证日期：2026-12-27 ｜ 版本：1.0.0 ｜ 环境：Windows 11 x64，单显示器 1920 × 1080 @ 100%，Lazarus 4.8 / FPC 3.2.2

## 1. 构建验证

- 项目：GUI 主程序；命令：`lazbuild ZSnap.lpi`；结果：通过，链接输出 `demos\lazarus\Binary\ZSnap.exe`
- 项目：控制台伴生；命令：`lazbuild ZSnapCli.lpi`；结果：通过，输出 `demos\lazarus\Binary\zsnap-cli.exe`
- 项目：图标加载；命令：启动时从 exe 同目录加载 `zsnap.ico`；结果：通过，主窗与任务栏显示新图标
- 项目：便携包；命令：`scripts\build_release.ps1`；结果：通过，生成 `ZSnap-1.0.0-win64-portable.zip` 与 `SHA256SUMS.txt`


源码闭包：`src/` 300 个文件、`dep/` 163 个文件；业务单元 7 个（`Z.Snap.Types`、`Z.Snap.Core`、`Z.Snap.Annotate`、`Z.Snap.UI`、`Z.Snap.GDIText`、`Z.Snap.IME`、`Z.Snap.MCP`）。

## 2. 端到端功能验证（真实热键 + 真实鼠标消息）

脚本：`scripts/demo_capture_flow.ps1`（演示桌面上从热键到成品全流程）与 `scripts/e2e_overlay_test.ps1`（回归）。

- 步骤：全局热键唤醒；观测证据：发送 `Alt + A` 后悬浮层窗口出现并置顶（日志 `key` / `dblclick` 路径可见）；结果：通过
- 步骤：全屏冻结 + 框选；观测证据：选区 `(480,380)-(1120,780)` 即 `640 × 400`，显示角标、放大镜与工具栏，产出 `overlay_selection.png`；结果：通过
- 步骤：工具切换；观测证据：依次点选矩形 / 椭圆 / 箭头 / 画笔 / 马赛克 / 文字，图标选中态随动；结果：通过
- 步骤：文字标注；观测证据：原生 `InlineEdit: TEdit` 收到键入 `Z-Snap 1.0`，`Enter` 提交；第二次 `Enter` 正常复制；结果：通过
- 步骤：撤销 / 重做；观测证据：`Ctrl + Z` / `Ctrl + Y` 形状计数正确变化；结果：通过
- 步骤：`Enter` 复制；观测证据：剪贴板读回图像成功（`clipboard True`），历史条数 `6 → 7`，形状数 `shapes=6`；结果：通过
- 步骤：成品核验；观测证据：`annotated_result.png` 含红矩形、绿椭圆、黄箭头、蓝画笔、马赛克与烧录文字 `Z-Snap 1.0`；结果：通过
- 步骤：历史写入；观测证据：`%APPDATA%\Z-Snap\history\index.tsv` 新增一条并生成 PNG 文件；结果：通过


## 3. MCP 与 CLI 验证

- 项目：HTTP 监听；探测方式：`netstat` 检查；结果：`127.0.0.1:19893 LISTENING`
- 项目：`initialize`；探测方式：`POST /mcp`；结果：返回 `serverInfo: zsnap-mcp 1.0.0`，协议 `2025-06-18`
- 项目：`tools/list`；探测方式：`POST /mcp`；结果：返回 6 个工具：`zsnap_capture`、`zsnap_list_displays`、`zsnap_history_list`、`zsnap_history_get`、`zsnap_history_delete`、`zsnap_capabilities`
- 项目：`tools/call` 历史；探测方式：`zsnap_history_list`；结果：返回 `total=7` 与条目数组
- 项目：stdio 通道；探测方式：`zsnap-cli.exe --stdio` 发送 JSON-RPC 行；结果：正常响应 `initialize` / `tools/list`（无 GUI 依赖）
- 项目：热键回退；探测方式：默认预设 `Ctrl+Alt+A` 被占用时；结果：自动回退 `Alt+A`，写回 `HotkeyIndex=1` 并保存，设置页芯片同步


## 4. 截图与隐私验证

- `demos/screenshots/` 共 15 张：悬浮层 4 张（空态 / 框选 / 文字编辑 / 标注完成）、成品 1 张、主窗页面 10 张（历史选中 / 设置 / MCP / 关于 × 深 / 浅两套）。
- 悬浮层截图在 `scripts/demo_backdrop.ps1` 生成的 1920 × 1080 中性合成桌面上由真实热键产生；主窗截图经 `PrintWindow(PW_RENDERFULLCONTENT)` 只抓目标窗口自身，不依赖窗口前后层级。
- 人工逐张查看：无用户名、无真实桌面内容、无其他应用窗口、无鼠标指针残余；设置页路径显示为 `%USERPROFILE%\Pictures\Z-Snap` 与 `%APPDATA%\Z-Snap`。
- 测试历史经备份后清理为 1 条干净记录（备份目录在 `demos/lazarus/Temp/`，不纳入版本库）。
- 调试日志默认不落盘，仅在环境变量 `ZSNAP_DEBUG` 存在时写入 `overlay.log`。

## 5. 发布前门禁

- 门禁：Markdown 版式；工具：`check_md_layout.ps1`；结果：15 个 Markdown 文件，0 违规（OK）
- 门禁：隐私扫描；工具：`check_submit_privacy.ps1`；结果：498 个文本文件，0 违规（OK）
- 门禁：仓库结构审计；工具：`pascal-repo-audit/audit_repo.py`；结果：首次提交后执行，提示项见发布 WorkLog


## 6. 未验证 / 已知缺口

- 真实中文输入法候选选词未纳入自动脚本（控件为原生 `TEdit`，理论支持）。
- 置顶贴图窗（`Ctrl + Shift + Enter`）已实现并编译，但未单独实拍。
- 设置页逐项点击（切换格式、改保存目录、切主题）未全部自动化。
- 托盘菜单、最小化与退出流程未自动化实点。
- 多显示器、混合 DPI（125% / 150%）未验证；端到端仅在单主屏 100% 缩放。
- Inno Setup 未安装，`installer/zsnap.iss` 未实际编译出 Setup exe；Release 提供已验证的便携 zip。
- 单实例互斥未实现；重复启动会多开。

以上缺口已同步登记在 `PLATFORM_COMPATIBILITY.md` 第 4 节。
