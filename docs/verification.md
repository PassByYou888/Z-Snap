# Z-Snap 验证记录（verification）

> 验证日期：2026-12-27 ｜ 版本：1.1.1（第 1–6 节为 1.0.0 回归基线，第 7–9 节为 1.1.0 动图与打包验证，第 10 节为 1.1.1 单实例验证） ｜ 环境：Windows 11 x64，单显示器 1920 × 1080 @ 100%，Lazarus 4.8 / FPC 3.2.2

## 1. 构建验证

- 项目：GUI 主程序；命令：`lazbuild ZSnap.lpi`；结果：通过，链接输出 `demos\lazarus\Binary\ZSnap.exe`
- 项目：控制台伴生；命令：`lazbuild zsnap-cli.lpi`；结果：通过，输出 `demos\lazarus\Binary\zsnap-cli.exe`
- 项目：pmmake 标准构建；命令：`pmmake pmmake.pms --build --mode=Release`；结果：`projects=2 lpi=2 failed=0 builds=2 buildfailed=0`，双工程均 build ok（Release）
- 项目：图标加载；命令：启动时从 exe 同目录加载 `zsnap.ico`；结果：通过，主窗与任务栏显示新图标
- 项目：便携包；命令：`scripts\build_release.ps1`；结果：通过，生成 `ZSnap-1.0.0-win64-portable.zip` 与 `SHA256SUMS.txt`


源码闭包（1.1.0）：`src/` 306 个文件、`dep/` 163 个文件；业务单元 13 个（`Z.Snap.Types`、`Z.Snap.Core`、`Z.Snap.Annotate`、`Z.Snap.UI`、`Z.Snap.GDIText`、`Z.Snap.IME`、`Z.Snap.MCP`、`Z.Snap.Anim`；`Z.GIF.Types`、`Z.GIF.LZW`、`Z.GIF.Decoder`、`Z.GIF.Encoder`、`Z.GIF`）。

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
- Inno Setup 未安装，`installer/zsnap.iss` 未实际编译出 Setup exe（已在第 9 节补验）；当时 Release 提供已验证的便携 zip。
- 单实例互斥未实现；重复启动会多开。

以上缺口已同步登记在 `PLATFORM_COMPATIBILITY.md` 第 4 节。


## 7. 1.1.0 动图 GIF 录制验证

- 构建：`pmmake pmmake.pms --build --mode=Release` 与 `lazbuild demos\lazarus\_350_ZSnap\ZSnap.lpi`、`zsnap-cli.lpi` 均 Linking 成功；新增单元 `Z.Snap.Anim`、`Z.GIF.*`、`ZSnapRecForm` 全部编入。
- pmmake 产物冒烟：`zsnap-cli.exe --version` 输出 `zsnap-cli 1.1.0`；`--monitors` 输出 1 台 1920 × 1080 主屏；`--gif --rect 80,80,400,225 --seconds 1 --fps 8 --colors 64 --backend auto` 输出 `backend=DXGI`、8 帧、7118 bytes、文件头 `GIF89a`、exit 0；`ZSnap.exe` 启动后主窗口标题 `Z-Snap 截图` 正常。
- 引擎自检：`tests\anim_selfcheck.lpr` 编译运行，`SUMMARY pass=12 fail=0 skip=1`；DXGI Desktop Duplication 实测 active，枚举显示器 1 台（1920 × 1080）；跨屏合成用例因单屏环境 SKIP。
- CLI 三后端实测（`--gif --rect 100,100,480,270 --seconds 2 --fps 10 --colors 128`）：
  - `--backend auto`：20 帧，480 × 270，`backend=DXGI`，exit 0；PIL 校验 GIF 可读、loop=0、时长合理。
  - `--backend dxgi`：20 帧，`backend=DXGI`，exit 0。
  - `--backend gdi`：20 帧，`backend=GDI`，exit 0。
  - `--monitors` 列出显示器编号、坐标与主屏标记。
