# Z-Snap 系统设计（DESIGN）

> 本文描述 2.3.0 的实际实现，不描述未落地设想。源码路径相对仓库根。

## 1. 设计目标

- **原生单进程**：一个 GUI 进程同时承担托盘常驻、全局热键、冻结悬浮层、贴图窗体、历史工作台与 MCP HTTP 服务；另有一个无界面控制台伴生程序 `zsnap-cli.exe` 提供脚本抓屏与 MCP stdio。
- **渲染统一**：所有像素输出（工作台、悬浮层、贴图、标注、图标、文字）走 Z 系渲染管线，避免 GDI / 原生控件混排带来的撕裂与风格割裂。
- **输入可靠**：中文输入法下的文字标注必须走系统原生编辑控件，不在窗口过程里自造 IME。
- **失败可观测**：热键冲突自动回退、MCP 绑定失败可诊断，调试日志默认关闭（仅在环境变量 `ZSNAP_DEBUG` 存在时写入 `overlay.log`）。

## 2. 分层与模块

```mermaid
flowchart TB
  subgraph Host[LCL 宿主层 demos/lazarus/_350_ZSnap]
    M[ZSnapMainForm 主窗口/托盘/热键]
    O[ZSnapOverlayForm 冻结悬浮层]
    P[ZSnapPinForm 置顶贴图]
    CLI[ZSnapCli 控制台伴生]
  end
  subgraph App[业务单元 src]
    UI[Z.Snap.UI 调色板/矢量图标/文本绘制]
    AN[Z.Snap.Annotate 标注形状渲染]
    CO[Z.Snap.Core 抓屏/历史/设置/剪贴板/存储]
    TY[Z.Snap.Types 公共类型与枚举]
    IM[Z.Snap.IME 输入法辅助常量]
    GT[Z.Snap.GDIText GDI+ 文字测量与排版]
    MC[Z.Snap.MCP JSON-RPC 服务/HTTP/stdio/工具]
  end
  subgraph ZStack[Z 系渲染运行时 src 与 dep]
    DE[Z.DrawEngine 矢量绘制引擎]
    MR[Z.MemoryRaster 位图容器与编解码]
    G2[Z.Geometry2D 几何与矩形]
    AG[Z.Agg.* AggPasMod 抗锯齿光栅]
    CO2[Z.Core.* 基础运行时]
  end
  M --> UI
  O --> UI
  P --> UI
  M --> CO
  O --> AN
  O --> CO
  CLI --> CO
  CLI --> MC
  M --> MC
  UI --> GT
  UI --> DE
  AN --> DE
  CO --> MR
  DE --> MR
  DE --> AG
  DE --> G2
  MR --> CO2
```

- 单元：`Z.Snap.Types`；职责：工具枚举、形状记录、选区矩形、设置记录、结果枚举；关键实现要点：纯数据与序列化辅助，无 UI 依赖
- 单元：`Z.Snap.Core`；职责：屏幕抓帧、显示器枚举、设置读写、历史索引与文件、剪贴板、默认目录；关键实现要点：设置落 `%APPDATA%\Z-Snap\settings.ini`；历史落 `history\index.tsv` + PNG
- 单元：`Z.Snap.Annotate`；职责：七类标注的绘制与几何命中；关键实现要点：矩形 / 椭圆 / 箭头 / 画笔 / 荧光笔用抗锯齿描边（荧光笔半透明叠加）；马赛克对选区网格化平均色块；文字经 GDIText 烧录
- 单元：`Z.Snap.UI`；职责：设计 Token、`ZSPalette`、圆角矩形 / 圆形 / 线条 / 文本辅助、`ZDrawIcon`（33 个矢量图标）；关键实现要点：全部图标按 `TZSIcon` 枚举用路径绘制，不依赖图片资源
- 单元：`Z.Snap.GDIText`；职责：基于 Windows GDI+ 的文字测量与渲染器；关键实现要点：统一中文字体度量，服务所有界面文字与文字标注
- 单元：`Z.Snap.IME`；职责：输入法相关的辅助常量与工具；关键实现要点：配合原生 `TEdit` 内联编辑器工作
- 单元：`Z.Snap.Anim` + `Z.GIF.*`；职责：DXGI Desktop Duplication / GDI 回退、多屏合成、流式 GIF 编码；关键实现要点：`TSnapAnimRecorder`、`TSnapDXDuplicator`、`TGIFEncoder`，运行时动态加载 DXGI/D3D11
- 单元：`Z.Snap.WinCapture`；职责：整窗拾取与离屏窗口截图；关键实现要点：`SnapWindowAtPoint` 按 Z 序拾取顶层窗口并取 DWM 可见矩形；`SnapCaptureWindow` 按 WGC → PrintWindow(PW_RENDERFULLCONTENT) → BitBlt 三级回退，纯 Pascal 动态 COM/WinRT 调用
- 单元：`Z.Snap.MCP`；职责：MCP 工具定义、JSON-RPC 调度、HTTP 服务端、stdio 循环；关键实现要点：协议版本 `2025-06-18`，`zsnap-mcp` 2.3.0，默认 `127.0.0.1:19893`，路径 `/mcp`
- 单元：`ZSnapMainForm`；职责：主窗口 + 托盘 + 全局热键 + 页面路由（历史 / 设置 / MCP / 关于）；关键实现要点：窗体在 `.lfm` 中声明，内容区由 `Z.Snap.UI` 自绘
- 单元：`ZSnapOverlayForm`；职责：全屏冻结层：选区、手柄、放大镜、工具栏、内联文字 `TEdit`；关键实现要点：`.lfm` 中声明 `InlineEdit: TEdit`（`bsNone`、深色底、随文字宽度增长）
- 单元：`ZSnapPinForm`；职责：置顶贴图窗口；关键实现要点：独立窗口持有最终合成位图，可拖动，双击 / 右键 / `Esc` 关闭


