; Z-Snap 2.5.0 Inno Setup 6 安装脚本
; 用法：先用 pmmake 或 lazbuild 构建 demos\lazarus\Binary\ 下的产物，再执行
;   iscc installer\zsnap.iss
; 输出：release\ZSnap-Setup-2.5.0.exe
; 简体中文语言文件 ChineseSimplified.isl 取自 Inno Setup 官方 issrc 仓库并随仓库提交。

#define MyAppName "Z-Snap"
#define MyAppDisplayName "Z-Snap 截图"
#define MyAppVersion "2.5.0"
#define MyAppPublisher "老张 (PassByYou888)"
#define MyAppURL "https://github.com/PassByYou888/Z-Snap"
#define MyAppExeName "ZSnap.exe"

[Setup]
AppId={{7C4E2D51-9B3A-4F0E-9E4D-5A1C2B7D6E30}
AppName={#MyAppDisplayName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppDisplayName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}/issues
AppUpdatesURL={#MyAppURL}/releases
VersionInfoVersion=2.5.0.0
VersionInfoProductName=Z-Snap
VersionInfoDescription=Z-Snap Screen Capture
VersionInfoCompany={#MyAppPublisher}
VersionInfoCopyright=Copyright (C) 2026 老张 (PassByYou888)
DefaultDirName={autopf}\Z-Snap
DefaultGroupName=Z-Snap
DisableProgramGroupPage=yes
LicenseFile=..\LICENSE
OutputDir=..\release
OutputBaseFilename=ZSnap-Setup-{#MyAppVersion}
SetupIconFile=..\assets\zsnap.ico
UninstallDisplayIcon={app}\zsnap.ico
UninstallDisplayName={#MyAppDisplayName}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
CloseApplications=yes

[Languages]
Name: "chinese"; MessagesFile: "ChineseSimplified.isl"

[Tasks]
Name: "desktopicon"; Description: "创建桌面快捷方式"; GroupDescription: "附加任务："; Flags: unchecked
Name: "startup"; Description: "登录 Windows 后自动启动 Z-Snap（托盘常驻）"; GroupDescription: "附加任务："

[Files]
Source: "..\demos\lazarus\Binary\ZSnap.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\demos\lazarus\Binary\zsnap-cli.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\demos\lazarus\Binary\zsnap.ico"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\demos\lazarus\Binary\PaintFE\PaintFE.exe"; DestDir: "{app}\PaintFE"; Flags: ignoreversion
Source: "..\demos\lazarus\Binary\LingoFuse64.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\demos\lazarus\Binary\z_ipc_64.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\demos\lazarus\Binary\mimalloc64.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\demos\lazarus\Binary\mimalloc-redirect.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\README.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\LICENSE"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\LICENSE_OVERVIEW.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\THIRD_PARTY_NOTICES.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\docs\MCP_API.md"; DestDir: "{app}\docs"; Flags: ignoreversion

[Icons]
Name: "{group}\{#MyAppDisplayName}"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\zsnap.ico"
Name: "{group}\卸载 {#MyAppDisplayName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppDisplayName}"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\zsnap.ico"; Tasks: desktopicon
Name: "{userstartup}\{#MyAppDisplayName}"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\zsnap.ico"; Tasks: startup

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "运行 {#MyAppDisplayName}"; Flags: nowait postinstall skipifsilent

[UninstallRun]
Filename: "{cmd}"; Parameters: "/C taskkill /IM ZSnap.exe /F >nul 2>&1"; Flags: runhidden; RunOnceId: "StopZSnap"
