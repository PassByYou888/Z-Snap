unit Z.Snap.Core;

{
  Z-Snap core services: paths, settings, screen capture (GDI), clipboard
  (CF_DIB), file export, history index and thumbnails.

  Windows-only by design. Screen pixels come from BitBlt into a 32-bit DIB;
  TMRaster stores pixels as packed RGBA in the same memory order as a 32bpp
  Windows DIB (B,G,R,A), so the captured buffer becomes a TMRaster without a
  copy.

  Threading: capture/clipboard run on the calling thread (GDI works from any
  thread); the history index is guarded by a process-wide critical section.
  PNG/JPEG/WebP encoding goes through Z.MemoryRaster (Z.Agg + JLS codecs).
}

{$IFDEF FPC}{$MODE DELPHI}{$H+}{$ENDIF}

interface

uses
  Windows, SysUtils, Classes, Math,
  Z.Core, Z.MemoryRaster, Z.MemoryRaster.JPEG.Type_LIB, Z.Snap.Types;

function SnapAppDataDir: string;
function SnapHistoryDir: string;
function SnapDefaultSaveDir: string;
function SnapSettingsPath: string;
function SnapSettingsLoad: TSnapSettings;
procedure SnapSettingsSave(const S: TSnapSettings);
procedure SnapEnableDPIAwareness;
function SnapVirtualScreen: Windows.TRect;
function SnapMonitorCount: Integer;
function SnapMonitorRect(Index: Integer): Windows.TRect;
function SnapMonitorIsPrimary(Index: Integer): Boolean;
function SnapCaptureRect(const R: Windows.TRect): TMRaster;
function SnapCaptureFullScreen: TMRaster;
function SnapCaptureMonitor(Index: Integer): TMRaster;
procedure SnapNormalizeAlpha(R: TMRaster);
function SnapSetClipboardImage(R: TMRaster): Boolean;
function SnapSaveRaster(R: TMRaster; const Path: string; Format: TSnapSaveFormat;
  Quality: Integer = 92): Boolean;
function SnapRasterPngBase64(R: TMRaster): string;
function SnapDefaultCaptureName(F: TSnapSaveFormat): string;
function SnapHistoryList: TSnapHistoryArray;
function SnapHistoryAdd(R: TMRaster; const Source: string;
  out Item: TSnapHistoryItem; Limit: Integer = C_ZSnap_HISTORY_LIMIT_DEFAULT): Boolean;
procedure SnapHistoryDelete(const Id: string);
procedure SnapHistoryClear;
function SnapHistoryLoad(const Item: TSnapHistoryItem): TMRaster;
function SnapHistoryReplace(const Id: string; R: TMRaster;
  out Item: TSnapHistoryItem): Boolean;
function SnapThumb(R: TMRaster; MaxW, MaxH: Integer): TMRaster;
procedure SnapOpenFolder(const Dir: string);
procedure SnapEnsureDir(const Dir: string);
function SnapFileSizeText(B: Int64): string;

implementation

const
  SNAP_CAPTUREBLT = $40000000;

type
  TWinRect = Windows.TRect;
  PWinRect = ^TWinRect;
  TSnapMonitorEnumProc = function(hMonitor: HMONITOR; hdcMonitor: HDC;
    lprcMonitor: PWinRect; dwData: LPARAM): BOOL; stdcall;
  TSnapEnumDisplayMonitorsFn = function(hdc: HDC; lprcClip: PWinRect;
    lpfnEnum: TSnapMonitorEnumProc; dwData: LPARAM): BOOL; stdcall;

var
  GEnumMonitors: TSnapEnumDisplayMonitorsFn = nil;
  HistoryLock: TRTLCriticalSection;
  HistoryLockReady: Boolean = False;
  GMonIndex: Integer;
  GMonFound: Boolean;
  GMonRect: Windows.TRect;

procedure EnsureHistoryLock;
begin
  if not HistoryLockReady then
    begin
      InitCriticalSection(HistoryLock);
      HistoryLockReady := True;
    end;
end;

function Bool01(B: Boolean): string;
begin
  if B then Result := '1' else Result := '0';
end;

function FileSizeOf(const Path: string): Int64;
var
  FS: TFileStream;
