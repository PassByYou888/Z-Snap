unit Z.Snap.WinCapture;

{
  Z-Snap whole-window capture for Windows.

  Three backends are tried in order:
    1. Windows Graphics Capture (Win10 1803+): reads the DWM surface of the
       target window, so occluded windows are captured in full.  Uses direct
       COM vtable calls (no C++/WinRT runtime dependency) and a staging D3D11
       texture to copy pixels back to a TMRaster.
    2. PrintWindow(PW_RENDERFULLCONTENT) then PrintWindow(0): works on older
       Windows and for windows that WGC refuses (e.g. certain system windows).
    3. BitBlt(GetWindowDC): last resort; on DWM systems it also reads the
       window's own surface, on older systems only visible pixels.

  Window picking enumerates top-level windows in Z-order and skips our own
  process (the full-screen overlay lives in it), minimized windows and DWM
  cloaked windows.  Minimized windows cannot be captured by any of the
  backends; SnapCaptureWindow returns a clear error instead of a black image.
}

{$IFDEF FPC}{$MODE DELPHI}{$H+}{$ENDIF}

interface

uses
  Windows, SysUtils, Classes, Math, Types, Z.MemoryRaster;

type
  TSnapWindowBackend = (swbNone, swbWGC, swbPrintWindow, swbBitBlt);

  TSnapWindowInfo = record
    Hwnd: HWND;
    Pid: DWORD;
    Rect: TRect;
    Title: string;
    ClassName: string;
    Minimized: Boolean;
    Cloaked: Boolean;
  end;
  TSnapWindowInfoArray = array of TSnapWindowInfo;

function SnapWindowVisibleRect(Hwnd: HWND): TRect;
function SnapWindowTitle(Hwnd: HWND): string;
function SnapWindowClassName(Hwnd: HWND): string;
function SnapWindowIsMinimized(Hwnd: HWND): Boolean;
function SnapWindowIsCloaked(Hwnd: HWND): Boolean;
function SnapWindowAtPoint(Pt: TPoint; ExcludePid: DWORD): HWND;
function SnapWindowList: TSnapWindowInfoArray;
function SnapCaptureWindow(Hwnd: HWND; out Backend: TSnapWindowBackend;
  out Err: string): TMRaster;
function SnapWindowBackendText(B: TSnapWindowBackend): string;
var
  ZSnapWinCaptureDiag: string;

implementation

const
  PW_RENDERFULLCONTENT = 2;
  DWMWA_CLOAKED = 14;
  DWMWA_EXTENDED_FRAME_BOUNDS = 9;
  DWM_CLOAKED_APP = 1;
  DWM_CLOAKED_SHELL = 2;
  DWM_CLOAKED_INHERITED = 4;
  SNAP_CAPTUREBLT = $40000000;

  // ---- WinRT / D3D11 constants ----
  RO_INIT_SINGLETHREADED = 0;
  D3D11_DRIVER_TYPE_HARDWARE = 1;
  D3D11_DRIVER_TYPE_WARP = 5;
  D3D11_CREATE_DEVICE_BGRA_SUPPORT = $20;
  D3D11_USAGE_STAGING = 3;
  D3D11_CPU_ACCESS_READ = $20000;
  D3D11_MAP_READ = 1;
  DXGI_FORMAT_B8G8R8A8_UNORM = 87;

  // COM vtable slots (IUnknown = 0..2, IInspectable = 3..5)
  SLOT_RELEASE = 2;
  SLOT_WINRT_CREATE_FRAME_POOL = 6; // IDirect3D11CaptureFramePoolStatics::Create
  SLOT_INTEROP_CREATE_FOR_WINDOW = 3; // IGraphicsCaptureItemInterop
  SLOT_FRAME_GET_SURFACE = 6; // IDirect3D11CaptureFrame::get_Surface
  SLOT_POOL_TRY_GET_NEXT_FRAME = 7;
  SLOT_POOL_CREATE_CAPTURE_SESSION = 10;
  SLOT_ITEM_GET_SIZE = 7;
  SLOT_SESSION_START = 6;
  SLOT_SESSION2_PUT_CURSOR = 7;
  SLOT_SESSION3_PUT_BORDER = 7;
  SLOT_CLOSE = 6; // IClosable::Close
  SLOT_DXGI_ACCESS_GET_INTERFACE = 3; // IDirect3DDxgiInterfaceAccess
  SLOT_DEVICE_CREATE_TEXTURE2D = 5;
  SLOT_CONTEXT_MAP = 14;
  SLOT_CONTEXT_UNMAP = 15;
  SLOT_CONTEXT_COPY_SUBRESOURCE_REGION = 46;
  SLOT_TEXTURE2D_GET_DESC = 10;

