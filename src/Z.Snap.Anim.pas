unit Z.Snap.Anim;

{
  Z-Snap animated screen-region capture engine.

  Capture backends:
    * DXGI Desktop Duplication (Windows 8+, DX11 / DXGI 1.2) - the preferred
      high-efficiency path.  One D3D11 device and one output duplication are
      created per adapter/output that intersects the target region, so a
      region spanning several monitors is composed from all relevant outputs
      on every frame.
    * GDI BitBlt fallback (Z.Snap.Core.SnapCaptureRect) - works on older
      Windows versions and whenever desktop duplication is unavailable
      (remote sessions, locked desktop, rotated outputs, ...).

  Frames are encoded on the fly by the bundled pure Pascal GIF codec
  (Z.GIF.*, from Z-GIF / Z-MediaKit).  TGIFEncoder.AddFrame quantizes and
  delta-compresses each frame immediately, so recording memory stays small
  even for long captures.  Per-frame delays use the measured wall-clock
  interval between captures, keeping playback speed true even when encoding
  takes longer than the nominal frame interval.

  All COM calls use explicit vtable dispatch and dynamic dxgi.dll / d3d11.dll
  loading, so the executable still starts on systems without DX11 (and on
  Windows 7, where IDXGIOutput1 is missing, the engine cleanly falls back to
  GDI).  The recorder and duplicator are single-thread affine: create, grab,
  and destroy them on the same thread.
}

{$IFDEF FPC}{$MODE DELPHI}{$H+}{$ENDIF}

interface

uses
  Windows, SysUtils, Classes, Math,
  Z.Core, Z.MemoryRaster, Z.Snap.Types, Z.Snap.Core,
  Z.GIF.Types, Z.GIF.Encoder, Z.GIF;

type
  TSnapAnimBackend = (sabAuto, sabDXGI, sabGDI);
  TSnapAnimBackendUsed = (sabuNone, sabuDXGI, sabuGDI);

  TSnapAnimOptions = record
    FPS: Integer;             // 1..30, default 12
    MaxSeconds: Integer;      // caller-enforced limit, 1..600
    Colors: Integer;          // GIF palette budget 2..256
    Dither: Boolean;          // Floyd-Steinberg dithering
    OptimizeFrames: Boolean;  // delta crop + transparent unchanged pixels
    LoopCount: Integer;       // 0 = loop forever
    Backend: TSnapAnimBackend;
  end;

  TSnapD3D11Texture2DDesc = record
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

  TSnapD3D11Box = record
    Left, Top, Front, Right, Bottom, Back: UINT;
  end;

  TSnapD3D11MappedSubresource = record
    Data: Pointer;
    RowPitch: UINT;
    DepthPitch: UINT;
  end;

  TSnapDXGIOutputDesc = record
    DeviceName: array[0..31] of WideChar;
    DesktopCoordinates: Windows.TRect;
    AttachedToDesktop: LongWord;
    Rotation: UINT;
    Monitor: HMONITOR;
  end;

  TSnapDXGIOutduplFrameInfo = record
    Raw: array[0..255] of Byte; // opaque, over-sized DXGI_OUTDUPL_FRAME_INFO
  end;

  { DXGI Desktop Duplication capture engine (multi-output, per-adapter device). }
  TSnapDXDuplicator = class
  private
    type
      TDeviceCtx = record
        Device: Pointer;
        Context: Pointer;
      end;
      TOutputCtx = record
        DeviceIdx: Integer;
        Output1: Pointer;
        Dup: Pointer;
        OutputRect: Windows.TRect;
        Region: Windows.TRect;
        RegionW: Integer;
        RegionH: Integer;
        Staging: Pointer;
        StagingW: Integer;
        StagingH: Integer;
        StagingFormat: UINT;
        LastBuf: Pointer;
        HasLast: Boolean;
        WarmedUp: Boolean;
      end;
    var
      FTarget: Windows.TRect;
      FW, FH: Integer;
      FDXGI: HMODULE;
      FD3D11: HMODULE;
      FCreateFactory: Pointer;
      FCreateDevice: Pointer;
      FFactory: Pointer;
      FDevices: array of TDeviceCtx;
      FDeviceCount: Integer;
      FOutputs: array of TOutputCtx;
      FOutputCount: Integer;
      FAllOutputsOK: Boolean;
      FInitError: string;
      FFatal: Boolean;
      FGrabError: string;
    function EnsureDevice(Adapter: Pointer; out Idx: Integer): Boolean;
    function AddOutput(Adapter, Output: Pointer; const Desc: TSnapDXGIOutputDesc): Boolean;
    function EnsureStaging(var O: TOutputCtx; W, H, AFormat: UINT): Boolean;
    function RefreshOutput(var O: TOutputCtx): Boolean;
    function RecreateDuplication(var O: TOutputCtx): Boolean;
    procedure ReleaseOutput(var O: TOutputCtx);
    procedure ReleaseAll;
    function GetOutDesc(Output: Pointer; out Desc: TSnapDXGIOutputDesc): Boolean;
    function GetTexDesc(Tex: Pointer; out Desc: TSnapD3D11Texture2DDesc): Boolean;
  public
    constructor Create(const TargetRect: Windows.TRect);
    destructor Destroy; override;
    function Init: Boolean;
    function GrabFrame(out R: TMRaster): Boolean;
    property InitError: string read FInitError;
    property GrabError: string read FGrabError;
    property OutputCount: Integer read FOutputCount;
  end;

  { Streaming animated GIF recorder: captures the screen region and feeds
    the pure Pascal GIF encoder one frame at a time. }
  TSnapAnimRecorder = class
  private
    FRect: Windows.TRect;
    FOptions: TSnapAnimOptions;
    FOutFile: string;
    FDX: TSnapDXDuplicator;
    FUseDX: Boolean;
    FBackendUsed: TSnapAnimBackendUsed;
    FEncoder: TGIFEncoder;
    FPending: TMRaster;
    FPendingTick: QWord;
    FNominalDelayCs: Integer;
    FFrameCount: Integer;
    FStartTick: QWord;
    FLastCaptureMs: Integer;
    FLastError: string;
    FStarted: Boolean;
    FFinished: Boolean;
    function Grab(out R: TMRaster; out Err: string): Boolean;
    procedure UseGDIFallback;
  public
    constructor Create(const ARect: Windows.TRect; const AOptions: TSnapAnimOptions;
      const AOutFile: string);
    destructor Destroy; override;
    function Start: Boolean;
    function CaptureNext: Boolean;
    function Finish: Boolean;
    procedure Cancel;
    function ElapsedMs: Int64;
    property OutFile: string read FOutFile;
    property BackendUsed: TSnapAnimBackendUsed read FBackendUsed;
    property FrameCount: Integer read FFrameCount;
    property LastCaptureMs: Integer read FLastCaptureMs;
    property LastError: string read FLastError;
    property Options: TSnapAnimOptions read FOptions;
    property Rect: Windows.TRect read FRect;
  end;