- GUI 端到端：`scripts\e2e_anim_test.ps1` 真实鼠标操作——主窗「立即截图」→ 拖选 640 × 400 → 点悬浮条「动图」（1057, 814）→ 录制 HUD 出现（460 × 158）→ 点击「停止并保存」→ 生成 `ZSnap_Anim_20261227_125052.gif`（43860 bytes）→ 主窗恢复并 Toast「已保存动图：… · N 帧 · DXGI」，exit 0。
- 设置页交互：逐项点击 15 fps / 128 色 / DXGI，`%APPDATA%\Z-Snap\settings.ini` 写入 `GifFps=15`、`GifMaxSeconds=30`、`GifColors=128`、`GifBackend=dxgi`，界面芯片高亮与 Toast 正常；测试后还原默认值（12 fps / 30 s / 256 色 / auto）。
- UI 走查：`overlay_anim_button.png`（悬浮条含红色「动图」按钮）、`recording_hud.png`（HUD 排版、徽标、进度条、按钮无重叠）、`anim_saved.png`（保存后主窗 Toast）；`page_settings_light.png` / `page_settings_dark.png` 重拍覆盖，新增「动图录制」「捕获引擎」两行在双主题下显示正常。
- 演示动图：`demos\anim_demo.gif` 由 `scripts\make_anim_demo.ps1` 真实录制（`zsnap-cli --gif --rect 605,652,925,244 --seconds 7 --fps 12 --colors 256 --backend dxgi`，同时真实点击设置页动图选项）：925 × 244、85 帧、loop=0、平均帧间隔 76.8 ms、16 次画面变化、49032 bytes；首帧显示 12 fps / 256 色 / 自动高亮，随后切换 15 fps、128 色、DXGI 并有 Toast 反馈，画面不含 HUD。
- 回归：`ZSNAP_QA_NO_AFFINITY=1` 仅用于自动截图走查时允许拍摄 HUD，正式运行不设置该变量，HUD 通过 `WDA_EXCLUDEFROMCAPTURE` 排除。

## 8. 1.1.0 未验证 / 已知缺口

- 跨多显示器真实录制：本机仅 1 台显示器，多适配器 / 多输出合成仅通过代码审查与枚举路径覆盖，自检明确 SKIP。
- 混合 DPI（125% / 150%）下录制与悬浮层坐标未实机验证。
- 显式 `--backend dxgi` 在不支持桌面复制的输出上按设计立即报错；`--backend auto` 已验证可自动切 GDI。
- 动图录制结果不进入光栅历史库（设计决定），也未提供动图历史回看；已列入 1.2 路线图。
- Windows 10（尤其 2004 之前版本）与 Windows 7 的 GDI 回退路径仅代码兼容，未在对应系统实机验证。
- 真实中文输入法、置顶贴图窗、托盘菜单等 1.0 遗留缺口同第 6 节。

以上缺口已同步登记在 `PLATFORM_COMPATIBILITY.md`。

## 9. 1.1.0 收尾补验：pmmake 标准化与 Inno Setup 安装包

- 构建脚本：仓库根新增 `pmmake.pms`（显式双工程：`ZSnap` LCL GUI + `zsnap_cli` 控制台），控制台工程与 `ZSnapCli.lpr/.lpi` 统一命名为 `zsnap-cli.lpr/.lpi`，`scripts/build_release.ps1`、README、架构与验证文档同步更新。`pmmake pmmake.pms --build --mode=Release` 输出 `projects=2 dproj=0 lpi=2 failed=0 warnings=0 builds=2 buildfailed=0`，`ZSnap.exe`（14,170,624 B）与 `zsnap-cli.exe`（11,518,976 B）构建成功。
- 安装包：Inno Setup 6.7.3（`ISCC.exe`）编译 `installer\zsnap.iss` 成功，`Verification successful`，产出 `release\ZSnap-Setup-1.1.0.exe`（23,546,264 B，VersionInfo ProductVersion 1.1.0）；使用官方 issrc 简体中文语言文件 `installer\ChineseSimplified.isl`。
- 安装 / 卸载实测：`ZSnap-Setup-1.1.0.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /DIR=<临时目录>\zsnap_install_test /NOICONS` 静默安装 exit 0，安装目录包含 `ZSnap.exe`、`zsnap-cli.exe`、`zsnap.ico`、`docs\MCP_API.md`、`LICENSE`、`LICENSE_OVERVIEW.md`、`THIRD_PARTY_NOTICES.md`、`README.md`、`unins000.exe`；安装后的 `zsnap-cli.exe --version` 输出 `zsnap-cli 1.1.0`（exit 0）；运行 `unins000.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART` 卸载 exit 0，安装目录已清除。