begin
  Result := 0;
  try
    FS := TFileStream.Create(Path, fmOpenRead or fmShareDenyNone);
    try
      Result := FS.Size;
    finally
      FS.Free;
    end;
  except
    Result := 0;
  end;
end;

function Base64OfBuf(Buf: PByte; Len: Integer): string;
const
  Tbl: array[0..63] of Char =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
var
  I, O: Integer;
  A, B, C: Byte;
begin
  Result := '';
  if (Buf = nil) or (Len <= 0) then Exit;
  SetLength(Result, ((Len + 2) div 3) * 4);
  I := 0; O := 1;
  while I + 2 < Len do
    begin
      A := Buf[I]; B := Buf[I + 1]; C := Buf[I + 2];
      Result[O] := Tbl[A shr 2];
      Result[O + 1] := Tbl[((A and 3) shl 4) or (B shr 4)];
      Result[O + 2] := Tbl[((B and $F) shl 2) or (C shr 6)];
      Result[O + 3] := Tbl[C and $3F];
      Inc(I, 3); Inc(O, 4);
    end;
  if I < Len then
    begin
      A := Buf[I];
      if I + 1 < Len then B := Buf[I + 1] else B := 0;
      Result[O] := Tbl[A shr 2];
      Result[O + 1] := Tbl[((A and 3) shl 4) or (B shr 4)];
      if I + 1 < Len then
          Result[O + 2] := Tbl[(B and $F) shl 2]
      else
          Result[O + 2] := '=';
      Result[O + 3] := '=';
    end;
end;

function ExeDir: string;
begin
  Result := ExtractFileDir(ParamStr(0));
end;

function SnapAppDataDir: string;
var
  Base: string;
begin
  Base := GetEnvironmentVariable('APPDATA');
  if Base = '' then
      Base := ExeDir;
  Result := IncludeTrailingPathDelimiter(Base) + 'Z-Snap';
end;

function SnapHistoryDir: string;
begin
  Result := IncludeTrailingPathDelimiter(SnapAppDataDir) + 'history';
end;

function SnapDefaultSaveDir: string;
var
  Base: string;
begin
  Base := GetEnvironmentVariable('USERPROFILE');
  if Base = '' then
      Base := ExeDir;
  Result := IncludeTrailingPathDelimiter(Base) + 'Pictures\Z-Snap';
end;

function SnapSettingsPath: string;
begin
  Result := IncludeTrailingPathDelimiter(SnapAppDataDir) + 'settings.ini';
end;

procedure SnapEnsureDir(const Dir: string);
begin
  if (Dir <> '') and (not DirectoryExists(Dir)) then
      ForceDirectories(Dir);
end;

procedure SnapOpenFolder(const Dir: string);
begin
  SnapEnsureDir(Dir);
  ShellExecuteW(0, 'open', PWideChar(WideString(Dir)), nil, nil, SW_SHOWNORMAL);
end;

function SnapFileSizeText(B: Int64): string;
begin
  if B >= 1024 * 1024 then
      Result := Format('%.1f MB', [B / (1024 * 1024)])
  else if B >= 1024 then
      Result := Format('%.0f KB', [B / 1024])
  else
      Result := IntToStr(B) + ' B';
end;

{ ---- settings ---- }

function SnapSettingsLoad: TSnapSettings;
var
  L: TStringList;
  I, P: Integer;
  K, V, S: string;
