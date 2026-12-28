# Z-Snap 截图

**Windows 原生、全 Z 系自研的开源屏幕截图工具**：一键热键冻结全屏，拖拽框选，像素级放大镜取色，九类可编辑矢量标注一气呵成，复制 / 保存 / 固定贴图 / 本地历史 / MCP 服务全部内置；支持基于 DXGI 桌面复制的高效动图 GIF 录制、带系统声音的 H.264/H.265 视频录制与时间线编辑，并可把任意截图交给 Z 系开源图片编辑器 PaintFE-LF 深度编辑后一键返回，也可把视频交给 Z 系开源视频编辑器 Z-Shotcut-LF 多轨剪辑后导出并载回。

- 仓库主页：<https://github.com/PassByYou888/Z-Snap> · <https://gitee.com/passbyyou888/Z-Snap>
- 许可协议：GPL-3.0-or-later（Copyright (C) 2026 老张 / PassByYou888）
- 当前版本：v2.4.1（Windows 10 / 11 x64）

![Z-Snap 主界面（深色）](demos/screenshots/main_history_selected_dark.png)

## 为什么是 Z-Snap

- **全 Z 系渲染栈**：主界面、截屏冻结层、工具栏、图标（33 个矢量图标全部程序化绘制）与标注全部由 Z.DrawEngine + Z.MemoryRaster + Z.Geometry2D 驱动；LCL 只承担窗口宿主与 4 个 `.lfm` 窗体设计文件（Main / Overlay / Pin / Rec），没有任何第三方 UI 框架。
- **单进程原生体验**：无 Electron、无 WebView、无外部运行时；单个 `ZSnap.exe` 启动即用，常驻托盘，内存与启动延迟远低于浏览器内核方案。
- **与 QQ / 微信截图同级的顺手，且在关键处更进一步**：
  - 全局热键一键冻结屏幕（默认 `Alt + A`，预设 4 组自动避让冲突）。
  - 框选即出工具栏，8 向手柄可移动 / 缩放选区，选区外再拖直接重选。
  - 放大镜实时显示坐标与 `#RRGGBB` 像素色值。
  - 九类标注：矩形、椭圆、箭头、直线、自由画笔、荧光笔、马赛克、文字；6 色 × 3 档线宽，`Ctrl + Z / Ctrl + Y` 撤销重做（覆盖几何与样式修改）。
  - 矢量对象可二次编辑：回到移动工具点选任意标注即可选中；箭头 / 直线 / 荧光笔显示两个端点圆柄，拖动可改长度与方向；矩形 / 椭圆 / 文字 / 马赛克 / 画笔显示包围盒与 8 个方形手柄，拖动可改大小；拖动对象内部整体移动，`Delete / Backspace` 删除；选中后点颜色或粗细按钮直接改该对象样式。
  - 截完图可点工具栏紫色「编辑」或在历史页点「编辑」，把当前画面交给 Z 系开源图片编辑器 PaintFE-LF 深度编辑；在编辑器中点「完成并返回」（`Ctrl + Enter`）后自动回到 Z-Snap 并应用结果（更新历史 / 新截图入库 / 复制 / 自动保存），取消编辑则保留原图。设置页可手动选择 PaintFE 路径，也会自动探测同目录 `PaintFE\PaintFE.exe`。
  - 视频/时间线编辑器底部新增「高级编辑…」：把当前视频交给 Z 系开源视频编辑器 Z-Shotcut-LF 做多轨剪辑、滤镜、转场、音量与精确裁剪；在 Z-Shotcut-LF 点「完成并导出并返回」（`Ctrl + Enter`）后自动回到 Z-Snap 并把导出视频载入时间线继续简单编辑或导出，取消则保留原视频。设置页「视频编辑器」卡片可指定 Z-Shotcut-LF 便携版的 `shotcut.exe`，也可设环境变量 `ZSNAP_SHOTCUT_EXE`，或把便携版放到 `ZSnap.exe` 同目录 `Shotcut\` / 兄弟目录 `Z-Shotcut-LF-Portable\app\` 自动探测；宿主协议走 LingoFuse，随包分发 `LingoFuse64.dll`、`z_ipc_64.dll`、`mimalloc64.dll`、`mimalloc-redirect.dll`。
  - 文字标注使用原生内联编辑器，完整支持中文输入法候选与中英混排（不再自己处理按键，不再被 IME 截断）。
  - `Enter` 复制到剪贴板、`Ctrl + S` 另存为、`Ctrl + Shift + Enter` 固定为置顶贴图；在选区上双击可复制并关闭，无选区时双击直接全屏复制。
  - 动图录制：框选后点工具栏「动图」或按 `Ctrl + G`，实时录制选区为循环 GIF；优先使用 Windows 8+ 的 DXGI Desktop Duplication 硬件级桌面复制，老系统或不可用时自动回退 GDI BitBlt；多显示器按虚拟桌面坐标自动合成。
  - 录制中显示置顶录制浮窗（计时、帧数、后端徽标、进度条、停止 / 取消），默认不写入录制画面；帧率 8 / 12 / 15 / 20 fps、64 / 128 / 256 色、默认最长 30 秒，按实测帧间隔回放不加速不变速。
  - 视频录制：框选后点工具栏「视频」或按 `Ctrl + Shift + G`，录制选区为 MP4 / MKV（H.264 或 H.265 编码可选、10–30 fps、2M–20M 码率），录制中通过 MiniAudio WASAPI loopback 实时采集系统声音并与画面同步；录完自动打开时间线编辑器，可裁剪起止、旋转、缩放、改码率/编码/封装重新导出。
  - 整窗截图（QQ / OBS 式点选窗口）：热键唤起悬浮层后不拖拽，移动鼠标即高亮光标下的顶层窗口并显示标题与尺寸胶囊；单击直接截取整个窗口，即使被其他窗口遮挡也能还原完整内容（Windows 10 2004+ 优先 WGC，旧系统回退 PrintWindow，再回退 BitBlt）；截取后自动进入标注工具条，复制 / 保存 / 动图 / 视频 / 双编辑器流程不变；支持多显示器与混合 DPI。`zsnap-cli --list-windows` 与 `--capture-window <hwnd>` 提供脚本入口。
- GIF 编解码为内置纯 Pascal 实现（`Z.GIF.*` 5 个单元，LZW 编码 / 解码），流式逐帧编码，不依赖任何外部 GIF 库或命令行工具。
  - 截图历史本地落盘，卡片式缩略图浏览，可回看、复制、固定、另存、定位文件与删除；默认保留 120 条，不上传任何云端。
  - 统一 Z-Studio 2.15 Flux Workbench 界面：76px 图标导航轨、64px 顶部命令栏、62px 历史列表行、Hero 详情卡（大图预览 + 4 列 Inspector + 66px 等宽动作栏）与 28px 状态栏；仅提供亮色与暗色两套主题（不设皮肤），采用 Microsoft YaHei UI + ClearType Natural 自然抗锯齿字体体系，界面文案全程中文。
  - 单实例互斥：再次启动 `ZSnap.exe` 会直接唤醒已有主窗口并置前，不再产生多个托盘图标或热键冲突；`--capture` / `--stdio` / `--version` 等命令行模式不受影响。
- **AI 原生**：内置 MCP 服务（JSON-RPC 2.0，Streamable HTTP 与 stdio 双通道），AI 客户端可直接调用 6 个截图工具，或唤起交互式框选让用户亲手选区域。

## 界面一览

**动图 GIF 录制（真实录制演示）**

![动图录制演示：实时切换动图帧率、色彩与捕获引擎](demos/anim_demo.gif)

![框选工具条的「动图」按钮](demos/screenshots/overlay_anim_button.png)

![录制浮窗](demos/screenshots/recording_hud.png)

**整窗截图（悬停高亮 → 单击截取被遮挡窗口）**

![悬停高亮光标下的窗口](demos/screenshots/window_capture_hover.png)

![单击截取整窗并进入标注工具条（遮挡内容已完整还原）](demos/screenshots/window_capture_after.png)

**截图历史工作台**

![历史-深色](demos/screenshots/main_history_selected_dark.png)

![历史-浅色](demos/screenshots/main_history_selected_light.png)

**设置页**

![设置-深色](demos/screenshots/page_settings_dark.png)

![设置-浅色](demos/screenshots/page_settings_light.png)

**MCP 服务页**

![MCP-深色](demos/screenshots/page_mcp_dark.png)

![MCP-浅色](demos/screenshots/page_mcp_light.png)

**关于页**

![关于-深色](demos/screenshots/page_about_dark.png)

![关于-浅色](demos/screenshots/page_about_light.png)

## 真实截图流程（热键 → 框选 → 标注 → 复制）

以下全部是真实运行画面：全局热键 `Alt + A` 在演示桌面上冻结全屏，拖出 `640 × 400` 选区，依次画矩形 / 椭圆 / 箭头 / 马赛克 / 画笔 / 文字后按 `Enter` 复制。

1. 热键唤起，屏幕冻结，等待框选。

   ![冻结全屏](demos/screenshots/overlay_empty.png)

2. 拖拽框选，出现尺寸角标、放大镜与悬浮工具栏。

   ![框选与工具栏](demos/screenshots/overlay_selection.png)

3. 文字工具：内联编辑器直接输入 `Z-Snap 1.0`。

   ![文字编辑](demos/screenshots/overlay_text_editing.png)

4. 多类标注叠加完成，准备复制。

   ![标注完成](demos/screenshots/overlay_annotated.png)

5. 按 `Enter` 复制到剪贴板并写入历史（成品图，可直接粘贴）。

   ![标注成品](demos/screenshots/annotated_result.png)

## 快速开始

### 直接运行（推荐）

1. 从 [GitHub Releases](https://github.com/PassByYou888/Z-Snap/releases) 或 [Gitee Releases](https://gitee.com/passbyyou888/Z-Snap/releases) 下载 `ZSnap-2.4.1-win64-portable.zip`，或下载 `ZSnap-Setup-2.4.1.exe` 安装包（由 `installer/zsnap.iss` 编译，安装包亦在 Release 附件中）。
2. 解压后双击 `ZSnap.exe`（与 `zsnap-cli.exe`、`zsnap.ico` 放在同一目录）。
3. 按 `Alt + A`（若被占用会自动切换到可用预设，主界面左下角会显示当前生效热键）开始截图。

### 从源码编译（Lazarus / FPC）

环境要求：Lazarus 4.8（FPC 3.2.2）+ 其自带的 LCL 包；仅 Windows x64 目标。

```powershell
# 方式 A：项目根目录，pmmake 一键生成/校验双工程并编译（推荐）
pmmake pmmake.pms --build --mode=Release