type
  TSizeInt32 = record
    Width: Int32;
    Height: Int32;
  end;
  TD3D11Texture2DDesc = record
    Width: UINT;
    Height: UINT;
    MipLevels: UINT;
    ArraySize: UINT;
    Format: UINT;
    SampleCount: UINT;
    SampleQuality: UINT;
    Usage: UINT;
    BindFlags: UINT;
    CPUAccessFlags: UINT;
    MiscFlags: UINT;
  end;
  TD3D11Box = record
    Left, Top, Front, Right, Bottom, Back: UINT;
  end;
  TD3D11MappedSubresource = record
    Data: Pointer;
    RowPitch: UINT;
    DepthPitch: UINT;
  end;

  TComRelease = function(Self: Pointer): ULONG; stdcall;
  TComQueryInterface = function(Self: Pointer; IID: Pointer;
    Obj: PPointer): HResult; stdcall;
  TWindowsCreateString = function(Source: PWideChar; Length: UINT;
    out HString: Pointer): HResult; stdcall;
  TWindowsDeleteString = function(HString: Pointer): HResult; stdcall;
  TRoGetActivationFactory = function(ClassId: Pointer; const IID: TGUID;
    out Factory: Pointer): HResult; stdcall;
  TRoInitialize = function(InitType: Integer): HResult; stdcall;
  TRoUninitialize = procedure; stdcall;
  TD3D11CreateDeviceFn = function(Adapter: Pointer; DriverType: UINT;
    Software: HMODULE; Flags: UINT; pFeatureLevels: PUINT; FeatureLevels: UINT;
    SDKVersion: UINT; out Device: Pointer; out FeatureLevel: UINT;
    out Context: Pointer): HResult; stdcall;
  TFramePoolCreate = function(Self: Pointer; Device: Pointer;
    PixelFormat: Integer; Buffers: Integer; Size: Int64;
    out Pool: Pointer): HResult; stdcall;
  TInteropCreateForWindow = function(Self: Pointer; Hwnd: HWND;
    IID: Pointer; out Item: Pointer): HResult; stdcall;
  TItemGetSize = function(Self: Pointer; out Size: TSizeInt32): HResult; stdcall;
  TFrameGetSurface = function(Self: Pointer; out Surface: Pointer): HResult; stdcall;
  TPoolTryGetNextFrame = function(Self: Pointer; out Frame: Pointer): HResult; stdcall;
  TPoolCreateSession = function(Self: Pointer; Item: Pointer;
    out Session: Pointer): HResult; stdcall;
  TSessionStart = function(Self: Pointer): HResult; stdcall;
  TSessionPutBool = function(Self: Pointer; Value: LongBool): HResult; stdcall;
  TClosableClose = function(Self: Pointer): HResult; stdcall;
  TDxgiAccessGetInterface = function(Self: Pointer; IID: Pointer;
    out Obj: Pointer): HResult; stdcall;
  TD3D11CreateTexture2D = function(Self: Pointer; Desc: Pointer;
    InitialData: Pointer; out Texture: Pointer): HResult; stdcall;
  TD3D11TextureGetDesc = procedure(Self: Pointer; Desc: Pointer); stdcall;
  TD3D11CopySubresourceRegion = procedure(Self: Pointer; Dst: Pointer;
    DstSubresource, DstX, DstY, DstZ: UINT; Src: Pointer; SrcSubresource: UINT;
    const SrcBox: TD3D11Box); stdcall;
  TD3D11Map = function(Self: Pointer; Resource: Pointer; Subresource, MapType,
    MapFlags: UINT; out Mapped: TD3D11MappedSubresource): HResult; stdcall;
  TD3D11Unmap = procedure(Self: Pointer; Resource: Pointer;
    Subresource: UINT); stdcall;

const
  IID_IGraphicsCaptureItemInterop: TGUID =
    (D1: $3628E81B; D2: $3CAC; D3: $4C60;
     D4: ($B7, $F4, $23, $CE, $0E, $0C, $33, $56));
  IID_IGraphicsCaptureItem: TGUID =
    (D1: $79C3F95B; D2: $31F7; D3: $4EC2;
     D4: ($A4, $64, $63, $2E, $F5, $D3, $07, $60));
  IID_IDirect3D11CaptureFramePoolStatics: TGUID =
    (D1: $7784056A; D2: $67AA; D3: $4D53;
     D4: ($AE, $54, $10, $88, $D5, $A8, $CA, $21));
  IID_IGraphicsCaptureSession2: TGUID =
    (D1: $2C39AE40; D2: $7D2E; D3: $5044;
     D4: ($80, $4E, $8B, $67, $99, $D4, $CF, $9E));
  IID_IGraphicsCaptureSession3: TGUID =
    (D1: $F2CDD966; D2: $22AE; D3: $5EA1;
     D4: ($95, $96, $3A, $28, $93, $44, $C3, $BE));
  IID_IClosable: TGUID =
    (D1: $30D5A829; D2: $7FA4; D3: $4026;
     D4: ($83, $BB, $D7, $5B, $AE, $84, $4B, $26));
  IID_IDirect3DDxgiInterfaceAccess: TGUID =
    (D1: $A9B3D012; D2: $3DF2; D3: $4EE3;
     D4: ($B8, $D1, $86, $95, $F4, $57, $D3, $C1));
  IID_ID3D11Texture2D: TGUID =
    (D1: $6F15AAF2; D2: $D208; D3: $4E89;
     D4: ($9A, $B4, $48, $95, $35, $D3, $4F, $9C));
  IID_IDXGIDevice: TGUID =
    (D1: $54EC77FA; D2: $1377; D3: $44E6;
     D4: ($8C, $32, $88, $FD, $5F, $44, $C8, $4C));

var
  GDwmGetWindowAttribute: function(Hwnd: HWND; Attr: DWORD;
    Pv: Pointer; Size: DWORD): HResult; stdcall = nil;
  GDwmReady: Boolean = False;
  GWinCaptureLock: TRTLCriticalSection;
  GWinCaptureLockReady: Boolean = False;

function PrintWindow(Hwnd: HWND; HdcBlt: HDC; Flags: UINT): BOOL; stdcall;
  external 'user32.dll' name 'PrintWindow';

procedure EnsureWinCaptureLock;
begin
  if not GWinCaptureLockReady then
    begin
      InitCriticalSection(GWinCaptureLock);
      GWinCaptureLockReady := True;
    end;
end;

procedure EnsureDwm;
begin
  if GDwmReady then Exit;
  GDwmReady := True;
  GDwmGetWindowAttribute := GetProcAddress(LoadLibraryW('dwmapi.dll'),
    'DwmGetWindowAttribute');
end;

function ComSlot(Self: Pointer; Slot: Integer): Pointer; inline;
var
  VT: Pointer;
begin
  VT := PPointer(Self)^;
  Result := PPointer(PByte(VT) + Slot * SizeOf(Pointer))^;