## 3. 关键流程

### 3.1 热键唤起与冻结

1. 主窗体创建时按设置 `HotkeyIndex` 调用 `RegisterHotKey`；若系统返回占用，则顺序尝试其余预设。
2. 回退成功后把实际生效的预设写回 `HotkeyIndex` 并调用 `SnapSettingsSave`，保证设置页热键芯片与真实热键一致。
3. 收到 `WM_HOTKEY`：`Z.Snap.Core` 先同步抓取全屏位图（含光标所在显示器边界），再创建 / 显示 `ZSnapOverlayForm` 并置顶、全屏、接管键盘。

### 3.2 悬浮层状态机

```mermaid
stateDiagram-v2
  [*] --> Idle: 显示冻结帧
  Idle --> Selecting: 鼠标按下并拖动
  Selecting --> Selected: 松开且面积达标
  Selected --> Moving: 选区内拖动
  Selected --> Resizing: 命中 8 个手柄
  Selected --> Selecting: 选区外再次拖动
  Selected --> Annotating: 选择标注工具并拖动
  Annotating --> Selected: 松开提交形状
  Selected --> TextEditing: 文字工具点击
  TextEditing --> Selected: Enter 提交 / Esc 取消
  Selected --> Finishing: Enter / Ctrl+S / Ctrl+Shift+Enter / 双击 / 工具栏按钮
  Finishing --> [*]: 复制 / 保存 / 固定并关闭悬浮层
  Idle --> Cancelled: Esc / 右键
  Selected --> Cancelled: Esc 回移动工具再 Esc / 右键
  Cancelled --> [*]
```

- 工具栏按选区位置自动选择显示在选区下方或上方，避免越界；工具使用、颜色、粗细、撤销 / 重做、取消、复制、保存、固定均在同一行。
- 放大镜在框选与移动阶段跟随光标，显示局部放大像素网格、中心十字、选区坐标与 `#RRGGBB` 读数。
- 所有形状保存在 `FShapes` 数组，`Ctrl + Z` / `Ctrl + Y` / `Ctrl + Shift + Z` 操作数组尾；提交输出时按序合成到选区位图。

### 3.3 文字标注（原生内联编辑）

- `.lfm` 中声明子控件 `InlineEdit: TEdit`（无边框、深色底、使用当前画笔色、字号随线宽档位变化、`OnKeyDown = InlineEditKeyDown`、`OnChange = InlineEditChange`）。
- 点击画布进入编辑：定位到点击点，清空文本并 `SetFocus`，宽度随 `ZTextW` 增长。
- `Enter` 提交为 `skText` 形状并刷新；`Esc` 取消；提交 / 取消后执行 `ActiveControl := nil; Self.SetFocus;`，把键盘还给悬浮层。
- 编辑态下 `FormUTF8KeyPress` 直接退出、`FormKeyPress` 吞掉控制字符；`InlineEdit` 失焦后若再收到 `OnKeyDown` 则转发给 `FormKeyDown`。这样既保住输入法组合，又不会出现「第二次 Enter 被隐藏编辑框吞掉」。
- 文字最终通过 `Z.Snap.GDIText` 烧录进位图与预览，保存、复制、历史缩略图三者一致。