begin
  Result := DefaultSnapSettings;
  Result.SaveDir := SnapDefaultSaveDir;
  if not FileExists(SnapSettingsPath) then
      Exit;
  L := TStringList.Create;
  try
    try
      L.LoadFromFile(SnapSettingsPath);
      for I := 0 to L.Count - 1 do
        begin
          S := Trim(L[I]);
          if (S = '') or (S[1] = '#') then Continue;
          P := Pos('=', S);
          if P <= 1 then Continue;
          K := Trim(Copy(S, 1, P - 1));
          V := Trim(Copy(S, P + 1, MaxInt));
          if K = 'HotkeyIndex' then Result.HotkeyIndex := StrToIntDef(V, 0);
          if K = 'SaveDir' then if V <> '' then Result.SaveDir := V;
          if K = 'SaveFormat' then
            begin
              if SameText(V, 'jpeg') or SameText(V, 'jpg') then Result.SaveFormat := sfJPEG
              else if SameText(V, 'webp') then Result.SaveFormat := sfWebP
              else Result.SaveFormat := sfPNG;
            end;
          if K = 'JpegQuality' then Result.JpegQuality := EnsureRange(StrToIntDef(V, 92), 40, 100);
          if K = 'AutoSave' then Result.AutoSave := V = '1';
          if K = 'AutoCopy' then Result.AutoCopy := V = '1';
          if K = 'HistoryLimit' then Result.HistoryLimit := EnsureRange(StrToIntDef(V, 120), 10, 2000);
          if K = 'MCPPort' then Result.MCPPort := EnsureRange(StrToIntDef(V, C_ZSnap_MCP_HTTP_PORT), 1024, 65535);
          if K = 'MCPToken' then Result.MCPToken := V;
          if K = 'GifFps' then Result.GifFps := EnsureRange(StrToIntDef(V, 12), 1, 30);
          if K = 'GifMaxSeconds' then Result.GifMaxSeconds := EnsureRange(StrToIntDef(V, 30), 1, 600);
          if K = 'GifColors' then Result.GifColors := EnsureRange(StrToIntDef(V, 256), 2, 256);
          if K = 'GifBackend' then
            begin
              if SameText(V, 'dxgi') then Result.GifBackend := gbDXGI
              else if SameText(V, 'gdi') then Result.GifBackend := gbGDI
              else Result.GifBackend := gbAuto;
            end;
          if K = 'VideoCodec' then
            begin
              if SameText(V, 'h265') or SameText(V, 'hevc') then Result.VideoCodec := vcH265
              else Result.VideoCodec := vcH264;
            end;
          if K = 'VideoContainer' then
            begin
              if SameText(V, 'mkv') then Result.VideoContainer := vctMKV
              else Result.VideoContainer := vctMP4;
            end;
          if K = 'VideoFps' then Result.VideoFps := EnsureRange(StrToIntDef(V, 15), 1, 30);
          if K = 'VideoBitrateKbps' then Result.VideoBitrateKbps := EnsureRange(StrToIntDef(V, 5000), 500, 40000);
          if K = 'VideoAudioEnabled' then Result.VideoAudioEnabled := V = '1';
          if K = 'VideoMaxSeconds' then Result.VideoMaxSeconds := EnsureRange(StrToIntDef(V, 120), 1, 3600);
          if K = 'PaintFEExe' then Result.PaintFEExe := V;
          if K = 'ShotcutExe' then Result.ShotcutExe := V;
          if K = 'ThemeOpt' then
            begin
              if V = 'light' then Result.ThemeOpt := tmLight
              else if V = 'dark' then Result.ThemeOpt := tmDark
              else Result.ThemeOpt := tmSystem;
            end;
        end;
    except
      Result := DefaultSnapSettings;
      Result.SaveDir := SnapDefaultSaveDir;
    end;
  finally
    L.Free;
  end;
end;

procedure SnapSettingsSave(const S: TSnapSettings);
var
  L: TStringList;