## 10. 1.1.1 单实例互斥验证

- 实现：`ZSnap.lpr` 在 GUI 分支、`Application.Initialize` 之前调用 `ZSnapSingleInstanceCheck`；`ZSnapMainForm` 使用会话级命名互斥量 + 自动重置命名激活事件，主窗体 200 ms 定时器消费事件后执行显示 / 还原 / 置前；`FormDestroy` 释放事件与互斥量。`--capture` / `--stdio` / `--version` 在检查之前处理，不受影响。
- 构建：`pmmake pmmake.pms --build --mode=Release` 成功（`projects=2 lpi=2 failed=0 builds=2 buildfailed=0`），`zsnap-cli.exe --version` 输出 `zsnap-cli 1.1.1`；GIF 冒烟 `--gif --rect 80,80,400,225 --seconds 1 --fps 8 --colors 64 --backend auto` 输出 `backend=DXGI`、8 帧、6504 bytes、exit 0。
- 1.1.1 安装包：Inno Setup 6.7.3 编译 `release\ZSnap-Setup-1.1.1.exe`（23,547,027 B，VersionInfo ProductVersion 1.1.1）成功；静默安装到临时目录 exit 0，安装后的 `zsnap-cli.exe --version` 输出 `zsnap-cli 1.1.1`（exit 0），静默卸载 exit 0 且安装目录已清除。
- 单实例实测（Windows 11 x64）：首启 `ZSnap.exe` → 进程数 1、主窗可见；隐藏主窗后再次启动 `ZSnap.exe` → 进程数仍为 1（同一 PID），原主窗恢复可见；最小化后再次启动 → 进程数仍为 1，原主窗取消最小化并可见；结束进程后再次启动 → 正常启动（命名对象随进程释放）；GUI 运行期间 `ZSnap.exe --version` 与 `zsnap-cli.exe --version` 均正常返回 exit 0，不被单实例互斥阻塞。
## 11. 2.1.0 矢量对象编辑与 PaintFE-LF 宿主编辑验证

### 构建

- `ZSnap.lpi` / `zsnap-cli.lpi` 使用 Lazarus 3.x + FPC 3.2.2（Win64，Release 模式）构建通过；`ZSnap.exe` 与 `zsnap-cli.exe` 链接成功。`pmmake.pms --build --mode=Release` 仍可构建（注意 `.res` 生成文件与 manifest 节点恢复）。
- 新增 `tests/annotation_selfcheck.lpr` 编译运行：`ANNOTATION_SELFCHECK OK`（31 项 PASS，覆盖矩形包围盒 / 8 手柄、箭头 2 端点、直线边界与命中、椭圆内部/角落命中、画笔折线命中、直线渲染像素）。

### 矢量对象编辑（真实鼠标操作走查）

- 框选 700 x 440 后画箭头 → 切到移动工具点选箭头，显示两个端点圆柄；拖动终点延长箭头，点蓝色 / 粗线宽按钮后选中对象同步变为蓝色粗箭头。
- 拖动箭杆中部整体移动（+80, -60）；继续画矩形，选中后显示 8 个包围盒手柄；拖动右下角手柄把 120 x 60 放大到 200 x 130；点击黄色后矩形变黄；再画椭圆并选中，显示 8 手柄。
- 选中椭圆按 `Delete` 删除成功；点击撤销按钮恢复椭圆；重做按钮恢复被撤销对象。
- 回归修复：修复 `InlineEditKeyDown` 重复分发 `FormKeyDown` 导致 `Ctrl + Z` 一次退两步；重建后画箭头 + 矩形，`Ctrl + Z` 一次仅撤销最后画的矩形，箭头保留；工具栏撤销 / 重做按钮均正常。
- 保存验证：点击保存（自动保存开启）后主窗历史页新增 700 x 440、38286 B 卡片，Toast 显示已保存路径。