### 3.4 输出管线

1. 悬浮层把 `srCopy` / `srSave` / `srPin` 结果交给主窗体，附带选区矩形、标注形状与冻结位图引用。
2. `Z.Snap.Core` 裁剪选区 → 按顺序烧录形状 → 得到最终位图。
3. `srCopy`：写剪贴板并追加历史；`srSave`：按 `SaveFormat`（PNG / JPEG 质量 92 / WebP）写入保存目录；`srPin`：打开贴图窗口并写历史。
4. 若 `AutoCopy` 打开且动作为保存，仍补写剪贴板；若 `AutoSave` 打开，复制动作也会落地文件。
5. 历史写入 `index.tsv` 并在超出 `HistoryLimit` 时删除最旧条目及其图片。

### 3.5 工作台与页面路由

- `ZSnapMainForm` 使用 `.lfm` 声明窗体与自绘 Surface；左侧 4 个导航项（历史 / 设置 / MCP / 关于）切换 `FPage`。
- 历史页：三列卡片网格、懒加载缩略图、滚轮滚动；首卡片默认选中并展示底部操作条。
- 设置页：热键芯片、保存目录（`AbbrevPath` 缩写）、默认格式、自动保存 / 自动复制、主题、历史保留数、数据目录。
- MCP 页：运行状态、端点、工具清单、HTTP 与 stdio 配置 JSON 一键复制。
- 关于页：版本、技术栈芯片、核心特性、仓库链接、许可声明。
- 所有路径展示经 `AbbrevPath` 将 `%USERPROFILE%`、`%APPDATA%` 缩写，避免截图中泄露用户名。

### 3.6 MCP 服务

- 主窗体启动即创建 `TZSnapMCPHttpServer`，解析 `MCPPort`（缺省 19893）后 `TcpServer` 只监听 `127.0.0.1`。
- `POST /mcp` 处理 JSON-RPC：`initialize`、`notifications/initialized`、`tools/list`、`tools/call`、`ping`。
- 若 `MCPToken` 非空，要求 `Authorization: Bearer <token>`；默认空 token，仅本机可访问。
- 抓屏工具 `zsnap_capture` 支持 `full`（整个虚拟桌面）/ `monitor`（单显示器）/ `rect`（显式矩形）/ `region`（交互式框选）四种模式；`region` 在 GUI 进程内经回调复用悬浮层等待用户选择，在 stdio 进程返回明确错误。
- `zsnap-cli.exe --stdio` 复用同一 JSON-RPC 调度层，按行读取 stdin 输出 stdout，不需要 GUI 进程。

## 4. 数据与存储

```text
%APPDATA%\Z-Snap\
├─ settings.ini        HotkeyIndex, SaveDir, SaveFormat, JpegQuality,
│                      AutoSave, AutoCopy, HistoryLimit, MCPPort, MCPToken, ThemeOpt
├─ history\
│  ├─ index.tsv        新增在前：文件名、时间、宽高、来源等字段
│  └─ ZSnap_*.png      历史截图原图
└─ overlay.log         仅当环境变量 ZSNAP_DEBUG 存在时写入
```

默认保存目录：`%USERPROFILE%\Pictures\Z-Snap`。

## 5. 错误处理与恢复

- 热键占用：自动回退并落盘，界面显示真实生效值。
- 端口绑定失败：MCP 页显示未运行与原因；不影响截图主流程。
- 设置项越界：读取时做范围钳制（历史数 20–500，JPEG 质量 1–100，未知格式回退 PNG）。
- 保存 / 写入历史失败：保留剪贴板结果并给出可读状态提示，不崩溃。

## 6. 工程约定

- 窗体一律用 `.lfm` + `.pas` 成对声明；正文不小于 12pt；主界面与悬浮层内容为 DrawEngine 自绘（理由：统一渲染、抗锯齿、矢量图标、无控件闪烁）。
- 新增界面文案一律中文，路径展示一律缩写。
- 新增外部行为（工具 / 参数 / 设置键）同步更新 `docs/MCP_API.md`、`README.md`、`CHANGELOG.md` 与 `docs/verification.md`。
- 调试输出默认静默，统一经 `ZOvlLog` 受 `ZSNAP_DEBUG` 门控。