function SnapAnimDefaultOptions: TSnapAnimOptions;
function SnapAnimBackendText(B: TSnapAnimBackendUsed): string;

implementation

const
  // COM vtable slots (IUnknown = 0..2)
  SLOT_RELEASE = 2;

  // IDXGIObject 0..6, IDXGIAdapter adds EnumOutputs at 7
  SLOT_FACTORY_ENUM_ADAPTERS1 = 12; // IDXGIFactory1
  SLOT_ADAPTER_ENUM_OUTPUTS = 7;
  // IDXGIOutput adds GetDesc at 7
  SLOT_OUTPUT_GET_DESC = 7;
  // IDXGIOutput1 adds DuplicateOutput at 22 (after 15 IDXGIOutput methods)
  SLOT_OUTPUT1_DUPLICATE_OUTPUT = 22;
  // IDXGIObject 0..6, then IDXGIOutputDuplication:
  // GetDesc=7, AcquireNextFrame=8, ..., ReleaseFrame=14
  SLOT_DUP_ACQUIRE_NEXT_FRAME = 8;
  SLOT_DUP_RELEASE_FRAME = 14;
  // ID3D11Device: CreateTexture2D at slot 5
  SLOT_DEVICE_CREATE_TEXTURE2D = 5;
  // ID3D11DeviceChild 0..6, ID3D11Resource 7..9, ID3D11Texture2D GetDesc at 10
  SLOT_TEXTURE2D_GET_DESC = 10;
  // ID3D11DeviceContext: Map=14, Unmap=15, CopySubresourceRegion=46
  SLOT_CTX_MAP = 14;
  SLOT_CTX_UNMAP = 15;
  SLOT_CTX_COPY_SUBRESOURCE_REGION = 46;

  DXGI_ERROR_ACCESS_LOST = $887A0026;
  DXGI_ERROR_WAIT_TIMEOUT = $887A0027;

  D3D11_DRIVER_TYPE_UNKNOWN = 0;
  D3D11_CREATE_DEVICE_BGRA_SUPPORT = $20;
  D3D11_USAGE_STAGING = 3;
  D3D11_CPU_ACCESS_READ = $20000;
  D3D11_MAP_READ = 1;

  // Explicit GUIDs keep both FPC and Delphi happy without string parsing.
  IID_IDXGIFactory1: TGUID =
    (D1: $770AAE78; D2: $F26F; D3: $4DBA;
     D4: ($A8, $29, $25, $3C, $83, $D1, $B3, $87));
  IID_IDXGIOutput1: TGUID =
    (D1: $00CDDEA8; D2: $939B; D3: $4B83;
     D4: ($A3, $40, $A6, $85, $22, $66, $66, $CC));
  IID_ID3D11Texture2D: TGUID =
    (D1: $6F15AAF2; D2: $D208; D3: $4E89;
     D4: ($9A, $B4, $48, $95, $35, $D3, $4F, $9C));

