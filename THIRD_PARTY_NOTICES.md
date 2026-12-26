# THIRD_PARTY_NOTICES — 第三方来源、版权与许可说明

本文档记录 `Z-Snap` 仓库中不属于作者（老张 / PassByYou888）完全原创的代码、算法移植、二进制与资源，以及它们各自的版权和许可。**本文档与 `LICENSES/` 一起构成仓库的第三方许可合规材料；不是法律意见。**

## 0. 总体结论

- 本仓库以 **GPL-3.0-or-later** 分发；根目录 [`LICENSE`](LICENSE) 为带项目归属头的完整 GPLv3 全文。
- 下列第三方组件中，能够核实的许可（MIT、BSD-3-Clause、Apache-2.0、IJG、AGG 2.4 Public License、LGPL-3.0-or-later）均与 GPL-3.0-or-later 兼容；许可全文已放在 [`LICENSES/`](LICENSES/)。
- `src/` 与 `dep/` 保留 Z 系母体单元名（`Z.*`）：其中既有作者原创的渲染引擎、光栅库与编解码，也有多个第三方组件（AGG / AggPasMod、pascal_jls、CharLS 参考、IJG JPEG、libwebp 派生）。**`src/` 不是全部作者原创。**
- Z-Snap 自身的业务代码为 `src/Z.Snap.*.pas`（7 个单元）与 `demos/lazarus/_350_ZSnap/` 下的窗体、工程文件、`scripts/`、`docs/`、`assets/`，全部由作者编写，GPL-3.0-or-later。
- Z-Snap 是独立的 Windows 截图工具实现，**不包含** QQ、微信或其他第三方截图工具的任何代码、图标或资源。

## 1. 逐项归属与许可

### 1.1 Z-Snap 本体

- **文件**: `src/Z.Snap.*.pas`（Types / Core / Annotate / UI / GDIText / IME / MCP）、`demos/lazarus/_350_ZSnap/*.pas|.lfm|.lpi|.lpr`、`scripts/`、`installer/`、`assets/`、`docs/`、`source-data/`、根文档。
- **版权**: Copyright (C) 2026 老张 (PassByYou888)。
- **许可**: GPL-3.0-or-later。

### 1.2 AGG / AggPasMod 与光栅库闭包（`src/Z.Agg.*`、`src/Z.MemoryRaster.*`、`src/Z.JLS.*`）

- **AGG / AggPasMod**: `src/Z.Agg.*`。Copyright (C) 2002-2005 Maxim Shemanarev；Pascal port Copyright (c) 2005-2006 Milan Marusinec；AggPasMod fork Copyright (c) 2012-2017 Christian-W. Budde。Anti-Grain Geometry 2.4 Public License，全文 [`LICENSES/AGG-2.4.txt`](LICENSES/AGG-2.4.txt)。原版权头保留。
- **pascal_jls**: `src/Z.JLS.*` 与 `src/Z.MemoryRaster.pas` 的 JPEG-LS 兼容路径。Copyright (c) 2018 zekiguven，MIT，见 [`LICENSES/MIT.txt`](LICENSES/MIT.txt)。
- **CharLS 参考**: `src/Z.JLS.BitIO.pas` 等中的 JPEG-LS 缓存算术逻辑参照 CharLS（BSD-3-Clause，Copyright (c) 2007, Jan de Vaan and Victor Derks）。
- **Independent JPEG Group (IJG)**: `src/Z.MemoryRaster.JPEG.*.pas`。Copyright (C) 1991-1998, Thomas G. Lane；Pascal 翻译/整理含 Nils Haeck（SIMDesign）记录。IJG License，全文 [`LICENSES/IJG.txt`](LICENSES/IJG.txt)。
- **libwebp 参考实现派生**: `src/Z.MemoryRaster.WEBP.pas` 及 `Z.MemoryRaster.WEBP.*.inc`。Copyright (c) 2010, Google Inc. All rights reserved. BSD-3-Clause，全文 [`LICENSES/BSD-3-Clause-libwebp.txt`](LICENSES/BSD-3-Clause-libwebp.txt)。不得使用 Google 名称背书。
- **PNG / Morphology / CVTool 及其它 `Z.MemoryRaster.*` 单元**: 作者编写的纯 Pascal 光栅与图像处理代码（PNG 编解码、形态学分割、字体渲染等），除上述派生部分外为作者原创，按 GPL-3.0-or-later 分发。`Z.MemoryRaster.CVTOOL.*` 中部分视觉算子参考 OpenCV 4.x（Apache-2.0；早期 3.x BSD-3-Clause）的算法口径重写，不包含完整 OpenCV 工程；再分发时保留 OpenCV 归属与 NOTICE（[`LICENSES/Apache-2.0.txt`](LICENSES/Apache-2.0.txt)）。
- **内置位图字体资源**: `src/MemoryRaster_DefaultFont.RES`、`src/Z.MemoryRaster.Font.inc` 及其 `.inc` 数据；主要服务于光栅字体兜底，Z-Snap 界面文字不使用它（使用系统微软雅黑经 GDI+ 渲染）。

