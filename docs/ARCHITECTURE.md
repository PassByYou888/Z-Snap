# Z-Snap 架构与源码地图（ARCHITECTURE）

## 1. 目录总览

```text
Z-Snap/
├─ src/                         自包含源码：Z 系运行时 + Z.Snap.* / Z.GIF.* 业务单元（306 个文件）
│  ├─ Z.Snap.Types.pas          版本常量、枚举、形状与设置记录
│  ├─ Z.Snap.Core.pas           抓屏、显示器、设置、历史、剪贴板、保存
│  ├─ Z.Snap.Annotate.pas       七类标注渲染与合成
│  ├─ Z.Snap.UI.pas             调色板 Token、绘图辅助、33 个矢量图标
│  ├─ Z.Snap.GDIText.pas        GDI+ 文字测量与渲染
│  ├─ Z.Snap.IME.pas            输入法辅助常量
│  ├─ Z.Snap.MCP.pas            MCP 工具、JSON-RPC、HTTP 服务端、stdio
│  ├─ Z.Snap.Anim.pas           动图抓取引擎：DXGI Desktop Duplication + GDI 回退 + 多屏合成 + 流式 GIF 录制
│  ├─ Z.Snap.WinCapture.pas     整窗拾取 + WGC / PrintWindow / BitBlt 三级窗口捕获（纯 Pascal）
│  ├─ Z.GIF.Types.pas           GIF 类型 / 调色板 / 头尾结构（纯 Pascal）
│  ├─ Z.GIF.LZW.pas             GIF LZW 编码 / 解码
│  ├─ Z.GIF.Decoder.pas         纯 Pascal GIF 解码器
│  ├─ Z.GIF.Encoder.pas         纯 Pascal GIF 编码器（流式 AddFrame / 全局本地调色板 / 透明阈值）
│  ├─ Z.GIF.pas                 GIF 门面 API（RastersToGIFFile / GIFFileToRasters / GIFInfoFromFile）
│  ├─ Z.DrawEngine.*            矢量绘制引擎（Z 系）
│  ├─ Z.MemoryRaster.*          位图容器与 PNG/JPEG/WebP 编解码（Z 系）
│  ├─ Z.Agg.*                   AggPasMod 抗锯齿光栅（AGG 2.4 派生）
│  └─ Z.Core.* / Z.Json.* / …   Z 系基础运行时
├─ dep/                         依赖闭包（163 个文件，随仓库提交，无需外部包管理器）
├─ demos/lazarus/_350_ZSnap/
│  ├─ ZSnap.lpi / ZSnap.lpr             GUI 工程
│  ├─ zsnap-cli.lpi / zsnap-cli.lpr     控制台伴生工程
│  ├─ ZSnapMainForm.pas / .lfm          主窗口 + 托盘 + 热键 + 页面路由
│  ├─ ZSnapOverlayForm.pas / .lfm       全屏冻结悬浮层（含 InlineEdit: TEdit）
│  ├─ ZSnapPinForm.pas / .lfm           置顶贴图窗
│  └─ ZSnapRecForm.pas / .lfm           动图录制浮动 HUD（Z.DrawEngine 自绘，捕获排除）
├─ tests/anim_selfcheck.lpr     动图引擎 + Z.GIF 独立自检程序（FPC 可编）
├─ demos/screenshots/           19 张实机界面截图 + 1 张标注成品图
├─ demos/anim_demo.gif          实机录制的动图设置页演示
├─ docs/                        产品 / 设计 / UI / 评审 / 架构 / MCP / 验证
├─ scripts/                     演示桌面、全流程截图、PrintWindow 取证、构建与打包脚本
├─ installer/                   Inno Setup 脚本 zsnap.iss
├─ assets/                      zsnap.ico（PNG-in-ICO 256）、zsnap_256.png
├─ source-data/                 发布清单 manifest.json
└─ LICENSES/                    第三方许可全文
```

## 2. 依赖方向

```mermaid
flowchart LR
  Host[ZSnap*.pas/.lfm 窗体与 CLI] --> Snap[Z.Snap.* 9 个业务单元]
  Snap --> GIF[Z.GIF.* 纯 Pascal GIF 编解码 5 单元]
  Snap --> Z[Z.DrawEngine / Z.MemoryRaster / Z.Geometry2D / Z.Core]
  Z --> Agg[Z.Agg.* AggPasMod]
  Host --> LCL[LCL + FPC RTL]
  Z --> RTL[Windows API / GDI+ 仅限文字]
  Snap --> GX[动态加载 dxgi.dll / d3d11.dll（DXGI Desktop Duplication）]
```

