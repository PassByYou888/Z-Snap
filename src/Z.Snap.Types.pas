unit Z.Snap.Types;

{
  Z-Snap shared types: shapes, settings, history items, hotkey labels.

  All source text in this unit is kept ASCII-only; user facing Chinese text
  lives in the UI units.
}

{$IFDEF FPC}{$MODE DELPHI}{$H+}{$ENDIF}

interface

uses
  SysUtils, Classes, Math,
  Z.Core, Z.Geometry2D, Z.MemoryRaster;

const
  C_ZSnap_VERSION = '2.2.0';
  C_ZSnap_APP = 'Z-Snap';
  C_ZSnap_MCP_SERVER = 'zsnap-mcp';
  C_ZSnap_MCP_PROTOCOL = '2025-06-18';
  C_ZSnap_MCP_VERSION = '2.2.0';
  C_ZSnap_MCP_HTTP_PORT = 19893;
  C_ZSnap_MCP_HTTP_PATH = '/mcp';
  C_ZSnap_HOTKEY_DEFAULT_INDEX = 0;
  C_ZSnap_HISTORY_LIMIT_DEFAULT = 120;

type
  TSnapToolKind = (stMove, stRect, stEllipse, stArrow, stPen, stMarker, stMosaic, stText, stLine);
  TSnapShapeKind = (skRect, skEllipse, skArrow, skPen, skMarker, skMosaic, skText, skLine);
  TSnapSaveFormat = (sfPNG, sfJPEG, sfWebP);
  TSnapThemeOpt = (tmSystem, tmLight, tmDark);
  TSnapGifBackend = (gbAuto, gbDXGI, gbGDI);
  TSnapVideoCodec = (vcH264, vcH265);
  TSnapVideoContainer = (vctMP4, vctMKV);

  TSnapShape = class
  public
    Kind: TSnapShapeKind;
    X1, Y1, X2, Y2: Double;
    Stroke: TRasterColor;
    StrokeW: Double;
    Text: string;
    FontPx: Double;
    Points: array of TVec2;
    constructor Create(AKind: TSnapShapeKind);
    procedure AddPoint(X, Y: Double);
    function Clone: TSnapShape;
    procedure AssignFrom(S: TSnapShape);
  end;

  TSnapShapeArray = array of TSnapShape;

  TSnapSettings = record
    HotkeyIndex: Integer;
    SaveDir: string;
    SaveFormat: TSnapSaveFormat;
    JpegQuality: Integer;
    AutoSave: Boolean;
    AutoCopy: Boolean;
    ThemeOpt: TSnapThemeOpt;
    HistoryLimit: Integer;
    MCPPort: Integer;
    MCPToken: string;
    GifFps: Integer;
    GifMaxSeconds: Integer;
    GifColors: Integer;
    GifBackend: TSnapGifBackend;
    VideoCodec: TSnapVideoCodec;
    VideoContainer: TSnapVideoContainer;
    VideoFps: Integer;
    VideoBitrateKbps: Integer;
    VideoAudioEnabled: Boolean;
    VideoMaxSeconds: Integer;
    PaintFEExe: string;
    ShotcutExe: string;
  end;

  TSnapHistoryItem = record
    Id: string;
    FileName: string;
    FullPath: string;
    Created: string;
    Width, Height: Integer;
    Source: string;
    Bytes: Int64;
  end;
  TSnapHistoryArray = array of TSnapHistoryItem;

  TSnapHotkeyDef = record
    Mods: Cardinal;
    VK: Cardinal;
    LabelText: string;
  end;

function SnapHotkeyDef(Index: Integer): TSnapHotkeyDef;
function SnapHotkeyCount: Integer;
function SnapToolCaption(T: TSnapToolKind): string;
function SnapToolHint(T: TSnapToolKind): string;
function SnapFormatExt(F: TSnapSaveFormat): string;
function SnapFormatLabel(F: TSnapSaveFormat): string;
function SnapVideoCodecLabel(C: TSnapVideoCodec): string;
function SnapVideoContainerExt(C: TSnapVideoContainer): string;
function SnapVideoBitrateLabel(Kbps: Integer): string;
function DefaultSnapSettings: TSnapSettings;
function SnapColor(R, G, B: Byte; A: Byte = 255): TRasterColor;
function SnapColorR(C: TRasterColor): Byte;
function SnapColorG(C: TRasterColor): Byte;
function SnapColorB(C: TRasterColor): Byte;
function SnapColorHex(C: TRasterColor): string;

implementation

const
  HotkeyTable: array[0..3] of TSnapHotkeyDef = (
    (Mods: 3; VK: Ord('A'); LabelText: 'Ctrl + Alt + A'),
    (Mods: 1; VK: Ord('A'); LabelText: 'Alt + A'),
    (Mods: 6; VK: Ord('A'); LabelText: 'Ctrl + Shift + A'),
    (Mods: 3; VK: Ord('S'); LabelText: 'Ctrl + Alt + S')
  );

function SnapHotkeyCount: Integer;
begin
  Result := Length(HotkeyTable);
end;

function SnapHotkeyDef(Index: Integer): TSnapHotkeyDef;
begin
  if (Index < 0) or (Index > High(HotkeyTable)) then
      Index := 0;
  Result := HotkeyTable[Index];
end;