type
  TComQueryInterface = function(Self: Pointer; IID: Pointer;
    Obj: PPointer): HResult; stdcall;
  TComRelease = function(Self: Pointer): ULONG; stdcall;
  TDXGICreateFactory1 = function(IID: Pointer; Factory: PPointer): HResult; stdcall;
  TD3D11CreateDeviceFn = function(Adapter: Pointer; DriverType: UINT;
    Software: HMODULE; Flags: UINT; pFeatureLevels: PUINT; FeatureLevels: UINT;
    SDKVersion: UINT; Device: PPointer; FeatureLevel: PUINT;
    Context: PPointer): HResult; stdcall;
  TIdxgiFactoryEnumAdapters1 = function(Self: Pointer; AdapterIndex: UINT;
    Adapter: PPointer): HResult; stdcall;
  TIdxgiAdapterEnumOutputs = function(Self: Pointer; OutputIndex: UINT;
    Output: PPointer): HResult; stdcall;
  TIdxgiOutputGetDesc = function(Self: Pointer;
    Desc: Pointer): HResult; stdcall;
  TIdxgiOutput1DuplicateOutput = function(Self: Pointer; Device: Pointer;
    Dup: PPointer): HResult; stdcall;
  TIdxgiDupAcquireNextFrame = function(Self: Pointer; TimeoutMs: UINT;
    FrameInfo: Pointer; Resource: PPointer): HResult; stdcall;
  TIdxgiDupReleaseFrame = function(Self: Pointer): HResult; stdcall;
  TD3D11CreateTexture2D = function(Self: Pointer;
    Desc: Pointer; InitialData: Pointer; Texture: PPointer): HResult; stdcall;
  TD3D11CopySubresourceRegion = procedure(Self: Pointer; Dst: Pointer;
    DstSubresource, DstX, DstY, DstZ: UINT; Src: Pointer; SrcSubresource: UINT;
    const SrcBox: TSnapD3D11Box); stdcall;
  TD3D11Map = function(Self: Pointer; Resource: Pointer; Subresource, MapType,
    MapFlags: UINT; Mapped: Pointer): HResult; stdcall;
  TD3D11Unmap = procedure(Self: Pointer; Resource: Pointer;
    Subresource: UINT); stdcall;
  TD3D11TextureGetDesc = procedure(Self: Pointer;
    Desc: Pointer); stdcall;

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

function HrCode(H: HResult): Cardinal; inline;
begin
  Result := Cardinal(H);
end;

function IntersectRect2(const A, B: Windows.TRect; out R: Windows.TRect): Boolean;
begin
  R.Left := Max(A.Left, B.Left);
  R.Top := Max(A.Top, B.Top);
  R.Right := Min(A.Right, B.Right);
  R.Bottom := Min(A.Bottom, B.Bottom);
  Result := (R.Right > R.Left) and (R.Bottom > R.Top);
end;

function SnapAnimDefaultOptions: TSnapAnimOptions;
begin
  Result.FPS := 12;
  Result.MaxSeconds := 30;
  Result.Colors := 256;
  Result.Dither := False;
  Result.OptimizeFrames := True;
  Result.LoopCount := 0;
  Result.Backend := sabAuto;
end;

function SnapAnimBackendText(B: TSnapAnimBackendUsed): string;
begin
  case B of
    sabuDXGI: Result := 'DXGI';
    sabuGDI: Result := 'GDI';
  else
    Result := '-';
  end;
end;

{ ================================================================ duplicator }

constructor TSnapDXDuplicator.Create(const TargetRect: Windows.TRect);
begin
  inherited Create;
  FTarget := TargetRect;
  FW := TargetRect.Right - TargetRect.Left;
  FH := TargetRect.Bottom - TargetRect.Top;
end;

destructor TSnapDXDuplicator.Destroy;
begin
  ReleaseAll;
  inherited Destroy;
end;

procedure TSnapDXDuplicator.ReleaseOutput(var O: TOutputCtx);
begin
  if O.LastBuf <> nil then
    begin
      FreeMem(O.LastBuf);
      O.LastBuf := nil;
    end;
  ComRelease(O.Staging);
  ComRelease(O.Dup);
  ComRelease(O.Output1);
  O.RegionW := 0;
  O.RegionH := 0;
  O.HasLast := False;
  O.WarmedUp := False;
end;

procedure TSnapDXDuplicator.ReleaseAll;
var
  I: Integer;
begin
  for I := 0 to FOutputCount - 1 do
      ReleaseOutput(FOutputs[I]);
  SetLength(FOutputs, 0);
  FOutputCount := 0;
  for I := 0 to FDeviceCount - 1 do
    begin
      ComRelease(FDevices[I].Context);
      ComRelease(FDevices[I].Device);
    end;
  SetLength(FDevices, 0);
  FDeviceCount := 0;
  ComRelease(FFactory);
  if FDXGI <> 0 then
    begin
      FreeLibrary(FDXGI);
      FDXGI := 0;
    end;
  if FD3D11 <> 0 then
    begin
      FreeLibrary(FD3D11);
      FD3D11 := 0;
    end;
  FCreateFactory := nil;
  FCreateDevice := nil;
end;