- `Z.Snap.*` 不反向依赖 LCL 窗体，可被 CLI 与测试脚本直接调用。
- `Z.Snap.Anim` 运行时才动态加载 `dxgi.dll` / `d3d11.dll`；Windows 7 或 DXGI 不可用时自动回退 `SnapCaptureRect`（GDI BitBlt），不引入静态链接依赖。
- `Z.GIF.*` 为纯 Pascal（仅依赖 Z.MemoryRaster / Z.Core / Z.Agg.Color32），不依赖任何外部 GIF 库。
- 渲染全部走 `Z.DrawEngine`；唯一的系统图形依赖是 `Z.Snap.GDIText` 调用的 Windows GDI+ 文字接口（系统自带，不随仓库分发）。
- `src/` 与 `dep/` 组成编译闭包：Lazarus 工程的搜索路径只指向这两个目录，无第三方包依赖（仅 LCL 标准包）。

## 3. 运行时对象关系

```mermaid
classDiagram
  TZSnapMainForm --> TZSnapMCPHttpServer : 拥有
  TZSnapMainForm --> TZSnapOverlayForm : 显示/隐藏
  TZSnapMainForm --> TZSnapPinForm : 创建贴图
  TZSnapMainForm --> TZSnapRecForm : 动图录制 HUD
  TZSnapRecForm --> TSnapAnimRecorder : Start / CaptureNext / Finish / Cancel
  TSnapAnimRecorder --> TSnapDXDuplicator : DXGI 输出枚举 + 桌面复制
  TSnapAnimRecorder --> TGIFEncoder : 流式帧编码
  TZSnapOverlayForm --> TZSnapShape : 标注列表
  TZSnapOverlayForm --> TInlineEdit : .lfm 子控件 TEdit
  TZSnapMCPHttpServer --> TZSnapMCPCore : 调用工具
  TZSnapMCPCore --> ZSnapCore : SnapCapture* / SnapHistory* / SnapSave*
  TZSnapOverlayForm --> ZSnapAnnotate : 合成位图
  TZSnapMainForm --> ZSnapUI : 自绘页面
```

## 4. 关键设计决策记录

- 决策：主窗与悬浮层内容全部 DrawEngine 自绘；取舍：放弃大量原生控件；理由：统一双主题、矢量图标、抗锯齿、零控件闪烁；`.lfm` 仍声明窗体与 `InlineEdit`，满足可设计性
- 决策：文字标注用原生 `TEdit` 内联编辑；取舍：放弃 `FormUTF8KeyPress` 自绘输入框；理由：系统中文 IME 合成态会吞掉后续按键，原生控件天然完整支持候选与中英混排
- 决策：快照冻结帧而非实时透传桌面；取舍：内存占用换取一致性；理由：冻结帧保证选区与标注所见即所得，不受底层窗口动画干扰
- 决策：MCP 只监听回环；取舍：放弃局域网访问；理由：截图属高敏数据，默认零信任；需要时由用户自行代理与设 token
- 决策：热键冲突自动回退并写回设置；取舍：不做弹窗打断；理由：用户永远拿到可用热键；设置界面与托盘展示真实值，避免「设置与行为不一致」
- 决策：调试日志受 `ZSNAP_DEBUG` 门控；取舍：—；理由：发布版零日志落盘，减少隐私残留与磁盘写入
- 决策：路径展示缩写为 `%USERPROFILE%` / `%APPDATA%`；取舍：—；理由：截图 / 演示 / 支持帖不泄露用户名
- 决策：动图抓屏优先 DXGI Desktop Duplication，失败时 `auto` 模式永久切换 GDI BitBlt，显式后端报错；取舍：硬件路径复杂度换取高帧率低拷贝；理由：DXGI 在 Win8+ 用 GPU 资源直接取桌面帧，GDI 保证旧系统 / 远程会话 / 受限驱动仍可录制
- 决策：多显示器按虚拟桌面坐标求每个输出与选区的交集，各适配器独立 D3D11 设备 + Duplication，逐帧合成完整选区；取舍：多设备枚举复杂度；理由：跨屏选区必须一次录全，且不依赖单个适配器
- 决策：录制 HUD 调用 `SetWindowDisplayAffinity(WDA_EXCLUDEFROMCAPTURE=0x11)`（失败回退 `WDA_MONITOR=1`）；取舍：旧系统上 HUD 会黑块；理由：默认录制结果不包含录制器自身
- 决策：GIF 流式逐帧编码，上一帧在实际采集下一帧时按真实间隔写入延迟；取舍：最后一帧用名义帧延迟；理由：边录边编码内存恒定，且不同匀速采集不会让动图变速
- 决策：整窗截图优先 Windows Graphics Capture（WGC），失败回退 PrintWindow(PW_RENDERFULLCONTENT) 再回退 BitBlt；取舍：WGC 需 Windows 10 2004+ 与 D3D11/WinRT 动态调用；理由：只有 WGC 能稳定抓取被其他窗口遮挡的完整窗口内容，旧系统与受限环境仍可用 PrintWindow/BitBlt 拿到窗口自身画面
- 决策：捕获后的整窗不是替换冻结帧尺寸，而是把整窗画面贴回原屏幕位置并设为选区，覆盖层保持全屏；取舍：多一次屏幕内粘贴；理由：标注工具条在窄窗口下不会裁切，且保留周边桌面上下文，复制结果仍只含选区
- 决策：启动阶段调用 `SnapEnableDPIAwareness`（动态 `SetProcessDpiAwarenessContext(-4)` → `SetProcessDpiAwareness(2)` → `SetProcessDPIAware`）；取舍：高 DPI 下坐标按物理像素；理由：DXGI 桌面复制输出物理像素，选区与录制坐标必须一致