### PaintFE-LF 宿主编译与往返

- Windows 改版 PaintFE 使用上游提交 `fcd8fe75…` + `paintfe-gui-host-return.patch` 在 Windows x64 主机以 Rust 1.100.1 `cargo build --release` 编译成功，产物 `PaintFE.exe` 48,390,656 B；界面顶部显示「完成并返回」按钮。
- 命令行实测 `PaintFE.exe <src.png> --return-output <out.png> --return-meta <meta.json> --return-format png`，点「完成并返回」（`Ctrl + Enter`）：生成 `out.png`（26196 B，700 x 440）与 meta JSON（`status=ok`, `format=png`, `width=700`, `height=440`, `bytes=26196`, `source` 指向原图）。
- 首版 Windows 构建在写出 meta 后因 wgpu/eframe 关闭阶段挂起（进程 Responding=False）；已改为宿主模式导出 / 取消写完 meta 后直接 `process::exit(0)`，重新做全量 `cargo build --release`（产物 2026-12-28 03:54，48,390,656 B）并覆盖随 Z-Snap 分发的 `Binary/PaintFE/PaintFE.exe`。修复后实测 `Ctrl + Enter`：输出 PNG 正确（306,001 B / 1920 x 1080 样例），进程约 0.8 s 内退出；`WM_CLOSE` 取消路径写出 `status=cancelled`、不生成输出图，约 0.6 s 退出。
- Z-Snap 自动探测：`PaintFE.exe` 置于 `demos/lazarus/Binary/PaintFE/PaintFE.exe`，与 `ZSnap.exe` 同级 `PaintFE\` 目录，`ResolvePaintFEExe` 自动命中；设置页路径卡片可在双主题下展示并支持手选。

### Z-Snap 2.1.0 宿主端到端联调（2026-12-28）

- 环境：Windows 11 x64，1920 x 1080 单屏，Z-Snap Release（demos/lazarus/Binary/ZSnap.exe）自动探测同目录 `Binary/PaintFE/PaintFE.exe`。
- 框选截图 → 「编辑」→ 自动隐藏 Z-Snap 并拉起 PaintFE（冷启动约 1.5–2 s 加载图片）→ 按 B 切画笔并在画布拖动 → `Ctrl + Enter`：PaintFE 0.3 s 内退出，Z-Snap 主窗恢复，历史库新增 700 x 440、来源 `paintfe` 的新条目（输入 29,891 B → 输出 31,901 B，字节发生变化，确认编辑结果生效并复制到剪贴板）。
- 取消路径：框选 → 「编辑」→ 关闭 PaintFE 窗口（`WM_CLOSE`）→ PaintFE 0.2 s 内退出；Z-Snap 主窗恢复，无 `paintfe` 条目，原截图落库保留，临时编辑文件清空。
- 历史编辑路径：历史页选中卡片 → 「编辑」→ PaintFE 打开该历史图 → 按 B 画两笔 → `Ctrl + Enter`：PaintFE 0.2 s 内退出，同一条历史记录原地更新（ID 不变、时间刷新、大小 61,883 B → 66,156 B、SHA-256 变化），条目数量不变、无新增副本，缩略图刷新。
- 备注：PaintFE 冷启动首 1–1.5 s 窗口标题为 `Untitled-1`，随后切到 `edit_*_in.png`；宿主按进程退出轮询，不依赖标题。自动化连续发送两次 `Ctrl + Enter` 更稳健（画笔落笔后立即发送首键在自动化环境偶有丢失，正常交互无影响）。

## 12. 2.3.0 Z-Shotcut-LF 视频编辑器宿主往返验证

### 构建与环境

- `lazbuild ZSnap.lpi --build-mode=Release` 与 `lazbuild zsnap-cli.lpi --build-mode=Release` 均通过；新增 `Shotcut.Video.Host.pas`、`Z.Shotcut.LF.Client.pas`、`lingofuse_import.pas`、`lingofuse_helper.pas` 编译链接正常，`Binary/ZSnap.exe` 15,166,464 B。
- 运行时依赖 `LingoFuse64.dll`（2,925,056 B）、`z_ipc_64.dll`（258,048 B）、`mimalloc64.dll`（191,488 B）、`mimalloc-redirect.dll`（60,416 B）随包放在 `ZSnap.exe` 同目录；便携包与安装包均由脚本/脚本条目收集。
- Z-Shotcut-LF 使用其 Windows x64 便携包 `Z-Shotcut-LF-Portable\app\shotcut.exe`（26.12.28，13,477,903 B）；测试通过环境变量 `ZSNAP_SHOTCUT_EXE` 指向该 exe，未修改用户默认 Shotcut 配置（宿主使用独立 `%APPDATA%\Z-Snap\shotcut_appdata`）。

### 确认导出路径（端到端真实 GUI）

- 启动 `ZSnap.exe --edit-video <样例 clipA.mp4>` → 点底部「高级编辑…」→ Z-Snap 隐藏并启动 `shotcut.exe --lf-service --lf-endpoint ipc:shotcut_zsnap_<pid>_<tick> --lf-app Shotcut --noupgrade --appdata %APPDATA%\Z-Snap\shotcut_appdata`。
- 首次冷启动约 9.5 s 出现「视频编辑器 - Z-Shotcut-LF」窗口；服务先注册、编辑器后就绪期间宿主自动轮询 `edit`（遇到 `unavailable / still starting` 每 500 ms 重试，最长 90 s）。
- 通过 UIAutomation 点「完成并导出并返回 (Ctrl+Enter)」：服务返回 `ok=true, data.completed=true, data.status=completed`，导出 `clipA_shotcut_20261228_044040.mp4`（190,668 B）与项目 `clipA_shotcut_20261228_044040.mlt`（6,596 B）；Z-Shotcut-LF 退出，Z-Snap 视频编辑窗恢复并把标题/当前视频更新为 `Z-Snap Video Editor - clipA_shotcut_20261228_044040.mp4`，面板提示「已应用 Z-Shotcut-LF 编辑结果」。

### 取消路径（端到端真实 GUI）

- 再次启动 `--edit-video clipA.mp4` →「高级编辑…」→ Z-Shotcut-LF 窗口就绪后点「取消」：服务返回 `ok=true, data.cancelled=true, data.status=cancelled`；Z-Shotcut-LF 退出，Z-Snap 标题保持 `Z-Snap Video Editor - clipA.mp4`，目录无新增 `_shotcut_` 导出与项目文件，面板提示「已取消 Z-Shotcut-LF 编辑，保留原视频」。

### 设置页与回归

- 设置页滚动到底部可见「视频编辑器」卡片：未配置时显示「未配置 · 点击「选择…」指定 Z-Shotcut-LF 的 shotcut.exe（便携版 app 目录）」；右侧「选择…」「自动探测」按钮可用；下排同一位置展示 PaintFE 编辑器与视频编辑器两张卡片，文字与按钮无越界。
- 修复测试中发现的提示行越界：提示文字改用面板裁剪区并截断超长错误信息；最终截图中「提示：已应用 Z-Shotcut-LF 编辑结果」「提示：已取消 Z-Shotcut-LF 编辑，保留原视频」均完整显示在输出参数卡片内。
- 宿主编译/打包注意：FPC `TProcess.Environment` 不可只写 `PATH` 一项（会覆盖整个环境块导致 Shotcut 内 `LF_LoadLibrary` 失败），最终实现继承父进程环境，不修改环境块。

## 13. 2.3.0 整窗截图验证（WGC / PrintWindow / 遮挡还原 / GUI 点选）

### 构建与环境

- `lazbuild ZSnap.lpi --build-mode=Release` 与 `lazbuild zsnap-cli.lpi --build-mode=Release` 均通过；新增 `src/Z.Snap.WinCapture.pas` 编译链接正常。
- 环境：Windows 11 x64，1920×1080 单屏；FPC 3.2.2 x86_64-win64。

### CLI 与遮挡专项

- `zsnap-cli --list-windows` 正常列出 Chrome / 终端 / 任务栏等可见顶层窗口，含 `hwnd / pid / rect（DWM 扩展可见框）/ min / cloak / class / title`。
- Chrome（Electron）窗口 `--capture-window` 走 `backend=WGC`，PNG 1556×914 内容正常；任务栏窗口走 `backend=PrintWindow`，PNG 1920×48。
- 遮挡测试：WinForms 洋红目标窗（120,120 560×380）上方覆盖 TopMost 黄绿遮挡窗（100,100 620×440）；`--capture-window <target>` 输出 `backend=WGC / diag=WGC ok / size=546x373`，PNG 中心像素 `R=255,G=0,B=255`（洋红），证明被遮挡仍抓到目标自身画面。

### GUI 点选整窗端到端

- 干净演示桌面（深色渐变背景 + 洋红目标窗 760×460 + TopMost 绿色遮挡窗 340×230）下：热键唤起全屏悬浮层，鼠标移至目标窗内 (660,360)，悬浮层暗化其余区域并亮显目标窗，顶部胶囊显示标题与 `746 × 453` 尺寸，底部提示「移动鼠标高亮窗口，单击截整窗 · 拖动框选区域 · 右键 / Esc 取消 · Enter 全屏复制」。
- 单击：顶部出现绿色提示「已捕获窗口：ZSnap Window Pick Target · 746 × 453 · WGC」；原遮挡窗区域已还原为目标窗自身渐变与文字，整窗成为选区并显示完整标注工具条（全屏覆盖层，小窗口工具条不裁切）。
- 按 `Enter`：悬浮层关闭并写入剪贴板，剪贴板图像 746×453；采样中心像素 `R=175,G=50,B=200`（目标窗洋红），确认绿色遮挡窗未进入结果。
- 公开截图：`demos/screenshots/window_capture_hover.png`（悬停高亮）、`demos/screenshots/window_capture_after.png`（单击捕获后遮挡内容还原 + 完整工具条）。

### 边界与说明

- 最小化窗口 `SnapWindowAtPoint` 跳过，若直接传句柄捕获返回 `window is minimized; restore it before capturing`；DWM Cloaked/其他虚拟桌面窗口返回明确错误。
- 多显示器坐标基于虚拟桌面原点 + Per-Monitor DPI 感知；本机为单屏 1920×1080，多屏/混合 DPI 仅按坐标逻辑验证，未在本轮接第二块物理屏实测。
- Win7 等旧系统无 WGC 时自动回退 PrintWindow / BitBlt，无法保证所有硬件合成窗口被遮挡时完整。
## 14. 2.4.0 UI 重设计验证（Flux Workbench / 亮暗双主题 / ClearType Natural）

### 构建

- `lazbuild ZSnap.lpi --build-mode=Release` 与 `lazbuild zsnap-cli.lpi --build-mode=Release` 通过（FPC 3.2.2 x86_64-win64），产出 2.4.0 版 `ZSnap.exe` / `zsnap-cli.exe`。
- 环境：Windows 11 x64，1920×1080 单屏；主窗客户区 1220×780。

### 字体与主题

- `TGDITextRenderer` 改用 `lfQuality = 6`（CLEARTYPE_NATURAL_QUALITY）并将子像素覆盖 `(R+G+B) div 3` 折叠为单通道 alpha：亮 / 暗两套主题下中英文体均明显更饱满清晰，平面色字形无彩边。
- `TSnapThemeOpt` 收敛为 `(tmLight, tmDark)`，默认 `tmLight`；旧 `settings.ini` 中 `ThemeOpt=system` 读取迁移为 `light`，保存仅写 `light|dark`。设置页「界面主题」仅显示「亮色 / 暗色」两个 96px 等宽分段按钮及“只提供亮色与暗色两套主题，不设皮肤”说明。
- 顶部主题按钮与设置页按钮均实测可即时切换并持久化；切换后主窗 4 个页面配色统一更新为 Flux Workbench 令牌（深色午夜蓝 `#0B1120 / #111A2E / #17233C` + `#818CF8`，浅色雾白 `#F3F6FC` + `#4F46E5`）。