function TSnapDXDuplicator.EnsureDevice(Adapter: Pointer; out Idx: Integer): Boolean;
var
  D: TDeviceCtx;
  Levels: array[0..3] of UINT;
  FeatureLevel: UINT;
  H: HResult;
  Device, Context: Pointer;
begin
  Idx := -1;
  if FCreateDevice = nil then Exit(False);
  Levels[0] := $B100; // 11_1
  Levels[1] := $B000; // 11_0
  Levels[2] := $A100; // 10_1
  Levels[3] := $A000; // 10_0
  Device := nil;
  Context := nil;
  FeatureLevel := 0;
  H := TD3D11CreateDeviceFn(FCreateDevice)(Adapter, D3D11_DRIVER_TYPE_UNKNOWN,
    0, D3D11_CREATE_DEVICE_BGRA_SUPPORT, @Levels[0], Length(Levels),
    7 { D3D11_SDK_VERSION }, @Device, @FeatureLevel, @Context);
  if (not HrOk(H)) or (Device = nil) or (Context = nil) then
    begin
      ComRelease(Device);
      ComRelease(Context);
      Exit(False);
    end;
  // D3D11CreateDevice keeps its own adapter reference; the caller releases
  // the enumeration reference after enumerating all outputs.
  D.Device := Device;
  D.Context := Context;
  if FDeviceCount >= Length(FDevices) then
      SetLength(FDevices, FDeviceCount + 4);
  FDevices[FDeviceCount] := D;
  Idx := FDeviceCount;
  Inc(FDeviceCount);
  Result := True;
end;

function TSnapDXDuplicator.GetOutDesc(Output: Pointer;
  out Desc: TSnapDXGIOutputDesc): Boolean;
var
  H: HResult;
begin
  FillChar(Desc, SizeOf(Desc), 0);
  H := TIdxgiOutputGetDesc(ComSlot(Output, SLOT_OUTPUT_GET_DESC))(Output, @Desc);
  Result := HrOk(H);
end;

function TSnapDXDuplicator.GetTexDesc(Tex: Pointer;
  out Desc: TSnapD3D11Texture2DDesc): Boolean;
begin
  FillChar(Desc, SizeOf(Desc), 0);
  if Tex = nil then Exit(False);
  TD3D11TextureGetDesc(ComSlot(Tex, SLOT_TEXTURE2D_GET_DESC))(Tex, @Desc);
  Result := (Desc.Width > 0) and (Desc.Height > 0);
end;

function TSnapDXDuplicator.AddOutput(Adapter, Output: Pointer;
  const Desc: TSnapDXGIOutputDesc): Boolean;
var
  DevIdx: Integer;
  Output1, Dup: Pointer;
  O: TOutputCtx;
  H: HResult;
begin
  Result := False;
  if not EnsureDevice(Adapter, DevIdx) then
    begin
      FInitError := 'D3D11CreateDevice failed';
      Exit;
    end;
  Output1 := nil;
  if not ComQI(Output, IID_IDXGIOutput1, Output1) then
    begin
      FInitError := 'IDXGIOutput1 unavailable (DXGI 1.2 required)';
      Exit;
    end;
  Dup := nil;
  H := TIdxgiOutput1DuplicateOutput(ComSlot(Output1, SLOT_OUTPUT1_DUPLICATE_OUTPUT))(
    Output1, FDevices[DevIdx].Device, @Dup);
  if (not HrOk(H)) or (Dup = nil) then
    begin
      FInitError := Format('DuplicateOutput failed (0x%.8x)', [HrCode(H)]);
      ComRelease(Dup);
      ComRelease(Output1);
      Exit;
    end;
  FillChar(O, SizeOf(O), 0);
  O.DeviceIdx := DevIdx;
  O.Output1 := Output1;
  O.Dup := Dup;
  O.OutputRect := Desc.DesktopCoordinates;
  if not IntersectRect2(O.OutputRect, FTarget, O.Region) then
    begin
      ReleaseOutput(O);
      Exit;
    end;
  O.RegionW := O.Region.Right - O.Region.Left;
  O.RegionH := O.Region.Bottom - O.Region.Top;
  O.LastBuf := AllocMem(O.RegionW * O.RegionH * 4);
  if O.LastBuf = nil then
    begin
      ReleaseOutput(O);
      FInitError := 'out of memory allocating output buffer';
      Exit;
    end;
  if FOutputCount >= Length(FOutputs) then
      SetLength(FOutputs, FOutputCount + 4);
  FOutputs[FOutputCount] := O;
  Inc(FOutputCount);
  Result := True;
end;

function TSnapDXDuplicator.Init: Boolean;
var
  Proc: Pointer;
  H: HResult;
  Factory, Adapter, Output: Pointer;
  AdapterIdx, OutputIdx: UINT;
  Desc: TSnapDXGIOutputDesc;
  R: Windows.TRect;
  G: TGUID;