begin
  SnapEnsureDir(SnapAppDataDir);
  L := TStringList.Create;
  try
    L.Add('# Z-Snap settings');
    L.Add('HotkeyIndex=' + IntToStr(S.HotkeyIndex));
    L.Add('SaveDir=' + S.SaveDir);
    L.Add('SaveFormat=' + LowerCase(SnapFormatLabel(S.SaveFormat)));
    L.Add('JpegQuality=' + IntToStr(S.JpegQuality));
    L.Add('AutoSave=' + Bool01(S.AutoSave));
    L.Add('AutoCopy=' + Bool01(S.AutoCopy));
    L.Add('HistoryLimit=' + IntToStr(S.HistoryLimit));
    L.Add('MCPPort=' + IntToStr(S.MCPPort));
    L.Add('MCPToken=' + S.MCPToken);
    L.Add('GifFps=' + IntToStr(EnsureRange(S.GifFps, 1, 30)));
    L.Add('GifMaxSeconds=' + IntToStr(EnsureRange(S.GifMaxSeconds, 1, 600)));
    L.Add('GifColors=' + IntToStr(EnsureRange(S.GifColors, 2, 256)));
    case S.GifBackend of
      gbDXGI: L.Add('GifBackend=dxgi');
      gbGDI: L.Add('GifBackend=gdi');
    else
      L.Add('GifBackend=auto');
    end;
    if S.VideoCodec = vcH265 then L.Add('VideoCodec=h265') else L.Add('VideoCodec=h264');
    if S.VideoContainer = vctMKV then L.Add('VideoContainer=mkv') else L.Add('VideoContainer=mp4');
    L.Add('VideoFps=' + IntToStr(EnsureRange(S.VideoFps, 1, 30)));
    L.Add('VideoBitrateKbps=' + IntToStr(EnsureRange(S.VideoBitrateKbps, 500, 40000)));
    L.Add('VideoAudioEnabled=' + Bool01(S.VideoAudioEnabled));
    L.Add('VideoMaxSeconds=' + IntToStr(EnsureRange(S.VideoMaxSeconds, 1, 3600)));
    L.Add('PaintFEExe=' + S.PaintFEExe);
    L.Add('ShotcutExe=' + S.ShotcutExe);
    case S.ThemeOpt of
      tmLight: L.Add('ThemeOpt=light');
      tmDark: L.Add('ThemeOpt=dark');
    else
      L.Add('ThemeOpt=system');
    end;
    L.SaveToFile(SnapSettingsPath);
  finally
    L.Free;
  end;
end;

{ ---- monitors & capture ---- }

procedure SnapEnableDPIAwareness;
type
  TSetProcessDpiAwarenessContextFn = function(Value: THandle): BOOL; stdcall;
  TSetProcessDpiAwarenessFn = function(Value: Integer): HResult; stdcall;
  TSetProcessDPIAwareFn = function: BOOL; stdcall;
var
  User32, Shcore: HMODULE;
  P: Pointer;
begin
  // Per-monitor v2 keeps GDI, DXGI Desktop Duplication, window coordinates and
  // captured pixels in the same physical coordinate space on HiDPI setups.
  User32 := GetModuleHandleW('user32.dll');
  if User32 <> 0 then
    begin
      P := GetProcAddress(User32, 'SetProcessDpiAwarenessContext');
      if Assigned(P) then
        if TSetProcessDpiAwarenessContextFn(P)(THandle(-4)) then Exit;
    end;
  Shcore := LoadLibraryW('shcore.dll');
  if Shcore <> 0 then
    begin
      P := GetProcAddress(Shcore, 'SetProcessDpiAwareness');
      if Assigned(P) then
        if TSetProcessDpiAwarenessFn(P)(2) >= 0 then
          begin
            FreeLibrary(Shcore);
            Exit;
          end;
      FreeLibrary(Shcore);
    end;
  if User32 <> 0 then
    begin
      P := GetProcAddress(User32, 'SetProcessDPIAware');
      if Assigned(P) then
          TSetProcessDPIAwareFn(P)();
    end;
end;


function SnapVirtualScreen: Windows.TRect;
begin
  Result.Left := GetSystemMetrics(SM_XVIRTUALSCREEN);
  Result.Top := GetSystemMetrics(SM_YVIRTUALSCREEN);
  Result.Right := Result.Left + GetSystemMetrics(SM_CXVIRTUALSCREEN);
  Result.Bottom := Result.Top + GetSystemMetrics(SM_CYVIRTUALSCREEN);
end;

function SnapMonitorCount: Integer;
begin
  Result := GetSystemMetrics(SM_CMONITORS);
  if Result < 1 then Result := 1;
end;

function MonEnumProc(hMonitor: HMONITOR; hdcMonitor: HDC;
  lprcMonitor: PWinRect; dwData: LPARAM): BOOL; stdcall;
begin
  Result := True;
  if GMonFound then
    begin
      Result := False;
      Exit;
    end;
  if GMonIndex = 0 then
    begin
      GMonRect := lprcMonitor^;
      GMonFound := True;
      Result := False;
      Exit;
    end;
  Dec(GMonIndex);
end;