### 1.3 Z 底座闭包（`dep/Z.*`）

- **文件**: 163 个文件（`.pas` / `.inc` / `.asm` / `.obj`）。
- **作者原创单元**: `Z.Core`（含 `Z.Core.*.inc`）、`Z.PascalStrings`、`Z.UPascalStrings`、`Z.UnicodeMixedLib`、`Z.Status`、`Z.Json`、`Z.ZDB*`、`Z.MemoryStream`、`Z.Geometry2D`、`Z.Cadencer`、`Z.Compress`、`Z.LZ4_Pas`、`Z.Snappy_Pas` 等 —— 老张（PassByYou888）编写，GPL-3.0-or-later。
- **JsonDataObjects**: `dep/Z.Delphi.JsonDataObjects.pas`。Copyright (c) 2015-2016 Andreas Hausladen，MIT，见 [`LICENSES/MIT.txt`](LICENSES/MIT.txt)。
- **mbed TLS Blowfish**: `dep/Z.Cipher.imp_TBlowfish.inc`。F 函数逐字移植自 mbed TLS（ARM Limited），Apache-2.0，全文 [`LICENSES/Apache-2.0.txt`](LICENSES/Apache-2.0.txt)。
- **FastMD5 / MD5_Transform-x64**: `dep/Z.MD5.pas`、`dep/Z.MD5_32.obj`、`dep/Z.MD5_64.obj`。32 位算法 Peter Sawatzki；64 位与 Rtlabs 版本 Copyright (C) 2018-2020 Ritlabs, SRL；Copyright (C) 2020-2025 Maxim Masiutin。按 LGPL-3.0-or-later 使用（MPL-2.0 或 LGPL-3.0-or-later 双许可）。
- **Z.AES / Z.Int128**: 洁净室独立实现，随本仓库按 GPL-3.0-or-later 分发。

### 1.4 构建与运行期依赖（不随仓库分发）

- **Lazarus / Free Pascal RTL 与 LCL**: LCL 为 LGPL-2.1 或更新版本并附链接例外；仅在构建时与运行期动态使用，不复制源码进本仓库。
- **Windows 系统库**: `gdiplus.dll`（GDI+ 文字渲染）、`gdi32.dll`、`user32.dll`、`shell32.dll`、`wininet`/`ws2_32` 等系统组件随 Windows 提供，不作为仓库内容分发。
- **GDI+ 文字字体**: 微软雅黑（Microsoft YaHei）为系统字体，不随仓库分发。

## 2. 残余边界

- `dep/Z.Cipher.imp_TSerpent.inc` 等历史密码算法整理代码上游未附明确许可声明，Z-Snap 运行期不调用任何 `Z.Cipher.*` 能力。
- 内置位图字体资源（`MemoryRaster_DefaultFont.RES` 等）来源未逐项留档，Z-Snap 运行期不使用。
- `Z.MemoryRaster.CVTOOL.*` 中 OpenCV 派生口径的单元未被 Z-Snap 运行期调用，但随源码闭包一并存在；商业分发前请复核 Apache-2.0 NOTICE 与修改声明。
- 本项目不构成法律意见，不提供专利 FTO 分析，也不构成权利无瑕疵担保。

## 3. 维护规则

- 新增或升级第三方代码、资源、预编译产物时，同步更新本文件、`LICENSES/` 与源文件头归属。
- 第三方许可不得被根许可覆盖或重写；不得删除上游版权头与许可文本。
- 分发源码或二进制时，保留 `LICENSE`、本文件与 `LICENSES/`。