begin
  Result := False;
  FInitError := '';
  FGrabError := '';
  FFatal := False;
  if (FW <= 0) or (FH <= 0) then
    begin
      FInitError := 'empty capture rectangle';
      Exit;
    end;
  FDXGI := LoadLibraryW('dxgi.dll');
  FD3D11 := LoadLibraryW('d3d11.dll');
  if (FDXGI = 0) or (FD3D11 = 0) then
    begin
      FInitError := 'dxgi.dll / d3d11.dll not available';
      Exit;
    end;
  Proc := GetProcAddress(FDXGI, 'CreateDXGIFactory1');
  if Proc = nil then
    begin
      FInitError := 'CreateDXGIFactory1 not exported';
      Exit;
    end;
  FCreateFactory := Proc;
  Proc := GetProcAddress(FD3D11, 'D3D11CreateDevice');
  if Proc = nil then
    begin
      FInitError := 'D3D11CreateDevice not exported';
      Exit;
    end;
  FCreateDevice := Proc;

  Factory := nil;
  G := IID_IDXGIFactory1;
  H := TDXGICreateFactory1(FCreateFactory)(@G, @Factory);
  if (not HrOk(H)) or (Factory = nil) then
    begin
      FInitError := Format('CreateDXGIFactory1 failed (0x%.8x)', [HrCode(H)]);
      ComRelease(Factory);
      Exit;
    end;
  FFactory := Factory;

  FAllOutputsOK := True;
  for AdapterIdx := 0 to 15 do
    begin
      Adapter := nil;
      H := TIdxgiFactoryEnumAdapters1(ComSlot(FFactory, SLOT_FACTORY_ENUM_ADAPTERS1))(
        FFactory, AdapterIdx, @Adapter);
      if (not HrOk(H)) or (Adapter = nil) then
        begin
          ComRelease(Adapter);
          Break;
        end;
      for OutputIdx := 0 to 15 do
        begin
          Output := nil;
          H := TIdxgiAdapterEnumOutputs(ComSlot(Adapter, SLOT_ADAPTER_ENUM_OUTPUTS))(
            Adapter, OutputIdx, @Output);
          if (not HrOk(H)) or (Output = nil) then
            begin
              ComRelease(Output);
              Break;
            end;
          FillChar(Desc, SizeOf(Desc), 0);
          if GetOutDesc(Output, Desc) then
            if Desc.AttachedToDesktop <> 0 then
              if IntersectRect2(Desc.DesktopCoordinates, FTarget, R) then
                if not AddOutput(Adapter, Output, Desc) then
                    FAllOutputsOK := False;
          ComRelease(Output);
        end;
      ComRelease(Adapter);
    end;

  if (FOutputCount = 0) or (not FAllOutputsOK) then
    begin
      if FInitError = '' then
          FInitError := 'no DXGI output duplication available for region';
      Exit;
    end;
  Result := True;
end;

function TSnapDXDuplicator.EnsureStaging(var O: TOutputCtx; W, H, AFormat: UINT): Boolean;
var
  Desc: TSnapD3D11Texture2DDesc;
  Tex: Pointer;
  Hr: HResult;
begin
  if (O.Staging <> nil) and (O.StagingW = Integer(W)) and
     (O.StagingH = Integer(H)) and (O.StagingFormat = AFormat) then
    begin
      Result := True;
      Exit;
    end;
  ComRelease(O.Staging);
  FillChar(Desc, SizeOf(Desc), 0);
  Desc.Width := W;
  Desc.Height := H;
  Desc.MipLevels := 1;
  Desc.ArraySize := 1;
  Desc.Format := AFormat;
  Desc.SampleCount := 1;
  Desc.SampleQuality := 0;
  Desc.Usage := D3D11_USAGE_STAGING;
  Desc.BindFlags := 0;
  Desc.CPUAccessFlags := D3D11_CPU_ACCESS_READ;
  Desc.MiscFlags := 0;
  Tex := nil;
  Hr := TD3D11CreateTexture2D(ComSlot(FDevices[O.DeviceIdx].Device,
    SLOT_DEVICE_CREATE_TEXTURE2D))(FDevices[O.DeviceIdx].Device, @Desc, nil, @Tex);
  if (not HrOk(Hr)) or (Tex = nil) then
    begin
      ComRelease(Tex);
      FGrabError := Format('CreateTexture2D staging failed (0x%.8x)', [HrCode(Hr)]);
      Exit(False);
    end;
  O.Staging := Tex;
  O.StagingW := Integer(W);
  O.StagingH := Integer(H);
  O.StagingFormat := AFormat;
  Result := True;
end;

function TSnapDXDuplicator.RecreateDuplication(var O: TOutputCtx): Boolean;
var
  Dup: Pointer;
  H: HResult;
begin
  ComRelease(O.Dup);
  Dup := nil;
  H := TIdxgiOutput1DuplicateOutput(ComSlot(O.Output1, SLOT_OUTPUT1_DUPLICATE_OUTPUT))(
    O.Output1, FDevices[O.DeviceIdx].Device, @Dup);
  if HrOk(H) and (Dup <> nil) then
    begin
      O.Dup := Dup;
      O.WarmedUp := False;
      Result := True;
    end
  else
    begin
      ComRelease(Dup);
      FGrabError := Format('DuplicateOutput lost (0x%.8x)', [HrCode(H)]);
      Result := False;
    end;
