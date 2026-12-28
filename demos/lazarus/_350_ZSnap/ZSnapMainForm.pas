unit ZSnapMainForm;

{
  Z-Snap hub window: borderless custom-chrome window fully painted by
  Z.DrawEngine (via TDrawEngineLCLImage on the Surface TImage declared in
  ZSnapMainForm.lfm). Pages: capture history, settings, MCP service, about.
  Also owns the tray icon, global hotkey, capture overlay launcher and the
  MCP HTTP server lifecycle.
}

{$IFDEF FPC}{$MODE DELPHI}{$H+}{$ENDIF}

interface

uses
  SysUtils, Classes, Math, Types, Controls, Forms, Graphics, ExtCtrls, Menus,
  Dialogs, Registry, Clipbrd, Windows, ShellAPI,
  Z.Core, Z.Geometry2D, Z.MemoryRaster, Z.DrawEngine, Z.DrawEngine.LCL.Image,
  Z.Snap.Types, Z.Snap.Core, Z.Snap.GDIText, Z.Snap.UI, Z.Snap.MCP,
  Z.Snap.Anim, Z.Snap.Video, ZSnapVideoEditForm, ZSnapOverlayForm, ZSnapPinForm, ZSnapRecForm,
  PaintFE.Editor.Host, Shotcut.Video.Host;

const
  WM_ZNAP_MCP_CAPTURE = WM_USER + 77;
  ZSNAP_MOD_NOREPEAT = $4000;
  { Z-Studio 2.15 Flux Workbench shell metrics. }
  C_UI_W = 1220;
  C_UI_H = 780;
  C_TOPBAR_H = 64;
  C_SIDE_W = 76;               // 76px icon rail
  C_STATUS_H = 28;
  C_CONTENT_X = 100;           // 76 rail + 24 gutter
  C_CONTENT_W = 1096;          // 1220 - 100 - 24
  C_GRID_Y = 152;              // first content row below 64px bar + heading
  C_LIST_W = 372;
  C_ROW_H = 62;
  C_LIST_H = C_UI_H - C_STATUS_H - 24 - C_GRID_Y; // 576
  C_LIST_TOP = C_GRID_Y + 54;
  C_LIST_VIEW_H = C_LIST_H - 62;
  C_HERO_X = C_CONTENT_X + C_LIST_W + 16;
  C_HERO_W = C_CONTENT_W - C_LIST_W - 16;

  CMD_NAV_BASE = 100;          // + page index (0..3)
  CMD_CAPTURE = 110;
  CMD_EMPTY_CAPTURE = 113;
  CMD_CLEAR_HISTORY = 112;
  CMD_ITEM_COPY = 120;
  CMD_ITEM_SAVE = 121;
  CMD_ITEM_PIN = 122;
  CMD_ITEM_DELETE = 123;
  CMD_ITEM_FOLDER = 124;
  CMD_ITEM_EDIT = 125;
  CMD_THEME_TOGGLE = 130;
  CMD_MIN = 131;
  CMD_CLOSE = 132;
  CMD_HOTKEY_BASE = 140;       // + index (0..3)
  CMD_HOTKEY_CYCLE = 146;
  CMD_FORMAT_BASE = 150;       // + format index
  CMD_THEME_BASE = 160;        // + theme option index
  CMD_AUTOSAVE = 170;
  CMD_AUTOCOPY = 171;
  CMD_HIST_MINUS = 172;
  CMD_HIST_PLUS = 173;
  CMD_SAVEDIR_CHANGE = 180;
  CMD_OPEN_SAVEDIR = 181;
  CMD_DATADIR = 182;
  CMD_MCP_COPY_HTTP = 190;
  CMD_MCP_COPY_STDIO = 191;
  CMD_MCP_TOGGLE = 192;
  CMD_GIF_FPS_BASE = 210;      // + index (0..3)
  CMD_GIF_COLOR_BASE = 220;    // + index (0..2)
  CMD_GIF_BACKEND_BASE = 230;  // + index (0..2)
  CMD_VID_FPS_BASE = 240;      // + index (0..3)
  CMD_VID_BITRATE_BASE = 244;  // + index (0..4)
  CMD_VID_CODEC_BASE = 250;    // + index (0..1)
  CMD_VID_CONTAINER_BASE = 253;// + index (0..1)
  CMD_VID_AUDIO = 260;
  CMD_PAINTFE_CHOOSE = 261;
  CMD_PAINTFE_AUTO = 262;
  CMD_SHOTCUT_CHOOSE = 263;
  CMD_SHOTCUT_AUTO = 264;
  CMD_ABOUT_GITHUB = 270;
  CMD_ABOUT_GITEE = 271;
  C_UI_GAP = 12;
  C_CARD_R = 16;
  C_SETTINGS_SCROLL_MAX = 760;
  CMD_ITEM_BASE = 1000;