function SnapToolCaption(T: TSnapToolKind): string;
begin
  case T of
    stMove:   Result := '移动选区';
    stRect:   Result := '矩形';
    stEllipse: Result := '椭圆';
    stArrow:  Result := '箭头';
    stPen:    Result := '画笔';
    stMarker: Result := '荧光笔';
    stMosaic: Result := '马赛克';
    stText:   Result := '文字';
    stLine:   Result := '直线';
  else
    Result := '';
  end;
end;

function SnapToolHint(T: TSnapToolKind): string;
begin
  case T of
    stMove: Result := 'Select / move region';
    stRect: Result := 'Rectangle';
    stEllipse: Result := 'Ellipse';
    stArrow: Result := 'Arrow';
    stPen: Result := 'Pen';
    stMarker: Result := 'Highlighter';
    stMosaic: Result := 'Mosaic';
    stText: Result := 'Text';
    stLine: Result := 'Line';
  end;
end;

function SnapFormatExt(F: TSnapSaveFormat): string;
begin
  case F of
    sfJPEG: Result := '.jpg';
    sfWebP: Result := '.webp';
  else
    Result := '.png';
  end;
end;

function SnapFormatLabel(F: TSnapSaveFormat): string;
begin
  case F of
    sfJPEG: Result := 'JPEG';
    sfWebP: Result := 'WebP';
  else
    Result := 'PNG';
  end;
end;

function SnapVideoCodecLabel(C: TSnapVideoCodec): string;
begin
  if C = vcH265 then Result := 'H.265' else Result := 'H.264';
end;

function SnapVideoContainerExt(C: TSnapVideoContainer): string;
begin
  if C = vctMKV then Result := '.mkv' else Result := '.mp4';
end;

function SnapVideoBitrateLabel(Kbps: Integer): string;
begin
  if Kbps >= 1000 then
    Result := Format('%.1f Mbps', [Kbps / 1000.0])
  else
    Result := IntToStr(Kbps) + ' kbps';
end;

function DefaultSnapSettings: TSnapSettings;
begin
  Result.HotkeyIndex := C_ZSnap_HOTKEY_DEFAULT_INDEX;
  Result.SaveDir := '';
  Result.SaveFormat := sfPNG;
  Result.JpegQuality := 92;
  Result.AutoSave := False;
  Result.AutoCopy := True;
  Result.ThemeOpt := tmSystem;
  Result.HistoryLimit := C_ZSnap_HISTORY_LIMIT_DEFAULT;
  Result.MCPPort := C_ZSnap_MCP_HTTP_PORT;
  Result.MCPToken := '';
  Result.GifFps := 12;
  Result.GifMaxSeconds := 30;
  Result.GifColors := 256;
  Result.GifBackend := gbAuto;
  Result.VideoCodec := vcH264;
  Result.VideoContainer := vctMP4;
  Result.VideoFps := 15;
  Result.VideoBitrateKbps := 5000;
  Result.VideoAudioEnabled := True;
  Result.VideoMaxSeconds := 120;
  Result.PaintFEExe := '';
  Result.ShotcutExe := '';
end;

function SnapColor(R, G, B: Byte; A: Byte): TRasterColor;
begin
  Result := TRasterColor((Cardinal(A) shl 24) or (Cardinal(R) shl 16) or
    (Cardinal(G) shl 8) or Cardinal(B));
end;

function SnapColorR(C: TRasterColor): Byte;
begin
  Result := Byte((C shr 16) and $FF);
end;

function SnapColorG(C: TRasterColor): Byte;
begin
  Result := Byte((C shr 8) and $FF);
end;

function SnapColorB(C: TRasterColor): Byte;
begin
  Result := Byte(C and $FF);
end;

function SnapColorHex(C: TRasterColor): string;
begin
  Result := '#' + IntToHex(SnapColorR(C), 2) + IntToHex(SnapColorG(C), 2) +
    IntToHex(SnapColorB(C), 2);
end;

constructor TSnapShape.Create(AKind: TSnapShapeKind);
begin
  inherited Create;
  Kind := AKind;
  X1 := 0; Y1 := 0; X2 := 0; Y2 := 0;
  Stroke := SnapColor(229, 72, 77);
  StrokeW := 4;
  Text := '';
  FontPx := 18;
end;

procedure TSnapShape.AddPoint(X, Y: Double);
var
  N: Integer;
begin
  N := Length(Points);
  SetLength(Points, N + 1);
  Points[N] := vec2(X, Y);
end;

function TSnapShape.Clone: TSnapShape;
var
  I: Integer;
begin
  Result := TSnapShape.Create(Kind);
  Result.X1 := X1;
  Result.Y1 := Y1;
  Result.X2 := X2;
  Result.Y2 := Y2;
  Result.Stroke := Stroke;
  Result.StrokeW := StrokeW;
  Result.Text := Text;
  Result.FontPx := FontPx;
  SetLength(Result.Points, Length(Points));
  for I := 0 to High(Points) do
      Result.Points[I] := Points[I];
end;

procedure TSnapShape.AssignFrom(S: TSnapShape);
var
  I: Integer;
begin
  Kind := S.Kind;
  X1 := S.X1; Y1 := S.Y1; X2 := S.X2; Y2 := S.Y2;
  Stroke := S.Stroke;
  StrokeW := S.StrokeW;
  Text := S.Text;
  FontPx := S.FontPx;
  SetLength(Points, Length(S.Points));
  for I := 0 to High(S.Points) do
      Points[I] := S.Points[I];
end;

end.