function SnapMonitorRect(Index: Integer): Windows.TRect;
begin
  FillChar(Result, SizeOf(Result), 0);
  GMonIndex := Index;
  GMonFound := False;
  FillChar(GMonRect, SizeOf(GMonRect), 0);
  if not Assigned(GEnumMonitors) then Exit; GEnumMonitors(0, nil, @MonEnumProc, 0);
  if GMonFound then
      Result := GMonRect
  else
      Result := SnapVirtualScreen;
end;

function SnapMonitorIsPrimary(Index: Integer): Boolean;
var
  R: Windows.TRect;
begin
  Result := False;
  if Index = 0 then Exit(True);
  R := SnapMonitorRect(Index);
  Result := (R.Left = 0) and (R.Top = 0);
end;

function SnapCaptureRect(const R: Windows.TRect): TMRaster;
var
  W, H: Integer;
  ScreenDC, MemDC: HDC;
  BI: BITMAPINFO;
  Bits: Pointer;
  BMP: HBITMAP;
  Old: HGDIOBJ;
  Mem: Pointer;
  P: PCardinal;
  I, N: Integer;
begin
  Result := nil;
  W := R.Right - R.Left;
  H := R.Bottom - R.Top;
  if (W <= 0) or (H <= 0) then Exit;
  ScreenDC := GetDC(0);
  if ScreenDC = 0 then Exit;
  MemDC := CreateCompatibleDC(ScreenDC);
  if MemDC = 0 then
    begin
      ReleaseDC(0, ScreenDC);
      Exit;
    end;
  FillChar(BI, SizeOf(BI), 0);
  BI.bmiHeader.biSize := SizeOf(BITMAPINFOHEADER);
  BI.bmiHeader.biWidth := W;
  BI.bmiHeader.biHeight := -H;   // top-down rows, same order as TMRaster
  BI.bmiHeader.biPlanes := 1;
  BI.bmiHeader.biBitCount := 32;
  BI.bmiHeader.biCompression := BI_RGB;
  Bits := nil;
  BMP := CreateDIBSection(MemDC, BI, DIB_RGB_COLORS, Bits, 0, 0);
  if (BMP = 0) or (Bits = nil) then
    begin
      DeleteDC(MemDC);
      ReleaseDC(0, ScreenDC);
      Exit;
    end;
  Old := SelectObject(MemDC, BMP);
  BitBlt(MemDC, 0, 0, W, H, ScreenDC, R.Left, R.Top, SRCCOPY or SNAP_CAPTUREBLT);
  GdiFlush;

  // copy while the DIB section is still alive: DeleteObject frees its pixels
  GetMem(Mem, W * H * 4);
  Move(Bits^, Mem^, W * H * 4);

  SelectObject(MemDC, Old);
  DeleteObject(BMP);
  DeleteDC(MemDC);
  ReleaseDC(0, ScreenDC);

  // BitBlt leaves the alpha byte undefined (usually 0); make the capture opaque.
  P := PCardinal(Mem);
  N := W * H;
  for I := 0 to N - 1 do
    begin
      P^ := P^ or $FF000000;
      Inc(P);
    end;

  Result := TMRaster.Create;
  Result.SetWorkMemory(True, Mem, W, H);
end;

function SnapCaptureFullScreen: TMRaster;
begin
  Result := SnapCaptureRect(SnapVirtualScreen);
end;

function SnapCaptureMonitor(Index: Integer): TMRaster;
begin
  Result := SnapCaptureRect(SnapMonitorRect(Index));
end;

procedure SnapNormalizeAlpha(R: TMRaster);
var
  X, Y: Integer;
  L: PCardinal;
begin
  if R = nil then Exit;
  for Y := 0 to R.Height - 1 do
    begin
      L := PCardinal(R.ScanLine[Y]);
      for X := 0 to R.Width - 1 do
          L[X] := L[X] or $FF000000;
    end;
end;

{ ---- clipboard ---- }

function SnapSetClipboardImage(R: TMRaster): Boolean;
var
  W, H, Y: Integer;
  Size: NativeUInt;
  HMem: THANDLE;
  P: PByte;
  Hdr: PBitmapInfoHeader;
  Src: PCardinal;
  Dst: PCardinal;
  I: Integer;