type
  TZSnapMainForm = class(TForm)
    Surface: TImage;
    TrayIcon: TTrayIcon;
    TrayMenu: TPopupMenu;
    MiCapture: TMenuItem;
    MiOpen: TMenuItem;
    MiSep: TMenuItem;
    MiExit: TMenuItem;
    ToastTimer: TTimer;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure SurfaceMouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure SurfaceMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure SurfaceMouseUp(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure SurfaceDblClick(Sender: TObject);
    procedure SurfaceMouseWheel(Sender: TObject; Shift: TShiftState;
      WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
    procedure ToastTimerTimer(Sender: TObject);
    procedure TrayIconClick(Sender: TObject);
    procedure MiCaptureClick(Sender: TObject);
    procedure MiOpenClick(Sender: TObject);
    procedure MiExitClick(Sender: TObject);
  private
    FPresenter: TDrawEngineLCLImage;
    FText: TGDITextRenderer;
    FPal: TZSPalette;
    FThemeDark: Boolean;
    FSettings: TSnapSettings;
    FPage: Integer;
    FSelected: Integer;
    FItems: TSnapHistoryArray;
    FThumbs: array of TMRaster;
    FPreview: TMRaster;
    FScrollY, FMaxScroll, FSettingsScroll: Integer;
    FHoverCmd, FPressCmd: Integer;
    FHot: array of record
      Cmd: Integer;
      R: TRectF;
    end;
    FHotCount: Integer;
    FHotCap: Integer;
    FInCapture: Boolean;
    FReallyExit: Boolean;
    FHotkeyOK: Boolean;
    FHotkeyLabel: string;
    FToastText: string;
    FToastUntil: QWord;
    FMCPCore: TZSnapMCPCore;
    FMCPServer: TZSnapMCPHttpServer;
    FMCPRunning: Boolean;
    FMCPError: string;
    FSingleTimer: TTimer;
    FEditTimer: TTimer;
    FEditHost: TPaintFEEditorHost;
    FEditOriginal: TMRaster;
    FEditHistoryId: string;
    FEditInput: string;
    FEditOutput: string;
    FEditMeta: string;
    FEditWasHidden: Boolean;
    procedure EditTimerTimer(Sender: TObject);
    procedure InstanceTimerTimer(Sender: TObject);
    procedure AddHot(Cmd: Integer; X, Y, W, H: Double);
    procedure AddHotR(Cmd: Integer; const R: TRectF);
    function HitTest(X, Y: Integer): Integer;
    function Hover(Cmd: Integer): Boolean;
    procedure Btn(D: TDrawEngine; Cmd: Integer; X, Y, W, H: Double;
      const Cap: string; Style: Integer = 1; Icon: TZSIcon = icNone);
    procedure SegBtn(D: TDrawEngine; Cmd: Integer; X, Y, W, H: Double;
      const Cap: string; Active: Boolean; Size: Double = 12.0);
    procedure Toggle(D: TDrawEngine; Cmd: Integer; X, Y: Double; On: Boolean);
    procedure PaintAll;
    procedure PaintTopBar(D: TDrawEngine);
    procedure PaintSidebar(D: TDrawEngine);
    procedure PaintStatusBar(D: TDrawEngine);
    procedure PaintHistory(D: TDrawEngine);
    procedure PaintSettings(D: TDrawEngine);
    procedure PaintMCP(D: TDrawEngine);
    procedure PaintAbout(D: TDrawEngine);
    procedure PaintToast(D: TDrawEngine);
    procedure DrawHeading(D: TDrawEngine; const Title, Sub: string);
    procedure RefreshHistory(ResetSel: Boolean);
    procedure EnsureThumbs;
    procedure ClampScroll;
    procedure FreeThumbs;
    procedure UpdatePreview;
    procedure SelectItem(Idx: Integer);
    procedure NavTo(P: Integer);
    procedure ShowToast(const S: string);
    procedure ExecuteCmd(Cmd: Integer);
    procedure DoCaptureAction;
    procedure DoHistoryCopy(Idx: Integer);
    procedure DoHistoryEdit(Idx: Integer);
    function ResolvePaintFEExe: string;
    procedure ChoosePaintFEExe;
    procedure ChooseShotcutExe;
    procedure StartPaintFEEdit(R: TMRaster; const ForHistoryId: string;
      ARestoreMain: Boolean);
    procedure FinishPaintFEEdit(const Res: TPaintFEReturnResult);
    procedure FallbackOriginalAfterEdit;
    procedure CleanupEditFiles;
    procedure DoHistorySave(Idx: Integer);
    procedure DoHistoryPin(Idx: Integer);
    procedure DoHistoryDelete(Idx: Integer);
    procedure DoClearHistory;
    procedure ChooseSaveDir;
    procedure ApplyTheme;
    function ResolveDark: Boolean;
    procedure RegisterSnapHotkey;
    procedure CycleHotkey;
    procedure StartMCP;
    procedure StopMCP;
    procedure CopyMcpHttpConfig;
    procedure CopyMcpStdioConfig;
    function SaveRasterToDir(R: TMRaster): string;
    function RunOverlay(out Kind: TSnapResultKind;
      out AnimRect: Windows.TRect): TMRaster;
    procedure DoAnimCapture(const AnimRect: Windows.TRect; ARestoreMain: Boolean);
    procedure DoVideoCapture(const AnimRect: Windows.TRect; ARestoreMain: Boolean);
  public
    procedure Repaint;
    procedure HandleMCPCaptureRequest;
  protected
    procedure WndProc(var Msg: TMessage); override;
  end;

var
  GSnapMainHwnd: HWND = 0;
  GMCPCapEvent: THandle = 0;
  GMCPCapResult: TMRaster = nil;

{ Single-instance guard for GUI mode. Returns True when this process is the
  primary instance. If another GUI instance already owns the per-session
  mutex, signals its activation event and returns False so the caller exits. }
function ZSnapSingleInstanceCheck: Boolean;

implementation

{$R *.lfm}

function AbbrevPath(const P: string): string;
var
  Home, Roam: string;
begin
  Result := P;
  Home := ExcludeTrailingPathDelimiter(SysUtils.GetEnvironmentVariable('USERPROFILE'));
  Roam := ExcludeTrailingPathDelimiter(SysUtils.GetEnvironmentVariable('APPDATA'));
  if (Roam <> '') and (Pos(LowerCase(Roam), LowerCase(Result)) = 1) then
    Result := '%APPDATA%' + Copy(Result, Length(Roam) + 1, MaxInt)
  else if (Home <> '') and (Pos(LowerCase(Home), LowerCase(Result)) = 1) then
    Result := '%USERPROFILE%' + Copy(Result, Length(Home) + 1, MaxInt);
end;

const
  Hover_None = 0;
  GifFpsTable: array[0..3] of Integer = (8,12,15,20);
  VideoFpsTable: array[0..3] of Integer = (10,15,20,30);
  VideoBitrateTable: array[0..4] of Integer = (2000,5000,8000,12000,20000);
  GifColorTable: array[0..2] of Integer = (64,128,256);
  GifBackendCaps: array[0..2] of string = ('自动', 'DXGI 桌面复制', 'GDI 兼容');
  C_INSTANCE_MUTEX_NAME = 'Local\Z-Snap.SingleInstance.7C4E2D51-9B3A-4F0E-9E4D-5A1C2B7D6E30';
  C_INSTANCE_EVENT_NAME = 'Local\Z-Snap.Activate.7C4E2D51-9B3A-4F0E-9E4D-5A1C2B7D6E30';

var
  GInstanceMutex: THandle = 0;
  GInstanceEvent: THandle = 0;

function ZSnapSingleInstanceCheck: Boolean;
var
  H: THandle;
begin
  GInstanceMutex := CreateMutexW(nil, False, PWideChar(WideString(C_INSTANCE_MUTEX_NAME)));
  if (GInstanceMutex <> 0) and (GetLastError = ERROR_ALREADY_EXISTS) then
    begin
      H := OpenEventW(EVENT_MODIFY_STATE, False, PWideChar(WideString(C_INSTANCE_EVENT_NAME)));
      if H <> 0 then
        begin
          SetEvent(H);
          CloseHandle(H);
        end;
      CloseHandle(GInstanceMutex);
      GInstanceMutex := 0;
      Result := False;
      Exit;
    end;
  GInstanceEvent := CreateEventW(nil, False, False, PWideChar(WideString(C_INSTANCE_EVENT_NAME)));
  Result := True;
end;

function IfThenStr(B: Boolean; const AT, AF: string): string;
begin
  if B then Result := AT else Result := AF;
end;

function DwmSetWindowAttribute(hwnd: HWND; dwAttribute: DWORD;
  pvAttribute: Pointer; cbAttribute: DWORD): HRESULT; stdcall;
  external 'dwmapi.dll' name 'DwmSetWindowAttribute';

function ResolveThemePrefersDark: Boolean;
var
  Reg: TRegistry;
  V: Integer;
begin
  Result := False;
  Reg := TRegistry.Create;
  try
    Reg.RootKey := HKEY_CURRENT_USER;
    if Reg.OpenKeyReadOnly('Software\Microsoft\Windows\CurrentVersion\Themes\Personalize') then
      begin
        V := Reg.ReadInteger('AppsUseLightTheme');
        Result := (V = 0);
        Reg.CloseKey;
      end;
  except
    Result := False;
  end;
  Reg.Free;
end;

function FormatItemTime(const S: string): string;
begin
  if Length(S) >= 16 then
      Result := Copy(S, 6, 5) + ' ' + Copy(S, 12, 5)
  else
      Result := S;
end;

function ItemIsMCP(const It: TSnapHistoryItem): Boolean;
begin
  Result := (Pos('mcp', LowerCase(It.Source)) = 1);
end;

function FormatForExt(const Fn: string): TSnapSaveFormat;
var
  E: string;
begin
  E := LowerCase(ExtractFileExt(Fn));
  if (E = '.jpg') or (E = '.jpeg') then Result := sfJPEG
  else if E = '.webp' then Result := sfWebP
  else Result := sfPNG;
end;

function MCPRegionBridge: TMRaster;
begin
  Result := nil;
  if GSnapMainHwnd = 0 then Exit;
  GMCPCapResult := nil;
  if GMCPCapEvent = 0 then
      GMCPCapEvent := CreateEvent(nil, True, False, nil);
  if GMCPCapEvent = 0 then Exit;
  ResetEvent(GMCPCapEvent);
  PostMessage(GSnapMainHwnd, WM_ZNAP_MCP_CAPTURE, 0, 0);
  if WaitForSingleObject(GMCPCapEvent, 180000) = WAIT_OBJECT_0 then
    begin
      Result := GMCPCapResult;
      GMCPCapResult := nil;
    end;
end;

// ---------------------------------------------------------------- lifecycle

procedure TZSnapMainForm.FormCreate(Sender: TObject);
begin
  Randomize;
  DoubleBuffered := True;
  FSettings := SnapSettingsLoad;
  FPage := 0;
  FSelected := -1;
  FScrollY := 0;
  FSettingsScroll := 0;
  FMaxScroll := 0;
  FHoverCmd := 0;
  FPressCmd := 0;
  FInCapture := False;
  FReallyExit := False;
  FHotkeyOK := False;
  FHotkeyLabel := '';
  FToastText := '';
  FToastUntil := 0;
  FMCPRunning := False;
  FMCPError := '';
  FMCPCore := nil;
  FMCPServer := nil;
  FSingleTimer := nil;
  FEditTimer := nil;
  FEditHost := nil;
  FEditOriginal := nil;
  FEditHistoryId := '';
  FEditInput := '';
  FEditOutput := '';
  FEditMeta := '';
  FEditWasHidden := False;

  FText := TGDITextRenderer.Create('Microsoft YaHei UI');
  FPresenter := TDrawEngineLCLImage.Create(Surface);
  ApplyTheme;
  RefreshHistory(True);

  // tray icon (use the shipped zsnap.ico when it sits next to the executable)
  try
    if FileExists(ExtractFilePath(ParamStr(0)) + 'zsnap.ico') then
        Application.Icon.LoadFromFile(ExtractFilePath(ParamStr(0)) + 'zsnap.ico');
    if Application.Icon <> nil then
      TrayIcon.Icon.Assign(Application.Icon);
    TrayIcon.Hint := 'Z-Snap 截图';
    TrayIcon.Visible := True;
  except
    on E: Exception do ;
  end;

  RegisterSnapHotkey;
  StartMCP;
  GSnapMainHwnd := Handle;
  FSingleTimer := TTimer.Create(Self);
  FSingleTimer.Interval := 200;
  FSingleTimer.OnTimer := InstanceTimerTimer;
  FSingleTimer.Enabled := True;
  FEditTimer := TTimer.Create(Self);
  FEditTimer.Interval := 250;
  FEditTimer.OnTimer := EditTimerTimer;
  FEditTimer.Enabled := False;
end;

procedure TZSnapMainForm.FormDestroy(Sender: TObject);
begin
  if FEditTimer <> nil then
    begin
      FEditTimer.Enabled := False;
      FreeAndNil(FEditTimer);
    end;
  if FEditHost <> nil then FreeAndNil(FEditHost);
  if FEditOriginal <> nil then FreeAndNil(FEditOriginal);
  if FSingleTimer <> nil then
    begin
      FSingleTimer.Enabled := False;
      FreeAndNil(FSingleTimer);
    end;
  if GInstanceEvent <> 0 then
    begin
      CloseHandle(GInstanceEvent);
      GInstanceEvent := 0;
    end;
  if GInstanceMutex <> 0 then
    begin
      CloseHandle(GInstanceMutex);
      GInstanceMutex := 0;
    end;
  UnregisterHotKey(Handle, 1);
  GSnapMainHwnd := 0;
  StopMCP;
  if FMCPCore <> nil then FreeAndNil(FMCPCore);
  FreeThumbs;
  if FPreview <> nil then FreeAndNil(FPreview);
  if FPresenter <> nil then FreeAndNil(FPresenter);
  if FText <> nil then FreeAndNil(FText);
end;

procedure TZSnapMainForm.FormShow(Sender: TObject);
var
  Pref: Integer;
begin
  Pref := 2; // DWMWCP_ROUND
  try
    DwmSetWindowAttribute(Handle, 33, @Pref, SizeOf(Pref));
  except
  end;
  Repaint;
end;

procedure TZSnapMainForm.InstanceTimerTimer(Sender: TObject);
begin
  if (GInstanceEvent = 0) or (WaitForSingleObject(GInstanceEvent, 0) <> WAIT_OBJECT_0) then
    Exit;
  if not Visible then Show;
  if WindowState = wsMinimized then WindowState := wsNormal;
  Application.Restore;
  BringWindowToTop(Handle);
  SetForegroundWindow(Handle);
  Repaint;
end;

procedure TZSnapMainForm.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  if not FReallyExit then
    begin
      CanClose := False;
      Hide;
    end;
end;

procedure TZSnapMainForm.WndProc(var Msg: TMessage);
begin
  if Msg.Msg = WM_HOTKEY then
    begin
      if (Msg.WParam = 1) and (not FInCapture) then
        begin
          DoCaptureAction;
          Exit;
        end;
    end
  else if Msg.Msg = WM_ZNAP_MCP_CAPTURE then
    begin
      HandleMCPCaptureRequest;
      Exit;
    end;
  inherited WndProc(Msg);
end;

// ---------------------------------------------------------------- helpers

procedure TZSnapMainForm.ApplyTheme;
begin
  FThemeDark := ResolveDark;
  FPal := ZSPalette(FThemeDark);
end;

function TZSnapMainForm.ResolveDark: Boolean;
begin
  Result := FSettings.ThemeOpt = tmDark;
end;

procedure TZSnapMainForm.AddHotR(Cmd: Integer; const R: TRectF);
begin
  if FHotCount >= FHotCap then
    begin
      Inc(FHotCap, 32);
      SetLength(FHot, FHotCap);
    end;
  FHot[FHotCount].Cmd := Cmd;
  FHot[FHotCount].R := R;
  Inc(FHotCount);
end;

procedure TZSnapMainForm.AddHot(Cmd: Integer; X, Y, W, H: Double);
begin
  AddHotR(Cmd, ZR(X, Y, W, H));
end;

function TZSnapMainForm.HitTest(X, Y: Integer): Integer;
var
  I: Integer;
  Dx, Dy: Double;
begin
  Result := 0;
  Dx := X;
  Dy := Y;
  for I := FHotCount - 1 downto 0 do
    if ZHit(FHot[I].R, Dx, Dy) then
      begin
        Result := FHot[I].Cmd;
        Exit;
      end;
end;

function TZSnapMainForm.Hover(Cmd: Integer): Boolean;
begin
  Result := (FHoverCmd = Cmd) and (Cmd <> 0);
end;

procedure TZSnapMainForm.Btn(D: TDrawEngine; Cmd: Integer; X, Y, W, H: Double;
  const Cap: string; Style: Integer; Icon: TZSIcon);
var
  Fill, Ink, StrokeC, C1, C2, White: TDEColor;
  DrawStroke, Hov, IsPrimary: Boolean;
  TW, IX, R, ISz: Double;
begin
  Hov := Hover(Cmd);
  White := DEColor(1, 1, 1, 1);
  DrawStroke := False;
  StrokeC := FPal.Border;
  IsPrimary := False;
  R := H / 2;
  if R > 10 then R := 10;
  case Style of
    0:
      begin
        IsPrimary := True;
        C1 := FPal.Accent;
        C2 := FPal.Violet;
        if Hov then
          begin
            C1 := ZColMix(C1, White, 0.14);
            C2 := ZColMix(C2, White, 0.08);
          end;
        Ink := FPal.AccentInk;
      end;
    2:
      begin
        if Hov then Fill := ZColMix(FPal.DangerSoft, FPal.Danger, 0.18)
        else Fill := FPal.DangerSoft;
        Ink := FPal.Danger;
        StrokeC := ZColA(FPal.Danger, 0.32);
        DrawStroke := True;
      end;
    3:
      begin
        if Hov then Fill := FPal.AccentSoft2 else Fill := FPal.AccentSoft;
        Ink := FPal.Accent;
      end;
  else
    begin
      if Hov then
        begin
          Fill := FPal.Hover;
          StrokeC := FPal.BorderStrong;
        end
      else
          Fill := FPal.Surface;
      Ink := FPal.Text;
      DrawStroke := True;
    end;
  end;
  if IsPrimary then
    begin
      { Soft indigo glow under the primary action, as in Z-Studio 2.15. }
      ZFillRR(D, X - 2, Y, W + 4, H + 3, R + 2, ZColA(FPal.Glow, 0.14));
      ZFillRRGradH(D, X, Y, W, H, R, C1, C2);
    end
  else
    begin
      ZFillRR(D, X, Y, W, H, R, Fill);
      if DrawStroke then
          ZStrokeRR(D, X + 0.5, Y + 0.5, W - 1, H - 1, R, StrokeC, 1);
    end;
  if Icon <> icNone then
    begin
      ISz := H * 0.46;
      if ISz > 18 then ISz := 18;
      if ISz < 14 then ISz := 14;
      if Cap = '' then
        begin
          ZDrawIcon(D, Icon, X + W / 2, Y + H / 2, ISz, Ink, 2.0);
        end
      else
        begin
          TW := ZTextW(FText, Cap, 12.5, True);
          IX := X + (W - (TW + ISz + 7)) / 2;
          ZDrawIcon(D, Icon, IX + ISz / 2, Y + H / 2, ISz, Ink, 2.0);
          ZTextC(D, FText, Cap, 12.5, IX + ISz + 7, Y, TW + 2, H, Ink, True);
        end;
    end
  else if Cap <> '' then
      ZTextC(D, FText, Cap, 12.5, X, Y, W, H, Ink, True);
  AddHot(Cmd, X, Y, W, H);
end;

procedure TZSnapMainForm.SegBtn(D: TDrawEngine; Cmd: Integer; X, Y, W, H: Double;
  const Cap: string; Active: Boolean; Size: Double);
var
  R: Double;
  Fill, Ink, StrokeC: TDEColor;
  DrawStroke: Boolean;
begin
  R := H / 2;
  if R > 9 then R := 9;
  DrawStroke := True;
  if Active then
    begin
      Fill := FPal.Accent;
      Ink := FPal.AccentInk;
      DrawStroke := False;
    end
  else if Hover(Cmd) then
    begin
      Fill := FPal.Hover;
      Ink := FPal.Text;
      StrokeC := FPal.BorderStrong;
    end
  else
    begin
      Fill := FPal.Surface2;
      Ink := FPal.Text;
      StrokeC := FPal.Border;
    end;
  ZFillRR(D, X, Y, W, H, R, Fill);
  if DrawStroke then
      ZStrokeRR(D, X + 0.5, Y + 0.5, W - 1, H - 1, R, StrokeC, 1);
  ZTextC(D, FText, Cap, Size, X, Y, W, H, Ink, Active);
  AddHot(Cmd, X, Y, W, H);
end;

procedure TZSnapMainForm.Toggle(D: TDrawEngine; Cmd: Integer; X, Y: Double; On: Boolean);
var
  Cx, R: Double;
  White, TrackC: TDEColor;
begin
  White := DEColor(1, 1, 1, 1);
  R := 12;
  if On then
    begin
      ZFillRRGradH(D, X, Y, 44, 24, R, FPal.Accent, FPal.Violet);
      Cx := X + 32;
    end
  else
    begin
      ZFillRR(D, X, Y, 44, 24, R, FPal.SurfaceAlt);
      ZStrokeRR(D, X + 0.5, Y + 0.5, 43, 23, R, FPal.BorderStrong, 1);
      Cx := X + 12;
    end;
  if Hover(Cmd) then
      ZStrokeRR(D, X - 1.5, Y - 1.5, 47, 27, 13.5, FPal.Focus, 1.5);
  ZCircleFill(D, Cx, Y + 13, 9, ZColA(FPal.Shadow, 0.25));
  ZCircleFill(D, Cx, Y + 12, 8.5, White);
  if On then
      ZCircleFill(D, Cx - 1.5, Y + 10.5, 2.0, ZColA(White, 0.55));
  AddHot(Cmd, X - 2, Y - 2, 48, 28);
end;

procedure TZSnapMainForm.ShowToast(const S: string);
begin
  FToastText := S;
  FToastUntil := GetTickCount64 + 2600;
  if not ToastTimer.Enabled then ToastTimer.Enabled := True;
end;

procedure TZSnapMainForm.ToastTimerTimer(Sender: TObject);
begin
  if FToastText = '' then
    begin
      ToastTimer.Enabled := False;
      Exit;
    end;
  if GetTickCount64 >= FToastUntil then
    begin
      FToastText := '';
      ToastTimer.Enabled := False;
    end;
  Repaint;
end;

procedure TZSnapMainForm.NavTo(P: Integer);
begin
  if P < 0 then P := 0;
  if P > 3 then P := 3;
  if FPage <> P then
    begin
      FPage := P;
      if P = 1 then FSettingsScroll := 0;
      FHoverCmd := 0;
      Repaint;
    end;
end;

// ---------------------------------------------------------------- history data

procedure TZSnapMainForm.FreeThumbs;
var
  I: Integer;
begin
  for I := 0 to High(FThumbs) do
    if FThumbs[I] <> nil then FreeAndNil(FThumbs[I]);
  SetLength(FThumbs, 0);
end;

procedure TZSnapMainForm.UpdatePreview;
begin
  if FPreview <> nil then FreeAndNil(FPreview);
  if (FSelected >= 0) and (FSelected <= High(FItems)) then
      FPreview := SnapHistoryLoad(FItems[FSelected]);
end;

procedure TZSnapMainForm.RefreshHistory(ResetSel: Boolean);
var
  I: Integer;
begin
  FreeThumbs;
  FItems := SnapHistoryList;
  SetLength(FThumbs, Length(FItems));
  for I := 0 to High(FThumbs) do FThumbs[I] := nil;
  if ResetSel then FSelected := -1;
  if FSelected > High(FItems) then FSelected := High(FItems);
  if FSelected < -1 then FSelected := -1;
  ClampScroll;
  EnsureThumbs;
  UpdatePreview;
end;

procedure TZSnapMainForm.ClampScroll;
var
  ContentH: Integer;
begin
  ContentH := Length(FItems) * C_ROW_H;
  FMaxScroll := Max(0, ContentH - C_LIST_VIEW_H + 8);
  if FScrollY < 0 then FScrollY := 0;
  if FScrollY > FMaxScroll then FScrollY := FMaxScroll;
end;

procedure TZSnapMainForm.EnsureThumbs;
var
  FirstRow, LastRow, I: Integer;
  R, T: TMRaster;
begin
  if Length(FItems) = 0 then Exit;
  FirstRow := FScrollY div C_ROW_H;
  LastRow := (FScrollY + C_LIST_VIEW_H) div C_ROW_H;
  for I := FirstRow to Min(High(FItems), LastRow + 1) do
    begin
      if (I < 0) or (I > High(FItems)) then Continue;
      if (I > High(FThumbs)) then Continue;
      if FThumbs[I] <> nil then Continue;
      R := SnapHistoryLoad(FItems[I]);
      if R <> nil then
        begin
          T := SnapThumb(R, 168, 96);
          R.Free;
          FThumbs[I] := T;
        end;
    end;
end;

procedure TZSnapMainForm.SelectItem(Idx: Integer);
begin
  if (Idx < 0) or (Idx > High(FItems)) then Exit;
  if FSelected = Idx then
      FSelected := -1
  else
      FSelected := Idx;
  UpdatePreview;
  Repaint;
end;

// ---------------------------------------------------------------- painting

procedure TZSnapMainForm.Repaint;
begin
  if (FPresenter = nil) or (Surface = nil) then Exit;
  try
    PaintAll;
  except
    on E: Exception do
      begin
        // keep the app alive; surface the error through a toast on next tick
        FToastText := '界面绘制异常: ' + E.Message;
        FToastUntil := GetTickCount64 + 5000;
      end;
  end;
end;

procedure TZSnapMainForm.PaintAll;
var
  D: TDrawEngine;
  W, H: Integer;
begin
  if Surface.Width <= 0 then Exit;
  W := Max(1, Surface.ClientWidth);
  H := Max(1, Surface.ClientHeight);
  FHotCount := 0;
  FPal := ZSPalette(FThemeDark);
  FPresenter.SetSize(W, H);
  FPresenter.BeginFrame;
  D := FPresenter.Engine;
  ZBox(D, 0, 0, W, H, FPal.Bg);
  PaintTopBar(D);
  PaintSidebar(D);
  case FPage of
    0: PaintHistory(D);
    1: PaintSettings(D);
    2: PaintMCP(D);
    3: PaintAbout(D);
  end;
  PaintStatusBar(D);
  PaintToast(D);
  FPresenter.Render;
end;

procedure TZSnapMainForm.DrawHeading(D: TDrawEngine; const Title, Sub: string);
begin
  ZTextL(D, FText, Title, 22, C_CONTENT_X, 78, FPal.Text, True);
  ZTextL(D, FText, Sub, 12.5, C_CONTENT_X, 113, FPal.TextMuted);
end;

procedure TZSnapMainForm.PaintTopBar(D: TDrawEngine);
var
  W: Integer;
  Bx, PillX, PillW, HintX, HintW: Double;
  PillFill, PillInk, PillDot, White: TDEColor;
begin
  W := Max(1, Surface.ClientWidth);
  White := DEColor(1, 1, 1, 1);
  ZBox(D, 0, 0, W, C_TOPBAR_H, FPal.TopBar);
  ZFillGradH(D, 0, 0, W, 2, FPal.Accent, FPal.Accent2);
  ZBox(D, 0, C_TOPBAR_H - 1, W, 1, FPal.Border);

  // Gradient brand tile + two-line identity, matching Z-Studio 2.15.
  ZFillRR(D, 13, 10, 46, 46, 14, ZColA(FPal.Glow, 0.24));
  ZFillRRGradH(D, 15, 11, 42, 42, 13, FPal.Accent, FPal.Violet);
  ZDrawIcon(D, icCamera, 36, 32, 22, FPal.AccentInk, 2.0);
  ZTextL(D, FText, 'Z-Snap', 18.5, 68, 12, FPal.Text, True);
  ZTextL(D, FText, '截图工作台 · v' + C_ZSnap_VERSION, 11.5, 68, 36, FPal.TextMuted);

  // Capability ticker capsule between brand and commands.
  ZFillRR(D, 218, 17, 344, 30, 15, FPal.Surface2);
  ZStrokeRR(D, 218.5, 17.5, 343, 29, 15, FPal.Border, 1);
  ZCircleFill(D, 234, 32, 3.5, FPal.Success);
  ZTextL(D, FText, '实时截屏  ·  整窗捕获  ·  动图 / 视频录制', 11.5, 246, 23, FPal.TextMuted);

  // window buttons (right), 36px hit tiles.
  ZBox(D, W - 146, 20, 1, 24, FPal.Border);
  Bx := W - 48;
  if Hover(CMD_CLOSE) then
    begin
      ZFillRR(D, Bx, 14, 36, 36, 10, FPal.DangerSoft);
      ZDrawIcon(D, icClose, Bx + 18, 32, 16, FPal.Danger, 1.9);
    end
  else
      ZDrawIcon(D, icClose, Bx + 18, 32, 16, FPal.TextMuted, 1.9);
  AddHot(CMD_CLOSE, Bx - 2, 12, 40, 40);

  Bx := W - 88;
  if Hover(CMD_MIN) then ZFillRR(D, Bx, 14, 36, 36, 10, FPal.Hover);
  ZDrawIcon(D, icMinus, Bx + 18, 32, 16, FPal.TextMuted, 1.9);
  AddHot(CMD_MIN, Bx - 2, 12, 40, 40);

  Bx := W - 128;
  if Hover(CMD_THEME_TOGGLE) then ZFillRR(D, Bx, 14, 36, 36, 10, FPal.Hover);
  // A crisp sun/contrast glyph is used for both themes; the old crescent
  // polygon filled as an unreadable blob at 18px.
  ZDrawIcon(D, icSun, Bx + 18, 32, 18, FPal.TextMuted, 1.9);
  AddHot(CMD_THEME_TOGGLE, Bx - 2, 12, 40, 40);

  // Hotkey hint capsule (non-interactive) directly left of MCP status.
  HintW := ZTextW(FText, FHotkeyLabel + ' 截图', 11.5, True) + 42;
  if HintW < 112 then HintW := 112;
  HintX := W - 146 - 176 - 12 - HintW;
  ZFillRR(D, HintX, 17, HintW, 30, 15, FPal.Surface2);
  ZStrokeRR(D, HintX + 0.5, 17.5, HintW - 1, 29, 15, FPal.Border, 1);
  ZDrawIcon(D, icCamera, HintX + 18, 32, 15, FPal.Accent, 1.9);
  ZTextC(D, FText, FHotkeyLabel + ' 截图', 11.5, HintX + 30, 17, HintW - 38, 30, FPal.Text, True);

  // MCP status capsule.
  PillW := 176;
  PillX := W - 146 - PillW;
  if FMCPRunning then
    begin
      PillFill := FPal.SuccessSoft;
      PillInk := FPal.Success;
      PillDot := FPal.Success;
    end
  else
    begin
      PillFill := FPal.Surface2;
      PillInk := FPal.TextMuted;
      PillDot := FPal.TextFaint;
    end;
  ZFillRR(D, PillX, 16, PillW, 32, 16, PillFill);
  if FMCPRunning then
      ZStrokeRR(D, PillX + 0.5, 16.5, PillW - 1, 31, 15.5, ZColA(FPal.Success, 0.28), 1)
  else
      ZStrokeRR(D, PillX + 0.5, 16.5, PillW - 1, 31, 15.5, FPal.Border, 1);
  if Hover(CMD_NAV_BASE + 2) then
      ZStrokeRR(D, PillX + 0.5, 16.5, PillW - 1, 31, 15.5, FPal.BorderStrong, 1);
  ZCircleFill(D, PillX + 17, 32, 4, PillDot);
  if FMCPRunning then
      ZTextC(D, FText, 'MCP 运行中 · :19893', 11.5, PillX + 28, 16, PillW - 36, 32, PillInk, True)
  else
      ZTextC(D, FText, 'MCP 未启动', 11.5, PillX + 28, 16, PillW - 36, 32, PillInk, True);
  AddHot(CMD_NAV_BASE + 2, PillX, 16, PillW, 32);
end;

procedure TZSnapMainForm.PaintSidebar(D: TDrawEngine);
const
  Caps: array[0..3] of string = ('历史', '设置', 'MCP', '关于');
  Ics: array[0..3] of TZSIcon = (icHistory, icSettings, icMCP, icAbout);
  NavY: array[0..3] of Integer = (98, 214, 282, 350);
var
  H, I, Y, RB: Integer;
  X, Wid, Hh, Tx, Ty, TS: Double;
  Active, Hov: Boolean;
  Ink, Fill, TxtCol, White: TDEColor;
  BadgeTxt: string;
  BW: Double;
begin
  H := Max(1, Surface.ClientHeight);
  RB := H - C_STATUS_H;
  White := DEColor(1, 1, 1, 1);
  ZBox(D, 0, C_TOPBAR_H, C_SIDE_W, RB - C_TOPBAR_H, FPal.RailBg);
  ZBox(D, C_SIDE_W - 1, C_TOPBAR_H, 1, RB - C_TOPBAR_H, FPal.Border);

  // Section labels give the rail the same rhythm as the Z-Studio workbench.
  ZTextC(D, FText, '工作区', 9.5, 0, 80, C_SIDE_W, 16, FPal.TextFaint, True);
  ZBox(D, 20, 174, 36, 1, FPal.Border);
  ZTextC(D, FText, '系统', 9.5, 0, 184, C_SIDE_W, 16, FPal.TextFaint, True);

  X := 10; Wid := 56; Hh := 62;
  for I := 0 to 3 do
    begin
      Y := NavY[I];
      Active := FPage = I;
      Hov := Hover(CMD_NAV_BASE + I);
      TS := 40;
      Tx := X + (Wid - TS) / 2;
      Ty := Y + 4;
      if Active then
        begin
          ZFillRR(D, Tx - 2, Ty - 1, TS + 4, TS + 4, 14, ZColA(FPal.Glow, 0.22));
          ZFillRRGradH(D, Tx, Ty, TS, TS, 12, FPal.Accent, FPal.Violet);
          Ink := FPal.AccentInk;
          TxtCol := FPal.Accent;
          ZFillRR(D, 0, Y + 18, 3, 26, 1.5, FPal.Accent);
        end
      else if Hov then
        begin
          ZFillRR(D, Tx, Ty, TS, TS, 12, FPal.SurfaceAlt);
          Ink := FPal.Text;
          TxtCol := FPal.Text;
        end
      else
        begin
          Ink := FPal.TextMuted;
          TxtCol := FPal.TextMuted;
        end;
      ZDrawIcon(D, Ics[I], Tx + TS / 2, Ty + TS / 2, 21, Ink, 2.0);
      ZTextC(D, FText, Caps[I], 10.5, X, Y + 46, Wid, 16, TxtCol, Active or Hov);
      if (I = 0) and (Length(FItems) > 0) then
        begin
          BadgeTxt := IntToStr(Length(FItems));
          if Length(FItems) > 99 then BadgeTxt := '99+';
          BW := ZTextW(FText, BadgeTxt, 9, True) + 10;
          if BW < 18 then BW := 18;
          if Active then Fill := FPal.Surface else Fill := FPal.Surface2;
          ZFillRR(D, Tx + TS - BW + 4, Ty - 3, BW, 17, 8.5, Fill);
          ZStrokeRR(D, Tx + TS - BW + 4.5, Ty - 2.5, BW - 1, 16, 8, FPal.Border, 1);
          if Active then TxtCol := FPal.Accent else TxtCol := FPal.TextMuted;
          ZTextC(D, FText, BadgeTxt, 9, Tx + TS - BW + 4, Ty - 3, BW, 17, TxtCol, True);
        end;
      AddHot(CMD_NAV_BASE + I, X, Y, Wid, Hh);
    end;

  // Rail-bottom primary capture tile.
  Y := RB - 16 - 68;
  ZFillRR(D, 8, Y - 2, 60, 72, 17, ZColA(FPal.Glow, 0.24));
  if Hover(CMD_CAPTURE) then
    begin
      ZFillRRGradH(D, 10, Y, 56, 68, 15,
        ZColMix(FPal.Accent, White, 0.14), ZColMix(FPal.Violet, White, 0.08));
    end
  else
      ZFillRRGradH(D, 10, Y, 56, 68, 15, FPal.Accent, FPal.Violet);
  ZDrawIcon(D, icCamera, 38, Y + 24, 23, FPal.AccentInk, 2.0);
  ZTextC(D, FText, '截图', 11.5, 10, Y + 42, 56, 18, FPal.AccentInk, True);
  AddHot(CMD_CAPTURE, 10, Y, 56, 68);
end;

procedure TZSnapMainForm.PaintStatusBar(D: TDrawEngine);
var
  W, H, Y: Integer;
  S: string;
  DotC: TDEColor;
  KX, KW: Double;
begin
  W := Max(1, Surface.ClientWidth);
  H := Max(1, Surface.ClientHeight);
  Y := H - C_STATUS_H;
  ZBox(D, 0, Y, W, C_STATUS_H, FPal.Surface);
  ZBox(D, 0, Y, W, 1, FPal.Border);

  if FHotkeyOK then DotC := FPal.Success else DotC := FPal.Danger;
  ZCircleFill(D, 18, Y + 14, 3, DotC);
  ZTextL(D, FText, '就绪', 10.5, 28, Y + 7, FPal.TextMuted);

  KW := ZTextW(FText, FHotkeyLabel, 10, True) + 16;
  KX := 64;
  ZFillRR(D, KX, Y + 5, KW, 18, 6, FPal.Surface2);
  ZStrokeRR(D, KX + 0.5, Y + 5.5, KW - 1, 17, 6, FPal.Border, 1);
  ZTextC(D, FText, FHotkeyLabel, 10, KX, Y + 5, KW, 18, FPal.Text, True);
  if FHotkeyOK then
      ZTextL(D, FText, '热键已生效', 10.5, KX + KW + 8, Y + 7, FPal.Success)
  else
      ZTextL(D, FText, '热键未生效', 10.5, KX + KW + 8, Y + 7, FPal.Danger);

  if FThemeDark then
      S := '主题  暗色  ·  历史 ' + IntToStr(Length(FItems)) + ' 张'
  else
      S := '主题  亮色  ·  历史 ' + IntToStr(Length(FItems)) + ' 张';
  ZTextC(D, FText, S, 10.5, W / 2 - 180, Y, 360, C_STATUS_H, FPal.TextMuted);

  if FMCPRunning then S := 'MCP 127.0.0.1:19893  ·  Z-Snap v' + C_ZSnap_VERSION
  else S := 'MCP 未启动  ·  Z-Snap v' + C_ZSnap_VERSION;
  ZTextR(D, FText, S, 10.5, W - 250, Y, 234, C_STATUS_H, FPal.TextMuted);
end;

procedure TZSnapMainForm.PaintHistory(D: TDrawEngine);
const
  Cmds: array[0..5] of Integer = (CMD_ITEM_EDIT, CMD_ITEM_COPY, CMD_ITEM_PIN,
    CMD_ITEM_SAVE, CMD_ITEM_FOLDER, CMD_ITEM_DELETE);
  Labels: array[0..5] of string = ('编辑', '复制', '固定', '另存为', '位置', '删除');
  Icons: array[0..5] of TZSIcon = (icExternal, icCopy, icPin, icSave, icFolder, icTrash);
  Styles: array[0..5] of Integer = (0, 1, 1, 1, 1, 2);
  TipCaps: array[0..2] of string = ('框选截图', '点击整窗', '动图 / 视频');
  TipIcons: array[0..2] of TZSIcon = (icSelect, icCamera, icVideo);
  HintCaps: array[0..2] of string = ('原图预览', '一键复制', '外部编辑回写');
var
  Sub, Meta: string;
  FirstRow, LastRow, I, Ry, K, Col: Integer;
  Sel, HovCard: Boolean;
  T: TMRaster;
  Dx, Dy, Dw, Dh, Sc: Double;
  It: TSnapHistoryItem;
  X, Y, W, H, Fx, Fy, Fw, Fh: Double;
  TW, PillW, TipX, TotalW: Double;
  StageX, StageY, StageW, StageH, InsY, ActY, HeroX, HeroY, HeroW, HeroH: Double;
  InfoCaps: array[0..3] of string;
  InfoVals: array[0..3] of string;
begin
  if Length(FItems) = 0 then
    begin
      DrawHeading(D, '截图历史', '每张截图自动写入本机历史库，可用 MCP 服务或本页再次使用');
      X := C_CONTENT_X; Y := C_GRID_Y; W := C_CONTENT_W; H := C_LIST_H;
      ZFillRR(D, X, Y, W, H, C_CARD_R, FPal.Surface);
      ZFillRRGradV(D, X + 1, Y + 1, W - 2, H - 2, C_CARD_R - 1, FPal.HeroBg, FPal.Surface);
      ZStrokeRR(D, X + 0.5, Y + 0.5, W - 1, H - 1, C_CARD_R, FPal.HeroBorder, 1);
      ZCircleStroke(D, X + W - 130, Y + 156, 122, ZColA(FPal.Accent, 0.08), 1.5);
      ZCircleStroke(D, X + W - 130, Y + 156, 78, ZColA(FPal.Accent2, 0.10), 1.5);

      Fx := X + W / 2;
      Fy := Y + 170;
      ZFillRR(D, Fx - 48, Fy - 48, 96, 96, 26, ZColA(FPal.Glow, 0.20));
      ZFillRRGradH(D, Fx - 44, Fy - 44, 88, 88, 24, FPal.Accent, FPal.Violet);
      ZDrawIcon(D, icCamera, Fx, Fy, 40, FPal.AccentInk, 2.0);
      ZTextC(D, FText, '开始第一次截图', 24, X, Y + 242, W, 34, FPal.Text, True);
      ZTextC(D, FText, '按 ' + FHotkeyLabel + ' 或点击下方按钮，拖拽框选任意区域', 13.5,
        X, Y + 284, W, 24, FPal.TextMuted);
      Btn(D, CMD_EMPTY_CAPTURE, Fx - 96, Y + 326, 192, 46, '立即截图', 0, icCamera);

      TotalW := 0;
      for K := 0 to 2 do
          TotalW := TotalW + ZTextW(FText, TipCaps[K], 11.5) + 44;
      TotalW := TotalW + 2 * 10;
      TipX := Fx - TotalW / 2;
      for K := 0 to 2 do
        begin
          PillW := ZTextW(FText, TipCaps[K], 11.5) + 44;
          ZFillRR(D, TipX, Y + 400, PillW, 32, 16, FPal.Surface);
          ZStrokeRR(D, TipX + 0.5, Y + 400.5, PillW - 1, 31, 16, FPal.Border, 1);
          ZDrawIcon(D, TipIcons[K], TipX + 17, Y + 416, 15, FPal.Accent, 1.9);
          ZTextL(D, FText, TipCaps[K], 11.5, TipX + 30, Y + 408, FPal.TextMuted);
          TipX := TipX + PillW + 10;
        end;
      ZTextC(D, FText, '截图自动进入本地历史库  ·  可通过 MCP 供 AI 客户端读取', 11.5,
        X, Y + 482, W, 20, FPal.TextFaint);
      Exit;
    end;

  Sub := '共 ' + IntToStr(Length(FItems)) + ' 张 · 上限 ' + IntToStr(FSettings.HistoryLimit) +
    ' 张 · 自动保存历史到本机，不上传';
  DrawHeading(D, '截图历史', Sub);

  Fw := 136;
  Fx := C_CONTENT_X + C_CONTENT_W - Fw;
  Btn(D, CMD_CAPTURE, Fx, 78, Fw, 40, '立即截图', 0, icCamera);
  Btn(D, CMD_CLEAR_HISTORY, Fx - 12 - 112, 78, 112, 40, '清空历史', 2, icTrash);

  // ---- left master list card (62px rows)
  X := C_CONTENT_X; Y := C_GRID_Y; W := C_LIST_W; H := C_LIST_H;
  ZFillRR(D, X, Y, W, H, C_CARD_R, FPal.Surface);
  ZStrokeRR(D, X + 0.5, Y + 0.5, W - 1, H - 1, C_CARD_R, FPal.Border, 1);
  ZTextL(D, FText, '最近记录', 15, X + 18, Y + 14, FPal.Text, True);
  TW := ZTextW(FText, '最近记录', 15, True);
  PillW := ZTextW(FText, IntToStr(Length(FItems)), 10.5, True) + 16;
  if PillW < 28 then PillW := 28;
  ZFillRR(D, X + 18 + TW + 9, Y + 15, PillW, 22, 11, FPal.AccentSoft);
  ZTextC(D, FText, IntToStr(Length(FItems)), 10.5, X + 18 + TW + 9, Y + 15,
    PillW, 22, FPal.Accent, True);
  ZTextR(D, FText, '按时间倒序', 11.5, X + 18, Y + 17, W - 36, 18, FPal.TextMuted);
  ZBox(D, X + 16, Y + 54, W - 32, 1, FPal.Border);

  D.PushClip(RectV2(X + 8, C_LIST_TOP, X + W - 8, Y + H - 8));
  FirstRow := Max(0, FScrollY div C_ROW_H);
  LastRow := Min(High(FItems), (FScrollY + C_LIST_VIEW_H) div C_ROW_H + 1);
  for I := FirstRow to LastRow do
    begin
      Ry := Round(C_LIST_TOP + I * C_ROW_H - FScrollY);
      Sel := (I = FSelected);
      HovCard := Hover(CMD_ITEM_BASE + I);
      if Sel then
        begin
          ZFillRR(D, X + 8, Ry, W - 16, 56, 12, FPal.Selection);
          ZStrokeRR(D, X + 8.5, Ry + 0.5, W - 17, 55, 12, ZColA(FPal.Accent, 0.35), 1);
          ZFillRRGradV(D, X + 8, Ry + 15, 3, 26, 1.5, FPal.Accent, FPal.Violet);
        end
      else if HovCard then
          ZFillRR(D, X + 8, Ry, W - 16, 56, 12, FPal.Hover);

      // 82x46 thumbnail well with framed preview
      ZFillRR(D, X + 18, Ry + 5, 82, 46, 9, FPal.Surface2);
      ZStrokeRR(D, X + 18.5, Ry + 5.5, 81, 45, 9, FPal.Border, 1);
      if (I <= High(FThumbs)) and (FThumbs[I] <> nil) then
        begin
          T := FThumbs[I];
          Sc := 78 / T.Width;
          if 42 / T.Height < Sc then Sc := 42 / T.Height;
          Dw := T.Width * Sc; Dh := T.Height * Sc;
          Dx := X + 20 + (78 - Dw) / 2; Dy := Ry + 7 + (42 - Dh) / 2;
          D.PushClip(RectV2(X + 20, Ry + 7, X + 98, Ry + 49));
          D.DrawPicture(T, RectV2(0, 0, T.Width, T.Height),
            RectV2(Dx, Dy, Dx + Dw, Dy + Dh), 1.0);
          D.PopClip;
        end
      else
          ZDrawIcon(D, icCamera, X + 59, Ry + 28, 20, FPal.TextFaint, 1.8);

      It := FItems[I];
      ZTextL(D, FText, IntToStr(It.Width) + ' × ' + IntToStr(It.Height), 14,
        X + 110, Ry + 8, FPal.Text, True);
      ZTextL(D, FText, FormatItemTime(It.Created) + '  ·  ' + SnapFileSizeText(It.Bytes), 11.5,
        X + 110, Ry + 31, FPal.TextMuted);
      if ItemIsMCP(It) then
        begin
          ZFillRR(D, X + W - 62, Ry + 18, 44, 20, 10, FPal.AccentSoft);
          ZTextC(D, FText, 'MCP', 10, X + W - 62, Ry + 18, 44, 20, FPal.Accent, True);
        end;
      AddHot(CMD_ITEM_BASE + I, X + 8, Ry, W - 16, 58);
    end;
  D.PopClip;

  // list scroll indicator
  if FMaxScroll > 0 then
    begin
      Fx := X + W - 6;
      Fy := C_LIST_TOP + 4 + (FScrollY / (FMaxScroll + C_LIST_VIEW_H)) * (C_LIST_VIEW_H - 76);
      ZFillRR(D, Fx, C_LIST_TOP + 4, 3, C_LIST_VIEW_H - 16, 1.5, FPal.SurfaceAlt);
      ZFillRR(D, Fx, Fy, 3, 64, 1.5, FPal.Accent);
    end;

  // ---- right Hero detail card
  X := C_HERO_X; Y := C_GRID_Y; W := C_HERO_W; H := C_LIST_H;
  ZFillRR(D, X, Y, W, H, C_CARD_R, FPal.Surface);
  ZStrokeRR(D, X + 0.5, Y + 0.5, W - 1, H - 1, C_CARD_R, FPal.Border, 1);

  if (FSelected < 0) or (FSelected > High(FItems)) then
    begin
      ZTextL(D, FText, '详情预览', 15, X + 20, Y + 14, FPal.Text, True);
      ZTextR(D, FText, '从左侧选择一条记录', 11.5, X + 20, Y + 17, W - 40, 18, FPal.TextMuted);
      ZBox(D, X + 18, Y + 54, W - 36, 1, FPal.Border);
      Fx := X + W / 2;
      Fy := Y + 178;
      ZCircleStroke(D, Fx + 148, Fy - 26, 116, ZColA(FPal.Accent, 0.07), 1.5);
      ZCircleStroke(D, Fx + 148, Fy - 26, 76, ZColA(FPal.Accent2, 0.09), 1.5);
      ZFillRR(D, Fx - 46, Fy - 46, 92, 92, 25, ZColA(FPal.Glow, 0.20));
      ZFillRRGradH(D, Fx - 42, Fy - 42, 84, 84, 23, FPal.Accent, FPal.Violet);
      ZDrawIcon(D, icHistory, Fx, Fy, 38, FPal.AccentInk, 2.0);
      ZTextC(D, FText, '选择一张截图查看详情', 22, X, Fy + 62, W, 34, FPal.Text, True);
      ZTextC(D, FText, '左侧点选任意记录，预览原图并执行复制、固定、另存或深度编辑', 13,
        X, Fy + 102, W, 24, FPal.TextMuted);
      Btn(D, CMD_EMPTY_CAPTURE, Fx - 86, Fy + 148, 172, 44, '立即截图', 0, icCamera);
      TotalW := 0;
      for K := 0 to 2 do
          TotalW := TotalW + ZTextW(FText, HintCaps[K], 11.5) + 30;
      TotalW := TotalW + 2 * 8;
      TipX := Fx - TotalW / 2;
      for K := 0 to 2 do
        begin
          PillW := ZTextW(FText, HintCaps[K], 11.5) + 30;
          ZFillRR(D, TipX, Fy + 216, PillW, 30, 15, FPal.Surface2);
          ZStrokeRR(D, TipX + 0.5, Fy + 216.5, PillW - 1, 29, 15, FPal.Border, 1);
          ZTextC(D, FText, HintCaps[K], 11.5, TipX, Fy + 216, PillW, 30, FPal.TextMuted);
          TipX := TipX + PillW + 8;
        end;
      Exit;
    end;

  It := FItems[FSelected];

  // Hero gradient header band with gradient icon tile and status pills.
  HeroX := X + 10; HeroY := Y + 10; HeroW := W - 20; HeroH := 96;
  ZFillRRGradH(D, HeroX, HeroY, HeroW, HeroH, 14, FPal.HeroBg, FPal.Surface);
  ZStrokeRR(D, HeroX + 0.5, HeroY + 0.5, HeroW - 1, HeroH - 1, 14, FPal.HeroBorder, 1);
  ZCircleStroke(D, HeroX + HeroW - 58, HeroY + 48, 44, ZColA(FPal.Accent2, 0.10), 1.2);
  ZCircleStroke(D, HeroX + HeroW - 58, HeroY + 48, 30, ZColA(FPal.Accent, 0.08), 1.0);
  ZFillRR(D, HeroX + 15, HeroY + 18, 60, 60, 16, ZColA(FPal.Glow, 0.20));
  ZFillRRGradH(D, HeroX + 18, HeroY + 21, 54, 54, 14, FPal.Accent, FPal.Violet);
  ZDrawIcon(D, icCamera, HeroX + 45, HeroY + 48, 26, FPal.AccentInk, 2.0);
  ZFillRR(D, HeroX + 86, HeroY + 12, 58, 22, 11, FPal.Accent);
  ZTextC(D, FText, '已选中', 10.5, HeroX + 86, HeroY + 12, 58, 22, FPal.AccentInk, True);
  if ItemIsMCP(It) then
    begin
      ZFillRR(D, HeroX + 150, HeroY + 12, 46, 22, 11, FPal.Surface);
      ZStrokeRR(D, HeroX + 150.5, HeroY + 12.5, 45, 21, 11, FPal.Border, 1);
      ZTextC(D, FText, 'MCP', 10.5, HeroX + 150, HeroY + 12, 46, 22, FPal.Accent, True);
    end;
  ZTextL(D, FText, IntToStr(It.Width) + ' × ' + IntToStr(It.Height), 22,
    HeroX + 86, HeroY + 35, FPal.Text, True);
  Meta := 'PNG 无损  ·  ' + SnapFileSizeText(It.Bytes) + '  ·  ' + FormatItemTime(It.Created);
  ZTextL(D, FText, Meta, 11.5, HeroX + 86, HeroY + 72, FPal.TextMuted);
  PillW := 102;
  Fx := HeroX + HeroW - 18 - PillW;
  ZFillRR(D, Fx, HeroY + 18, PillW, 28, 14, FPal.Surface);
  ZStrokeRR(D, Fx + 0.5, HeroY + 18.5, PillW - 1, 27, 14, FPal.Border, 1);
  ZTextC(D, FText, 'PNG · 本地', 11, Fx, HeroY + 18, PillW, 28, FPal.TextMuted, True);

  // 16:10 stage with fitted full-resolution preview.
  StageX := X + 16; StageY := Y + 118; StageW := W - 32; StageH := 290;
  ZFillRRGradV(D, StageX, StageY, StageW, StageH, 12, FPal.Surface2, FPal.SurfaceAlt);
  ZStrokeRR(D, StageX + 0.5, StageY + 0.5, StageW - 1, StageH - 1, 12, FPal.Border, 1);
  if FPreview <> nil then
    begin
      Sc := (StageW - 36) / FPreview.Width;
      if (StageH - 36) / FPreview.Height < Sc then
          Sc := (StageH - 36) / FPreview.Height;
      Dw := FPreview.Width * Sc; Dh := FPreview.Height * Sc;
      Dx := StageX + (StageW - Dw) / 2; Dy := StageY + (StageH - Dh) / 2;
      ZFillRR(D, Dx + 2, Dy + 5, Dw, Dh, 6, ZColA(FPal.Shadow, 0.55));
      D.PushClip(RectV2(Dx, Dy, Dx + Dw, Dy + Dh));
      D.DrawPicture(FPreview, RectV2(0, 0, FPreview.Width, FPreview.Height),
        RectV2(Dx, Dy, Dx + Dw, Dy + Dh), 1.0);
      D.PopClip;
      ZStrokeRR(D, Dx - 0.5, Dy - 0.5, Dw + 1, Dh + 1, 4, FPal.BorderStrong, 1);
    end
  else
      ZDrawIcon(D, icCamera, StageX + StageW / 2, StageY + StageH / 2, 40, FPal.TextFaint, 1.7);
  // Stage corner pills
  ZFillRR(D, StageX + 12, StageY + StageH - 34, 92, 24, 12, ZColA(FPal.Surface, 0.94));
  ZStrokeRR(D, StageX + 12.5, StageY + StageH - 33.5, 91, 23, 12, FPal.Border, 1);
  ZTextC(D, FText, '适应窗口', 10.5, StageX + 12, StageY + StageH - 34, 92, 24, FPal.TextMuted, True);
  ZFillRR(D, StageX + StageW - 92, StageY + StageH - 34, 80, 24, 12, ZColA(FPal.Surface, 0.94));
  ZStrokeRR(D, StageX + StageW - 91.5, StageY + StageH - 33.5, 79, 23, 12, FPal.Border, 1);
  ZTextC(D, FText, '原图预览', 10.5, StageX + StageW - 92, StageY + StageH - 34, 80, 24, FPal.TextMuted, True);

  // Inspector tiles (4 semantic info cards)
  InsY := Y + 420;
  Fw := (W - 32 - 3 * 8) / 4;
  InfoCaps[0] := '格式'; InfoVals[0] := 'PNG 无损';
  InfoCaps[1] := '尺寸'; InfoVals[1] := IntToStr(It.Width) + ' × ' + IntToStr(It.Height) + ' px';
  InfoCaps[2] := '体积'; InfoVals[2] := SnapFileSizeText(It.Bytes);
  InfoCaps[3] := '创建时间'; InfoVals[3] := FormatItemTime(It.Created);
  for Col := 0 to 3 do
    begin
      Fx := X + 16 + Col * (Fw + 8);
      ZFillRR(D, Fx, InsY, Fw, 62, 10, FPal.Surface2);
      ZStrokeRR(D, Fx + 0.5, InsY + 0.5, Fw - 1, 61, 10, FPal.Border, 1);
      ZTextL(D, FText, InfoCaps[Col], 10.5, Fx + 12, InsY + 10, FPal.TextMuted);
      ZTextL(D, FText, InfoVals[Col], 13.5, Fx + 12, InsY + 29, FPal.Text, True);
    end;

  // Flux icon action bar: six equal-width buttons.
  ActY := Y + 496;
  ZBox(D, X + 16, ActY, W - 32, 1, FPal.Border);
  Fw := (W - 32 - 5 * 8) / 6;
  for K := 0 to 5 do
    begin
      Fx := X + 16 + K * (Fw + 8);
      Btn(D, Cmds[K], Fx, ActY + 14, Fw, 42, Labels[K], Styles[K], Icons[K]);
    end;
end;

procedure TZSnapMainForm.PaintSettings(D: TDrawEngine);
const
  ThemeCaps: array[0..1] of string = ('亮色', '暗色');
  FmtCaps: array[0..2] of string = ('PNG', 'JPEG', 'WebP');
var
  X, W, Y, H: Integer;
  Cx: Double;
  I: Integer;
  ChipW: Double;
  SegX: Double;
  Active: Boolean;
  TW, PathX, PathW: Double;
  LabelStr: string;
  TrackY, TrackH, ThumbH, ThumbY: Double;

  procedure BeginCard(Icon: TZSIcon; const Title, Sub: string;
    const C1, C2: TDEColor);
  begin
    ZFillRR(D, X, Y, W, H, C_CARD_R, FPal.Surface);
    ZStrokeRR(D, X + 0.5, Y + 0.5, W - 1, H - 1, C_CARD_R, FPal.Border, 1);
    ZFillRR(D, X + 14, Y + 11, 46, 46, 13, ZColA(FPal.Glow, 0.18));
    ZFillRRGradH(D, X + 17, Y + 14, 40, 40, 12, C1, C2);
    ZDrawIcon(D, Icon, X + 37, Y + 34, 20, FPal.AccentInk, 1.9);
    ZTextL(D, FText, Title, 15, X + 70, Y + 12, FPal.Text, True);
    ZTextL(D, FText, Sub, 11.5, X + 70, Y + 36, FPal.TextMuted);
    ZBox(D, X + 16, Y + 62, W - 32, 1, FPal.Border);
  end;

begin
  DrawHeading(D, '设置', '所有选项即时生效并写入 %APPDATA%\Z-Snap\settings.ini');
  X := C_CONTENT_X; W := C_CONTENT_W;
  D.PushClip(RectV2(0, 148, Surface.Width, Surface.Height - C_STATUS_H));

  // --- card: hotkeys
  Y := 156 - FSettingsScroll; H := 136;
  BeginCard(icKeyboard, '全局热键',
    '按下即冻结屏幕进入框选；组合被占用时自动回退到下一个可用预设',
    FPal.Accent, FPal.Violet);
  Cx := X + 18;
  for I := 0 to SnapHotkeyCount - 1 do
    begin
      LabelStr := SnapHotkeyDef(I).LabelText;
      ChipW := ZTextW(FText, LabelStr, 12.5, True) + 32;
      Active := (I = FSettings.HotkeyIndex);
      SegBtn(D, CMD_HOTKEY_BASE + I, Cx, Y + 76, ChipW, 36, LabelStr, Active, 12.5);
      Cx := Cx + ChipW + 8;
    end;

  // --- card: save & format
  Y := 304 - FSettingsScroll; H := 252;
  BeginCard(icSave, '保存与输出', '截图格式、保存目录与自动化行为', FPal.Accent, FPal.Accent2);

  // row 1: save dir in a framed field
  ZTextL(D, FText, '保存目录', 13, X + 18, Y + 81, FPal.Text);
  PathX := X + 132;
  PathW := W - 132 - 18 - 64 - 8 - 76 - 12;
  ZFillRR(D, PathX, Y + 72, PathW, 34, 8, FPal.Surface2);
  ZStrokeRR(D, PathX + 0.5, Y + 72.5, PathW - 1, 33, 8, FPal.Border, 1);
  D.PushClip(RectV2(PathX + 10, Y + 74, PathX + PathW - 10, Y + 106));
  ZTextL(D, FText, AbbrevPath(FSettings.SaveDir), 12, PathX + 10, Y + 81, FPal.Text);
  D.PopClip;
  Btn(D, CMD_OPEN_SAVEDIR, X + W - 18 - 64, Y + 73, 64, 32, '打开', 1);
  Btn(D, CMD_SAVEDIR_CHANGE, X + W - 18 - 64 - 8 - 76, Y + 73, 76, 32, '更改…', 1);
  ZBox(D, X + 16, Y + 116, W - 32, 1, FPal.Border);

  // row 2: default format
  ZTextL(D, FText, '默认格式', 13, X + 18, Y + 135, FPal.Text);
  SegX := X + 132;
  for I := 0 to 2 do
    begin
      Active := Ord(FSettings.SaveFormat) = I;
      SegBtn(D, CMD_FORMAT_BASE + I, SegX, Y + 126, 76, 34, FmtCaps[I], Active, 12);
      SegX := SegX + 76 + 6;
    end;
  ZTextL(D, FText, '无损 PNG 适合截图存档；JPEG / WebP 体积更小（质量 92）', 12,
    SegX + 8, Y + 132, FPal.TextMuted);
  ZBox(D, X + 16, Y + 170, W - 32, 1, FPal.Border);

  // row 3: auto save / auto copy
  ZTextL(D, FText, '自动保存', 13, X + 18, Y + 191, FPal.Text);
  Toggle(D, CMD_AUTOSAVE, X + 132, Y + 180, FSettings.AutoSave);
  ZTextL(D, FText, '框选复制后同时把原图写入保存目录', 12, X + 190, Y + 182, FPal.TextMuted);
  ZTextL(D, FText, '自动复制', 13, X + 18, Y + 225, FPal.Text);
  Toggle(D, CMD_AUTOCOPY, X + 132, Y + 214, FSettings.AutoCopy);
  ZTextL(D, FText, '框选保存时同时复制一份到剪贴板', 12, X + 190, Y + 216, FPal.TextMuted);

  // --- card: appearance, history & animated capture
  Y := 568 - FSettingsScroll; H := 312;
  BeginCard(icPalette, '外观、历史与动图',
    '亮 / 暗双主题、历史保留数与 DX11 / GDI 动图采集参数',
    FPal.Violet, FPal.Accent);

  // theme
  ZTextL(D, FText, '界面主题', 13, X + 18, Y + 82, FPal.Text);
  SegX := X + 132;
  for I := 0 to 1 do
    begin
      Active := Ord(FSettings.ThemeOpt) = I;
      SegBtn(D, CMD_THEME_BASE + I, SegX, Y + 72, 76, 32, ThemeCaps[I], Active, 12);
      SegX := SegX + 76 + 6;
    end;
  ZTextL(D, FText, '只提供亮 / 暗两套主题，不设皮肤；右上角一键切换', 12,
    SegX + 6, Y + 78, FPal.TextMuted);
  ZBox(D, X + 16, Y + 114, W - 32, 1, FPal.Border);

  // history limit
  ZTextL(D, FText, '历史保留数', 13, X + 18, Y + 135, FPal.Text);
  Btn(D, CMD_HIST_MINUS, X + 132, Y + 125, 30, 30, '', 1, icMinusSmall);
  ZTextC(D, FText, IntToStr(FSettings.HistoryLimit) + ' 张', 13, X + 168, Y + 125, 76, 30, FPal.Text, True);
  Btn(D, CMD_HIST_PLUS, X + 250, Y + 125, 30, 30, '', 1, icPlus);
  ZTextL(D, FText, '超出上限时自动清理最旧的截图文件（20–500）', 12,
    X + 300, Y + 130, FPal.TextMuted);
  ZBox(D, X + 16, Y + 166, W - 32, 1, FPal.Border);

  // data dir
  ZTextL(D, FText, '数据目录', 13, X + 18, Y + 188, FPal.Text);
  Btn(D, CMD_DATADIR, X + 132, Y + 176, 136, 32, '打开数据目录', 1, icFolder);
  D.PushClip(RectV2(X + 282, Y + 178, X + W - 20, Y + 208));
  ZTextL(D, FText, AbbrevPath(SnapAppDataDir), 12, X + 282, Y + 185, FPal.TextMuted);
  D.PopClip;
  ZBox(D, X + 16, Y + 218, W - 32, 1, FPal.Border);

  // animated gif fps + palette colours
  ZTextL(D, FText, '动图录制', 13, X + 18, Y + 239, FPal.Text);
  SegX := X + 132;
  for I := 0 to 3 do
    begin
      Active := FSettings.GifFps = GifFpsTable[I];
      LabelStr := IntToStr(GifFpsTable[I]) + ' fps';
      SegBtn(D, CMD_GIF_FPS_BASE + I, SegX, Y + 228, 54, 32, LabelStr, Active, 11.5);
      SegX := SegX + 54 + 4;
    end;
  SegX := SegX + 10;
  for I := 0 to 2 do
    begin
      Active := FSettings.GifColors = GifColorTable[I];
      LabelStr := IntToStr(GifColorTable[I]) + ' 色';
      SegBtn(D, CMD_GIF_COLOR_BASE + I, SegX, Y + 228, 60, 32, LabelStr, Active, 11.5);
      SegX := SegX + 60 + 4;
    end;
  ZTextL(D, FText, '最长 ' + IntToStr(FSettings.GifMaxSeconds) + ' 秒 · 按实测帧间隔回放', 12,
    SegX + 8, Y + 234, FPal.TextMuted);

  // capture engine
  ZTextL(D, FText, '捕获引擎', 13, X + 18, Y + 283, FPal.Text);
  SegX := X + 132;
  for I := 0 to 2 do
    begin
      Active := Ord(FSettings.GifBackend) = I;
      if I = 0 then ChipW := 74 else if I = 1 then ChipW := 128 else ChipW := 96;
      LabelStr := GifBackendCaps[I];
      SegBtn(D, CMD_GIF_BACKEND_BASE + I, SegX, Y + 272, ChipW, 32, LabelStr, Active, 11.5);
      SegX := SegX + ChipW + 6;
    end;
  ZTextL(D, FText, '自动优先 DX11 桌面复制，旧系统回退 GDI · 支持多显示屏', 12,
    SegX + 6, Y + 278, FPal.TextMuted);

  // --- card: video recording (H.264 / H.265 + MP4 / MKV + system audio)
  Y := 892 - FSettingsScroll; H := 268;
  BeginCard(icVideo, '视频录制',
    'H.264 / H.265 纯 Pascal 编码、MP4 / MKV 容器与 MiniAudio 系统声音',
    FPal.Accent2, FPal.Info);

  // codec + container
  ZTextL(D, FText, '视频编码', 13, X + 18, Y + 82, FPal.Text);
  SegX := X + 132;
  for I := 0 to 1 do
    begin
      Active := Ord(FSettings.VideoCodec) = I;
      if I = 0 then LabelStr := 'H.264' else LabelStr := 'H.265';
      SegBtn(D, CMD_VID_CODEC_BASE + I, SegX, Y + 72, 74, 32, LabelStr, Active, 12);
      SegX := SegX + 74 + 6;
    end;
  SegX := SegX + 16;
  for I := 0 to 1 do
    begin
      Active := Ord(FSettings.VideoContainer) = I;
      if I = 0 then LabelStr := 'MP4' else LabelStr := 'MKV';
      SegBtn(D, CMD_VID_CONTAINER_BASE + I, SegX, Y + 72, 62, 32, LabelStr, Active, 12);
      SegX := SegX + 62 + 6;
    end;
  ZTextL(D, FText, 'H.264 兼容最好 · H.265 体积更小 · 纯 Pascal 编码', 12,
    SegX + 8, Y + 78, FPal.TextMuted);
  ZBox(D, X + 16, Y + 114, W - 32, 1, FPal.Border);

  // fps
  ZTextL(D, FText, '视频帧率', 13, X + 18, Y + 134, FPal.Text);
  SegX := X + 132;
  for I := 0 to 3 do
    begin
      Active := FSettings.VideoFps = VideoFpsTable[I];
      LabelStr := IntToStr(VideoFpsTable[I]) + ' fps';
      SegBtn(D, CMD_VID_FPS_BASE + I, SegX, Y + 124, 58, 32, LabelStr, Active, 11.5);
      SegX := SegX + 58 + 6;
    end;
  ZTextL(D, FText, '最长 ' + IntToStr(FSettings.VideoMaxSeconds) + ' 秒后自动停止 · 录后进入时间线编辑', 12,
    SegX + 8, Y + 130, FPal.TextMuted);
  ZBox(D, X + 16, Y + 166, W - 32, 1, FPal.Border);

  // bitrate
  ZTextL(D, FText, '目标码率', 13, X + 18, Y + 186, FPal.Text);
  SegX := X + 132;
  for I := 0 to 4 do
    begin
      Active := FSettings.VideoBitrateKbps = VideoBitrateTable[I];
      LabelStr := SnapVideoBitrateLabel(VideoBitrateTable[I]);
      SegBtn(D, CMD_VID_BITRATE_BASE + I, SegX, Y + 176, 76, 32, LabelStr, Active, 11.5);
      SegX := SegX + 76 + 6;
    end;
  ZTextL(D, FText, '码率越高越清晰、文件越大；导出编辑可用 ABR', 12,
    SegX + 8, Y + 182, FPal.TextMuted);
  ZBox(D, X + 16, Y + 218, W - 32, 1, FPal.Border);

  // system audio
  ZTextL(D, FText, '系统声音', 13, X + 18, Y + 238, FPal.Text);
  Toggle(D, CMD_VID_AUDIO, X + 132, Y + 230, FSettings.VideoAudioEnabled);
  ZTextL(D, FText, 'MiniAudio WASAPI 环回采集系统声音并与画面同步；无音频设备自动降级无声', 12,
    X + 190, Y + 234, FPal.TextMuted);

  // --- card: PaintFE host editor (deep edit handoff)
  Y := 1172 - FSettingsScroll; H := 150;
  BeginCard(icBrush, '图片编辑器',
    '连接 PaintFE-LF，点「完成并返回」后自动写回 Z-Snap',
    FPal.Violet, FPal.Accent);
  PathX := X + 18;
  PathW := W - 18 - 72 - 8 - 72 - 12 - 18;
  ZFillRR(D, PathX, Y + 72, PathW, 32, 8, FPal.Surface2);
  ZStrokeRR(D, PathX + 0.5, Y + 72.5, PathW - 1, 31, 8, FPal.Border, 1);
  D.PushClip(RectV2(PathX + 10, Y + 74, PathX + PathW - 10, Y + 104));
  LabelStr := ResolvePaintFEExe;
  if LabelStr = '' then
      ZTextL(D, FText, '未配置 · 点击「选择…」指定 PaintFE-LF（带「完成并返回」的版本）', 12,
        PathX + 10, Y + 79, FPal.TextMuted)
  else
      ZTextL(D, FText, AbbrevPath(LabelStr), 12, PathX + 10, Y + 79, FPal.Text);
  D.PopClip;
  Btn(D, CMD_PAINTFE_CHOOSE, X + W - 18 - 72 - 8 - 72, Y + 72, 72, 32, '选择…', 1);
  Btn(D, CMD_PAINTFE_AUTO, X + W - 18 - 72, Y + 72, 72, 32, '自动探测', 1);
  ZBox(D, X + 16, Y + 114, W - 32, 1, FPal.Border);
  ZTextL(D, FText, '选图后点「编辑」交给 PaintFE-LF 深度编辑；在编辑器内点「完成并返回」（Ctrl+Enter）后自动写回 Z-Snap。', 12,
    X + 18, Y + 122, FPal.TextMuted);

  // --- card: Z-Shotcut-LF video editor (advanced video edit handoff)
  Y := 1334 - FSettingsScroll; H := 150;
  BeginCard(icVideo, '视频编辑器',
    '连接 Z-Shotcut-LF 多轨剪辑，导出后自动载回 Z-Snap 时间线',
    FPal.Accent, FPal.Accent2);
  PathX := X + 18;
  PathW := W - 18 - 72 - 8 - 72 - 12 - 18;
  ZFillRR(D, PathX, Y + 72, PathW, 32, 8, FPal.Surface2);
  ZStrokeRR(D, PathX + 0.5, Y + 72.5, PathW - 1, 31, 8, FPal.Border, 1);
  D.PushClip(RectV2(PathX + 10, Y + 74, PathX + PathW - 10, Y + 104));
  LabelStr := ResolveShotcutVideoExe(FSettings.ShotcutExe);
  if LabelStr = '' then
      ZTextL(D, FText, '未配置 · 点击「选择…」指定 Z-Shotcut-LF 的 shotcut.exe（便携版 app 目录）', 12,
        PathX + 10, Y + 79, FPal.TextMuted)
  else
      ZTextL(D, FText, AbbrevPath(LabelStr), 12, PathX + 10, Y + 79, FPal.Text);
  D.PopClip;
  Btn(D, CMD_SHOTCUT_CHOOSE, X + W - 18 - 72 - 8 - 72, Y + 72, 72, 32, '选择…', 1);
  Btn(D, CMD_SHOTCUT_AUTO, X + W - 18 - 72, Y + 72, 72, 32, '自动探测', 1);
  ZBox(D, X + 16, Y + 114, W - 32, 1, FPal.Border);
  ZTextL(D, FText, '录完视频进入时间线后点「高级编辑…」交给 Z-Shotcut-LF 多轨剪辑；点「完成并导出并返回」（Ctrl+Enter）后自动载回。', 12,
    X + 18, Y + 122, FPal.TextMuted);

  // Scroll indicator (fixed track, proportional thumb)
  TrackY := 160;
  TrackH := Surface.Height - 190;
  ThumbH := TrackH * (TrackH / 1330);
  if ThumbH < 56 then ThumbH := 56;
  ThumbY := TrackY + (FSettingsScroll / C_SETTINGS_SCROLL_MAX) * (TrackH - ThumbH);
  ZFillRR(D, Surface.Width - 12, TrackY, 4, TrackH, 2, FPal.SurfaceAlt);
  if FSettingsScroll > 0 then
      ZFillRR(D, Surface.Width - 12, ThumbY, 4, ThumbH, 2, FPal.BorderStrong);

  D.PopClip;
end;

procedure TZSnapMainForm.PaintMCP(D: TDrawEngine);
const
  ToolNames: array[0..5] of string = ('zsnap_capture', 'zsnap_list_displays', 'zsnap_history_list',
    'zsnap_history_get', 'zsnap_history_delete', 'zsnap_capabilities');
  ToolDescs: array[0..5] of string = (
    '实时抓屏：full / monitor / rect / region',
    '列出全部显示器与多屏虚拟桌面边界',
    '读取本机截图历史（分页、倒序）',
    '按 id 读取历史 PNG 原图（base64）',
    '按 id 删除历史截图及其文件',
    '返回服务端版本、能力与端口信息');
  ToolIcons: array[0..5] of TZSIcon = (icCamera, icSelect, icHistory, icCopy, icTrash, icMCP);
var
  X, W, Y, H, I, Row, Col: Integer;
  X0, ColW, CardW, CardH, Fx: Double;
  Endpoint, PillTxt: string;
  Code: array[0..6] of string;
  C1, C2: TDEColor;
begin
  DrawHeading(D, 'MCP 服务', '把 Z-Snap 的抓屏与历史库作为 MCP 工具暴露给本机 AI 客户端');
  X := C_CONTENT_X; W := C_CONTENT_W;

  // --- hero status card with gradient head band
  Y := 156; H := 150;
  ZFillRR(D, X, Y, W, H, C_CARD_R, FPal.Surface);
  ZFillRRGradV(D, X + 1, Y + 1, W - 2, H - 2, C_CARD_R - 1, FPal.HeroBg, FPal.Surface);
  ZStrokeRR(D, X + 0.5, Y + 0.5, W - 1, H - 1, C_CARD_R, FPal.HeroBorder, 1);
  ZCircleStroke(D, X + W - 84, Y + 74, 62, ZColA(FPal.Accent, 0.08), 1.5);
  ZCircleStroke(D, X + W - 84, Y + 74, 40, ZColA(FPal.Accent2, 0.10), 1.5);

  if FMCPRunning then
    begin
      ZFillRR(D, X + 18, Y + 22, 62, 62, 17, ZColA(FPal.Glow, 0.22));
      ZFillRRGradH(D, X + 22, Y + 26, 56, 56, 15, FPal.Accent, FPal.Violet);
      ZDrawIcon(D, icMCP, X + 50, Y + 54, 28, FPal.AccentInk, 2.0);
      ZTextL(D, FText, 'MCP 服务运行中', 20, X + 98, Y + 24, FPal.Text, True);
      ZTextL(D, FText, '本机 AI 客户端可调用 6 个工具：实时抓屏、交互框选、显示器枚举与历史读取', 12.5,
        X + 98, Y + 56, FPal.TextMuted);
    end
  else
    begin
      ZFillRR(D, X + 22, Y + 26, 56, 56, 15, FPal.SurfaceAlt);
      ZStrokeRR(D, X + 22.5, Y + 26.5, 55, 55, 15, FPal.Border, 1);
      ZDrawIcon(D, icMCP, X + 50, Y + 54, 28, FPal.TextMuted, 2.0);
      ZTextL(D, FText, 'MCP 服务未启动', 20, X + 98, Y + 24, FPal.Text, True);
      ZTextL(D, FText, '服务已停止。点击右侧按钮启动 HTTP MCP 服务（仅监听 127.0.0.1）', 12.5,
        X + 98, Y + 56, FPal.TextMuted);
    end;
  if (not FMCPRunning) and (FMCPError <> '') then
      ZTextL(D, FText, FMCPError, 11.5, X + 98, Y + 122, FPal.Danger);

  Endpoint := 'HTTP  http://127.0.0.1:' + IntToStr(C_ZSnap_MCP_HTTP_PORT) + C_ZSnap_MCP_HTTP_PATH;
  Fx := ZTextW(FText, Endpoint, 12, True) + 28;
  ZFillRR(D, X + 98, Y + 86, Fx, 30, 15, FPal.Surface);
  ZStrokeRR(D, X + 98.5, Y + 86.5, Fx - 1, 29, 15, FPal.Border, 1);
  ZTextC(D, FText, Endpoint, 12, X + 98, Y + 86, Fx, 30, FPal.Accent, True);

  if FMCPRunning then
      Btn(D, CMD_MCP_TOGGLE, X + W - 18 - 116, Y + 26, 116, 38, '停止服务', 2, icClose)
  else
      Btn(D, CMD_MCP_TOGGLE, X + W - 18 - 116, Y + 26, 116, 38, '启动服务', 0, icMCP);

  // protocol chips bottom right
  PillTxt := 'Streamable HTTP';
  Fx := ZTextW(FText, PillTxt, 10.5, True) + 22;
  ZFillRR(D, X + W - 18 - Fx, Y + 102, Fx, 26, 13, FPal.Surface);
  ZStrokeRR(D, X + W - 18 - Fx + 0.5, Y + 102.5, Fx - 1, 25, 13, FPal.Border, 1);
  ZTextC(D, FText, PillTxt, 10.5, X + W - 18 - Fx, Y + 102, Fx, 26, FPal.TextMuted, True);
  PillTxt := 'JSON-RPC 2.0';
  Fx := ZTextW(FText, PillTxt, 10.5, True) + 22;
  ZFillRR(D, X + W - 18 - 8 - ZTextW(FText, 'Streamable HTTP', 10.5, True) - 22 - Fx, Y + 102, Fx, 26, 13, FPal.Surface);
  ZStrokeRR(D, X + W - 18 - 8 - ZTextW(FText, 'Streamable HTTP', 10.5, True) - 22 - Fx + 0.5, Y + 102.5, Fx - 1, 25, 13, FPal.Border, 1);
  ZTextC(D, FText, PillTxt, 10.5, X + W - 18 - 8 - ZTextW(FText, 'Streamable HTTP', 10.5, True) - 22 - Fx, Y + 102, Fx, 26, FPal.TextMuted, True);

  // --- tools card: 2 columns x 3 compact tool cards
  Y := 318; H := 238;
  ZFillRR(D, X, Y, W, H, C_CARD_R, FPal.Surface);
  ZStrokeRR(D, X + 0.5, Y + 0.5, W - 1, H - 1, C_CARD_R, FPal.Border, 1);
  ZTextL(D, FText, '可用工具', 15, X + 18, Y + 14, FPal.Text, True);
  Fx := ZTextW(FText, '可用工具', 15, True);
  ZFillRR(D, X + 18 + Fx + 9, Y + 15, 28, 22, 11, FPal.AccentSoft);
  ZTextC(D, FText, '6', 10.5, X + 18 + Fx + 9, Y + 15, 28, 22, FPal.Accent, True);
  ZTextR(D, FText, 'JSON-RPC 2.0  ·  Streamable HTTP', 11.5, X + 18, Y + 17, W - 36, 18, FPal.TextMuted);
  ZBox(D, X + 16, Y + 50, W - 32, 1, FPal.Border);

  ColW := (W - 36 - 10) / 2;
  CardW := ColW; CardH := 52;
  for I := 0 to 5 do
    begin
      Row := I div 2;
      Col := I mod 2;
      X0 := X + 18 + Col * (ColW + 10);
      Fx := Y + 58 + Row * 58;
      ZFillRR(D, X0, Fx, CardW, CardH, 10, FPal.Surface2);
      ZStrokeRR(D, X0 + 0.5, Fx + 0.5, CardW - 1, CardH - 1, 10, FPal.Border, 1);
      if I mod 3 = 0 then begin C1 := FPal.Accent; C2 := FPal.Violet; end

      else if I mod 3 = 1 then begin C1 := FPal.Violet; C2 := FPal.Accent2; end
      else begin C1 := FPal.Accent2; C2 := FPal.Accent; end;
      ZFillRRGradH(D, X0 + 10, Fx + 11, 30, 30, 9, C1, C2);
      if I = 3 then
          ZDrawIcon(D, icCopy, X0 + 25, Fx + 26, 16, FPal.AccentInk, 1.9)
      else
          ZDrawIcon(D, ToolIcons[I], X0 + 25, Fx + 26, 16, FPal.AccentInk, 1.9);
      ZTextL(D, FText, ToolNames[I], 12, X0 + 50, Fx + 8, FPal.Accent, True);
      ZTextL(D, FText, ToolDescs[I], 11, X0 + 50, Fx + 28, FPal.TextMuted);
    end;

  // --- config card
  Y := 568; H := 176;
  ZFillRR(D, X, Y, W, H, C_CARD_R, FPal.Surface);
  ZStrokeRR(D, X + 0.5, Y + 0.5, W - 1, H - 1, C_CARD_R, FPal.Border, 1);
  ZTextL(D, FText, '接入配置', 15, X + 18, Y + 12, FPal.Text, True);
  Fx := ZTextW(FText, '接入配置', 15, True);
  ZTextL(D, FText, '复制后粘贴到支持 MCP 的客户端配置文件中', 11.5,
    X + 18 + Fx + 14, Y + 16, FPal.TextMuted);
  Btn(D, CMD_MCP_COPY_STDIO, X + W - 18 - 132, Y + 10, 132, 32, '复制 stdio 配置', 1);
  Btn(D, CMD_MCP_COPY_HTTP, X + W - 18 - 132 - 8 - 132, Y + 10, 132, 32, '复制 HTTP 配置', 3);

  ZFillRR(D, X + 18, Y + 52, W - 36, 110, 10, FPal.Surface2);
  ZStrokeRR(D, X + 18.5, Y + 52.5, W - 37, 109, 10, FPal.Border, 1);
  ZFillRR(D, X + 18, Y + 64, 3, 86, 1.5, FPal.Accent);
  Code[0] := '{';
  Code[1] := '  "mcpServers": {';
  Code[2] := '    "zsnap": {';
  Code[3] := '      "url": "http://127.0.0.1:' + IntToStr(C_ZSnap_MCP_HTTP_PORT) + C_ZSnap_MCP_HTTP_PATH + '"';
  Code[4] := '    }';
  Code[5] := '  }';
  Code[6] := '}';
  for I := 0 to 6 do
    if I mod 2 = 0 then
        ZTextL(D, FText, Code[I], 11.5, X + 34, Y + 57 + I * 13.5, FPal.TextMuted)
  else
        ZTextL(D, FText, Code[I], 11.5, X + 34, Y + 57 + I * 13.5, FPal.Text);
end;

procedure TZSnapMainForm.PaintAbout(D: TDrawEngine);
const
  Chips: array[0..5] of string = ('Z.DrawEngine', 'Z.MemoryRaster', 'Z.Agg', 'Z.JLS', 'Z.Core', 'Z-UI 视觉系统');
  Feats: array[0..4] of string = (
    '全自绘原生 Windows 程序，单进程，无 Electron / WebView',
    '冻结屏幕框选、放大镜取色、八方向手柄与多屏虚拟桌面',
    '矩形 / 椭圆 / 箭头 / 画笔 / 荧光笔 / 马赛克 / 文字标注',
    '剪贴板、PNG / JPEG / WebP、固定贴图、本地历史与 MCP',
    '动图与 H.264 / H.265 视频录制、系统声音与时间线编辑');
var
  X, W, Y, H, I, Row, Col: Integer;
  Cx, Cy, Tw, Fx, ColW: Double;
  RepoUrl: string;
  RepoName: string;
  RepoCmd: Integer;
begin
  DrawHeading(D, '关于', '开源、通用、以产品体验为先的 Windows 截图与录屏工具');
  X := C_CONTENT_X; W := C_CONTENT_W;

  // --- brand Hero card
  Y := 156; H := 204;
  ZFillRR(D, X, Y, W, H, C_CARD_R, FPal.Surface);
  ZFillRRGradV(D, X + 1, Y + 1, W - 2, H - 2, C_CARD_R - 1, FPal.HeroBg, FPal.Surface);
  ZStrokeRR(D, X + 0.5, Y + 0.5, W - 1, H - 1, C_CARD_R, FPal.HeroBorder, 1);
  ZCircleStroke(D, X + W - 104, Y + 94, 86, ZColA(FPal.Accent, 0.07), 1.5);
  ZCircleStroke(D, X + W - 104, Y + 94, 56, ZColA(FPal.Accent2, 0.09), 1.5);
  ZFillRR(D, X + 24, Y + 28, 80, 80, 22, ZColA(FPal.Glow, 0.22));
  ZFillRRGradH(D, X + 28, Y + 32, 72, 72, 20, FPal.Accent, FPal.Violet);
  ZDrawIcon(D, icCamera, X + 64, Y + 68, 36, FPal.AccentInk, 2.0);
  ZTextL(D, FText, 'Z-Snap 截图', 27, X + 120, Y + 28, FPal.Text, True);
  Cx := X + 120 + ZTextW(FText, 'Z-Snap 截图', 27, True) + 16;
  Tw := ZTextW(FText, 'v' + C_ZSnap_VERSION, 11.5, True) + 22;
  ZFillRR(D, Cx, Y + 34, Tw, 26, 13, FPal.AccentSoft);
  ZTextC(D, FText, 'v' + C_ZSnap_VERSION, 11.5, Cx, Y + 34, Tw, 26, FPal.Accent, True);
  Cx := Cx + Tw + 8;
  ZFillRR(D, Cx, Y + 34, 74, 26, 13, FPal.SuccessSoft);
  ZTextC(D, FText, 'Windows', 11.5, Cx, Y + 34, 74, 26, FPal.Success, True);
  Cx := Cx + 74 + 8;
  ZFillRR(D, Cx, Y + 34, 122, 26, 13, FPal.Surface);
  ZStrokeRR(D, Cx + 0.5, Y + 34.5, 121, 25, 13, FPal.Border, 1);
  ZTextC(D, FText, 'GPL-3.0-or-later', 11, Cx, Y + 34, 122, 26, FPal.TextMuted, True);

  ZTextL(D, FText, 'Windows 原生高性能截图与录屏工具：热键触发、像素级框选、即时标注、固定贴图、动图 / 视频录制，', 12.5,
    X + 120, Y + 70, FPal.TextMuted);
  ZTextL(D, FText, '并内置 MCP 服务供 AI 客户端调用。整个项目构建在 Z 系自研渲染与光栅栈之上。', 12.5,
    X + 120, Y + 92, FPal.TextMuted);

  Cx := X + 24;
  for I := 0 to 5 do
    begin
      Tw := ZTextW(FText, Chips[I], 11.5) + 24;
      ZFillRR(D, Cx, Y + 134, Tw, 28, 14, FPal.Surface);
      ZStrokeRR(D, Cx + 0.5, Y + 134.5, Tw - 1, 27, 14, FPal.Border, 1);
      ZTextC(D, FText, Chips[I], 11.5, Cx, Y + 134, Tw, 28, FPal.Text, True);
      Cx := Cx + Tw + 8;
    end;
  ZTextL(D, FText, '单进程原生  ·  亮 / 暗双主题  ·  MCP 可接入', 11, X + 24, Y + 174, FPal.TextFaint);

  // --- capabilities card (2 columns, 5 items)
  Y := 372; H := 188;
  ZFillRR(D, X, Y, W, H, C_CARD_R, FPal.Surface);
  ZStrokeRR(D, X + 0.5, Y + 0.5, W - 1, H - 1, C_CARD_R, FPal.Border, 1);
  ZTextL(D, FText, '核心能力', 15, X + 20, Y + 14, FPal.Text, True);
  ZTextR(D, FText, '截图  ·  标注  ·  录屏  ·  MCP', 11.5, X + 20, Y + 17, W - 40, 18, FPal.TextMuted);
  ZBox(D, X + 18, Y + 46, W - 36, 1, FPal.Border);
  ColW := (W - 40 - 20) / 2;
  for I := 0 to 4 do
    begin
      if I < 3 then Col := 0 else Col := 1;
      Row := I - Col * 3;
      Fx := X + 20 + Col * (ColW + 20);
      Cy := Y + 58 + Row * 40;
      ZFillRR(D, Fx, Cy, 24, 24, 8, FPal.AccentSoft);
      ZDrawIcon(D, icCheck, Fx + 12, Cy + 12, 13, FPal.Accent, 2.0);
      ZTextL(D, FText, Feats[I], 12.5, Fx + 34, Cy + 3, FPal.Text);
    end;

  // --- repositories card with clickable link cards
  Y := 572; H := 148;
  ZFillRR(D, X, Y, W, H, C_CARD_R, FPal.Surface);
  ZStrokeRR(D, X + 0.5, Y + 0.5, W - 1, H - 1, C_CARD_R, FPal.Border, 1);
  ZTextL(D, FText, '开源仓库', 15, X + 20, Y + 14, FPal.Text, True);
  ZTextR(D, FText, '源码公开  ·  欢迎 Star / Issue / PR', 11.5, X + 20, Y + 17, W - 40, 18, FPal.TextMuted);

  ColW := (W - 40 - 10) / 2;
  for I := 0 to 1 do
    begin
      if I = 0 then
        begin
          RepoName := 'GitHub';
          RepoUrl := 'https://github.com/PassByYou888/Z-Snap';
          RepoCmd := CMD_ABOUT_GITHUB;
        end
      else
        begin
          RepoName := 'Gitee';
          RepoUrl := 'https://gitee.com/passbyyou888/Z-Snap';
          RepoCmd := CMD_ABOUT_GITEE;
        end;
      Fx := X + 20 + I * (ColW + 10);
      Cy := Y + 50;
      if Hover(RepoCmd) then
        begin
          ZFillRR(D, Fx, Cy, ColW, 46, 10, FPal.Hover);
          ZStrokeRR(D, Fx + 0.5, Cy + 0.5, ColW - 1, 45, 10, FPal.BorderStrong, 1);
        end
      else
        begin
          ZFillRR(D, Fx, Cy, ColW, 46, 10, FPal.Surface2);
          ZStrokeRR(D, Fx + 0.5, Cy + 0.5, ColW - 1, 45, 10, FPal.Border, 1);
        end;
      ZFillRRGradH(D, Fx + 10, Cy + 9, 28, 28, 9, FPal.Accent, FPal.Violet);
      ZDrawIcon(D, icLink, Fx + 24, Cy + 23, 15, FPal.AccentInk, 1.9);
      ZTextL(D, FText, RepoName, 12.5, Fx + 48, Cy + 7, FPal.Text, True);
      ZTextL(D, FText, RepoUrl, 11.5, Fx + 48, Cy + 25, FPal.TextMuted);
      ZDrawIcon(D, icChevronRight, Fx + ColW - 20, Cy + 23, 15, FPal.TextMuted, 1.9);
      AddHot(RepoCmd, Fx, Cy, ColW, 46);
    end;
  ZBox(D, X + 20, Y + 108, W - 40, 1, FPal.Border);
  ZTextL(D, FText, '开源许可  GPL-3.0-or-later   ·   Copyright (C) 2026 老张 (PassByYou888)', 11.5,
    X + 20, Y + 120, FPal.TextMuted);
end;

procedure TZSnapMainForm.PaintToast(D: TDrawEngine);
var
  W, H: Integer;
  Tw, Tx, Ty: Double;
begin
  if (FToastText = '') or (GetTickCount64 >= FToastUntil) then Exit;
  W := Max(1, Surface.ClientWidth);
  H := Max(1, Surface.ClientHeight);
  Tw := ZTextW(FText, FToastText, 13) + 44;
  if Tw > 760 then Tw := 760;
  Tx := C_CONTENT_X + (C_CONTENT_W - Tw) / 2;
  Ty := H - C_STATUS_H - 14 - 42;
  ZFillRR(D, Tx, Ty, Tw, 42, 21, ZColA(FPal.Text, 0.94));
  ZTextC(D, FText, FToastText, 13, Tx, Ty, Tw, 42, FPal.Bg);
end;

// ---------------------------------------------------------------- hotkey / MCP

procedure TZSnapMainForm.RegisterSnapHotkey;
var
  I, Idx, N: Integer;
  Def: TSnapHotkeyDef;
begin
  UnregisterHotKey(Handle, 1);
  FHotkeyOK := False;
  N := SnapHotkeyCount;
  Idx := FSettings.HotkeyIndex;
  for I := 0 to N - 1 do
    begin
      Def := SnapHotkeyDef((Idx + I) mod N);
      if RegisterHotKey(Handle, 1, Def.Mods or ZSNAP_MOD_NOREPEAT, Def.VK) then
        begin
          FHotkeyOK := True;
          FHotkeyLabel := Def.LabelText;
          // remember a fallback preset so the settings chips match the live hotkey
          if ((Idx + I) mod N) <> FSettings.HotkeyIndex then
            begin
              FSettings.HotkeyIndex := (Idx + I) mod N;
              SnapSettingsSave(FSettings);
            end;
          Exit;
        end;
    end;
  Def := SnapHotkeyDef(Idx);
  FHotkeyLabel := Def.LabelText;
end;

procedure TZSnapMainForm.CycleHotkey;
var
  I, N, StartIdx, TryIdx: Integer;
  Def: TSnapHotkeyDef;
begin
  N := SnapHotkeyCount;
  StartIdx := FSettings.HotkeyIndex;
  for I := 1 to N do
    begin
      TryIdx := (StartIdx + I) mod N;
      Def := SnapHotkeyDef(TryIdx);
      UnregisterHotKey(Handle, 1);
      if RegisterHotKey(Handle, 1, Def.Mods or ZSNAP_MOD_NOREPEAT, Def.VK) then
        begin
          FSettings.HotkeyIndex := TryIdx;
          SnapSettingsSave(FSettings);
          FHotkeyOK := True;
          FHotkeyLabel := Def.LabelText;
          ShowToast('全局热键已切换为 ' + Def.LabelText);
          Repaint;
          Exit;
        end;
    end;
  // restore the previous one
  RegisterSnapHotkey;
  ShowToast('没有可用的热键预设，请先关闭占用热键的程序');
  Repaint;
end;

procedure TZSnapMainForm.StartMCP;
begin
  if FMCPRunning then Exit;
  if FMCPCore = nil then
    FMCPCore := TZSnapMCPCore.Create(C_ZSnap_MCP_SERVER, SnapHistoryDir);
  if FMCPServer = nil then
    FMCPServer := TZSnapMCPHttpServer.Create(FMCPCore, '127.0.0.1', C_ZSnap_MCP_HTTP_PATH, FSettings.MCPToken);
  if FMCPServer.Start then
    begin
      FMCPRunning := True;
      FMCPError := '';
    end
  else
    begin
      FMCPRunning := False;
      FMCPError := FMCPError + FMCPServer.LastError;
    end;
end;

procedure TZSnapMainForm.StopMCP;
begin
  if FMCPServer <> nil then
    begin
      try
        FMCPServer.Stop;
      except
      end;
      FreeAndNil(FMCPServer);
    end;
  FMCPRunning := False;
end;

procedure TZSnapMainForm.CopyMcpHttpConfig;
var
  S: string;
begin
  S := '{' + #13#10 +
    '  "mcpServers": {' + #13#10 +
    '    "zsnap": {' + #13#10 +
    '      "url": "http://127.0.0.1:' + IntToStr(C_ZSnap_MCP_HTTP_PORT) + C_ZSnap_MCP_HTTP_PATH + '"' + #13#10 +
    '    }' + #13#10 +
    '  }' + #13#10 + '}';
  try
    Clipboard.AsText := S;
    ShowToast('已复制 HTTP 接入配置到剪贴板');
  except
    ShowToast('复制失败');
  end;
  Repaint;
end;

procedure TZSnapMainForm.CopyMcpStdioConfig;
var
  S, Exe: string;
begin
  Exe := StringReplace(IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + 'zsnap-cli.exe', '\', '\\', [rfReplaceAll]);
  S := '{' + #13#10 +
    '  "mcpServers": {' + #13#10 +
    '    "zsnap": {' + #13#10 +
    '      "command": "' + Exe + '",' + #13#10 +
    '      "args": ["--stdio"]' + #13#10 +
    '    }' + #13#10 +
    '  }' + #13#10 + '}';
  try
    Clipboard.AsText := S;
    ShowToast('已复制 stdio 接入配置到剪贴板');
  except
    ShowToast('复制失败');
  end;
  Repaint;
end;

// ---------------------------------------------------------------- actions

function TZSnapMainForm.SaveRasterToDir(R: TMRaster): string;
var
  Fn, P: string;
begin
  Result := '';
  if R = nil then Exit;
  SnapEnsureDir(FSettings.SaveDir);
  Fn := 'ZSnap_' + SnapDefaultCaptureName(FSettings.SaveFormat) + SnapFormatExt(FSettings.SaveFormat);
  P := IncludeTrailingPathDelimiter(FSettings.SaveDir) + Fn;
  if SnapSaveRaster(R, P, FSettings.SaveFormat, FSettings.JpegQuality) then
      Result := P;
end;

function TZSnapMainForm.RunOverlay(out Kind: TSnapResultKind;
  out AnimRect: Windows.TRect): TMRaster;
var
  Shot: TMRaster;
  V: Windows.TRect;
  Ovl: TZSnapOverlayForm;
begin
  Result := nil;
  Kind := srNone;
  FillChar(AnimRect, SizeOf(AnimRect), 0);
  if FInCapture then Exit;
  FInCapture := True;
  try
    if Visible then Hide;
    Shot := SnapCaptureFullScreen;
    if Shot = nil then Exit;
    V := SnapVirtualScreen;
    Ovl := TZSnapOverlayForm.Create(nil);
    try
      Ovl.Prepare(Shot, V.Left, V.Top);
      Shot := nil; // owned by overlay from now on
      Ovl.ShowModal;
      Kind := Ovl.ResultKind;
      AnimRect := Ovl.ResultRect;
      Result := Ovl.ResultRaster;
      Ovl.ResultRaster := nil;
    finally
      Ovl.Free;
    end;
  finally
    FInCapture := False;
  end;
end;

procedure TZSnapMainForm.DoAnimCapture(const AnimRect: Windows.TRect; ARestoreMain: Boolean);
var
  Opt: TSnapAnimOptions;
  Rec: TSnapAnimRecorder;
  Hud: TZSnapRecForm;
  OutPath, FileName, Msg: string;
  WasHidden: Boolean;
  N: Integer;
  Dir: string;
begin
  if (AnimRect.Right <= AnimRect.Left) or (AnimRect.Bottom <= AnimRect.Top) then Exit;
  WasHidden := not ARestoreMain;
  if Visible then Hide;
  Opt := SnapAnimDefaultOptions;
  Opt.FPS := EnsureRange(FSettings.GifFps, 1, 30);
  Opt.MaxSeconds := EnsureRange(FSettings.GifMaxSeconds, 1, 600);
  Opt.Colors := EnsureRange(FSettings.GifColors, 2, 256);
  case FSettings.GifBackend of
    gbDXGI: Opt.Backend := sabDXGI;
    gbGDI: Opt.Backend := sabGDI;
  else
    Opt.Backend := sabAuto;
  end;

  Dir := FSettings.SaveDir;
  SnapEnsureDir(Dir);
  FileName := 'ZSnap_Anim_' + FormatDateTime('yyyymmdd_hhnnss', Now) + '.gif';
  OutPath := IncludeTrailingPathDelimiter(Dir) + FileName;
  N := 1;
  while FileExists(OutPath) do
    begin
      Inc(N);
      FileName := 'ZSnap_Anim_' + FormatDateTime('yyyymmdd_hhnnss', Now) +
        '_' + IntToStr(N) + '.gif';
      OutPath := IncludeTrailingPathDelimiter(Dir) + FileName;
    end;

  Msg := '';
  Rec := TSnapAnimRecorder.Create(AnimRect, Opt, OutPath);
  Hud := TZSnapRecForm.Create(Application);
  try
    if not Rec.Start then
      begin
        ShowToast('动图录制启动失败：' + Rec.LastError);
        Repaint;
        Exit;
      end;
    Hud.StartRecording(Rec, Types.Rect(AnimRect.Left, AnimRect.Top,
      AnimRect.Right, AnimRect.Bottom));
    if Hud.ErrorText = '' then
        Hud.ShowModal;
    if Hud.WasSaved then
      begin
        Msg := '已保存动图：' + ExtractFileName(Hud.SavedFile) + ' · ' +
          IntToStr(Hud.SavedFrames) + ' 帧 · ' +
          SnapAnimBackendText(Hud.SavedBackend);
      end
    else if Hud.ErrorText <> '' then
        Msg := '动图录制失败：' + Hud.ErrorText;
  finally
    Hud.Free;
    Rec.Free;
  end;
  if not WasHidden then
    begin
      Show;
      BringToFront;
      if Msg <> '' then ShowToast(Msg);
      Repaint;
    end
  else if Msg <> '' then
    begin
      try
        TrayIcon.Hint := 'Z-Snap 动图 — ' + Msg;
      except
      end;
    end;
end;

procedure TZSnapMainForm.DoVideoCapture(const AnimRect: Windows.TRect; ARestoreMain: Boolean);
var
  Opt: TSnapVideoOptions;
  Rec: TSnapVideoRecorder;
  Hud: TZSnapRecForm;
  Ed: TZSnapVideoEditForm;
  OutPath, FileName, Msg, Ext, SavedPath: string;
  WasHidden: Boolean;
  N: Integer;
  Dir: string;
begin
  if (AnimRect.Right <= AnimRect.Left) or (AnimRect.Bottom <= AnimRect.Top) then Exit;
  WasHidden := not ARestoreMain;
  if Visible then Hide;
  Opt := SnapVideoDefaultOptions;
  Opt.Codec := FSettings.VideoCodec;
  Opt.Container := FSettings.VideoContainer;
  Opt.FPS := EnsureRange(FSettings.VideoFps, 1, 30);
  Opt.MaxSeconds := EnsureRange(FSettings.VideoMaxSeconds, 1, 3600);
  Opt.BitrateKbps := EnsureRange(FSettings.VideoBitrateKbps, 500, 40000);
  Opt.AudioEnabled := FSettings.VideoAudioEnabled;
  Opt.Backend := sabAuto;

  Dir := FSettings.SaveDir;
  SnapEnsureDir(Dir);
  Ext := SnapVideoContainerExt(Opt.Container);  // includes leading dot (.mp4/.mkv)
  FileName := 'ZSnap_Video_' + FormatDateTime('yyyymmdd_hhnnss', Now) + Ext;
  OutPath := IncludeTrailingPathDelimiter(Dir) + FileName;
  N := 1;
  while FileExists(OutPath) do
    begin
      Inc(N);
      FileName := 'ZSnap_Video_' + FormatDateTime('yyyymmdd_hhnnss', Now) +
        '_' + IntToStr(N) + Ext;
      OutPath := IncludeTrailingPathDelimiter(Dir) + FileName;
    end;

  Msg := '';
  SavedPath := '';
  Rec := TSnapVideoRecorder.Create(AnimRect, Opt, OutPath);
  Hud := TZSnapRecForm.Create(Application);
  try
    Hud.StartVideoRecording(Rec, Types.Rect(AnimRect.Left, AnimRect.Top,
      AnimRect.Right, AnimRect.Bottom));
    if Hud.ErrorText = '' then
        Hud.ShowModal;
    if Hud.WasSaved then
      begin
        SavedPath := Hud.SavedFile;
        Msg := '已保存视频：' + ExtractFileName(Hud.SavedFile) + ' · ' +
          SnapVideoCodecLabel(Opt.Codec) + ' · ' + IntToStr(Hud.SavedFrames) + ' 帧';
        if Rec.AudioCaptured then
          Msg := Msg + ' · 含系统声音'
        else if Opt.AudioEnabled then
          Msg := Msg + ' · 未捕获系统声音（设备不可用）';
      end
    else if Hud.ErrorText <> '' then
        Msg := '视频录制失败：' + Hud.ErrorText;
  finally
    Hud.Free;
    Rec.Free;
  end;
  // open the timeline editor automatically for a freshly recorded clip
  if (SavedPath <> '') and FileExists(SavedPath) then
    begin
      Ed := TZSnapVideoEditForm.Create(Application);
      try
        Ed.ShotcutConfigured := FSettings.ShotcutExe;
        Ed.LoadVideo(SavedPath, Opt.Codec, Opt.Container, Opt.Fps,
          Opt.BitrateKbps, Opt.AudioEnabled);
        Ed.ShowModal;
      finally
        Ed.Free;
      end;
    end;
  if not WasHidden then
    begin
      Show;
      BringToFront;
      if Msg <> '' then ShowToast(Msg);
      Repaint;
    end
  else if Msg <> '' then
    begin
      try
        TrayIcon.Hint := 'Z-Snap 视频 — ' + Msg;
      except
      end;
    end;
end;

function TZSnapMainForm.ResolvePaintFEExe: string;
var
  Env, Dir, P: string;
  Cands: array of string;
  I: Integer;
procedure AddCand(const S: string);
begin
  if Trim(S) = '' then Exit;
  SetLength(Cands, Length(Cands) + 1);
  Cands[High(Cands)] := S;
end;
begin
  Result := '';
  if (Trim(FSettings.PaintFEExe) <> '') and FileExists(Trim(FSettings.PaintFEExe)) then
      Exit(Trim(FSettings.PaintFEExe));
  Env := Trim(SysUtils.GetEnvironmentVariable('ZSNAP_PAINTFE_EXE'));
  if (Env <> '') and FileExists(Env) then Exit(Env);
  Dir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
  AddCand(Dir + 'PaintFE\PaintFE.exe');
  AddCand(Dir + 'PaintFE.exe');
  AddCand(Dir + '..\PaintFE\PaintFE.exe');
  AddCand(Dir + '..\PaintFE-LF\Binary\engine\PaintFE.exe');
  AddCand(ExpandFileName(Dir + '..\..\..\..\PaintFE-LF\Binary\engine\PaintFE.exe'));
  AddCand(IncludeTrailingPathDelimiter(SysUtils.GetEnvironmentVariable('LOCALAPPDATA')) +
    'PaintFE-LF\PaintFE.exe');
  AddCand(IncludeTrailingPathDelimiter(SysUtils.GetEnvironmentVariable('ProgramFiles')) +
    'PaintFE-LF\PaintFE.exe');
  for I := 0 to High(Cands) do
    begin
      P := ExpandFileName(Cands[I]);
      if FileExists(P) then Exit(P);
    end;
end;

procedure TZSnapMainForm.ChoosePaintFEExe;
var
  Dlg: TOpenDialog;
begin
  Dlg := TOpenDialog.Create(nil);
  try
    Dlg.Title := '选择改版 PaintFE 编辑器（支持 --return-output）';
    Dlg.Filter := 'PaintFE 编辑器 (PaintFE.exe)|PaintFE.exe|可执行文件 (*.exe)|*.exe';
    Dlg.InitialDir := ExtractFilePath(ResolvePaintFEExe);
    if not Dlg.Execute then Exit;
    if Dlg.FileName <> '' then
      begin
        FSettings.PaintFEExe := Dlg.FileName;
        SnapSettingsSave(FSettings);
        ShowToast('PaintFE 编辑器路径已更新');
        Repaint;
      end;
  finally
    Dlg.Free;
  end;
end;

procedure TZSnapMainForm.ChooseShotcutExe;
var
  Dlg: TOpenDialog;
begin
  Dlg := TOpenDialog.Create(nil);
  try
    Dlg.Title := '选择 Z-Shotcut-LF 视频编辑器（shotcut.exe）';
    Dlg.Filter := 'Z-Shotcut-LF 编辑器 (shotcut.exe)|shotcut.exe|可执行文件 (*.exe)|*.exe';
    Dlg.InitialDir := ExtractFilePath(ResolveShotcutVideoExe(FSettings.ShotcutExe));
    if not Dlg.Execute then Exit;
    if Dlg.FileName <> '' then
      begin
        FSettings.ShotcutExe := Dlg.FileName;
        SnapSettingsSave(FSettings);
        ShowToast('Z-Shotcut-LF 编辑器路径已更新');
        Repaint;
      end;
  finally
    Dlg.Free;
  end;
end;

procedure TZSnapMainForm.CleanupEditFiles;
begin
  if (FEditInput <> '') and FileExists(FEditInput) then SysUtils.DeleteFile(FEditInput);
  if (FEditOutput <> '') and FileExists(FEditOutput) then SysUtils.DeleteFile(FEditOutput);
  if (FEditMeta <> '') and FileExists(FEditMeta) then SysUtils.DeleteFile(FEditMeta);
  FEditInput := ''; FEditOutput := ''; FEditMeta := '';
end;

procedure TZSnapMainForm.FallbackOriginalAfterEdit;
var
  R: TMRaster;
  Item: TSnapHistoryItem;
  Saved: string;
begin
  R := FEditOriginal;
  FEditOriginal := nil;
  if R = nil then Exit;
  if SnapHistoryAdd(R, 'hotkey', Item, FSettings.HistoryLimit) then
    begin
      RefreshHistory(True);
      FSelected := 0;
      FScrollY := 0;
      ClampScroll;
      EnsureThumbs;
    end;
  SnapSetClipboardImage(R);
  if FSettings.AutoSave then
    begin
      Saved := SaveRasterToDir(R);
      if Saved <> '' then ;
    end;
  R.Free;
end;

procedure TZSnapMainForm.StartPaintFEEdit(R: TMRaster; const ForHistoryId: string;
  ARestoreMain: Boolean);
var
  Exe, Tag: string;
  Ok: Boolean;
begin
  if R = nil then Exit;
  if FEditHost <> nil then
    begin
      ShowToast('已有 PaintFE 编辑会话正在进行');
      Exit;
    end;
  FEditHistoryId := ForHistoryId;
  FEditWasHidden := ARestoreMain;
  if ForHistoryId = '' then
      FEditOriginal := R
  else
      FEditOriginal := nil;

  SnapEnsureDir(IncludeTrailingPathDelimiter(SnapAppDataDir) + 'edit');
  Tag := FormatDateTime('yyyymmdd_hhnnsszzz', Now) + '_' + IntToHex(Random($FFFF), 4);
  FEditInput := IncludeTrailingPathDelimiter(SnapAppDataDir) + 'edit\edit_' + Tag + '_in.png';
  FEditOutput := IncludeTrailingPathDelimiter(SnapAppDataDir) + 'edit\edit_' + Tag + '_out.png';
  FEditMeta := FEditOutput + '.meta.json';

  Ok := SnapSaveRaster(R, FEditInput, sfPNG, 100);
  if ForHistoryId <> '' then R.Free; // history edit keeps the original file untouched
  if not Ok then
    begin
      ShowToast('无法写入临时编辑输入文件');
      if FEditHistoryId = '' then FallbackOriginalAfterEdit;
      FEditHistoryId := '';
      Exit;
    end;

  Exe := ResolvePaintFEExe;
  if Exe = '' then
    begin
      ShowToast('未找到 PaintFE 编辑器：请在设置页选择带「完成并返回」的 PaintFE-LF');
      if FEditHistoryId = '' then FallbackOriginalAfterEdit;
      CleanupEditFiles;
      FEditHistoryId := '';
      if FEditWasHidden then Show;
      Repaint;
      Exit;
    end;

  FEditHost := TPaintFEEditorHost.Create(Exe);
  if not FEditHost.Launch(FEditInput, FEditOutput, FEditMeta, 'png', 0, True) then
    begin
      ShowToast('启动 PaintFE 失败：' + FEditHost.LastError);
      FreeAndNil(FEditHost);
      if FEditHistoryId = '' then FallbackOriginalAfterEdit;
      CleanupEditFiles;
      FEditHistoryId := '';
      if FEditWasHidden then Show;
      Repaint;
      Exit;
    end;

  if Visible then Hide;
  FEditTimer.Enabled := True;
  ShowToast('已在 PaintFE 中打开，编辑后点「完成并返回」');
end;

procedure TZSnapMainForm.EditTimerTimer(Sender: TObject);
var
  Res: TPaintFEReturnResult;
begin
  if FEditHost = nil then
    begin
      FEditTimer.Enabled := False;
      Exit;
    end;
  if not FEditHost.CheckCompleted(Res) then Exit;
  FEditTimer.Enabled := False;
  FinishPaintFEEdit(Res);
end;

procedure TZSnapMainForm.FinishPaintFEEdit(const Res: TPaintFEReturnResult);
var
  R: TMRaster;
  Item: TSnapHistoryItem;
  Saved, Msg: string;
  WasCapture: Boolean;
begin
  if FEditHost <> nil then FreeAndNil(FEditHost);
  FEditTimer.Enabled := False;
  WasCapture := FEditHistoryId = '';
  Msg := '';
  if Res.Success and FileExists(Res.OutputFile) then
    begin
      R := TMRaster.Create;
      try
        R.LoadFromFile(Res.OutputFile);
        if (R.Width <= 0) or (R.Height <= 0) then FreeAndNil(R);
      except
        FreeAndNil(R);
      end;
      if R <> nil then
        begin
          if not WasCapture then
            begin
              if SnapHistoryReplace(FEditHistoryId, R, Item) then
                begin
                  RefreshHistory(False);
                  Msg := 'PaintFE 编辑完成，已更新当前截图 · ' +
                    IntToStr(R.Width) + ' × ' + IntToStr(R.Height);
                end
              else
                  Msg := '编辑结果写回历史失败';
            end
          else
            begin
              if SnapHistoryAdd(R, 'paintfe', Item, FSettings.HistoryLimit) then
                begin
                  RefreshHistory(True);
                  FSelected := 0;
                  FScrollY := 0;
                  ClampScroll;
                  EnsureThumbs;
                end;
              if SnapSetClipboardImage(R) then
                  Msg := 'PaintFE 编辑完成，已应用并复制到剪贴板 · ' +
                    IntToStr(R.Width) + ' × ' + IntToStr(R.Height)
              else
                  Msg := 'PaintFE 编辑完成，已应用';
              if FSettings.AutoSave then
                begin
                  Saved := SaveRasterToDir(R);
                  if Saved <> '' then Msg := Msg + '，并已保存';
                end;
            end;
          R.Free;
        end
      else
        begin
          if WasCapture then FallbackOriginalAfterEdit;
          Msg := '编辑器返回成功但无法读取输出图片，已保留原图';
        end;
    end
  else
    begin
      if Res.Status = phsCancelled then
        begin
          if WasCapture then
            begin
              FallbackOriginalAfterEdit;
              Msg := '已取消 PaintFE 编辑，保留原截图';
            end
          else
              Msg := '已取消 PaintFE 编辑，保留原历史图片';
        end
      else
        begin
          if WasCapture then FallbackOriginalAfterEdit;
          if Res.Message <> '' then
              Msg := 'PaintFE 编辑未完成：' + Res.Message
          else
              Msg := 'PaintFE 编辑未完成（' + Res.StatusText + '）';
          if WasCapture then Msg := Msg + '，已保留原截图';
        end;
    end;
  if FEditOriginal <> nil then FreeAndNil(FEditOriginal);
  CleanupEditFiles;
  FEditHistoryId := '';
  if FEditWasHidden then
    begin
      Show;
      BringToFront;
    end;
  FEditWasHidden := False;
  if Msg <> '' then ShowToast(Msg);
  Repaint;
end;

procedure TZSnapMainForm.DoHistoryEdit(Idx: Integer);
var
  R: TMRaster;
begin
  if (Idx < 0) or (Idx > High(FItems)) then Exit;
  R := SnapHistoryLoad(FItems[Idx]);
  if R = nil then
    begin
      ShowToast('历史文件不存在');
      Repaint;
      Exit;
    end;
  StartPaintFEEdit(R, FItems[Idx].Id, True);
end;

procedure TZSnapMainForm.DoCaptureAction;
var
  R: TMRaster;
  Kind: TSnapResultKind;
  AnimRect: Windows.TRect;
  Item: TSnapHistoryItem;
  Saved, Msg: string;
  Pin: TZSnapPinForm;
  WasHidden: Boolean;
begin
  WasHidden := not Visible;
  try
    R := RunOverlay(Kind, AnimRect);
  except
    on E: Exception do
      begin
        ShowToast('截屏失败: ' + E.Message);
        Repaint;
        Exit;
      end;
  end;
  if Kind = srAnim then
    begin
      if R <> nil then R.Free;
      DoAnimCapture(AnimRect, not WasHidden);
      Exit;
    end;
  if Kind = srVideo then
    begin
      if R <> nil then R.Free;
      DoVideoCapture(AnimRect, not WasHidden);
      Exit;
    end;
  if Kind = srEdit then
    begin
      // hand the flattened capture to PaintFE; original is kept as fallback
      StartPaintFEEdit(R, '', not WasHidden);
      R := nil;
      Exit;
    end;
  if (R = nil) or (Kind = srNone) then
    begin
      if R <> nil then R.Free;
      // Cancel / empty result: restore the main window if capture was started
      // from the visible UI (do not pop it up when invoked from hotkey/tray).
      if not WasHidden then
        begin
          Show;
          BringToFront;
          Repaint;
        end;
      Exit;
    end;
  // record into local history library
  if SnapHistoryAdd(R, 'hotkey', Item, FSettings.HistoryLimit) then
    begin
      RefreshHistory(True);
      FSelected := 0;
      FScrollY := 0;
      ClampScroll;
      EnsureThumbs;
    end;
  Msg := '';
  case Kind of
    srCopy:
      begin
        if SnapSetClipboardImage(R) then
        begin
          Msg := '已复制到剪贴板 · ' + IntToStr(R.Width) + ' × ' + IntToStr(R.Height);
          if FSettings.AutoSave then
            begin
              Saved := SaveRasterToDir(R);
              if Saved <> '' then
                Msg := Msg + '，并已保存';
            end;
        end
        else
            Msg := '写入剪贴板失败';
      end;
    srSave:
      begin
        Saved := SaveRasterToDir(R);
        if Saved <> '' then
          begin
            Msg := '已保存：' + ExtractFileName(Saved);
            if FSettings.AutoCopy then SnapSetClipboardImage(R);
          end
        else
            Msg := '保存失败，请检查保存目录';
      end;
    srPin:
      begin
        Pin := TZSnapPinForm.Create(Application);
        Pin.SetRaster(R);
        R := nil; // owned by pin window
        Pin.Show;
        Msg := '已固定到桌面 · 双击关闭';
      end;
  end;
  if R <> nil then FreeAndNil(R);
  if not WasHidden then
    begin
      Show;
      BringToFront;
      if Msg <> '' then ShowToast(Msg);
      Repaint;
    end
  else if Msg <> '' then
    begin
      // started from tray / hotkey while hidden: surface the result as a tray hint
      try
        TrayIcon.Hint := 'Z-Snap 截图 — ' + Msg;
      except
      end;
    end;
end;

procedure TZSnapMainForm.HandleMCPCaptureRequest;
var
  R: TMRaster;
  Kind: TSnapResultKind;
  AnimRect: Windows.TRect;
  Item: TSnapHistoryItem;
begin
  R := nil;
  try
    R := RunOverlay(Kind, AnimRect);
    if (R <> nil) and (Kind <> srNone) then
      begin
        SnapHistoryAdd(R, 'mcp:region', Item, FSettings.HistoryLimit);
        RefreshHistory(True);
        FSelected := 0;
        ClampScroll;
        EnsureThumbs;
      end;
  except
    on E: Exception do
      begin
        if R <> nil then FreeAndNil(R);
        R := nil;
      end;
  end;
  GMCPCapResult := R;
  if GMCPCapEvent <> 0 then SetEvent(GMCPCapEvent);
  if Visible then Repaint;
end;

procedure TZSnapMainForm.DoHistoryCopy(Idx: Integer);
var
  R: TMRaster;
begin
  if (Idx < 0) or (Idx > High(FItems)) then Exit;
  R := SnapHistoryLoad(FItems[Idx]);
  if R = nil then
    begin
      ShowToast('历史文件不存在');
      Repaint;
      Exit;
    end;
  if SnapSetClipboardImage(R) then
      ShowToast('已复制到剪贴板 · ' + IntToStr(R.Width) + ' × ' + IntToStr(R.Height))
  else
      ShowToast('写入剪贴板失败');
  R.Free;
  Repaint;
end;

procedure TZSnapMainForm.DoHistorySave(Idx: Integer);
var
  R: TMRaster;
  Dlg: TSaveDialog;
  Fn: string;
begin
  if (Idx < 0) or (Idx > High(FItems)) then Exit;
  Dlg := TSaveDialog.Create(nil);
  try
    Dlg.InitialDir := FSettings.SaveDir;
    Dlg.FileName := FItems[Idx].Id + SnapFormatExt(FSettings.SaveFormat);
    Dlg.DefaultExt := StringReplace(SnapFormatExt(FSettings.SaveFormat), '.', '', []);
    Dlg.Filter := 'PNG 图片 (*.png)|*.png|JPEG 图片 (*.jpg)|*.jpg|WebP 图片 (*.webp)|*.webp';
    Dlg.FilterIndex := Ord(FSettings.SaveFormat) + 1;
    Dlg.Options := [ofOverwritePrompt, ofHideReadOnly];
    if not Dlg.Execute then Exit;
    Fn := Dlg.FileName;
  finally
    Dlg.Free;
  end;
  R := SnapHistoryLoad(FItems[Idx]);
  if R = nil then
    begin
      ShowToast('历史文件不存在');
      Repaint;
      Exit;
    end;
  if SnapSaveRaster(R, Fn, FormatForExt(Fn), FSettings.JpegQuality) then
      ShowToast('已另存为：' + ExtractFileName(Fn))
  else
      ShowToast('保存失败');
  R.Free;
  Repaint;
end;

procedure TZSnapMainForm.DoHistoryPin(Idx: Integer);
var
  R: TMRaster;
  Pin: TZSnapPinForm;
begin
  if (Idx < 0) or (Idx > High(FItems)) then Exit;
  R := SnapHistoryLoad(FItems[Idx]);
  if R = nil then
    begin
      ShowToast('历史文件不存在');
      Repaint;
      Exit;
    end;
  Pin := TZSnapPinForm.Create(Application);
  Pin.SetRaster(R);
  Pin.Show;
  ShowToast('已固定到桌面 · 双击关闭');
  Repaint;
end;

procedure TZSnapMainForm.DoHistoryDelete(Idx: Integer);
begin
  if (Idx < 0) or (Idx > High(FItems)) then Exit;
  SnapHistoryDelete(FItems[Idx].Id);
  RefreshHistory(False);
  FSelected := -1;
  ShowToast('已删除该条历史');
  Repaint;
end;

procedure TZSnapMainForm.DoClearHistory;
begin
  if Length(FItems) = 0 then Exit;
  if MessageDlg('确定清空全部截图历史吗？此操作会删除历史库中的全部文件，且不可恢复。',
    mtConfirmation, [mbYes, mbNo], 0) <> mrYes then Exit;
  SnapHistoryClear;
  RefreshHistory(True);
  FSelected := -1;
  ShowToast('截图历史已清空');
  Repaint;
end;

procedure TZSnapMainForm.ChooseSaveDir;
var
  Dlg: TSelectDirectoryDialog;
begin
  Dlg := TSelectDirectoryDialog.Create(nil);
  try
    Dlg.InitialDir := FSettings.SaveDir;
    if not Dlg.Execute then Exit;
    if Dlg.FileName <> '' then
      begin
        FSettings.SaveDir := ExcludeTrailingPathDelimiter(Dlg.FileName);
        SnapSettingsSave(FSettings);
        ShowToast('保存目录已更新');
        Repaint;
      end;
  finally
    Dlg.Free;
  end;
end;

procedure TZSnapMainForm.ExecuteCmd(Cmd: Integer);
begin
  if (Cmd >= CMD_ITEM_BASE) and (Cmd < CMD_ITEM_BASE + 10000) then
    begin
      SelectItem(Cmd - CMD_ITEM_BASE);
      Exit;
    end;
  if (Cmd >= CMD_NAV_BASE) and (Cmd <= CMD_NAV_BASE + 3) then
    begin
      NavTo(Cmd - CMD_NAV_BASE);
      Exit;
    end;
  if (Cmd >= CMD_HOTKEY_BASE) and (Cmd < CMD_HOTKEY_BASE + 4) then
    begin
      FSettings.HotkeyIndex := Cmd - CMD_HOTKEY_BASE;
      SnapSettingsSave(FSettings);
      RegisterSnapHotkey;
      ShowToast('全局热键：' + FHotkeyLabel + IfThenStr(FHotkeyOK, '', '（被占用）'));
      Repaint;
      Exit;
    end;
  if (Cmd >= CMD_FORMAT_BASE) and (Cmd < CMD_FORMAT_BASE + 3) then
    begin
      FSettings.SaveFormat := TSnapSaveFormat(Cmd - CMD_FORMAT_BASE);
      SnapSettingsSave(FSettings);
      ShowToast('默认保存格式：' + SnapFormatLabel(FSettings.SaveFormat));
      Repaint;
      Exit;
    end;
  if (Cmd >= CMD_THEME_BASE) and (Cmd < CMD_THEME_BASE + 2) then
    begin
      FSettings.ThemeOpt := TSnapThemeOpt(Cmd - CMD_THEME_BASE);
      SnapSettingsSave(FSettings);
      ApplyTheme;
      if FSettings.ThemeOpt = tmDark then ShowToast('界面主题：暗色')
      else ShowToast('界面主题：亮色');
      Repaint;
      Exit;
    end;
  if (Cmd >= CMD_GIF_FPS_BASE) and (Cmd < CMD_GIF_FPS_BASE + 4) then
    begin
      FSettings.GifFps := GifFpsTable[Cmd - CMD_GIF_FPS_BASE];
      SnapSettingsSave(FSettings);
      ShowToast('动图帧率：' + IntToStr(FSettings.GifFps) + ' fps');
      Repaint;
      Exit;
    end;
  if (Cmd >= CMD_GIF_COLOR_BASE) and (Cmd < CMD_GIF_COLOR_BASE + 3) then
    begin
      FSettings.GifColors := GifColorTable[Cmd - CMD_GIF_COLOR_BASE];
      SnapSettingsSave(FSettings);
      ShowToast('动图色彩：' + IntToStr(FSettings.GifColors) + ' 色');
      Repaint;
      Exit;
    end;
  if (Cmd >= CMD_GIF_BACKEND_BASE) and (Cmd < CMD_GIF_BACKEND_BASE + 3) then
    begin
      FSettings.GifBackend := TSnapGifBackend(Cmd - CMD_GIF_BACKEND_BASE);
      SnapSettingsSave(FSettings);
      ShowToast('动图捕获引擎：' + GifBackendCaps[Cmd - CMD_GIF_BACKEND_BASE]);
      Repaint;
      Exit;
    end;
  if (Cmd >= CMD_VID_FPS_BASE) and (Cmd < CMD_VID_FPS_BASE + 4) then
    begin
      FSettings.VideoFps := VideoFpsTable[Cmd - CMD_VID_FPS_BASE];
      SnapSettingsSave(FSettings);
      ShowToast('视频帧率：' + IntToStr(FSettings.VideoFps) + ' fps');
      Repaint;
      Exit;
    end;
  if (Cmd >= CMD_VID_BITRATE_BASE) and (Cmd < CMD_VID_BITRATE_BASE + 5) then
    begin
      FSettings.VideoBitrateKbps := VideoBitrateTable[Cmd - CMD_VID_BITRATE_BASE];
      SnapSettingsSave(FSettings);
      ShowToast('视频码率：' + SnapVideoBitrateLabel(FSettings.VideoBitrateKbps));
      Repaint;
      Exit;
    end;
  if (Cmd >= CMD_VID_CODEC_BASE) and (Cmd < CMD_VID_CODEC_BASE + 2) then
    begin
      if Cmd = CMD_VID_CODEC_BASE then FSettings.VideoCodec := vcH264
      else FSettings.VideoCodec := vcH265;
      SnapSettingsSave(FSettings);
      ShowToast('视频编码：' + SnapVideoCodecLabel(FSettings.VideoCodec));
      Repaint;
      Exit;
    end;
  if (Cmd >= CMD_VID_CONTAINER_BASE) and (Cmd < CMD_VID_CONTAINER_BASE + 2) then
    begin
      if Cmd = CMD_VID_CONTAINER_BASE then FSettings.VideoContainer := vctMP4
      else FSettings.VideoContainer := vctMKV;
      SnapSettingsSave(FSettings);
      ShowToast('视频封装：' + Copy(UpperCase(SnapVideoContainerExt(FSettings.VideoContainer)), 2, 8));
      Repaint;
      Exit;
    end;
  if Cmd = CMD_VID_AUDIO then
    begin
      FSettings.VideoAudioEnabled := not FSettings.VideoAudioEnabled;
      SnapSettingsSave(FSettings);
      if FSettings.VideoAudioEnabled then ShowToast('录制系统声音：开')
      else ShowToast('录制系统声音：关');
      Repaint;
      Exit;
    end;
  Case Cmd of
    CMD_CAPTURE, CMD_EMPTY_CAPTURE: DoCaptureAction;
    CMD_CLEAR_HISTORY: DoClearHistory;
    CMD_ITEM_COPY: DoHistoryCopy(FSelected);
    CMD_ITEM_SAVE: DoHistorySave(FSelected);
    CMD_ITEM_PIN: DoHistoryPin(FSelected);
    CMD_ITEM_EDIT: DoHistoryEdit(FSelected);
    CMD_ITEM_DELETE: DoHistoryDelete(FSelected);
    CMD_PAINTFE_CHOOSE: ChoosePaintFEExe;
    CMD_PAINTFE_AUTO:
      begin
        if ResolvePaintFEExe <> '' then
            ShowToast('已找到 PaintFE：' + AbbrevPath(ResolvePaintFEExe))
        else
            ShowToast('未探测到 PaintFE，请点击「选择…」手动指定');
        Repaint;
      end;
    CMD_SHOTCUT_CHOOSE: ChooseShotcutExe;
    CMD_SHOTCUT_AUTO:
      begin
        if ResolveShotcutVideoExe(FSettings.ShotcutExe) <> '' then
            ShowToast('已找到 Z-Shotcut-LF：' + AbbrevPath(ResolveShotcutVideoExe(FSettings.ShotcutExe)))
        else
            ShowToast('未探测到 Z-Shotcut-LF，请点击「选择…」指定 shotcut.exe');
        Repaint;
      end;
    CMD_ITEM_FOLDER:
      begin
        SnapOpenFolder(SnapHistoryDir);
        ShowToast('已打开历史库目录');
        Repaint;
      end;
    CMD_THEME_TOGGLE:
      begin
        if FThemeDark then FSettings.ThemeOpt := tmLight else FSettings.ThemeOpt := tmDark;
        SnapSettingsSave(FSettings);
        ApplyTheme;
        Repaint;
      end;
    CMD_MIN: Hide;
    CMD_CLOSE: Hide;
    CMD_HOTKEY_CYCLE: CycleHotkey;
    CMD_AUTOSAVE:
      begin
        FSettings.AutoSave := not FSettings.AutoSave;
        SnapSettingsSave(FSettings);
        ShowToast('自动保存：' + IfThenStr(FSettings.AutoSave, '开', '关'));
        Repaint;
      end;
    CMD_AUTOCOPY:
      begin
        FSettings.AutoCopy := not FSettings.AutoCopy;
        SnapSettingsSave(FSettings);
        ShowToast('自动复制：' + IfThenStr(FSettings.AutoCopy, '开', '关'));
        Repaint;
      end;
    CMD_HIST_MINUS:
      begin
        if FSettings.HistoryLimit > 20 then FSettings.HistoryLimit := FSettings.HistoryLimit - 10;
        SnapSettingsSave(FSettings);
        RefreshHistory(True);
        Repaint;
      end;
    CMD_HIST_PLUS:
      begin
        if FSettings.HistoryLimit < 500 then FSettings.HistoryLimit := FSettings.HistoryLimit + 10;
        SnapSettingsSave(FSettings);
        RefreshHistory(True);
        Repaint;
      end;
    CMD_SAVEDIR_CHANGE: ChooseSaveDir;
    CMD_OPEN_SAVEDIR:
      begin
        SnapOpenFolder(FSettings.SaveDir);
        ShowToast('已打开保存目录');
        Repaint;
      end;
    CMD_DATADIR: SnapOpenFolder(SnapAppDataDir);
    CMD_MCP_TOGGLE:
      begin
        if FMCPRunning then
          begin
            StopMCP;
            ShowToast('MCP 服务已停止');
          end
        else
          begin
            StartMCP;
            if FMCPRunning then ShowToast('MCP 服务已启动 · 127.0.0.1:' + IntToStr(C_ZSnap_MCP_HTTP_PORT))
            else ShowToast('MCP 服务启动失败：' + FMCPError);
          end;
        Repaint;
      end;
    CMD_MCP_COPY_HTTP: CopyMcpHttpConfig;
    CMD_MCP_COPY_STDIO: CopyMcpStdioConfig;
    CMD_ABOUT_GITHUB:
      begin
        ShellExecuteW(0, 'open', PWideChar(WideString('https://github.com/PassByYou888/Z-Snap')),
          nil, nil, SW_SHOWNORMAL);
        ShowToast('已在浏览器打开 GitHub 仓库');
        Repaint;
      end;
    CMD_ABOUT_GITEE:
      begin
        ShellExecuteW(0, 'open', PWideChar(WideString('https://gitee.com/passbyyou888/Z-Snap')),
          nil, nil, SW_SHOWNORMAL);
        ShowToast('已在浏览器打开 Gitee 仓库');
        Repaint;
      end;
  end;
end;

// ---------------------------------------------------------------- mouse

procedure TZSnapMainForm.SurfaceMouseDown(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  Hit: Integer;
begin
  if Button <> mbLeft then Exit;
  Hit := HitTest(X, Y);
  FPressCmd := Hit;
  if Hit = 0 then
    begin
      if Y < C_TOPBAR_H then
        begin
          ReleaseCapture;
          SendMessage(Handle, WM_NCLBUTTONDOWN, HTCAPTION, 0);
        end;
    end;
end;

procedure TZSnapMainForm.SurfaceMouseMove(Sender: TObject; Shift: TShiftState;
  X, Y: Integer);
var
  Hit: Integer;
begin
  Hit := HitTest(X, Y);
  if Hit <> FHoverCmd then
    begin
      FHoverCmd := Hit;
      if Hit <> 0 then Surface.Cursor := crHandPoint
      else Surface.Cursor := crDefault;
      Repaint;
    end;
end;

procedure TZSnapMainForm.SurfaceMouseUp(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  Hit, Cmd: Integer;
begin
  if Button <> mbLeft then Exit;
  Cmd := FPressCmd;
  FPressCmd := 0;
  if Cmd = 0 then Exit;
  Hit := HitTest(X, Y);
  if Hit <> Cmd then Exit;
  ExecuteCmd(Cmd);
end;

procedure TZSnapMainForm.SurfaceDblClick(Sender: TObject);
var
  Hit: Integer;
begin
  Hit := HitTest(Surface.ScreenToClient(Mouse.CursorPos).X, Surface.ScreenToClient(Mouse.CursorPos).Y);
  if (Hit >= CMD_ITEM_BASE) and (Hit < CMD_ITEM_BASE + 10000) then
      DoHistoryCopy(Hit - CMD_ITEM_BASE);
end;

procedure TZSnapMainForm.SurfaceMouseWheel(Sender: TObject; Shift: TShiftState;
  WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
var
  Step: Integer;
begin
  Step := WheelDelta div 120;
  if Step = 0 then
    begin
      if WheelDelta > 0 then Step := 1 else Step := -1;
    end;
  if FPage = 1 then
    begin
      FSettingsScroll := EnsureRange(FSettingsScroll - Step * 80, 0, C_SETTINGS_SCROLL_MAX);
      FHoverCmd := 0;
      Handled := True;
      Repaint;
      Exit;
    end;
  if FPage <> 0 then Exit;
  FScrollY := FScrollY - Step * 110;
  ClampScroll;
  EnsureThumbs;
  FHoverCmd := 0;
  Handled := True;
  Repaint;
end;

// ---------------------------------------------------------------- tray

procedure TZSnapMainForm.TrayIconClick(Sender: TObject);
begin
  Show;
  WindowState := wsNormal;
  BringToFront;
  Repaint;
end;

procedure TZSnapMainForm.MiCaptureClick(Sender: TObject);
begin
  DoCaptureAction;
end;

procedure TZSnapMainForm.MiOpenClick(Sender: TObject);
begin
  TrayIconClick(nil);
end;

procedure TZSnapMainForm.MiExitClick(Sender: TObject);
begin
  FReallyExit := True;
  try
    TrayIcon.Visible := False;
  except
  end;
  Application.Terminate;
end;

initialization
  SnapMCPInteractiveCapture := @MCPRegionBridge;
end.





