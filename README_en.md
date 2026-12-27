# Z-Snap

**An open-source Windows screen capture tool built end-to-end on the Z stack.** One hotkey freezes the screen; drag to select; magnify, pick pixels, annotate with seven tool types; copy, save, pin or revisit history — with a built-in MCP server for AI clients and high-performance animated GIF recording via DXGI Desktop Duplication.

- Repositories: <https://github.com/PassByYou888/Z-Snap> · <https://gitee.com/passbyyou888/Z-Snap>
- License: GPL-3.0-or-later (Copyright (C) 2026 老张 / PassByYou888)
- Version: v1.1.1 (Windows 10 / 11 x64)

![Z-Snap workbench (dark)](demos/screenshots/main_history_selected_dark.png)

- Video recording: click "Video" in the selection toolbar or press `Ctrl + Shift + G` to record the region to MP4 / MKV (H.264 or H.265, 10-30 fps, 2M-20M bitrate) with synchronized system audio via MiniAudio WASAPI loopback; the timeline editor opens after recording for trim, rotate, resize, bitrate/codec/container re-export.

## Highlights

- **All-Z rendering stack.** Workbench, freeze overlay, toolbar, annotation and all 33 vector icons are drawn by Z.DrawEngine + Z.MemoryRaster + Z.Geometry2D. LCL only hosts windows and three `.lfm` forms — no Electron, no WebView, no external runtime.
- **Private by design.** History stays local (`%APPDATA%\Z-Snap\history`); the MCP endpoint binds `127.0.0.1` only; UI abbreviates user paths to `%USERPROFILE%` / `%APPDATA%`.
- **Hotkey-first workflow.** Default active hotkey `Alt + A` (four presets with automatic conflict fallback). Drag outside the selection to reselect, drag inside to move, eight handles to resize.
- **Seven annotation tools.** Rectangle, ellipse, arrow, freehand pen, highlighter marker, mosaic and inline text (native editor with full IME support). Six colors, three stroke widths, `Ctrl + Z` / `Ctrl + Y` undo / redo.
- **Complete output actions.** `Enter` copies (with history), `Ctrl + S` saves PNG / JPEG / WebP, `Ctrl + Shift + Enter` pins the capture on top as a floating window; double-click copies.
- **Local history workbench.** Lazy thumbnail grid, card actions (copy, pin, save as, reveal in folder, delete), clear all, depth settings.
- **Three-state theme.** System / Light / Dark, live-applied.
- **Single instance.** Launching `ZSnap.exe` again signals the running GUI to show or restore its window instead of creating another tray icon or a hotkey conflict; CLI modes (`--capture`, `--stdio`, `--version`) stay independent.
- **MCP server.** JSON-RPC 2.0 (protocol `2025-06-18`) over HTTP `127.0.0.1:19893/mcp` and stdio via `zsnap-cli.exe --stdio`, exposing 6 tools.

- Video recording: click "Video" in the selection toolbar or press `Ctrl + Shift + G` to record the region to MP4 / MKV (H.264 or H.265, 10-30 fps, 2M-20M bitrate) with synchronized system audio via MiniAudio WASAPI loopback; the timeline editor opens after recording for trim, rotate, resize, bitrate/codec/container re-export.

## Animated GIF recording

After selecting a region, press `Ctrl + G` or click **动图** (GIF) on the floating toolbar. Z-Snap records the live desktop region into a looping GIF: DXGI Desktop Duplication is preferred on Windows 8+, with an automatic GDI BitBlt fallback for older systems or unavailable outputs; multi-monitor spans are composited in virtual-desktop coordinates. The built-in pure-Pascal `Z.GIF.*` encoder streams frames with real measured frame delays (8/12/15/20 fps target, 64/128/256 colours, 30 s default cap) and no external GIF dependency.

![Animated GIF recording demo](demos/anim_demo.gif)

![GIF button on the selection toolbar](demos/screenshots/overlay_anim_button.png)

![Recording HUD](demos/screenshots/recording_hud.png)

- Video recording: click "Video" in the selection toolbar or press `Ctrl + Shift + G` to record the region to MP4 / MKV (H.264 or H.265, 10-30 fps, 2M-20M bitrate) with synchronized system audio via MiniAudio WASAPI loopback; the timeline editor opens after recording for trim, rotate, resize, bitrate/codec/container re-export.

## Real capture flow

1. Hotkey freezes the whole screen and waits for selection: ![freeze](demos/screenshots/overlay_empty.png)
2. Drag to select — size badge, magnifier and floating toolbar appear: ![selection](demos/screenshots/overlay_selection.png)
3. Text tool opens an inline editor: ![text editing](demos/screenshots/overlay_text_editing.png)
4. Annotations applied: ![annotated overlay](demos/screenshots/overlay_annotated.png)
5. Press `Enter` — copied to clipboard and written to history: ![result](demos/screenshots/annotated_result.png)

