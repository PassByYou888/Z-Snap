# Z-Snap 安装与发布打包

## 1. 便携包（无需安装工具）

```powershell
powershell -ExecutionPolicy Bypass -File scripts\build_release.ps1
```

- 先调用 `lazbuild` 重建 `ZSnap.exe` 与 `zsnap-cli.exe`（传 `-SkipBuild` 可跳过）。
- 收集 `Binary\` 下的可执行文件与 `zsnap.ico`，连同 `README.md`、`LICENSE`、`LICENSE_OVERVIEW.md`、`THIRD_PARTY_NOTICES.md`、`docs\MCP_API.md`、`LICENSES\` 与 `screenshots\` 打进 `release\ZSnap-1.0.0-win64-portable.zip`。
- 同时生成 `release\SHA256SUMS.txt` 并打印哈希。

## 2. Inno Setup 安装包

脚本：`installer\zsnap.iss`（Inno Setup 6，需本机安装 `iscc.exe`）。

```powershell
iscc installer\zsnap.iss
```

- 输出：`release\ZSnap-Setup-1.0.0.exe`。
- 安装选项：桌面快捷方式（可选）、开机自启（可选）；默认安装到当前用户目录，无需管理员权限。
- 卸载时自动结束 `ZSnap.exe` 进程；历史与设置数据保留在 `%APPDATA%\Z-Snap`，如需清理由用户手动删除。

## 3. 发布产物清单

| 产物 | 说明 |
|---|---|
| `ZSnap-1.0.0-win64-portable.zip` | 绿色便携包，解压即用 |
| `ZSnap-Setup-1.0.0.exe` | Inno Setup 安装包（有 iscc 时生成） |
| `SHA256SUMS.txt` | 所有发布产物的 SHA-256 校验值 |