# LICENSES — 第三方许可全文与索引

本目录保存 Z-Snap 仓库中非作者原创部分所对应的许可全文或标准许可文本。根目录 `LICENSE` 是项目整体的 GPL-3.0-or-later 许可；本目录不改变任何上游许可。逐项归属与兼容性说明见根目录 [`THIRD_PARTY_NOTICES.md`](../THIRD_PARTY_NOTICES.md)。

- `AGG-2.4.txt` — Anti-Grain Geometry 2.4 / AggPasMod（`src/Z.Agg.*`，AGG 2.4 Public License）。
- `IJG.txt` — Independent JPEG Group JPEG 代码（`src/Z.MemoryRaster.JPEG.*`，IJG License）。
- `BSD-3-Clause-libwebp.txt` — libwebp 参考实现派生部分（`src/Z.MemoryRaster.WEBP.*`，BSD-3-Clause）。
- `Apache-2.0.txt` — mbed TLS Blowfish 移植（`dep/Z.Cipher.imp_TBlowfish.inc`，Apache-2.0）与 OpenCV 派生口径算子（`src/Z.MemoryRaster.CVTOOL.*`，Apache-2.0）。
- `MIT.txt` — pascal_jls（`src/Z.JLS.*`，MIT）与 JsonDataObjects（`dep/Z.Delphi.JsonDataObjects.pas`，MIT）。

CharLS 参考（BSD-3-Clause）与 FastMD5（LGPL-3.0-or-later）的完整文本请参见上游发布页；如需离线随包分发可自行补齐对应标准文本。

如果未来新增或替换依赖，请同步更新本目录和 `THIRD_PARTY_NOTICES.md`。