# 方式 B：直接 lazbuild 工程文件
cd demos\lazarus\_350_ZSnap
lazbuild ZSnap.lpi       # 输出 demos\lazarus\Binary\ZSnap.exe（GUI）
lazbuild zsnap_cli.lpi   # 输出 demos\lazarus\Binary\zsnap-cli.exe（控制台伴生）
```

源码目录即自包含依赖闭包：`src/`（306 个单元，含 8 个 `Z.Snap.*` 业务单元、5 个 `Z.GIF.*` 纯 Pascal GIF 单元与 Z 系运行时）与 `dep/`（163 个依赖单元），无需额外拉取任何包。构建产物目录 `demos/lazarus/Binary/` 与中间目录 `demos/lazarus/Temp/` 已加入 `.gitignore`。

## 快捷键速查

- **`Alt + A`（可切换 4 组预设）**：全局唤起截图；预设为 `Ctrl + Alt + A` / `Alt + A` / `Ctrl + Shift + A` / `Ctrl + Alt + S`。
- **拖拽**：框选区域；选区外再拖重选，选区内拖动移动。
- **8 向手柄**：拖动缩放选区。
- **右键**：退出当前工具回到移动；已是移动工具则取消截图。
- **`Enter` 或 `Ctrl + C`**：复制选区 + 标注结果到剪贴板并关闭；有文字编辑时 `Enter` 先提交文字。
- **`Ctrl + S`**：另存为文件（PNG / JPEG / WebP，按设置默认格式）。
- **`Ctrl + Shift + Enter`**：固定为置顶贴图窗口（双击 / 右键 / `Esc` 关闭）。
- **`Ctrl + G` / 工具栏「动图」**：把当前选区作为录制区域，启动动画 GIF 录制（无选区时先框选）。录制浮窗中 `Enter` / `Space` 停止并保存，`Esc` 取消。
- **对象编辑（移动工具）**：点选对象；拖端点 / 控制点改长度、端点或尺寸；拖对象内部整体移动；`Delete / Backspace` 删除选中对象；选中对象后点颜色 / 粗细按钮直接改其样式。
- **`Ctrl + E` / 工具栏「编辑」/ 历史页「编辑」**：交给 PaintFE-LF 深度编辑，编辑器内 `Ctrl + Enter` 或点「完成并返回」一键写回 Z-Snap。
- **`Ctrl + Z` / `Ctrl + Y` / `Ctrl + Shift + Z`**：撤销 / 重做上一步标注（含新增、删除、移动、缩放、改色、改粗细）。
- **`Esc`**：取消对象选中 → 取消文字编辑 → 退出当前工具 → 取消截图。
- **双击**：有选区且为移动工具时复制并关闭；无选区时框定全屏后复制关闭。

## 功能清单

- **主工作台（截图历史）**：Flux Workbench 主从布局——左侧 62px 行高记录列表（懒加载缩略图、滚轮滚动、MCP 徽标），右侧 Hero 详情卡（原图预览、格式 / 尺寸 / 体积 / 创建时间四列 Inspector，以及编辑（PaintFE）/ 复制 / 固定 / 另存为 / 打开位置 / 删除六个等宽动作按钮）；顶部可清空历史与立即截图；空态给出引导。
- **设置**：全局热键 4 预设；保存目录与一键打开；默认格式 PNG / JPEG / WebP（JPEG 质量 92）；自动保存开关；自动复制开关；界面主题仅亮色 / 暗色两套（不设跟随系统、不设皮肤，默认亮色）；历史保留数 20–500 步进；数据目录一键打开；动图录制 8 / 12 / 15 / 20 fps、64 / 128 / 256 色、捕获引擎 自动 / DXGI 桌面复制 / GDI 兼容；视频录制编码 / 封装 / 帧率 / 码率 / 系统声音 / 最长时长；PaintFE 外部编辑器路径与自动探测。所有设置即时生效并写入 `%APPDATA%\Z-Snap\settings.ini`。
- **MCP 服务**：服务状态与启停；6 个工具的中文说明；一键复制 HTTP 与 stdio 两种客户端配置 JSON。
- **关于**：版本、技术栈芯片、五条核心特性、GitHub / Gitee 开源仓库入口、GPL-3.0-or-later 声明。
- **记录与隐私**：历史图片仅保存在本机 `%APPDATA%\Z-Snap\history\`；截图数据不上传任何服务器；MCP 默认只监听 `127.0.0.1:19893`。

## MCP 接入（AI 客户端直接截图）

Z-Snap 启动后自动监听 `http://127.0.0.1:19893/mcp`（JSON-RPC 2.0，MCP 协议版本 `2025-06-18`）。