end;

function TSnapDXDuplicator.RefreshOutput(var O: TOutputCtx): Boolean;
var
  Info: TSnapDXGIOutduplFrameInfo;
  Resource, Tex: Pointer;
  H, HMap: HResult;
  TexDesc: TSnapD3D11Texture2DDesc;
  Box: TSnapD3D11Box;
  Mapped: TSnapD3D11MappedSubresource;
  Context: Pointer;
  SrcX, SrcY, Y, X, N: Integer;
  SrcRow, DstRow: PByte;
  P: PCardinal;
  TimeoutMs: UINT;
begin
  Result := True;
  if O.Dup = nil then
    begin
      FFatal := True;
      FGrabError := 'duplication object released';
      Exit(False);
    end;

  // The very first frame after DuplicateOutput can be an uninitialised /
  // black warm-up surface on some drivers.  Acquire and discard it once so
  // the first recorded frame already shows the real desktop.
  if not O.WarmedUp then
    begin
      O.WarmedUp := True;
      FillChar(Info, SizeOf(Info), 0);
      Resource := nil;
      H := TIdxgiDupAcquireNextFrame(ComSlot(O.Dup, SLOT_DUP_ACQUIRE_NEXT_FRAME))(
        O.Dup, 50, @Info, @Resource);
      if HrOk(H) and (Resource <> nil) then
        begin
          ComRelease(Resource);
          TIdxgiDupReleaseFrame(ComSlot(O.Dup, SLOT_DUP_RELEASE_FRAME))(O.Dup);
        end;
    end;

  FillChar(Info, SizeOf(Info), 0);
  Resource := nil;
  if O.HasLast then
      TimeoutMs := 0
  else
      TimeoutMs := 50; // first frame: wait briefly for the current desktop
  H := TIdxgiDupAcquireNextFrame(ComSlot(O.Dup, SLOT_DUP_ACQUIRE_NEXT_FRAME))(
    O.Dup, TimeoutMs, @Info, @Resource);
  if HrOk(H) and (Resource <> nil) then
    begin
      Tex := nil;
      if not ComQI(Resource, IID_ID3D11Texture2D, Tex) then
        begin
          ComRelease(Resource);
          TIdxgiDupReleaseFrame(ComSlot(O.Dup, SLOT_DUP_RELEASE_FRAME))(O.Dup);
          Exit(True); // treat as no update, never fatal
        end;
      ComRelease(Resource);
      try
        if not GetTexDesc(Tex, TexDesc) then
          begin
            FGrabError := 'desktop texture descriptor unavailable';
            FFatal := True;
            Exit(False);
          end;
        // Desktop Duplication surfaces are used directly only when the
        // texture matches the output's desktop rectangle 1:1.  Rotated or
        // otherwise transformed outputs fall back to the GDI capture path.
        if (TexDesc.Width <> UINT(O.OutputRect.Right - O.OutputRect.Left)) or
           (TexDesc.Height <> UINT(O.OutputRect.Bottom - O.OutputRect.Top)) then
          begin
            FGrabError := Format('duplicated surface %dx%d does not match output %dx%d',
              [TexDesc.Width, TexDesc.Height,
               O.OutputRect.Right - O.OutputRect.Left,
               O.OutputRect.Bottom - O.OutputRect.Top]);
            FFatal := True;
            Exit(False);
          end;
        if not EnsureStaging(O, UINT(O.RegionW), UINT(O.RegionH), TexDesc.Format) then
          begin
            FFatal := True;
            Exit(False);
          end;
        Context := FDevices[O.DeviceIdx].Context;
        SrcX := O.Region.Left - O.OutputRect.Left;
        SrcY := O.Region.Top - O.OutputRect.Top;
        if (SrcX < 0) or (SrcY < 0) or
           (SrcX + O.RegionW > Integer(TexDesc.Width)) or
           (SrcY + O.RegionH > Integer(TexDesc.Height)) then
          begin
            FGrabError := 'duplication region out of texture bounds';
            FFatal := True;
            Exit(False);
          end;
        FillChar(Box, SizeOf(Box), 0);
        Box.Left := UINT(SrcX);
        Box.Top := UINT(SrcY);
        Box.Front := 0;
        Box.Right := UINT(SrcX + O.RegionW);
        Box.Bottom := UINT(SrcY + O.RegionH);
        Box.Back := 1;
        TD3D11CopySubresourceRegion(ComSlot(Context,
          SLOT_CTX_COPY_SUBRESOURCE_REGION))(Context, O.Staging, 0, 0, 0, 0,
          Tex, 0, Box);
        FillChar(Mapped, SizeOf(Mapped), 0);
        HMap := TD3D11Map(ComSlot(Context, SLOT_CTX_MAP))(Context, O.Staging,
          0, D3D11_MAP_READ, 0, @Mapped);
        if (not HrOk(HMap)) or (Mapped.Data = nil) then
          begin
            FGrabError := Format('Map staging texture failed (0x%.8x)', [HrCode(HMap)]);
            FFatal := True;
            Exit(False);
          end;
        try
          N := O.RegionW;
          for Y := 0 to O.RegionH - 1 do
            begin
              SrcRow := PByte(Mapped.Data) + Int64(Y) * Mapped.RowPitch;
              DstRow := PByte(O.LastBuf) + Int64(Y) * O.RegionW * 4;
              Move(SrcRow^, DstRow^, O.RegionW * 4);
              P := PCardinal(DstRow);
              for X := 0 to N - 1 do
                begin
                  P^ := (P^ and $00FFFFFF) or $FF000000;
                  Inc(P);
                end;
            end;
          O.HasLast := True;
        finally
          TD3D11Unmap(ComSlot(Context, SLOT_CTX_UNMAP))(Context, O.Staging, 0);
        end;
      finally
        ComRelease(Tex);
        TIdxgiDupReleaseFrame(ComSlot(O.Dup, SLOT_DUP_RELEASE_FRAME))(O.Dup);
      end;
      Exit(True);
    end
  else if HrCode(H) = DXGI_ERROR_WAIT_TIMEOUT then
    begin
      // No desktop update since the previous frame: keep the last pixels.
      Exit(True);
    end
  else if HrCode(H) = DXGI_ERROR_ACCESS_LOST then
    begin
      if not RecreateDuplication(O) then
        begin
          FFatal := True;
          Exit(False);
        end;
      Exit(True);
    end
  else if HrOk(H) then
    begin
      // Success with no resource is unexpected; ignore this tick.
      Exit(True);
    end
  else
    begin
      FGrabError := Format('AcquireNextFrame failed (0x%.8x)', [HrCode(H)]);
      FFatal := True;
      Exit(False);
    end;
