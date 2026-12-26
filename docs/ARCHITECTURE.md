# Z-Snap 架构与源码地图（ARCHITECTURE）

## 1. 目录总览

```text
Z-Snap/
├─ src/                         自包含源码：Z 系运行时 + Z.Snap.* 业务单元（300 个文件）
│  ├─ Z.Snap.Types.pas          版本常量、枚举、形状与设置记录
│  ├─ Z.Snap.Core.pas           抓屏、显示器、设置、历史、剪贴板、保存
│  ├─ Z.Snap.Annotate.pas       七类标注渲染与合成
│  ├─ Z.Snap.UI.pas             调色板 Token、绘图辅助、33 个矢量图标
│  ├─ Z.Snap.GDIText.pas        GDI+ 文字测量与渲染
│  ├─ Z.Snap.IME.pas            输入法辅助常量
│  ├─ Z.Snap.MCP.pas            MCP 工具、JSON-RPC、HTTP 服务端、stdio
│  ├─ Z.DrawEngine.*            矢量绘制引擎（Z 系）
│  ├─ Z.MemoryRaster.*          位图容器与 PNG/JPEG/WebP 编解码（Z 系）
│  ├─ Z.Agg.*                   AggPasMod 抗锯齿光栅（AGG 2.4 派生）
│  └─ Z.Core.* / Z.Json.* / …   Z 系基础运行时
├─ dep/                         依赖闭包（163 个文件，随仓库提交，无需外部包管理器）
├─ demos/lazarus/_350_ZSnap/
│  ├─ ZSnap.lpi / ZSnap.lpr             GUI 工程
│  ├─ ZSnapCli.lpi / ZSnapCli.lpr       控制台伴生工程
│  ├─ ZSnapMainForm.pas / .lfm          主窗口 + 托盘 + 热键 + 页面路由
│  ├─ ZSnapOverlayForm.pas / .lfm       全屏冻结悬浮层（含 InlineEdit: TEdit）
│  └─ ZSnapPinForm.pas / .lfm           置顶贴图窗
├─ demos/screenshots/           14 张实机界面截图 + 1 张标注成品图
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
  Host[ZSnap*.pas/.lfm 窗体与 CLI] --> Snap[Z.Snap.* 7 个业务单元]
  Snap --> Z[Z.DrawEngine / Z.MemoryRaster / Z.Geometry2D / Z.Core]
  Z --> Agg[Z.Agg.* AggPasMod]
  Host --> LCL[LCL + FPC RTL]
  Z --> RTL[Windows API / GDI+ 仅限文字]
```

- `Z.Snap.*` 不反向依赖 LCL 窗体，可被 CLI 与测试脚本直接调用。
- 渲染全部走 `Z.DrawEngine`；唯一的系统图形依赖是 `Z.Snap.GDIText` 调用的 Windows GDI+ 文字接口（系统自带，不随仓库分发）。
- `src/` 与 `dep/` 组成编译闭包：Lazarus 工程的搜索路径只指向这两个目录，无第三方包依赖（仅 LCL 标准包）。

## 3. 运行时对象关系

```mermaid
classDiagram
  TZSnapMainForm --> TZSnapMCPHttpServer : 拥有
  TZSnapMainForm --> TZSnapOverlayForm : 显示/隐藏
  TZSnapMainForm --> TZSnapPinForm : 创建贴图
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


## 5. 构建与产物

- 编译器：Lazarus 4.8（FPC 3.2.2），目标 Windows x64。
- 构建命令见 `README.md`；产物 `demos/lazarus/Binary/ZSnap.exe`、`zsnap-cli.exe`、`zsnap.ico`。
- 图标加载：`ZSnapMainForm.FormCreate` 在创建托盘前从可执行文件同目录加载 `zsnap.ico`（存在时）。
- 安装包：`installer/zsnap.iss`（Inno Setup 6 脚本，安装现成 Binary 产物）；无 Inno Setup 环境时使用 `scripts/build_release.ps1` 生成便携 zip 与 SHA-256。

## 6. 扩展点

- 新增标注工具：在 `TSnapToolKind` / `TSnapShapeKind` 增加枚举 → `ZSnapOverlayForm` 工具栏绘制与命中 → `Z.Snap.Annotate` 渲染分支 → 同步 `UI_DESIGN.md`。
- 新增 MCP 工具：在 `Z.Snap.MCP` 的 `ToolList` / 调度分支增加实现 → 更新 `docs/MCP_API.md`。
- 新增设置项：`TSnapSettings` → `Z.Snap.Core` 读写 → 设置页控件 → `README.md` 键表。