end;

procedure ComRelease(var P: Pointer); inline;
var
  Q: Pointer;
begin
  if P = nil then Exit;
  Q := P;
  P := nil;
  TComRelease(ComSlot(Q, SLOT_RELEASE))(Q);
end;

function ComQI(Self: Pointer; const IID: TGUID; out Obj: Pointer): Boolean;
var
  H: HResult;
  P: Pointer;
  G: TGUID;
begin
  Obj := nil;
  if Self = nil then Exit(False);
  P := nil;
  G := IID;
  H := TComQueryInterface(ComSlot(Self, 0))(Self, @G, @P);
  Result := (H >= 0) and (P <> nil);
  if Result then
      Obj := P
  else if P <> nil then
      ComRelease(P);
end;

function HrOk(H: HResult): Boolean; inline;
begin
  Result := H >= 0;
end;

function HrHex(H: HResult): string;
begin
  Result := Format('0x%.8x', [Cardinal(H)]);
end;

{ ---- window inspection ---- }

function SnapWindowTitle(Hwnd: HWND): string;
var
  Len: Integer;
  Buf: array[0..511] of WideChar;
begin
  Result := '';
  if (Hwnd = 0) or (not IsWindow(Hwnd)) then Exit;
  Buf[0] := #0;
  Len := GetWindowTextW(Hwnd, @Buf[0], Length(Buf));
  if Len > 0 then
      Result := string(WideString(Buf));
end;

function SnapWindowClassName(Hwnd: HWND): string;
var
  Buf: array[0..255] of WideChar;
  Len: Integer;
begin
  Result := '';
  if (Hwnd = 0) or (not IsWindow(Hwnd)) then Exit;
  Buf[0] := #0;
  Len := GetClassNameW(Hwnd, @Buf[0], Length(Buf));
  if Len > 0 then
      Result := string(WideString(Buf));
end;

function SnapWindowIsMinimized(Hwnd: HWND): Boolean;
begin
  Result := (Hwnd <> 0) and IsIconic(Hwnd);
end;

function SnapWindowIsCloaked(Hwnd: HWND): Boolean;
var
  Cloaked: DWORD;
  H: HResult;
begin
  Result := False;
  if (Hwnd = 0) or (not IsWindow(Hwnd)) then Exit;
  EnsureDwm;
  if not Assigned(GDwmGetWindowAttribute) then Exit;
  Cloaked := 0;
  H := GDwmGetWindowAttribute(Hwnd, DWMWA_CLOAKED, @Cloaked, SizeOf(Cloaked));
  Result := HrOk(H) and (Cloaked <> 0);
end;

function SnapWindowVisibleRect(Hwnd: HWND): TRect;
var
  H: HResult;
  R: TRect;
begin
  FillChar(Result, SizeOf(Result), 0);
  if (Hwnd = 0) or (not IsWindow(Hwnd)) then Exit;
  EnsureDwm;
  if Assigned(GDwmGetWindowAttribute) then
    begin
      FillChar(R, SizeOf(R), 0);
      H := GDwmGetWindowAttribute(Hwnd, DWMWA_EXTENDED_FRAME_BOUNDS,
        @R, SizeOf(R));
      if HrOk(H) and (R.Right > R.Left) and (R.Bottom > R.Top) then
        begin
          Result := R;
          Exit;
        end;
    end;
  if not GetWindowRect(Hwnd, Result) then
      FillChar(Result, SizeOf(Result), 0);
end;

function WindowClassIsDesktop(const Cls: string): Boolean;
begin
  Result := SameText(Cls, 'Progman') or SameText(Cls, 'WorkerW');
end;

function WindowInfoFromHandle(Hwnd: HWND): TSnapWindowInfo;
var
  Cls: string;
  R: TRect;
  Pid: DWORD;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.Hwnd := Hwnd;
  Pid := 0;
  GetWindowThreadProcessId(Hwnd, @Pid);
  Result.Pid := Pid;
  Result.Minimized := IsIconic(Hwnd);
  Result.Cloaked := SnapWindowIsCloaked(Hwnd);
  Result.Title := SnapWindowTitle(Hwnd);
  Cls := SnapWindowClassName(Hwnd);
  Result.ClassName := Cls;
  R := SnapWindowVisibleRect(Hwnd);
  Result.Rect := R;
end;

type
  TPickState = record
    Pt: TPoint;
    ExcludePid: DWORD;
    Found: HWND;
  end;
  PPickState = ^TPickState;

function EnumPickProc(Hwnd: HWND; LParam: LPARAM): BOOL; stdcall;
var
  St: PPickState;
  Pid: DWORD;
  Cls: string;
  R: TRect;
  ExStyle: DWORD;
begin
  Result := True;
  St := PPickState(LParam);
  if St^.Found <> 0 then Exit(False);
  if not IsWindowVisible(Hwnd) then Exit;
  if IsIconic(Hwnd) then Exit;
  Pid := 0;
  GetWindowThreadProcessId(Hwnd, @Pid);
  if Pid = St^.ExcludePid then Exit;
  ExStyle := DWORD(GetWindowLongPtrW(Hwnd, GWL_EXSTYLE));
  if (ExStyle and WS_EX_TRANSPARENT) <> 0 then Exit;
  if SnapWindowIsCloaked(Hwnd) then Exit;
  Cls := SnapWindowClassName(Hwnd);
  if WindowClassIsDesktop(Cls) then Exit;
  R := SnapWindowVisibleRect(Hwnd);
  if (R.Right <= R.Left) or (R.Bottom <= R.Top) then Exit;
  if (St^.Pt.X >= R.Left) and (St^.Pt.X < R.Right) and
     (St^.Pt.Y >= R.Top) and (St^.Pt.Y < R.Bottom) then
    begin
      St^.Found := Hwnd;
      Result := False;
    end;
end;