```json
{
  "mcpServers": {
    "zsnap": {
      "url": "http://127.0.0.1:19893/mcp"
    }
  }
}
```

或使用 stdio 通道（不依赖 GUI 进程）：

```json
{
  "mcpServers": {
    "zsnap": {
      "command": "zsnap-cli.exe",
      "args": ["--stdio"]
    }
  }
}
```

可用工具：`zsnap_capture`（全屏 / 指定显示器 / 矩形 / 交互式框选，可返回图片并可选保存或复制）、`zsnap_list_displays`、`zsnap_history_list`、`zsnap_history_get`、`zsnap_history_delete`、`zsnap_capabilities`。完整参数与返回结构见 [docs/MCP_API.md](docs/MCP_API.md)。

## 命令行工具 zsnap-cli

`zsnap-cli.exe` 是无界面控制台伴生程序，可用于脚本、MCP stdio 与自动化取证：

- `zsnap-cli --stdio`：启动 MCP stdio 服务（按行 JSON-RPC）。
- `zsnap-cli --capture 1`：抓第 1 个显示器并保存（省略编号则抓主屏）。
- `zsnap-cli --capture-rect 100,100,640,400 --out shot.png`：抓指定屏幕矩形。
- `--no-history`：只保存文件，不写入历史库。
- `zsnap-cli --gif --rect 100,100,480,270 --seconds 2 --fps 10 --colors 128 --backend dxgi --out demo.gif`：录制屏幕区域为动图 GIF（`--backend auto|dxgi|gdi`，默认 `auto` 优先 DXGI；`--gif N` 录制第 N 个显示器；输出帧数 / 后端 / 大小 / 字节数）。
- `zsnap-cli --monitors`：列出全部显示器编号、坐标与主屏标记（多屏录制用）。
- `--version` / `--help`：版本与用法。