### 界面走查（PrintWindow 单窗口客户区，无桌面 / 鼠标 / 其它应用内容）

- 历史页（亮 / 暗）：76px 导航轨 4 项 + 底部截图主按钮；372px 列表卡 + 708px Hero 详情卡；未选中时右卡为引导占位；选中首条后显示原图预览、4 列 Inspector 与 6 个等宽 40px 动作按钮（编辑 / 复制 / 固定 / 另存为 / 位置 / 删除），无截断错位。
- 设置页（亮 / 暗）：坐标随 64px 顶栏与 28px 状态栏下移；字号 12–14px；滚轮可滚动到底部，捕获引擎 / 视频录制 / PaintFE / Z-Shotcut-LF 卡片与按钮完整可见；双主题分段按钮文案清晰。
- MCP 页（亮 / 暗）：状态卡、6 个工具清单、JSON 代码块行距与按钮正常，无溢出。
- 关于页（亮 / 暗）：品牌卡、版本 v2.4.0 胶囊、技术栈 chips、5 条左对齐特性、GitHub / Gitee 仓库卡完整可见。
- Toast（42px 高圆角胶囊、13px 字号）位于状态栏上方；导航选中态（AccentSoft 底 + 3px 左侧强调条）、列表选中态（AccentSoft 底 + 2px 强调描边 + 左侧条）在两主题下对比清晰。