function SnapWindowAtPoint(Pt: TPoint; ExcludePid: DWORD): HWND;
var
  St: TPickState;
begin
  Result := 0;
  EnsureWinCaptureLock;
  EnterCriticalSection(GWinCaptureLock);
  try
    St.Pt := Pt;
    St.ExcludePid := ExcludePid;
    St.Found := 0;
    EnumWindows(@EnumPickProc, LPARAM(@St));
    Result := St.Found;
  finally
    LeaveCriticalSection(GWinCaptureLock);
  end;
end;

type
  TListState = record
    Items: TSnapWindowInfoArray;
    Count: Integer;
  end;
  PListState = ^TListState;

function EnumListProc(Hwnd: HWND; LParam: LPARAM): BOOL; stdcall;
var
  St: PListState;
  Info: TSnapWindowInfo;
begin
  Result := True;
  St := PListState(LParam);
  if not IsWindowVisible(Hwnd) then Exit;
  if IsWindowVisible(Hwnd) and (not IsIconic(Hwnd)) and
     SnapWindowIsCloaked(Hwnd) then Exit;
  Info := WindowInfoFromHandle(Hwnd);
  if (Info.Rect.Right <= Info.Rect.Left) or
     (Info.Rect.Bottom <= Info.Rect.Top) then Exit;
  if St^.Count >= Length(St^.Items) then
      SetLength(St^.Items, St^.Count + 64);
  St^.Items[St^.Count] := Info;
  Inc(St^.Count);
end;

function SnapWindowList: TSnapWindowInfoArray;
var
  St: TListState;
begin
  St.Count := 0;
  SetLength(St.Items, 0);
  EnumWindows(@EnumListProc, LPARAM(@St));
  SetLength(St.Items, St.Count);
  Result := St.Items;
end;

{ ---- pixel helpers ---- }

procedure NormalizeAlphaBuf(Buf: Pointer; W, H: Integer);
var
  P: PCardinal;
  I, N: Integer;
begin
  P := PCardinal(Buf);
  N := W * H;
  for I := 0 to N - 1 do
    begin
      P^ := P^ or $FF000000;
      Inc(P);
    end;
end;

function BufferHasContent(Buf: Pointer; W, H: Integer): Boolean;
var
  P: PCardinal;
  I, N: Integer;
begin
  Result := False;
  P := PCardinal(Buf);
  N := W * H;
  for I := 0 to N - 1 do
    begin
      if (P^ and $00FFFFFF) <> 0 then Exit(True);
      Inc(P);
    end;
end;

function CropBuffer(const Src: Pointer; W, H, CX, CY, CW, CH: Integer;
  out Buf: Pointer): Boolean;
var
  Row, NBytes: Integer;
  Dst: PByte;
begin
  Buf := nil;
  Result := False;
  if (Src = nil) or (CW <= 0) or (CH <= 0) then Exit;
  NBytes := CW * CH * 4;
  GetMem(Buf, NBytes);
  if Buf = nil then Exit;
  for Row := 0 to CH - 1 do
      Move(PByte(Src)[Int64(CY + Row) * W * 4 + Int64(CX) * 4],
        PByte(Buf)[Int64(Row) * CW * 4], CW * 4);
  Result := True;
end;

function RasterFromOwnedBuffer(Buf: Pointer; W, H: Integer): TMRaster;
begin
  Result := TMRaster.Create;
  Result.SetWorkMemory(True, Buf, W, H);
end;

function CropRasterToVisible(R: TMRaster; Hwnd: HWND): TMRaster;
var
  WR, Ext: TRect;
  CX, CY, CW, CH: Integer;
  Buf: Pointer;
begin
  Result := R;
  if R = nil then Exit;
  if not GetWindowRect(Hwnd, WR) then Exit;
  Ext := SnapWindowVisibleRect(Hwnd);
  if (Ext.Right <= Ext.Left) or (Ext.Bottom <= Ext.Top) then Exit;
  CX := Ext.Left - WR.Left;
  CY := Ext.Top - WR.Top;
  CW := Ext.Right - Ext.Left;
  CH := Ext.Bottom - Ext.Top;
  if (CX = 0) and (CY = 0) and (CW = R.Width) and (CH = R.Height) then Exit;
  if (CX < 0) or (CY < 0) or (CX + CW > R.Width) or (CY + CH > R.Height) then Exit;
  if not CropBuffer(R.ScanLine[0], R.Width, R.Height, CX, CY, CW, CH, Buf) then Exit;
  R.Free;
  Result := RasterFromOwnedBuffer(Buf, CW, CH);
end;

function CaptureWithPrintWindow(Hwnd: HWND; out Err: string): TMRaster;
var
  W, H: Integer;
  WR: TRect;
  ScreenDC, MemDC: HDC;
  BI: BITMAPINFO;
  Bits: Pointer;
  BMP: HBITMAP;
  Old: HGDIOBJ;
  Buf: Pointer;
  Ok: BOOL;