## 文档导航

- [docs/PRODUCT.md](docs/PRODUCT.md)：产品定义、用户与场景、竞品对照、路线图。
- [docs/DESIGN.md](docs/DESIGN.md)：系统架构、模块职责、关键流程与时序。
- [docs/UI_DESIGN.md](docs/UI_DESIGN.md)：视觉与设计系统、组件、交互、可访问性。
- [docs/UI_PRODUCT_DESIGN.md](docs/UI_PRODUCT_DESIGN.md)：评审记录与回改清单（含双轨评审）。
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)：源码目录与依赖分层。
- [docs/MCP_API.md](docs/MCP_API.md)：MCP 服务接口规范与示例。
- [docs/verification.md](docs/verification.md)：编译、端到端与回归验证记录。
- [LICENSE_OVERVIEW.md](LICENSE_OVERVIEW.md) 与 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)：许可汇总与第三方声明。
- [PLATFORM_COMPATIBILITY.md](PLATFORM_COMPATIBILITY.md)：平台兼容性矩阵。
- [CHANGELOG.md](CHANGELOG.md)：版本记录。
- [llms.txt](llms.txt)：面向大模型与 AI 索引的极简项目说明。

## 仓库结构

```text
Z-Snap/
├─ src/                      Z.Snap.* 业务单元 + 自包含 Z 系运行时（300 个单元）
├─ dep/                      依赖闭包（163 个单元）
├─ demos/lazarus/
│  ├─ _350_ZSnap/            工程源：ZSnap.lpi/.lpr、zsnap_cli.lpi/.lpr、四个 .lfm/.pas 窗体
│  ├─ Binary/                构建产物（不入库）
│  ├─ Temp/                  中间文件（不入库）
│  └─ screenshots → ../screenshots 的同源图库位于 demos/screenshots/
├─ docs/                     产品、设计、架构、MCP、验证与评审文档
├─ scripts/                  端到端驱动、窗口取证、演示桌面、发布打包脚本
├─ installer/                Inno Setup 安装脚本（zsnap.iss）
├─ assets/                   图标（zsnap.ico / zsnap_256.png）
├─ source-data/              清单与原始验证证据
├─ pmmake.pms                Pascal Make 标准构建脚本（双工程）
├─ LICENSES/                 第三方许可全文
├─ README.md / README_en.md / llms.txt
├─ LICENSE / LICENSE_OVERVIEW.md / THIRD_PARTY_NOTICES.md
└─ PLATFORM_COMPATIBILITY.md / CHANGELOG.md
```