begin
  Result := False;
  if (R = nil) or (R.Width <= 0) or (R.Height <= 0) then Exit;
  W := R.Width; H := R.Height;
  Size := SizeOf(BITMAPINFOHEADER) + NativeUInt(W) * NativeUInt(H) * 4;
  if not OpenClipboard(0) then Exit;
  try
    EmptyClipboard;
    HMem := GlobalAlloc(GMEM_MOVEABLE, Size);
    if HMem = 0 then Exit;
    P := PByte(GlobalLock(HMem));
    if P = nil then
      begin
        GlobalFree(HMem);
        Exit;
      end;
    try
      FillChar(P^, SizeOf(BITMAPINFOHEADER), 0);
      Hdr := PBitmapInfoHeader(P);
      Hdr^.biSize := SizeOf(BITMAPINFOHEADER);
      Hdr^.biWidth := W;
      Hdr^.biHeight := H;          // bottom-up: maximum compatibility
      Hdr^.biPlanes := 1;
      Hdr^.biBitCount := 32;
      Hdr^.biCompression := BI_RGB;
      Hdr^.biSizeImage := W * H * 4;
      Inc(P, SizeOf(BITMAPINFOHEADER));
      Dst := PCardinal(P);
      for Y := H - 1 downto 0 do
        begin
          Src := PCardinal(R.ScanLine[Y]);
          for I := 0 to W - 1 do
            begin
              Dst^ := Src[I] or $FF000000;
              Inc(Dst);
            end;
        end;
      Result := SetClipboardData(CF_DIB, HMem) <> 0;
      if Result then
          HMem := 0;   // clipboard owns it now
    finally
      GlobalUnlock(HMem);
      if HMem <> 0 then GlobalFree(HMem);
    end;
  finally
    CloseClipboard;
  end;
end;

{ ---- saving ---- }

function SnapSaveRaster(R: TMRaster; const Path: string; Format: TSnapSaveFormat;
  Quality: Integer): Boolean;
var
  Dir, Ext: string;
begin
  Result := False;
  if R = nil then Exit;
  Dir := ExtractFileDir(Path);
  SnapEnsureDir(Dir);
  Ext := LowerCase(ExtractFileExt(Path));
  if Ext = '' then
    begin
      // caller passed a bare path: add the extension for the chosen format
      Result := SnapSaveRaster(R, Path + SnapFormatExt(Format), Format, Quality);
      Exit;
    end;
  try
    if (Ext = '.jpg') or (Ext = '.jpeg') then
      begin
        SnapNormalizeAlpha(R);
        R.SaveToJpegYCbCrFile(Path, TJpegQuality(EnsureRange(Quality, 40, 100)));
      end
    else if Ext = '.webp' then
      begin
        SnapNormalizeAlpha(R);
        R.SaveToWebPFile(Path);
      end
    else
      begin
        SnapNormalizeAlpha(R);
        R.SaveToPNGFile(Path);
      end;
    Result := FileExists(Path);
  except
    Result := False;
  end;
end;

function SnapRasterPngBase64(R: TMRaster): string;
var
  MS: TMemoryStream;
begin
  Result := '';
  if R = nil then Exit;
  MS := TMemoryStream.Create;
  try
    try
      R.SaveToPNGStream(MS);
      if MS.Size > 0 then
          Result := Base64OfBuf(PByte(MS.Memory), MS.Size);
    except
      Result := '';
    end;
  finally
    MS.Free;
  end;
end;

function SnapDefaultCaptureName(F: TSnapSaveFormat): string;
begin
  Result := FormatDateTime('yyyymmdd_hhnnss', Now) + '_' +
    IntToHex(Random($FFFF), 4);
end;

{ ---- history ---- }

function HistoryIndexPath: string;
begin
  Result := IncludeTrailingPathDelimiter(SnapHistoryDir) + 'index.tsv';
end;