begin
  Result := nil;
  Err := '';
  if not IsWindow(Hwnd) then
    begin
      Err := 'window handle is no longer valid';
      Exit;
    end;
  if IsIconic(Hwnd) then
    begin
      Err := 'window is minimized';
      Exit;
    end;
  if not GetWindowRect(Hwnd, WR) then
    begin
      Err := 'GetWindowRect failed';
      Exit;
    end;
  W := WR.Right - WR.Left;
  H := WR.Bottom - WR.Top;
  if (W <= 0) or (H <= 0) or (W > 20000) or (H > 20000) then
    begin
      Err := 'window has an invalid size';
      Exit;
    end;
  ScreenDC := GetDC(0);
  if ScreenDC = 0 then
    begin
      Err := 'GetDC failed';
      Exit;
    end;
  MemDC := CreateCompatibleDC(ScreenDC);
  if MemDC = 0 then
    begin
      ReleaseDC(0, ScreenDC);
      Err := 'CreateCompatibleDC failed';
      Exit;
    end;
  FillChar(BI, SizeOf(BI), 0);
  BI.bmiHeader.biSize := SizeOf(BITMAPINFOHEADER);
  BI.bmiHeader.biWidth := W;
  BI.bmiHeader.biHeight := -H;
  BI.bmiHeader.biPlanes := 1;
  BI.bmiHeader.biBitCount := 32;
  BI.bmiHeader.biCompression := BI_RGB;
  Bits := nil;
  BMP := CreateDIBSection(MemDC, BI, DIB_RGB_COLORS, Bits, 0, 0);
  if (BMP = 0) or (Bits = nil) then
    begin
      DeleteDC(MemDC);
      ReleaseDC(0, ScreenDC);
      Err := 'CreateDIBSection failed';
      Exit;
    end;
  Old := SelectObject(MemDC, BMP);
  try
    FillChar(Bits^, W * H * 4, 0);
    Ok := PrintWindow(Hwnd, MemDC, PW_RENDERFULLCONTENT);
    if not Ok then
      begin
        FillChar(Bits^, W * H * 4, 0);
        Ok := PrintWindow(Hwnd, MemDC, 0);
      end;
    GdiFlush;
    if (not Ok) or (not BufferHasContent(Bits, W, H)) then
      begin
        Err := 'PrintWindow returned no pixels';
        Exit;
      end;
    GetMem(Buf, W * H * 4);
    if Buf = nil then
      begin
        Err := 'out of memory';
        Exit;
      end;
    Move(Bits^, Buf^, W * H * 4);
    NormalizeAlphaBuf(Buf, W, H);
    Result := RasterFromOwnedBuffer(Buf, W, H);
    Result := CropRasterToVisible(Result, Hwnd);
  finally
    SelectObject(MemDC, Old);
    DeleteObject(BMP);
    DeleteDC(MemDC);
    ReleaseDC(0, ScreenDC);
  end;
end;

function CaptureWithBitBlt(Hwnd: HWND; out Err: string): TMRaster;
var
  W, H: Integer;
  WR: TRect;
  WndDC, MemDC: HDC;
  BI: BITMAPINFO;
  Bits: Pointer;
  BMP: HBITMAP;
  Old: HGDIOBJ;
  Buf: Pointer;
  Ok: BOOL;
  Zero: DWORD;
begin
  Result := nil;
  Err := '';
  if (Hwnd = 0) or (not IsWindow(Hwnd)) or IsIconic(Hwnd) then
    begin
      Err := 'window unavailable';
      Exit;
    end;
  if not GetWindowRect(Hwnd, WR) then
    begin
      Err := 'GetWindowRect failed';
      Exit;
    end;
  W := WR.Right - WR.Left;
  H := WR.Bottom - WR.Top;
  if (W <= 0) or (H <= 0) or (W > 20000) or (H > 20000) then
    begin
      Err := 'window has an invalid size';
      Exit;
    end;
  WndDC := GetWindowDC(Hwnd);
  if WndDC = 0 then
    begin
      Err := 'GetWindowDC failed';
      Exit;
    end;
  MemDC := CreateCompatibleDC(WndDC);
  if MemDC = 0 then
    begin
      ReleaseDC(Hwnd, WndDC);
      Err := 'CreateCompatibleDC failed';
      Exit;
    end;
  FillChar(BI, SizeOf(BI), 0);
  BI.bmiHeader.biSize := SizeOf(BITMAPINFOHEADER);
  BI.bmiHeader.biWidth := W;
  BI.bmiHeader.biHeight := -H;
  BI.bmiHeader.biPlanes := 1;
  BI.bmiHeader.biBitCount := 32;
  BI.bmiHeader.biCompression := BI_RGB;
  Bits := nil;
  BMP := CreateDIBSection(MemDC, BI, DIB_RGB_COLORS, Bits, 0, 0);
  if (BMP = 0) or (Bits = nil) then
    begin
      DeleteDC(MemDC);
      ReleaseDC(Hwnd, WndDC);
      Err := 'CreateDIBSection failed';
      Exit;
    end;
  Old := SelectObject(MemDC, BMP);
  try
    Zero := 0;
    Ok := BitBlt(MemDC, 0, 0, W, H, WndDC, 0, 0, SRCCOPY or SNAP_CAPTUREBLT);
    GdiFlush;
    if (not Ok) or (not BufferHasContent(Bits, W, H)) then
      begin
        Err := 'BitBlt returned no pixels';
        Exit;
      end;
    GetMem(Buf, W * H * 4);
    if Buf = nil then
      begin
        Err := 'out of memory';
        Exit;
      end;
    Move(Bits^, Buf^, W * H * 4);
    NormalizeAlphaBuf(Buf, W, H);
    Result := RasterFromOwnedBuffer(Buf, W, H);
    Result := CropRasterToVisible(Result, Hwnd);
  finally
    SelectObject(MemDC, Old);
    DeleteObject(BMP);
    DeleteDC(MemDC);
    ReleaseDC(Hwnd, WndDC);
  end;
end;

{ ---- Windows Graphics Capture ---- }

function TryMakeHString(const S: string; out H: Pointer): Boolean;
var
  WS: WideString;
  Hr: HResult;
  Fn: TWindowsCreateString;
  P: Pointer;
begin
  H := nil;
  WS := WideString(S);
  P := GetProcAddress(GetModuleHandleW('combase.dll'), 'WindowsCreateString');
  if P = nil then Exit(False);
  Fn := P;
  Hr := Fn(@WS[1], Length(WS), H);
  Result := HrOk(Hr) and (H <> nil);
end;

function CopyTextureToRaster(Device, Context, Tex: Pointer;
  out R: TMRaster; out Err: string): Boolean;