## Z 系工具体系与仓库互链

- 工具体系底座：Z-AgentHub（含 Z-AgentHub RAG 信息支持子系统）。
- 依赖 Z-AgentHub 的工具：Z-AgentHub RAG、Z-AgentChat、ZSearch Studio、zWiki-LF。
- 层级关系：Z-AgentChat 是最高层应用；其下为中间层 ZSearch Studio；底座为 Z-AgentHub（含 RAG）。
- 检索链路：Z-AgentChat 触发搜索时，把搜索请求转给 ZSearch Studio；ZSearch Studio 按当前环境决定是否检索 zWiki-LF，并同时把查询转给 Z-AgentHub RAG。
- 本仓库定位：本仓库是 Z 系工具体系中的工具之一，不直接参与 Z-AgentChat → ZSearch Studio → zWiki-LF / Z-AgentHub RAG 的检索链。

### 其他 Z 系工具仓库

- Z-Studio Desktop：https://github.com/PassByYou888/Z-Studio
- Z-AgentHub（含 RAG）：https://github.com/PassByYou888/Z-AgentHub
- Z-AgentChat：https://github.com/PassByYou888/Z-AgentChat
- ZSearch Studio：https://github.com/PassByYou888/ZSearch-Studio
- Z-MediaStudio：https://github.com/PassByYou888/Z-MediaStudio
- Z.ImLang Studio：https://github.com/PassByYou888/Z-ImLang
- zCaption Studio（zCaption-LF）：https://github.com/PassByYou888/zCaption-LF
- zWiki-LF：https://github.com/PassByYou888/zWiki-LF
- zFileTunnel-LF：https://github.com/PassByYou888/zFileTunnel-LF
- zSDCPP-LF（zSDStudio）：https://github.com/PassByYou888/zSDCPP-LF
- zShell（远程执行工作室）：https://github.com/PassByYou888/zShell