### 公开截图（10 张，均 1220×780）

- 亮色：`main_history_light.png`、`main_history_selected_light.png`、`page_settings_light.png`、`page_mcp_light.png`、`page_about_light.png`
- 暗色：`main_history_dark.png`、`main_history_selected_dark.png`、`page_settings_dark.png`、`page_mcp_dark.png`、`page_about_dark.png`
- 全部截图通过 `EnumWindows` 定位 `Z-Snap 截图` 主窗并用 `PrintWindow(h, hdc, 2)` 截取单窗口客户区，满足 P0 隐私要求。旧 2.3.0 的 `window_capture_*.png` 与 `overlay_*.png` 等流程截图保留。

## 15. 2.4.1 截图悬浮层首帧黑屏修复验证

### 根因与修改

- 根因：`TZSnapOverlayForm` 为全屏 `Color=clBlack` 无边框窗体，`Prepare` 只接管冻结帧并设置尺寸，未在 `ShowModal` 前绘制 `Surface`；`TDrawEngineLCLImage` 构造时只分配初始空白位图，首帧必须等到鼠标移动命中 `UpdateHoverWindow` / `SurfaceMouseMove` 后触发 `Repaint` 才渲染，期间整屏显示黑色。
- 修改：新增 `RenderFrame(AWidth, AHeight)`；`Prepare` 中设置 `Surface` 边界并调用 `RenderInitial` 在隐藏状态离屏绘制冻结截图；新增 `FormShow` 在同窗口获得最终客户区尺寸后复绘并调用 `Surface.Update` 立即刷新。重编译 Release 版 `ZSnap.exe`（FPC 3.2.2 x86_64-win64，Windows 11 x64，1920×1080）。