function EncodeField(const S: string): string;
begin
  Result := StringReplace(S, #9, ' ', [rfReplaceAll]);
  Result := StringReplace(Result, #13, ' ', [rfReplaceAll]);
  Result := StringReplace(Result, #10, ' ', [rfReplaceAll]);
end;

function SnapHistoryListUnlocked: TSnapHistoryArray;
var
  L: TStringList;
  I, N: Integer;
  Parts: TStringArray;
  Item: TSnapHistoryItem;
begin
  Result := nil;
  if not FileExists(HistoryIndexPath) then Exit;
  L := TStringList.Create;
  try
    try
      L.LoadFromFile(HistoryIndexPath);
      for I := 0 to L.Count - 1 do
        begin
          Parts := L[I].Split([#9]);
          if Length(Parts) < 6 then Continue;
          Item.Id := Parts[0];
          Item.FileName := Parts[1];
          Item.Created := Parts[2];
          Item.Width := StrToIntDef(Parts[3], 0);
          Item.Height := StrToIntDef(Parts[4], 0);
          Item.Source := Parts[5];
          if Length(Parts) >= 7 then
              Item.Bytes := StrToInt64Def(Parts[6], 0)
          else
              Item.Bytes := FileSizeOf(IncludeTrailingPathDelimiter(SnapHistoryDir) + Item.FileName);
          Item.FullPath := IncludeTrailingPathDelimiter(SnapHistoryDir) + Item.FileName;
          if not FileExists(Item.FullPath) then Continue;
          N := Length(Result);
          SetLength(Result, N + 1);
          Result[N] := Item;
        end;
    except
    end;
  finally
    L.Free;
  end;
end;

procedure SaveHistoryIndex(const Items: TSnapHistoryArray);
var
  L: TStringList;
  I: Integer;
begin
  L := TStringList.Create;
  try
    for I := 0 to High(Items) do
      L.Add(EncodeField(Items[I].Id) + #9 + EncodeField(Items[I].FileName) + #9 +
        EncodeField(Items[I].Created) + #9 + IntToStr(Items[I].Width) + #9 +
        IntToStr(Items[I].Height) + #9 + EncodeField(Items[I].Source) + #9 +
        IntToStr(Items[I].Bytes));
    L.SaveToFile(HistoryIndexPath);
  finally
    L.Free;
  end;
end;

function SnapHistoryList: TSnapHistoryArray;
begin
  EnsureHistoryLock;
  EnterCriticalSection(HistoryLock);
  try
    Result := SnapHistoryListUnlocked;
  finally
    LeaveCriticalSection(HistoryLock);
  end;
end;

function SnapHistoryAdd(R: TMRaster; const Source: string;
  out Item: TSnapHistoryItem; Limit: Integer): Boolean;
var
  Items: TSnapHistoryArray;
  I, N: Integer;
  Id, FileName, Path: string;
begin
  Result := False;
  Item.Id := ''; Item.FileName := ''; Item.FullPath := ''; Item.Created := '';
  Item.Width := 0; Item.Height := 0; Item.Source := ''; Item.Bytes := 0;
  if (R = nil) or (R.Width <= 0) or (R.Height <= 0) then Exit;
  EnsureHistoryLock;
  SnapEnsureDir(SnapHistoryDir);
  Id := 'ZSnap_' + SnapDefaultCaptureName(sfPNG);
  FileName := Id + '.png';
  Path := IncludeTrailingPathDelimiter(SnapHistoryDir) + FileName;
  if not SnapSaveRaster(R, Path, sfPNG, 100) then Exit;
  Item.Id := Id;
  Item.FileName := FileName;
  Item.FullPath := Path;
  Item.Created := FormatDateTime('yyyy-mm-dd hh:nn:ss', Now);
  Item.Width := R.Width;
  Item.Height := R.Height;
  Item.Source := Source;
  Item.Bytes := FileSizeOf(Path);

  EnterCriticalSection(HistoryLock);
  try
    Items := SnapHistoryListUnlocked;
    N := Length(Items);
    SetLength(Items, N + 1);
    for I := N downto 1 do
        Items[I] := Items[I - 1];
    Items[0] := Item;
    if Limit < 10 then Limit := 10;
    if Length(Items) > Limit then
      begin
        for I := Limit to High(Items) do
          begin
            if FileExists(Items[I].FullPath) then
                DeleteFile(Items[I].FullPath);
          end;
        SetLength(Items, Limit);
      end;
    SaveHistoryIndex(Items);
    Result := True;
  finally
    LeaveCriticalSection(HistoryLock);
  end;
end;

function SnapHistoryReplace(const Id: string; R: TMRaster;
  out Item: TSnapHistoryItem): Boolean;
var
  Items: TSnapHistoryArray;
  I: Integer;
  TmpPath: string;
begin
  Result := False;
  Item.Id := ''; Item.FileName := ''; Item.FullPath := ''; Item.Created := '';
  Item.Width := 0; Item.Height := 0; Item.Source := ''; Item.Bytes := 0;
  if (R = nil) or (R.Width <= 0) or (R.Height <= 0) or (Id = '') then Exit;
  EnsureHistoryLock;
  EnterCriticalSection(HistoryLock);
  try
    Items := SnapHistoryListUnlocked;
    for I := 0 to High(Items) do
      if Items[I].Id = Id then
        begin
          TmpPath := Items[I].FullPath + '.edit.tmp';
          if not SnapSaveRaster(R, TmpPath, sfPNG, 100) then Exit;
          if FileExists(Items[I].FullPath) then DeleteFile(Items[I].FullPath);
          if not RenameFile(TmpPath, Items[I].FullPath) then
            begin
              DeleteFile(TmpPath);
              Exit;
            end;
          Items[I].Width := R.Width;
          Items[I].Height := R.Height;
          Items[I].Bytes := FileSizeOf(Items[I].FullPath);
          Items[I].Created := FormatDateTime('yyyy-mm-dd hh:nn:ss', Now);
          SaveHistoryIndex(Items);
          Item := Items[I];
          Result := True;
          Exit;
        end;
  finally
    LeaveCriticalSection(HistoryLock);
  end;
end;

function SnapHistoryLoad(const Item: TSnapHistoryItem): TMRaster;
begin
  Result := nil;
  if (Item.FullPath = '') or (not FileExists(Item.FullPath)) then Exit;
  try
    Result := TMRaster.Create;
    Result.LoadFromFile(Item.FullPath);
    if (Result.Width <= 0) or (Result.Height <= 0) then
        FreeAndNil(Result);
  except
    FreeAndNil(Result);
  end;
end;

procedure SnapHistoryDelete(const Id: string);
var
  Items: TSnapHistoryArray;
  I, N: Integer;
begin
  EnsureHistoryLock;
  EnterCriticalSection(HistoryLock);
  try
    Items := SnapHistoryListUnlocked;
    N := 0;
    for I := 0 to High(Items) do
      begin
        if Items[I].Id = Id then
          begin
            if FileExists(Items[I].FullPath) then
                DeleteFile(Items[I].FullPath);
          end
        else
          begin
            Items[N] := Items[I];
            Inc(N);
          end;
      end;
    SetLength(Items, N);
    SaveHistoryIndex(Items);
  finally
    LeaveCriticalSection(HistoryLock);
  end;
end;

procedure SnapHistoryClear;
var
  Items: TSnapHistoryArray;
  I: Integer;
begin
  EnsureHistoryLock;
  EnterCriticalSection(HistoryLock);
  try
    Items := SnapHistoryListUnlocked;
    for I := 0 to High(Items) do
        if FileExists(Items[I].FullPath) then DeleteFile(Items[I].FullPath);
    SetLength(Items, 0);
    SaveHistoryIndex(Items);
  finally
    LeaveCriticalSection(HistoryLock);
  end;
end;

function SnapThumb(R: TMRaster; MaxW, MaxH: Integer): TMRaster;
var
  S: Double;
begin
  Result := nil;
  if (R = nil) or (R.Width <= 0) or (R.Height <= 0) then Exit;
  S := Min(MaxW / R.Width, MaxH / R.Height);
  if S <= 0 then S := 0.01;
  try
    Result := R.FitScaleAsNew(Max(Round(R.Width * S), 1), Max(Round(R.Height * S), 1));
  except
    Result := nil;
  end;
end;

initialization
  GEnumMonitors := TSnapEnumDisplayMonitorsFn(GetProcAddress(GetModuleHandle('user32.dll'), 'EnumDisplayMonitors'));
  EnsureHistoryLock;
finalization
  if HistoryLockReady then
    begin
      DoneCriticalSection(HistoryLock);
      HistoryLockReady := False;
    end;
end.