## 隐私与数据

- 运行数据只落在本机：`%APPDATA%\Z-Snap\settings.ini`（设置）、`%APPDATA%\Z-Snap\history\index.tsv`（历史索引）与同目录 PNG 文件；默认保存目录为 `%USERPROFILE%\Pictures\Z-Snap`。
- 界面里的目录均以 `%USERPROFILE%` / `%APPDATA%` 环境变量形式显示，不暴露本机用户名。
- 截图流程只在本地内存与磁盘完成；MCP 仅绑定回环地址，默认无 token（可在设置中填写 `MCPToken` 后以 `Authorization: Bearer <token>` 访问）。
- 仓库内所有截图均来自真实运行画面，并在中性演示桌面上采集；演示壁纸由 `scripts/demo_backdrop.ps1` 本地绘制，不含任何真实桌面、聊天记录、机器名或用户路径。

## 贡献与问题反馈

- Issue / PR 欢迎提交到 GitHub 或 Gitee；提交前请先阅读 [docs/DESIGN.md](docs/DESIGN.md) 的架构约定与 [docs/UI_DESIGN.md](docs/UI_DESIGN.md) 的 UI 规范。
- 修改 `.lfm` / `.pas` 请保持成对；界面正文不小于 12pt、正文使用微软雅黑；主界面与悬浮层为 DrawEngine 自绘，新增控件请沿用 Z.Snap.UI 的矢量图标与语义色 Token。

## 许可协议

本项目以 **GPL-3.0-or-later** 发布，版权归 老张（PassByYou888）所有；第三方组件（AGG 2.4 / AggPasMod、LCL 链接例外、IJG JPEG 等）按其各自许可保留权利。完整条款见 [LICENSE](LICENSE)、[LICENSE_OVERVIEW.md](LICENSE_OVERVIEW.md) 与 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