### 实测（热键唤起全屏悬浮层，未移动鼠标）

- 三轮重复（最终 2.4.1 Release 构建）：悬浮层可见耗时 `263 ms / 245 ms / 232 ms`；`overlay.log` 显示 `Prepare` 离屏首帧耗时 `128 ms / 115 ms / 116 ms`（`prepare` 到 `prepare rendered`）。
- 悬浮层可见 120 ms 后对全屏 35 点抽样：三轮为 `avg=249 / 240 / 240、max=255`（截图画面已显示，最大亮度 255，非全黑）；随后发送 `WM_MOUSEMOVE` 高亮窗口重绘正常。
- 发送 Esc：悬浮层关闭且日志记录 `key=27`、`cancel`，无异常；从可见主窗发起时 Esc 取消后约 250 ms 内主窗恢复显示（`DoCaptureAction` 空结果分支修复，三轮均为 `main_back=True`）。

### 说明

- 此修复只改变首帧绘制时序，不改变选区、标注、窗口拾取、动图/视频录制与外部编辑器流程。
- 复测环境为单屏 1920×1080；多屏虚拟桌面路径沿用原有 `SnapVirtualScreen` 与 `SetBounds` 逻辑，未接第二块物理屏实测。

## 16. 2.5.0 全量 UI 二次重构验证