var
  Desc, StageDesc: TD3D11Texture2DDesc;
  Stage: Pointer;
  Hr: HResult;
  Box: TD3D11Box;
  Mapped: TD3D11MappedSubresource;
  W, H, Y: Integer;
  Buf: Pointer;
  P: PCardinal;
  X: Integer;
begin
  Result := False;
  R := nil;
  Err := '';
  if (Device = nil) or (Context = nil) or (Tex = nil) then
    begin
      Err := 'no texture';
      Exit;
    end;
  FillChar(Desc, SizeOf(Desc), 0);
  TD3D11TextureGetDesc(ComSlot(Tex, SLOT_TEXTURE2D_GET_DESC))(Tex, @Desc);
  W := Integer(Desc.Width);
  H := Integer(Desc.Height);
  if (W <= 0) or (H <= 0) then
    begin
      Err := 'empty frame texture';
      Exit;
    end;
  FillChar(StageDesc, SizeOf(StageDesc), 0);
  StageDesc.Width := Desc.Width;
  StageDesc.Height := Desc.Height;
  StageDesc.MipLevels := 1;
  StageDesc.ArraySize := 1;
  StageDesc.Format := Desc.Format;
  StageDesc.SampleCount := 1;
  StageDesc.SampleQuality := 0;
  StageDesc.Usage := D3D11_USAGE_STAGING;
  StageDesc.BindFlags := 0;
  StageDesc.CPUAccessFlags := D3D11_CPU_ACCESS_READ;
  StageDesc.MiscFlags := 0;
  Stage := nil;
  Hr := TD3D11CreateTexture2D(ComSlot(Device, SLOT_DEVICE_CREATE_TEXTURE2D))(
    Device, @StageDesc, nil, Stage);
  if (not HrOk(Hr)) or (Stage = nil) then
    begin
      ComRelease(Stage);
      Err := 'CreateTexture2D staging failed ' + HrHex(Hr);
      Exit;
    end;
  try
    FillChar(Box, SizeOf(Box), 0);
    Box.Left := 0;
    Box.Top := 0;
    Box.Front := 0;
    Box.Right := Desc.Width;
    Box.Bottom := Desc.Height;
    Box.Back := 1;
    TD3D11CopySubresourceRegion(ComSlot(Context,
      SLOT_CONTEXT_COPY_SUBRESOURCE_REGION))(Context, Stage, 0, 0, 0, 0,
      Tex, 0, Box);
    FillChar(Mapped, SizeOf(Mapped), 0);
    Hr := TD3D11Map(ComSlot(Context, SLOT_CONTEXT_MAP))(Context, Stage, 0,
      D3D11_MAP_READ, 0, Mapped);
    if (not HrOk(Hr)) or (Mapped.Data = nil) then
      begin
        Err := 'Map staging texture failed ' + HrHex(Hr);
        Exit;
      end;
    try
      GetMem(Buf, W * H * 4);
      if Buf = nil then
        begin
          Err := 'out of memory';
          Exit;
        end;
      for Y := 0 to H - 1 do
        begin
          Move(PByte(Mapped.Data)[Int64(Y) * Mapped.RowPitch],
            PByte(Buf)[Int64(Y) * W * 4], W * 4);
          P := PCardinal(PByte(Buf) + Int64(Y) * W * 4);
          for X := 0 to W - 1 do
            begin
              P^ := (P^ and $00FFFFFF) or $FF000000;
              Inc(P);
            end;
        end;
      R := RasterFromOwnedBuffer(Buf, W, H);
      Result := True;
    finally
      TD3D11Unmap(ComSlot(Context, SLOT_CONTEXT_UNMAP))(Context, Stage, 0);
    end;
  finally
    ComRelease(Stage);
  end;
end;

function TryCaptureWGC(Hwnd: HWND; out R: TMRaster; out Err: string): Boolean;
var
  Combase, D3D11Mod: HMODULE;
  FnCreateStr: TWindowsCreateString;
  FnDelStr: TWindowsDeleteString;
  FnRoGetFactory: TRoGetActivationFactory;
  FnRoInit: TRoInitialize;
  FnRoUninit: TRoUninitialize;
  FnD3DCreate: TD3D11CreateDeviceFn;
  RoInited: Boolean;
  Hr: HResult;
  HS: Pointer;
  Interop, Item: Pointer;
  PoolStatics, Pool, Session, Session2, Session3, Closable: Pointer;
  Device, Context, Frame, Surface, Access, Tex: Pointer;
  DxgiDevice, WinrtDevice: Pointer;
  FnCreateWinrtDevice: function(DxgiDevice: Pointer;
    out GraphicsDevice: Pointer): HResult; stdcall;
  Size: TSizeInt32;
  PackedSize: Int64;
  Levels: array[0..1] of UINT;
  FeatureLevel: UINT;
  DeviceType: UINT;
  StartTick, FirstFrameTick: QWord;
  GotFrame: Boolean;
  FrameRes: TMRaster;
  FrameErr: string;
