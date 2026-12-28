# Z-Snap 安装与发布打包

## 1. 从源码构建

推荐使用仓库根目录的 `pmmake.pms`（需 `pmmake`，可同时校验/生成两个 `.lpi` 并构建）：

```powershell
pmmake pmmake.pms --build --mode=Release
```

或直接用 Lazarus 构建 `demos\lazarus\_350_ZSnap\ZSnap.lpi` 与 `zsnap_cli.lpi`。

## 2. 便携包（无需安装工具）

```powershell
powershell -ExecutionPolicy Bypass -File scripts\build_release.ps1
```

- 默认先调用 `lazbuild` 重建 `ZSnap.exe` 与 `zsnap-cli.exe`（传 `-SkipBuild` 可跳过，直接用 `Binary\` 下已有产物）。
- 收集 `Binary\` 下的可执行文件与 `zsnap.ico`，连同 `README.md`、`LICENSE`、`LICENSE_OVERVIEW.md`、`THIRD_PARTY_NOTICES.md`、`docs\MCP_API.md`、`LICENSES\` 与 `screenshots\` 打进 `release\ZSnap-2.3.0-win64-portable.zip`。
- 同时生成 `release\SHA256SUMS.txt` 并打印哈希。

## 3. Inno Setup 安装包

脚本：`installer\zsnap.iss`（Inno Setup 6，需本机安装 `iscc.exe`，已在 Inno Setup 6.7.3 验证）。简体中文语言文件 `ChineseSimplified.isl` 取自 Inno Setup 官方 issrc 仓库，随仓库提交，无需额外安装语言包。

```powershell
iscc installer\zsnap.iss
```

- 输出：`release\ZSnap-Setup-2.3.0.exe`。
- 安装选项：桌面快捷方式（可选）、开机自启（可选）；默认安装到当前用户目录，无需管理员权限。
- 卸载时自动结束 `ZSnap.exe` 进程；历史与设置数据保留在 `%APPDATA%\Z-Snap`，如需清理由用户手动删除。

## 4. 发布产物清单

| 产物 | 说明 |
|---|---|
| `ZSnap-2.3.0-win64-portable.zip` | 绿色便携包，解压即用 |
| `ZSnap-Setup-2.3.0.exe` | Inno Setup 安装包 |
| `SHA256SUMS.txt` | 所有发布产物的 SHA-256 校验值 |