### 重构范围

- 主窗 4 页（历史空态 / 未选中 / 选中详情 / 长列表滚动、设置全高、MCP 运行与停止、关于）与顶栏、导航轨、状态栏、Toast 全量重绘，仅亮 / 暗两套主题。
- 悬浮层工具栏、录制 HUD、置顶贴图窗、视频时间线编辑窗同步统一到同一套 `ZSPalette`；视频编辑器新增导出进度条与完成态。
- `Z.Snap.GDIText` 新增 Bold 字重与 `MeasureEx / DrawEx`；`Z.Snap.UI` 扩展渐变、语义色与矢量图标；`ZFillRR` 改为扫描线填充以遵守滚动裁剪区。

### 实测记录

- **主窗逐页截图**：亮 / 暗历史空态、未选中、选中详情、21 条历史列表滚动选中、设置顶部与底部、MCP 运行 / 停止、关于均单窗口客户区 1220×780 截图目检通过，无越界、无圆角溢出白边、无装饰圆环出卡。
- **控件与接口**：设置页累计选择 / 热键 / 帧率 / 码率 / 捕获引擎 / 视频封装 / 音频 / 外部编辑器按钮逐项变更并回读 `settings.ini`；MCP 启动 / 停止 / 复制配置实测通过；窗口捕获悬停高亮与整窗合成沿用既有回归。
- **悬浮层**：在新工具栏实测矩形、椭圆、箭头、直线、高亮笔、画笔、马赛克、文字输入（子窗口 `WM_CHAR` 输入 `Z-Snap 2.5` 后提交）、撤销 / 重做与颜色 / 粗细切换；动图按钮与视频按钮均可触发录制模式；选区 480,380→1120,780 工具栏自动置于选区下方居中，无越界。
- **动图 / 视频录制 HUD**：中性示例桌面上实测 GIF 录制并保存/取消，录制 HUD 显示编码、封装、帧率、分辨率、帧数与声音状态；视频录制 HUD 标签显示 `H.264 · MP4 · 15 fps · 500×350 · ... · 声音不可用`（无前导点）；HUD 停止按钮点击保存成功；`..mp4` 双点问题修复后实测文件名 `ZSnap_Video_20261228_191434.mp4`（单点）。
- **视频时间线编辑器**：亮 / 暗双主题初始界面目检通过；切换 H.265 / MKV / 90° / 50% / 2 Mbps 参数正确回显；点击时间线移动播放头更新预览；拖动右裁剪柄把 `TrimEnd` 从 0:52.4 收到 0:34.9（35.0 秒）；点击导出进入进度条「重编码 131 / 1600 帧」，约 20 秒后完成并生成 `..._edit_20261228_191642.mp4`（单点正常、无音轨提示正确），点击完成返回主窗。
- **PaintFE 宿主往返**：历史项点「编辑」→ PaintFE-LF 载入临时 PNG（标题为编辑文件名，500×350）→ 点击「完成并返回」→ PaintFE 退出、主窗恢复、历史时间刷新、临时 edit 目录清空。
- **置顶贴图**：历史项点「固定」生成 `Z-Snap Pin` 500×350 无边框窗口，蓝边与内容正常，可关闭。
- **干净收尾**：测试生成的历史与会话文件已恢复到测试前状态；`settings.ini` 恢复 `ThemeOpt=light`；所有测试 GIF / MP4 输出删除；截图全部使用中性示例桌面与单窗口客户区截取，不含真实桌面、任务栏、鼠标或其它应用。

### 公开截图更新

- 主窗与各页（10 张 1220×780）：`main_history_light/dark.png`、`main_history_selected_light/dark.png`、`page_settings_light/dark.png`、`page_mcp_light/dark.png`、`page_about_light/dark.png`。
- 悬浮层与录制 HUD（6 张）：`overlay_empty.png`、`overlay_selection.png`、`overlay_text_editing.png`、`overlay_annotated.png`、`overlay_anim_button.png`、`recording_hud.png`。