begin
  Result := False;
  R := nil;
  Err := '';
  Combase := GetModuleHandleW('combase.dll');
  if Combase = 0 then
    begin
      Err := 'combase unavailable';
      Exit;
    end;
  FnCreateStr := GetProcAddress(Combase, 'WindowsCreateString');
  FnDelStr := GetProcAddress(Combase, 'WindowsDeleteString');
  FnRoGetFactory := GetProcAddress(Combase, 'RoGetActivationFactory');
  FnRoInit := GetProcAddress(Combase, 'RoInitialize');
  FnRoUninit := GetProcAddress(Combase, 'RoUninitialize');
  if (not Assigned(FnCreateStr)) or (not Assigned(FnDelStr)) or
     (not Assigned(FnRoGetFactory)) then
    begin
      Err := 'WinRT entry points unavailable';
      Exit;
    end;

  D3D11Mod := LoadLibraryW('d3d11.dll');
  if D3D11Mod = 0 then
    begin
      Err := 'd3d11.dll unavailable';
      Exit;
    end;
  FnD3DCreate := GetProcAddress(D3D11Mod, 'D3D11CreateDevice');
  if not Assigned(FnD3DCreate) then
    begin
      FreeLibrary(D3D11Mod);
      Err := 'D3D11CreateDevice unavailable';
      Exit;
    end;

  RoInited := False;
  if Assigned(FnRoInit) then
    begin
      Hr := FnRoInit(RO_INIT_SINGLETHREADED);
      RoInited := HrOk(Hr);
    end;

  Interop := nil;
  Item := nil;
  PoolStatics := nil;
  Pool := nil;
  Session := nil;
  Session2 := nil;
  Session3 := nil;
  Closable := nil;
  Device := nil;
  Context := nil;
  DxgiDevice := nil;
  WinrtDevice := nil;
  R := nil;
  GotFrame := False;
  try
    // 1. GraphicsCaptureItem for the HWND.
    if not TryMakeHString('Windows.Graphics.Capture.GraphicsCaptureItem', HS) then
      begin
        Err := 'HSTRING failed (GraphicsCaptureItem)';
        Exit;
      end;
    try
      Hr := FnRoGetFactory(HS, IID_IGraphicsCaptureItemInterop, Interop);
    finally
      FnDelStr(HS);
    end;
    if (not HrOk(Hr)) or (Interop = nil) then
      begin
        ComRelease(Interop);
        Err := 'GraphicsCapture unavailable ' + HrHex(Hr);
        Exit;
      end;
    Hr := TInteropCreateForWindow(ComSlot(Interop,
      SLOT_INTEROP_CREATE_FOR_WINDOW))(Interop, Hwnd,
      @IID_IGraphicsCaptureItem, Item);
    if (not HrOk(Hr)) or (Item = nil) then
      begin
        ComRelease(Item);
        Err := 'CreateForWindow failed ' + HrHex(Hr);
        Exit;
      end;
    FillChar(Size, SizeOf(Size), 0);
    Hr := TItemGetSize(ComSlot(Item, SLOT_ITEM_GET_SIZE))(Item, Size);
    if (not HrOk(Hr)) or (Size.Width <= 0) or (Size.Height <= 0) then
      begin
        Err := 'GraphicsCaptureItem size failed ' + HrHex(Hr);
        Exit;
      end;

    // 2. D3D11 device (hardware first, WARP fallback).
    Levels[0] := $B000; // 11_0
    Levels[1] := $A000; // 10_0
    FeatureLevel := 0;
    Hr := E_FAIL;
    for DeviceType in [D3D11_DRIVER_TYPE_HARDWARE, D3D11_DRIVER_TYPE_WARP] do
      begin
        Device := nil;
        Context := nil;
        Hr := FnD3DCreate(nil, DeviceType, 0, D3D11_CREATE_DEVICE_BGRA_SUPPORT,
          @Levels[0], Length(Levels), 7, Device, FeatureLevel, Context);
        if HrOk(Hr) and (Device <> nil) and (Context <> nil) then Break;
        ComRelease(Device);
        ComRelease(Context);
      end;
    if (not HrOk(Hr)) or (Device = nil) or (Context = nil) then
      begin
        Err := 'D3D11CreateDevice failed ' + HrHex(Hr);
        Exit;
      end;

    // 3. Frame pool (static activation factory).
    if not TryMakeHString('Windows.Graphics.Capture.Direct3D11CaptureFramePool',
      HS) then
      begin
        Err := 'HSTRING failed (FramePool)';
        Exit;
      end;
    try
      Hr := FnRoGetFactory(HS, IID_IDirect3D11CaptureFramePoolStatics,
        PoolStatics);
    finally
      FnDelStr(HS);
    end;
    if (not HrOk(Hr)) or (PoolStatics = nil) then
      begin
        Err := 'FramePool factory failed ' + HrHex(Hr);
        Exit;
      end;
    PackedSize := Int64(UInt64(Cardinal(Size.Width)) or
      (UInt64(Cardinal(Size.Height)) shl 32));
    // FramePool.Create wants a WinRT IDirect3DDevice, not a raw ID3D11Device.
    FnCreateWinrtDevice := GetProcAddress(D3D11Mod,
      'CreateDirect3D11DeviceFromDXGIDevice');
    if (not Assigned(FnCreateWinrtDevice)) or
       (not ComQI(Device, IID_IDXGIDevice, DxgiDevice)) then
      begin
        Err := 'CreateDirect3D11DeviceFromDXGIDevice unavailable';
        Exit;
      end;
    Hr := FnCreateWinrtDevice(DxgiDevice, WinrtDevice);
    ComRelease(DxgiDevice);
    if (not HrOk(Hr)) or (WinrtDevice = nil) then
      begin
        Err := 'CreateDirect3D11DeviceFromDXGIDevice failed ' + HrHex(Hr);
        Exit;
      end;
    Hr := TFramePoolCreate(ComSlot(PoolStatics,
      SLOT_WINRT_CREATE_FRAME_POOL))(PoolStatics, WinrtDevice,
      DXGI_FORMAT_B8G8R8A8_UNORM, 2, PackedSize, Pool);
    ComRelease(WinrtDevice);
    if (not HrOk(Hr)) or (Pool = nil) then
      begin
        Err := 'Direct3D11CaptureFramePool.Create failed ' + HrHex(Hr);
        Exit;
      end;

    // 4. Capture session; hide cursor and (Win11) the yellow border.
    Hr := TPoolCreateSession(ComSlot(Pool,
      SLOT_POOL_CREATE_CAPTURE_SESSION))(Pool, Item, Session);
    if (not HrOk(Hr)) or (Session = nil) then
      begin
        Err := 'CreateCaptureSession failed ' + HrHex(Hr);
        Exit;
      end;
    if ComQI(Session, IID_IGraphicsCaptureSession2, Session2) then
      begin
        TSessionPutBool(ComSlot(Session2, SLOT_SESSION2_PUT_CURSOR))(
          Session2, False);
        ComRelease(Session2);
      end;
    if ComQI(Session, IID_IGraphicsCaptureSession3, Session3) then
      begin
        TSessionPutBool(ComSlot(Session3, SLOT_SESSION3_PUT_BORDER))(
          Session3, False);
        ComRelease(Session3);
      end;
    Hr := TSessionStart(ComSlot(Session, SLOT_SESSION_START))(Session);
    if not HrOk(Hr) then
      begin
        Err := 'StartCapture failed ' + HrHex(Hr);
        Exit;
      end;

    // 5. Poll frames.  Keep the latest frame after a short settle window so a
    // warm-up blank frame never becomes the result.
    StartTick := GetTickCount64;
    FirstFrameTick := 0;
    while GetTickCount64 - StartTick < 3500 do
      begin
        Frame := nil;
        Hr := TPoolTryGetNextFrame(ComSlot(Pool,
          SLOT_POOL_TRY_GET_NEXT_FRAME))(Pool, Frame);
        if HrOk(Hr) and (Frame <> nil) then
          begin
            try
              Surface := nil;
              Tex := nil;
              Access := nil;
              if HrOk(TFrameGetSurface(ComSlot(Frame,
                SLOT_FRAME_GET_SURFACE))(Frame, Surface)) and (Surface <> nil) then
                begin
                  if ComQI(Surface, IID_IDirect3DDxgiInterfaceAccess, Access) then
                    begin
                      Hr := TDxgiAccessGetInterface(ComSlot(Access,
                        SLOT_DXGI_ACCESS_GET_INTERFACE))(Access,
                        @IID_ID3D11Texture2D, Tex);
                      if HrOk(Hr) and (Tex <> nil) then
                        begin
                          if CopyTextureToRaster(Device, Context, Tex, FrameRes,
                            FrameErr) then
                            begin
                              if R <> nil then FreeAndNil(R);
                              R := FrameRes;
                              GotFrame := True;
                              if FirstFrameTick = 0 then
                                  FirstFrameTick := GetTickCount64;
                            end;
                        end;
                      ComRelease(Tex);
                      ComRelease(Access);
                    end;
                  ComRelease(Surface);
                end;
            finally
              ComRelease(Frame);
            end;
          end;
        if GotFrame and (GetTickCount64 - FirstFrameTick >= 160) then Break;
        Sleep(8);
      end;
    if not GotFrame then
      begin
        Err := 'no frame arrived from Windows Graphics Capture';
        Exit;
      end;
    Result := True;
  finally
    if (Session <> nil) and ComQI(Session, IID_IClosable, Closable) then
      begin
        TClosableClose(ComSlot(Closable, SLOT_CLOSE))(Closable);
        ComRelease(Closable);
      end;
    ComRelease(Session);
    ComRelease(Session2);
    ComRelease(Session3);
    ComRelease(Pool);
    ComRelease(PoolStatics);
    ComRelease(Item);
    ComRelease(Interop);
    ComRelease(WinrtDevice);
    ComRelease(DxgiDevice);
    ComRelease(Device);
    ComRelease(Context);
    FreeLibrary(D3D11Mod);
    if RoInited and Assigned(FnRoUninit) then FnRoUninit();
  end;