end;

function TSnapDXDuplicator.GrabFrame(out R: TMRaster): Boolean;
var
  I, X, Y: Integer;
  Buf: Pointer;
  P: PCardinal;
  N, DestX, DestY: Integer;
  SrcRow, DstRow: PByte;
begin
  R := nil;
  Result := False;
  if FFatal then Exit(False);
  for I := 0 to FOutputCount - 1 do
    begin
      if not RefreshOutput(FOutputs[I]) then Exit(False);
    end;
  GetMem(Buf, FW * FH * 4);
  if Buf = nil then
    begin
      FGrabError := 'out of memory allocating frame buffer';
      Exit;
    end;
  // Fill uncovered gaps / first frame with opaque black.
  P := PCardinal(Buf);
  N := FW * FH;
  for I := 0 to N - 1 do
    begin
      P^ := $FF000000;
      Inc(P);
    end;
  for I := 0 to FOutputCount - 1 do
    begin
      if not FOutputs[I].HasLast then Continue;
      DestX := FOutputs[I].Region.Left - FTarget.Left;
      DestY := FOutputs[I].Region.Top - FTarget.Top;
      for Y := 0 to FOutputs[I].RegionH - 1 do
        begin
          SrcRow := PByte(FOutputs[I].LastBuf) + Int64(Y) * FOutputs[I].RegionW * 4;
          DstRow := PByte(Buf) + Int64((DestY + Y) * FW + DestX) * 4;
          Move(SrcRow^, DstRow^, FOutputs[I].RegionW * 4);
        end;
    end;
  R := TMRaster.Create;
  R.SetWorkMemory(True, Buf, FW, FH);
  Result := True;
end;

{ ================================================================ recorder }

constructor TSnapAnimRecorder.Create(const ARect: Windows.TRect;
  const AOptions: TSnapAnimOptions; const AOutFile: string);
begin
  inherited Create;
  FRect := ARect;
  FOptions := AOptions;
  FOptions.FPS := EnsureRange(FOptions.FPS, 1, 30);
  FOptions.Colors := EnsureRange(FOptions.Colors, 2, 256);
  FOptions.MaxSeconds := EnsureRange(FOptions.MaxSeconds, 1, 600);
  FOutFile := AOutFile;
  FBackendUsed := sabuNone;
  FNominalDelayCs := Max(2, Round(100.0 / FOptions.FPS));
end;

destructor TSnapAnimRecorder.Destroy;
begin
  if not FFinished then Cancel;
  FreeAndNil(FEncoder);
  FreeAndNil(FDX);
  inherited Destroy;
end;

procedure TSnapAnimRecorder.UseGDIFallback;
begin
  FUseDX := False;
  FBackendUsed := sabuGDI;
  FreeAndNil(FDX);
end;

function TSnapAnimRecorder.Start: Boolean;
var
  Opt: TGIFEncoderOptions;
  Dir: string;