## 5. 构建与产物

- 编译器：Lazarus 4.8（FPC 3.2.2），目标 Windows x64。
- 构建命令见 `README.md`；产物 `demos/lazarus/Binary/ZSnap.exe`、`zsnap-cli.exe`、`zsnap.ico`。
- 图标加载：`ZSnapMainForm.FormCreate` 在创建托盘前从可执行文件同目录加载 `zsnap.ico`（存在时）。
- 单实例（2.3.0）：`ZSnapSingleInstanceCheck` 在 GUI 分支进入 `Application.Initialize` 之前获取会话级命名互斥量 `Local\Z-Snap.SingleInstance.*`；已在运行则由第二实例置位命名事件 `Local\Z-Snap.Activate.*` 后退出。主窗体 200 ms 定时器消费事件，执行 `Show` / 还原最小化 / `BringWindowToTop` / `SetForegroundWindow`；`--capture`、`--stdio`、`--version` 在互斥检查之前处理，不受影响。
- 构建入口：`pmmake.pms`（项目根，显式双工程，`pmmake pmmake.pms --build --mode=Release`）或直接 `lazbuild demos\lazarus\_350_ZSnap\ZSnap.lpi` / `zsnap-cli.lpi`。
- 安装包：`installer/zsnap.iss`（Inno Setup 6 脚本，安装现成 Binary 产物；已编译产出 `release/ZSnap-Setup-2.3.0.exe`；附官方简体中文语言文件 `installer/ChineseSimplified.isl`）；无 Inno Setup 环境时使用 `scripts/build_release.ps1` 生成便携 zip 与 SHA-256。

## 6. 扩展点

- 新增标注工具：在 `TSnapToolKind` / `TSnapShapeKind` 增加枚举 → `ZSnapOverlayForm` 工具栏绘制与命中 → `Z.Snap.Annotate` 渲染分支 → 同步 `UI_DESIGN.md`。
- 新增 MCP 工具：在 `Z.Snap.MCP` 的 `ToolList` / 调度分支增加实现 → 更新 `docs/MCP_API.md`。
- 新增设置项：`TSnapSettings` → `Z.Snap.Core` 读写 → 设置页控件 → `README.md` 键表（动图设置键：`GifFps` / `GifMaxSeconds` / `GifColors` / `GifBackend`）。
- 新增动图后端：`TSnapAnimBackend` / `TSnapAnimBackendUsed` → `TSnapAnimRecorder.Start` 选择实现 → 录制 HUD 徽标文案 → 自检程序增补用例。