end;

function SnapCaptureWindow(Hwnd: HWND; out Backend: TSnapWindowBackend;
  out Err: string): TMRaster;
var
  ErrWGC, ErrPW, ErrBB: string;
begin
  Result := nil;
  Backend := swbNone;
  Err := '';
  if (Hwnd = 0) or (not IsWindow(Hwnd)) then
    begin
      Err := 'window handle is not valid';
      Exit;
    end;
  if IsIconic(Hwnd) then
    begin
      Err := 'window is minimized; restore it before capturing';
      Exit;
    end;
  if SnapWindowIsCloaked(Hwnd) then
    begin
      Err := 'window is cloaked or on another virtual desktop';
      Exit;
    end;

  if TryCaptureWGC(Hwnd, Result, ErrWGC) and (Result <> nil) then
    begin
      Backend := swbWGC;
      ZSnapWinCaptureDiag := 'WGC ok';
      Exit;
    end;
  if Result <> nil then FreeAndNil(Result);
  ZSnapWinCaptureDiag := 'WGC: ' + ErrWGC;

  Result := CaptureWithPrintWindow(Hwnd, ErrPW);
  if Result <> nil then
    begin
      Backend := swbPrintWindow;
      ZSnapWinCaptureDiag := ZSnapWinCaptureDiag + '; PrintWindow ok';
      Exit;
    end;
  ZSnapWinCaptureDiag := ZSnapWinCaptureDiag + '; PrintWindow: ' + ErrPW;

  Result := CaptureWithBitBlt(Hwnd, ErrBB);
  if Result <> nil then
    begin
      Backend := swbBitBlt;
      ZSnapWinCaptureDiag := ZSnapWinCaptureDiag + '; BitBlt ok';
      Exit;
    end;
  ZSnapWinCaptureDiag := ZSnapWinCaptureDiag + '; BitBlt: ' + ErrBB;

  Err := ZSnapWinCaptureDiag;
end;

function SnapWindowBackendText(B: TSnapWindowBackend): string;
begin
  case B of
    swbWGC: Result := 'WGC';
    swbPrintWindow: Result := 'PrintWindow';
    swbBitBlt: Result := 'BitBlt';
  else
    Result := '-';
  end;
end;

initialization
  EnsureWinCaptureLock;

end.