begin
  Result := False;
  FLastError := '';
  if FStarted then Exit(False);
  if (FRect.Right <= FRect.Left) or (FRect.Bottom <= FRect.Top) then
    begin
      FLastError := 'capture region is empty';
      Exit;
    end;
  Dir := ExtractFileDir(FOutFile);
  if Dir <> '' then SnapEnsureDir(Dir);
  if FileExists(FOutFile) then DeleteFile(FOutFile);

  FEncoder := TGIFEncoder.Create;
  Opt := FEncoder.Options;
  Opt.MaxColors := FOptions.Colors;
  Opt.Dither := FOptions.Dither;
  Opt.OptimizeFrames := FOptions.OptimizeFrames;
  Opt.LoopCount := FOptions.LoopCount;
  Opt.AlphaThreshold := 128;
  Opt.Comment := 'Z-Snap animated capture (pure Pascal GIF, Z stack)';
  FEncoder.Options := Opt;

  FUseDX := False;
  FBackendUsed := sabuNone;
  if FOptions.Backend = sabGDI then
    begin
      FBackendUsed := sabuGDI;
    end
  else
    begin
      FDX := TSnapDXDuplicator.Create(FRect);
      if FDX.Init then
        begin
          FUseDX := True;
          FBackendUsed := sabuDXGI;
        end
      else
        begin
          FLastError := FDX.InitError;
          FreeAndNil(FDX);
          if FOptions.Backend = sabDXGI then
            begin
              // Explicit DXGI request must fail loudly instead of silently
              // degrading, so users can diagnose environment limitations.
              FLastError := 'DXGI Desktop Duplication unavailable: ' + FLastError;
              FreeAndNil(FEncoder);
              Exit;
            end;
          // Auto mode falls back to the classic GDI capture path.
          FBackendUsed := sabuGDI;
          FLastError := '';
        end;
    end;
  FStartTick := GetTickCount64;
  FLastCaptureMs := 0;
  FFrameCount := 0;
  FPending := nil;
  FStarted := True;
  FFinished := False;
  Result := True;
end;

function TSnapAnimRecorder.Grab(out R: TMRaster; out Err: string): Boolean;
begin
  R := nil;
  Err := '';
  if FUseDX and (FDX <> nil) then
    begin
      if FDX.GrabFrame(R) and (R <> nil) then
        begin
          Result := True;
          Exit;
        end;
      Err := FDX.GrabError;
      if FOptions.Backend = sabAuto then
        begin
          // Runtime DXGI failure (access lost, display mode change, ...):
          // switch to GDI for the rest of this recording.
          UseGDIFallback;
          R := SnapCaptureRect(FRect);
          Result := R <> nil;
          if not Result then Err := 'GDI fallback capture failed';
          Exit;
        end;
      Result := False;
      Exit;
    end;
  R := SnapCaptureRect(FRect);
  Result := R <> nil;
  if not Result then Err := 'GDI screen capture failed';
end;

function TSnapAnimRecorder.CaptureNext: Boolean;
var
  T0, Now: QWord;
  R: TMRaster;
  Err: string;
  DelayCs: Integer;
begin
  Result := False;
  if (not FStarted) or FFinished then Exit;
  T0 := GetTickCount64;
  R := nil;
  if not Grab(R, Err) then
    begin
      FLastError := Err;
      Exit;
    end;
  Now := GetTickCount64;
  if FPending <> nil then
    begin
      DelayCs := Integer((Now - FPendingTick) div 10);
      if DelayCs < 2 then DelayCs := 2;
      if DelayCs > 65535 then DelayCs := 65535;
      try
        FEncoder.AddFrame(FPending, DelayCs);
      except
        on E: Exception do
          begin
            FLastError := 'GIF encode failed: ' + E.Message;
            FreeAndNil(FPending);
            R.Free;
            Exit;
          end;
      end;
      FreeAndNil(FPending);
    end;
  FPending := R;
  FPendingTick := Now;
  Inc(FFrameCount);
  FLastCaptureMs := Integer(GetTickCount64 - T0);
  Result := True;
end;

function TSnapAnimRecorder.Finish: Boolean;
begin
  Result := False;
  if (not FStarted) or FFinished then Exit;
  FFinished := True;
  if FPending <> nil then
    begin
      try
        FEncoder.AddFrame(FPending, FNominalDelayCs);
      except
        on E: Exception do
          begin
            FLastError := 'GIF encode failed: ' + E.Message;
            FreeAndNil(FPending);
            Exit;
          end;
      end;
      FreeAndNil(FPending);
    end;
  if FEncoder.FrameCount <= 0 then
    begin
      FLastError := 'no frames captured';
      Exit;
    end;
  try
    FEncoder.SaveToFile(FOutFile);
  except
    on E: Exception do
      begin
        FLastError := 'GIF save failed: ' + E.Message;
        if FileExists(FOutFile) then DeleteFile(FOutFile);
        Exit;
      end;
  end;
  Result := FileExists(FOutFile);
  if not Result then FLastError := 'GIF file was not created';
end;

procedure TSnapAnimRecorder.Cancel;
begin
  FreeAndNil(FPending);
  FStarted := False;
  FFinished := True;
  if (FOutFile <> '') and FileExists(FOutFile) then
      DeleteFile(FOutFile);
end;

function TSnapAnimRecorder.ElapsedMs: Int64;
begin
  if not FStarted then Exit(0);
  Result := Int64(GetTickCount64 - FStartTick);
end;

end.