- Video recording: click "Video" in the selection toolbar or press `Ctrl + Shift + G` to record the region to MP4 / MKV (H.264 or H.265, 10-30 fps, 2M-20M bitrate) with synchronized system audio via MiniAudio WASAPI loopback; the timeline editor opens after recording for trim, rotate, resize, bitrate/codec/container re-export.

## Quick start

1. Download `ZSnap-1.1.1-win64-portable.zip` from Releases, or download `ZSnap-Setup-1.1.1.exe` (built from `installer/zsnap.iss` and also attached to Releases).
2. Extract and run `ZSnap.exe` next to `zsnap-cli.exe` and `zsnap.ico`.
3. Press `Alt + A` (or whichever preset is shown as active) and start capturing.

Build from source with Lazarus 4.8 / FPC 3.2.2:

```powershell
# A: from the repository root, pmmake regenerates/validates both lpi files and builds
pmmake pmmake.pms --build --mode=Release

# B: build the lpi files directly with lazbuild
cd demos\lazarus\_350_ZSnap
lazbuild ZSnap.lpi
lazbuild zsnap-cli.lpi
```

Outputs land in `demos\lazarus\Binary\`. Dependencies are vendored in `src/` (300 units) and `dep/` (163 units).

- Video recording: click "Video" in the selection toolbar or press `Ctrl + Shift + G` to record the region to MP4 / MKV (H.264 or H.265, 10-30 fps, 2M-20M bitrate) with synchronized system audio via MiniAudio WASAPI loopback; the timeline editor opens after recording for trim, rotate, resize, bitrate/codec/container re-export.

## Keyboard reference

- Keys：`Alt + A` (preset)；Action：Global capture hotkey; presets include `Ctrl + Alt + A`, `Alt + A`, `Ctrl + Shift + A`, `Ctrl + Alt + S`
- Keys：Drag / drag inside / handles；Action：Select / move / resize
- Keys：Right-click；Action：Back to Move tool; cancel when already on Move
- Keys：`Enter` / `Ctrl + C`；Action：Copy annotated selection and close
- Keys：`Ctrl + S`；Action：Save as file in the default format
- Keys：`Ctrl + Shift + Enter`；Action：Pin capture as a topmost window
- Keys：`Ctrl + Z` / `Ctrl + Y` / `Ctrl + Shift + Z`；Action：Undo / redo / redo
- Keys：`Esc`；Action：Cancel text editing → leave current tool → cancel capture
- Keys：Double-click；Action：With selection: copy and close; without: full-screen copy


- Video recording: click "Video" in the selection toolbar or press `Ctrl + Shift + G` to record the region to MP4 / MKV (H.264 or H.265, 10-30 fps, 2M-20M bitrate) with synchronized system audio via MiniAudio WASAPI loopback; the timeline editor opens after recording for trim, rotate, resize, bitrate/codec/container re-export.

## MCP configuration

```json
{
  "mcpServers": {
    "zsnap": {
      "url": "http://127.0.0.1:19893/mcp"
    }
  }
}
```

Or stdio:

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

Tools: `zsnap_capture`, `zsnap_list_displays`, `zsnap_history_list`, `zsnap_history_get`, `zsnap_history_delete`, `zsnap_capabilities`. See [docs/MCP_API.md](docs/MCP_API.md).

- Video recording: click "Video" in the selection toolbar or press `Ctrl + Shift + G` to record the region to MP4 / MKV (H.264 or H.265, 10-30 fps, 2M-20M bitrate) with synchronized system audio via MiniAudio WASAPI loopback; the timeline editor opens after recording for trim, rotate, resize, bitrate/codec/container re-export.

## CLI

- `zsnap-cli --stdio` — MCP over stdio.
- `zsnap-cli --capture 1` — capture display 1 to the save directory.
- `zsnap-cli --capture-rect 100,100,640,400 --out shot.png` — capture a screen rectangle.
- `zsnap-cli --gif --rect 100,100,480,270 --seconds 2 --fps 10 --colors 128 --backend dxgi --out demo.gif` — record an animated GIF (`--backend auto|dxgi|gdi`, `--gif N` for monitor N).
- `zsnap-cli --monitors` — list monitors with bounds and primary flag.
- `--no-history` — do not write captured files into history.

- Video recording: click "Video" in the selection toolbar or press `Ctrl + Shift + G` to record the region to MP4 / MKV (H.264 or H.265, 10-30 fps, 2M-20M bitrate) with synchronized system audio via MiniAudio WASAPI loopback; the timeline editor opens after recording for trim, rotate, resize, bitrate/codec/container re-export.

## Documentation

- [docs/PRODUCT.md](docs/PRODUCT.md) — product definition and roadmap.
- [docs/DESIGN.md](docs/DESIGN.md) — architecture and key flows.
- [docs/UI_DESIGN.md](docs/UI_DESIGN.md) — design system and interaction rules.
- [docs/UI_PRODUCT_DESIGN.md](docs/UI_PRODUCT_DESIGN.md) — dual-track review and change log.
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — source layout and dependency layers.
- [docs/MCP_API.md](docs/MCP_API.md) — MCP API specification.
- [docs/verification.md](docs/verification.md) — build and E2E verification evidence.
- [LICENSE_OVERVIEW.md](LICENSE_OVERVIEW.md), [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md), [PLATFORM_COMPATIBILITY.md](PLATFORM_COMPATIBILITY.md), [CHANGELOG.md](CHANGELOG.md), [llms.txt](llms.txt).

- Video recording: click "Video" in the selection toolbar or press `Ctrl + Shift + G` to record the region to MP4 / MKV (H.264 or H.265, 10-30 fps, 2M-20M bitrate) with synchronized system audio via MiniAudio WASAPI loopback; the timeline editor opens after recording for trim, rotate, resize, bitrate/codec/container re-export.

## Z-Series Tool System and Repository Links

- Base of the tool system: Z-AgentHub (including the Z-AgentHub RAG information support subsystem).
- Tools that depend on Z-AgentHub: Z-AgentHub RAG, Z-AgentChat, ZSearch Studio, zWiki-LF.
- Layering: Z-AgentChat is the top-level application; below it sits ZSearch Studio in the middle; the base is Z-AgentHub (with RAG).
- Retrieval chain: when Z-AgentChat triggers a search, it forwards the request to ZSearch Studio; ZSearch Studio decides by environment whether to search zWiki-LF, and forwards the query to Z-AgentHub RAG at the same time.
- This repository: This repository is one of the tools in the Z-series tool system; it does not sit directly on the Z-AgentChat → ZSearch Studio → zWiki-LF / Z-AgentHub RAG retrieval chain.

- Video recording: click "Video" in the selection toolbar or press `Ctrl + Shift + G` to record the region to MP4 / MKV (H.264 or H.265, 10-30 fps, 2M-20M bitrate) with synchronized system audio via MiniAudio WASAPI loopback; the timeline editor opens after recording for trim, rotate, resize, bitrate/codec/container re-export.

### Other Z-series tool repositories

- Z-Studio Desktop: https://github.com/PassByYou888/Z-Studio
- Z-AgentHub (with RAG): https://github.com/PassByYou888/Z-AgentHub
- Z-AgentChat: https://github.com/PassByYou888/Z-AgentChat
- ZSearch Studio: https://github.com/PassByYou888/ZSearch-Studio
- Z-MediaStudio: https://github.com/PassByYou888/Z-MediaStudio
- Z.ImLang Studio: https://github.com/PassByYou888/Z-ImLang
- zCaption Studio (zCaption-LF): https://github.com/PassByYou888/zCaption-LF
- zWiki-LF: https://github.com/PassByYou888/zWiki-LF
- zFileTunnel-LF: https://github.com/PassByYou888/zFileTunnel-LF
- zSDCPP-LF (zSDStudio): https://github.com/PassByYou888/zSDCPP-LF
- zShell (remote execution studio): https://github.com/PassByYou888/zShell

- Video recording: click "Video" in the selection toolbar or press `Ctrl + Shift + G` to record the region to MP4 / MKV (H.264 or H.265, 10-30 fps, 2M-20M bitrate) with synchronized system audio via MiniAudio WASAPI loopback; the timeline editor opens after recording for trim, rotate, resize, bitrate/codec/container re-export.

## Privacy

All runtime data lives locally: `%APPDATA%\Z-Snap\settings.ini`, `%APPDATA%\Z-Snap\history\index.tsv` plus PNG files; default save folder `%USERPROFILE%\Pictures\Z-Snap`. Nothing is uploaded. Screenshots in this repository were captured on a neutral synthetic desktop drawn by `scripts/demo_backdrop.ps1` and contain no real desktop content, hostnames or user paths.

- Video recording: click "Video" in the selection toolbar or press `Ctrl + Shift + G` to record the region to MP4 / MKV (H.264 or H.265, 10-30 fps, 2M-20M bitrate) with synchronized system audio via MiniAudio WASAPI loopback; the timeline editor opens after recording for trim, rotate, resize, bitrate/codec/container re-export.

## License

GPL-3.0-or-later. See [LICENSE](LICENSE), [LICENSE_OVERVIEW.md](LICENSE_OVERVIEW.md) and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

