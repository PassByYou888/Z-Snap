# Z-Snap 许可协议统一说明

> 适用项目：`Z-Snap`（GitHub：`PassByYou888/Z-Snap`，Gitee：`passbyyou888/Z-Snap`）
> 版本：v2.1.0（2026-12-27）；本文件只汇总许可事实，不替代根 `LICENSE` 与第三方许可原文，也不构成法律意见。

## 1. 结论速览

- 项目定位：Windows 原生屏幕截图与标注工具（热键唤起 → 冻结框选 → 标注 → 复制 / 保存 / 固定 / 历史 / MCP）
- 根许可：**GPL-3.0-or-later**
- SPDX 标识：`GPL-3.0-or-later`
- 版权归属：Copyright (C) 2026 老张（PassByYou888）；第三方版权归各权利人
- 根许可全文：`LICENSE`（带项目归属头的 GPLv3 全文）
- 第三方材料登记：`THIRD_PARTY_NOTICES.md` 逐项清单 + `LICENSES/` 许可全文
- 许可结构：GPL-3.0-or-later 主许可 + 第三方组件各自许可（已登记并附全文）
- 商业分发关注度：**低–中**。运行期实际编译进产物的第三方主要为 AggPasMod（AGG 2.4 Public License）、IJG JPEG 与 libwebp 派生（BSD-3-Clause），均与 GPL 兼容并已附全文；残余边界为随源码闭包存在但未在运行期调用的 `Z.Cipher.*` 与 `Z.MemoryRaster.CVTOOL.*`。

## 2. 原创部分与许可范围

`src/Z.Snap.*.pas`（7 个业务单元）、`demos/lazarus/_350_ZSnap/` 窗体与工程、`scripts/`、`installer/`、`assets/`、`docs/`、`source-data/` 与根文档由作者编写，按 GPL-3.0-or-later 发布。

`src/` 的其余单元（`Z.DrawEngine.*`、`Z.MemoryRaster.*`、`Z.Agg.*`、`Z.JLS.*`、`Z.Core.*` 等）与 `dep/` 构成 Z 系运行时闭包：作者原创部分同样按 GPL-3.0-or-later，第三方部分不因根 GPL 改变许可。

## 3. 第三方组件与派生来源

- AGG 2.4 / AggPasMod（AGG 2.4 Public License）：`src/Z.Agg.*`。
- pascal_jls（MIT）：`src/Z.JLS.*`。
- CharLS 参考（BSD-3-Clause）：JPEG-LS 算术缓存逻辑参考。
- IJG JPEG（IJG License）：`src/Z.MemoryRaster.JPEG.*.pas`。
- libwebp 派生（BSD-3-Clause，Google）：`src/Z.MemoryRaster.WEBP.*`。
- JsonDataObjects（MIT，Andreas Hausladen）：`dep/Z.Delphi.JsonDataObjects.pas`。
- mbed TLS Blowfish 移植（Apache-2.0，ARM Limited）：`dep/Z.Cipher.imp_TBlowfish.inc`。
- FastMD5 / MD5_Transform-x64（LGPL-3.0-or-later 使用）：`dep/Z.MD5*`。
- OpenCV 派生口径算子（Apache-2.0）：`src/Z.MemoryRaster.CVTOOL.*`，随闭包存在，运行期未调用。

逐项范围、上游版权与修改声明见 `THIRD_PARTY_NOTICES.md`；许可全文见 `LICENSES/`（AGG-2.4、IJG、BSD-3-Clause-libwebp、Apache-2.0、MIT）。

## 4. 非代码资产与外部依赖

- `assets/zsnap.ico`、`assets/zsnap_256.png`：由作者以 GDI+ 程序化绘制，GPL-3.0-or-later。
- `demos/screenshots/*.png`：真实运行画面，背景为 `scripts/demo_backdrop.ps1` 本地绘制的合成桌面，不含真实桌面或第三方素材。
- 运行期外部依赖：Windows 系统库（GDI+、User32、GDI32、Shell32）与 LCL 动态库；Lazarus/FPC 与 LCL 不随仓库分发（LCL 为 LGPL 附链接例外）。

## 5. 专利、标准与名称

- JPEG / WebP 编解码涉及的标准与可能专利由各自权利人管理；GPLv3 仅授予著作权，不提供专利许可或 FTO。
- 「Z-Snap」为项目名称；文中提及的 QQ、微信、Windows 为其各自权利人商标，仅用于功能对照说明，不暗示背书或关联。

## 6. 分发义务与使用前自评

- 分发源码或二进制前：保留 `LICENSE`、版权声明与源文件头归属；随分发附带 `THIRD_PARTY_NOTICES.md` 与 `LICENSES/` 中的第三方声明与全文；按 GPLv3 提供对应源码并沿用同一许可。
- 修改第三方文件时：保留原版权头与许可声明，并注明修改内容与日期。
- 商业分发、闭源集成、应用商店上架前：核对第 3、4、5 节第三方条款；不得把衍生作品改为闭源专有许可。

## 7. 平台与验证范围

- Windows 10 / 11 x64（Lazarus 4.8 / FPC 3.2.2）为唯一目标平台，详见 `PLATFORM_COMPATIBILITY.md` 与 `docs/verification.md`。

## 8. 维护规则

- 根 `LICENSE` 是根许可的唯一权威文本；本文件只做汇总，冲突时以根许可与第三方原文为准。
- 新增或升级第三方代码、资源时，同步更新 `THIRD_PARTY_NOTICES.md`、`LICENSES/`、源文件头与本文件。
- 修改本文件须更新整理日期与版本号。

## 9. 声明

本文件不构成法律意见，不提供专利 FTO 分析，也不构成权利无瑕疵担保。采用前请按自身使用场景核对全部许可原文；有商业或合规疑问时咨询专业律师。
