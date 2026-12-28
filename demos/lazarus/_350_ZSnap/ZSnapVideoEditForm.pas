unit ZSnapVideoEditForm;

{
  Z-Snap video timeline editor.

  A single custom-painted surface (Surface TImage in ZSnapVideoEditForm.lfm)
  with a live frame preview, trim timeline, rotation, resolution presets,
  codec/container/bitrate/audio options, and one-click re-export through the
  pure Pascal Z-Snap video edit engine.
}

{$IFDEF FPC}{$MODE DELPHI}{$H+}{$ENDIF}

interface

uses
  SysUtils, Classes, Math, Types, Controls, Forms, Graphics, ExtCtrls,
  Dialogs, LCLType, Windows, ShellAPI,
  Z.Core, Z.Geometry2D, Z.MemoryRaster, Z.DrawEngine, Z.DrawEngine.LCL.Image,
  Z.Snap.Types, Z.Snap.Core, Z.Snap.UI, Z.Snap.GDIText, Z.Snap.Video, Z.Snap.VideoEdit, Shotcut.Video.Host;

type
  TSnapHot = record
    Cmd: Integer;
    R: TRect;
  end;

  TZSnapVideoEditForm = class(TForm)
    Surface: TImage;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure SurfaceMouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure SurfaceMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure SurfaceMouseUp(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
  private
    FText: TGDITextRenderer;
    FPresenter: TDrawEngineLCLImage;
    FPal: TZSPalette;
    FInput: string;
    FInfo: TSnapVideoInfo;
    FOpt: TSnapVideoEditOptions;
    FSizePreset: Integer;
    FPlayheadMs: Integer;
    FPreviewSrc: TMRaster;
    FPreview: TMRaster;
    FPreviewErr: string;
    FHots: array of TSnapHot;
    FHoverCmd: Integer;
    FTrackRect: TRect;
    FDragging: Integer; // 0 none, 1 start handle, 2 end handle, 3 playhead
    FBusy: Boolean;
    FDone: Boolean;
    FProg: Integer;
    FStatus: string;
    FErrorText: string;
    FOutFile: string;
    FNote: string;
    FShotcutConfigured: string;
    procedure ClearHots;
    procedure AddHot(ACmd: Integer; X, Y, W, H: Integer);
    function HitTest(X, Y: Integer): Integer;
    function Hover(ACmd: Integer): Boolean;
    function NaturalW: Integer;
    function NaturalH: Integer;
    procedure GetTargetSize(out W, H: Integer);
    procedure RefreshPreview;
    procedure RebuildPreview;
    procedure PaintEditor(D: TDrawEngine);
    procedure PaintButton(D: TDrawEngine; ACmd: Integer; X, Y, W, H: Integer;
      const CaptionText: string; Primary, Disabled: Boolean);
    procedure PaintChips(D: TDrawEngine; X, Y: Integer; const Captions: array of string;
      BaseCmd, ActiveIdx: Integer; ChipW: Integer);
    procedure UpdateFromMouse(X: Integer);
    procedure DoExport;
    procedure DoShotcutEdit;
    procedure ProgressProc(Pct: Integer; const Stage: string);
  public
    procedure Repaint;
    procedure LoadVideo(const AFile: string; ACodec: TSnapVideoCodec;
      AContainer: TSnapVideoContainer; AFps, ABitrate: Integer; AAudio: Boolean);
    property ShotcutConfigured: string read FShotcutConfigured write FShotcutConfigured;
    property OutFile: string read FOutFile;
    property ErrorText: string read FErrorText;
  end;

implementation

{$R *.lfm}

const
  CMD_CLOSE = 1;
  CMD_EXPORT = 2;
  CMD_FOLDER = 3;
  CMD_ROTATE_BASE = 10;    // 0..3 => 0/90/180/270
  CMD_SIZE_BASE = 20;      // 0..2
  CMD_CODEC_BASE = 30;     // 0..1
  CMD_CONTAINER_BASE = 40; // 0..1
  CMD_BITRATE_BASE = 50;   // 0..4
  CMD_AUDIO = 60;
  CMD_SHOTCUT = 4;

  C_PREVIEW_X = 24;
  C_PREVIEW_Y = 76;
  C_PREVIEW_W = 632;
  C_PREVIEW_H = 372;
  C_PANEL_X = 676;
  C_PANEL_Y = 76;
  C_PANEL_W = 300;
  C_PANEL_H = 372;
  C_TIMELINE_X = 24;
  C_TIMELINE_Y = 464;
  C_TIMELINE_W = 952;
  C_TIMELINE_H = 148;
  Bitrates: array[0..4] of Integer = (2000, 5000, 8000, 12000, 20000);
  Sizes: array[0..2] of string = ('原始', '75%', '50%');

function FmtMs(MS: Integer): string;
var
  Sec, Cs: Integer;
begin
  if MS < 0 then MS := 0;
  Sec := MS div 1000;
  Cs := (MS mod 1000) div 100;
  if Sec >= 3600 then
    Result := Format('%d:%02d:%02d', [Sec div 3600, (Sec div 60) mod 60, Sec mod 60])
  else
    Result := Format('%d:%02d.%d', [Sec div 60, Sec mod 60, Cs]);
end;

procedure TZSnapVideoEditForm.FormCreate(Sender: TObject);
var
  S: TSnapSettings;
begin
  FText := TGDITextRenderer.Create('Microsoft YaHei UI');
  FPresenter := TDrawEngineLCLImage.Create(Surface);
  S := SnapSettingsLoad;
  FPal := ZSPalette(S.ThemeOpt = tmDark);
  DoubleBuffered := True;
  KeyPreview := True;
  FPreviewSrc := nil;
  FPreview := nil;
  FDone := False;
  FBusy := False;
  FDragging := 0;
  FHoverCmd := 0;
  FProg := 0;
  FStatus := '';
  FErrorText := '';
  FOutFile := '';
  FNote := '';
  FSizePreset := 0;
end;

procedure TZSnapVideoEditForm.FormDestroy(Sender: TObject);
begin
  if FPreview <> nil then FreeAndNil(FPreview);
  if FPreviewSrc <> nil then FreeAndNil(FPreviewSrc);
  if FText <> nil then FreeAndNil(FText);
  if FPresenter <> nil then FreeAndNil(FPresenter);
end;

procedure TZSnapVideoEditForm.FormShow(Sender: TObject);
begin
  if Handle <> 0 then
    begin
      SetForegroundWindow(Handle);
      SetFocus;
    end;
  Repaint;
end;

function TZSnapVideoEditForm.NaturalW: Integer;
begin
  if (FOpt.Rotation = 90) or (FOpt.Rotation = 270) then Result := FInfo.Height
  else Result := FInfo.Width;
end;

function TZSnapVideoEditForm.NaturalH: Integer;
begin
  if (FOpt.Rotation = 90) or (FOpt.Rotation = 270) then Result := FInfo.Width
  else Result := FInfo.Height;
end;

procedure TZSnapVideoEditForm.GetTargetSize(out W, H: Integer);
var
  ReqW, ReqH: Integer;
begin
  ReqW := 0;
  ReqH := 0;
  case FSizePreset of
    1:
      begin
        ReqW := Max(1, Round(NaturalW * 0.75));
        ReqH := Max(1, Round(NaturalH * 0.75));
      end;
    2:
      begin
        ReqW := Max(1, Round(NaturalW * 0.5));
        ReqH := Max(1, Round(NaturalH * 0.5));
      end;
  end;
  SnapVideoEditTargetSize(FInfo, FOpt.Rotation, ReqW, ReqH, FOpt.Codec, W, H);
end;

procedure TZSnapVideoEditForm.LoadVideo(const AFile: string; ACodec: TSnapVideoCodec;
  AContainer: TSnapVideoContainer; AFps, ABitrate: Integer; AAudio: Boolean);
var
  Err: string;
begin
  FInput := AFile;
  FErrorText := '';
  FDone := False;
  FBusy := False;
  FNote := '';
  FSizePreset := 0;
  FPlayheadMs := 0;
  if not SnapVideoProbe(AFile, FInfo, Err) then
    begin
      FErrorText := Err;
      Caption := 'Z-Snap Video Editor - error';
      Exit;
    end;
  FOpt := SnapVideoDefaultEditOptions(FInfo);
  FOpt.Codec := FInfo.VideoCodec;
  FOpt.Container := AContainer;
  if ABitrate >= 500 then FOpt.BitrateKbps := ABitrate;
  FOpt.AudioEnabled := AAudio and FInfo.HasAudio;
  FOpt.TrimStartMs := 0;
  FOpt.TrimEndMs := FInfo.DurationMs;
  FPlayheadMs := Min(FInfo.DurationMs div 3, 300);
  Caption := 'Z-Snap Video Editor - ' + ExtractFileName(AFile);
  RefreshPreview;
end;

procedure TZSnapVideoEditForm.RefreshPreview;
var
  Err: string;
begin
  if FPreviewSrc <> nil then FreeAndNil(FPreviewSrc);
  FPreviewErr := '';
  if (FInput = '') or (FInfo.SampleCount <= 0) then
    begin
      FPreviewErr := '没有可预览的视频';
      RebuildPreview;
      Exit;
    end;
  if not SnapVideoExtractFrame(FInput, FPlayheadMs, FPreviewSrc, Err) then
    begin
      FPreviewErr := Err;
      FPreviewSrc := nil;
    end;
  RebuildPreview;
end;

procedure TZSnapVideoEditForm.RebuildPreview;
begin
  if FPreview <> nil then FreeAndNil(FPreview);
  if FPreviewSrc <> nil then
      SnapVideoMakePreview(FPreviewSrc, FOpt.Rotation, C_PREVIEW_W - 32,
        C_PREVIEW_H - 32, FPreview)
  else
      FPreview := nil;
  Repaint;
end;

procedure TZSnapVideoEditForm.ClearHots;
begin
  SetLength(FHots, 0);
end;

procedure TZSnapVideoEditForm.AddHot(ACmd: Integer; X, Y, W, H: Integer);
var
  n: Integer;
begin
  n := Length(FHots);
  SetLength(FHots, n + 1);
  FHots[n].Cmd := ACmd;
  FHots[n].R := Types.Rect(X, Y, X + W, Y + H);
end;

function TZSnapVideoEditForm.HitTest(X, Y: Integer): Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := High(FHots) downto 0 do
    if (X >= FHots[i].R.Left) and (X < FHots[i].R.Right) and
       (Y >= FHots[i].R.Top) and (Y < FHots[i].R.Bottom) then
      Exit(FHots[i].Cmd);
end;

function TZSnapVideoEditForm.Hover(ACmd: Integer): Boolean;
begin
  Result := FHoverCmd = ACmd;
end;

procedure TZSnapVideoEditForm.PaintButton(D: TDrawEngine; ACmd: Integer; X, Y,
  W, H: Integer; const CaptionText: string; Primary, Disabled: Boolean);
var
  Col, Col2, TxtCol: TDEColor;
  Hov: Boolean;
begin
  Hov := (not Disabled) and Hover(ACmd);
  if Disabled then
    begin
      ZFillRR(D, X, Y, W, H, 10, FPal.SurfaceAlt);
      ZStrokeRR(D, X + 0.5, Y + 0.5, W - 1, H - 1, 10, FPal.Border, 1);
      ZTextC(D, FText, CaptionText, 12, X, Y, W, H, FPal.TextFaint, True);
    end
  else if Primary then
    begin
      if Hov then
        begin Col := FPal.AccentHover; Col2 := ZColMix(FPal.Violet, FPal.AccentInk, 0.08); end
      else
        begin Col := FPal.Accent; Col2 := FPal.Violet; end;
      ZFillRR(D, X - 1, Y, W + 2, H + 2, 12, ZColA(FPal.Glow, 0.20));
      ZFillRRGradH(D, X, Y, W, H, 10, Col, Col2);
      TxtCol := FPal.AccentInk;
      ZTextC(D, FText, CaptionText, 12.5, X, Y, W, H, TxtCol, True);
    end
  else
    begin
      if Hov then
        begin
          ZFillRR(D, X, Y, W, H, 10, FPal.Hover);
          ZStrokeRR(D, X + 0.5, Y + 0.5, W - 1, H - 1, 10, FPal.BorderStrong, 1);
        end
      else
        begin
          ZFillRR(D, X, Y, W, H, 10, FPal.Surface);
          ZStrokeRR(D, X + 0.5, Y + 0.5, W - 1, H - 1, 10, FPal.Border, 1);
        end;
      ZTextC(D, FText, CaptionText, 12, X, Y, W, H, FPal.Text, True);
    end;
  if not Disabled then AddHot(ACmd, X, Y, W, H);
end;

procedure TZSnapVideoEditForm.PaintChips(D: TDrawEngine; X, Y: Integer;
  const Captions: array of string; BaseCmd, ActiveIdx: Integer; ChipW: Integer);
var
  i, n: Integer;
  Cmd: Integer;
begin
  n := Length(Captions);
  for i := 0 to n - 1 do
    begin
      Cmd := BaseCmd + i;
      if i = ActiveIdx then
        begin
          ZFillRR(D, X, Y, ChipW, 30, 8, FPal.Accent);
          ZTextC(D, FText, Captions[i], 11.5, X, Y, ChipW, 30, FPal.AccentInk, True);
        end
      else
        begin
          if Hover(Cmd) then
            begin
              ZFillRR(D, X, Y, ChipW, 30, 8, FPal.Hover);
              ZStrokeRR(D, X + 0.5, Y + 0.5, ChipW - 1, 29, 8, FPal.BorderStrong, 1);
            end
          else
            begin
              ZFillRR(D, X, Y, ChipW, 30, 8, FPal.Surface2);
              ZStrokeRR(D, X + 0.5, Y + 0.5, ChipW - 1, 29, 8, FPal.Border, 1);
            end;
          ZTextC(D, FText, Captions[i], 11.5, X, Y, ChipW, 30, FPal.Text);
        end;
      AddHot(Cmd, X, Y, ChipW, 30);
      X := X + ChipW + 6;
    end;
end;

procedure TZSnapVideoEditForm.PaintEditor(D: TDrawEngine);
const
  C_CANVAS_BG = '#05080F';
var
  W, H, I, OutW, OutH, SelW, X0, TrackY, TrackH, Px, Py: Integer;
  Caps: array[0..4] of string;
  Cmd: Integer;
  DestR, SrcR: TDERect;
  Ratio, SX, EX, CX, FooterY, SelSpan: Double;
  TrimDur: Integer;
  PreviewText, MetaText: string;
  Ink, SubInk: TDEColor;
begin
  W := Surface.Width;
  H := Surface.Height;
  ClearHots;
  D.FillBox(RectV2(0, 0, W, H), FPal.Bg);

  // ---- Flux command header (64px)
  ZBox(D, 0, 0, W, 64, FPal.TopBar);
  ZBox(D, 0, 63, W, 1, FPal.Border);
  ZFillGradH(D, 0, 0, W, 3, FPal.Accent, FPal.Accent2);
  ZFillRR(D, 21, 11, 44, 44, 14, ZColA(FPal.Glow, 0.22));
  ZFillRRGradH(D, 24, 13, 38, 38, 12, FPal.Accent, FPal.Violet);
  ZDrawIcon(D, icVideo, 43, 32, 20, FPal.AccentInk, 2.0);
  ZTextL(D, FText, '视频编辑', 17, 72, 12, FPal.Text, True);
  D.PushClip(RectV2(72, 34, W - 140, 58));
  ZTextL(D, FText, ExtractFileName(FInput), 11.5, 72, 36, FPal.TextMuted);
  D.PopClip;
  // close button
  if Hover(CMD_CLOSE) then
    begin
      ZFillRR(D, W - 52, 15, 34, 34, 10, FPal.DangerSoft);
      ZDrawIcon(D, icClose, W - 35, 32, 16, FPal.Danger, 1.9);
    end
  else
    begin
      ZFillRR(D, W - 52, 15, 34, 34, 10, FPal.Surface2);
      ZStrokeRR(D, W - 51.5, 15.5, 33, 33, 10, FPal.Border, 1);
      ZDrawIcon(D, icClose, W - 35, 32, 16, FPal.TextMuted, 1.9);
    end;
  AddHot(CMD_CLOSE, W - 52, 15, 34, 34);

  if FErrorText <> '' then
    begin
      ZFillRR(D, 180, 210, W - 360, 190, 16, FPal.Surface);
      ZStrokeRR(D, 180.5, 210.5, W - 361, 189, 16, FPal.Border, 1);
      ZCircleFill(D, W div 2, 264, 24, FPal.WarningSoft);
      ZDrawIcon(D, icVideo, W div 2, 264, 24, FPal.Warning, 2.0);
      ZTextC(D, FText, '无法打开视频', 17, 0, 296, W, 30, FPal.Text, True);
      ZTextC(D, FText, FErrorText, 12, 200, 330, W - 400, 26, FPal.TextMuted);
      PaintButton(D, CMD_CLOSE, W div 2 - 60, 364, 120, 38, '关闭', True, False);
      Exit;
    end;

  // ---- preview card (dark canvas in both themes)
  ZFillRR(D, C_PREVIEW_X, C_PREVIEW_Y, C_PREVIEW_W, C_PREVIEW_H, 14, ZHex(C_CANVAS_BG));
  ZStrokeRR(D, C_PREVIEW_X + 0.5, C_PREVIEW_Y + 0.5, C_PREVIEW_W - 1, C_PREVIEW_H - 1,
    14, FPal.Border, 1);
  if FPreview <> nil then
    begin
      Px := C_PREVIEW_X + Max(12, (C_PREVIEW_W - FPreview.Width) div 2);
      Py := C_PREVIEW_Y + Max(12, (C_PREVIEW_H - FPreview.Height) div 2);
      SrcR := RectV2(0, 0, FPreview.Width, FPreview.Height);
      DestR := RectV2(Px, Py, Px + FPreview.Width, Py + FPreview.Height);
      try
        D.DrawPicture(FPreview, SrcR, DestR, 1.0);
      except
      end;
    end
  else if FPreviewErr <> '' then
    ZTextC(D, FText, '预览不可用：' + FPreviewErr, 12, C_PREVIEW_X, C_PREVIEW_Y,
      C_PREVIEW_W, C_PREVIEW_H, ZColA(DEColor(1, 1, 1, 1), 0.62), True)
  else
    ZTextC(D, FText, '正在加载预览…', 12, C_PREVIEW_X, C_PREVIEW_Y,
      C_PREVIEW_W, C_PREVIEW_H, ZColA(DEColor(1, 1, 1, 1), 0.62), True);

  // preview chips (fixed light ink on dark canvas)
  Ink := DEColor(1, 1, 1, 0.92);
  SubInk := DEColor(1, 1, 1, 0.64);
  ZFillRR(D, C_PREVIEW_X + 12, C_PREVIEW_Y + 12, 196, 28, 9,
    ZColA(ZHex(C_CANVAS_BG), 0.78));
  ZStrokeRR(D, C_PREVIEW_X + 12.5, C_PREVIEW_Y + 12.5, 195, 27, 9,
    ZColA(DEColor(1, 1, 1, 1), 0.14), 1);
  ZTextC(D, FText, Format('预览 · %s / %s', [FmtMs(FPlayheadMs), FmtMs(FInfo.DurationMs)]),
    11, C_PREVIEW_X + 12, C_PREVIEW_Y + 12, 196, 28, Ink, True);
  PreviewText := Format('%d×%d · %d fps · %s', [FInfo.Width, FInfo.Height,
    FInfo.FPS, SnapVideoCodecLabel(FInfo.VideoCodec)]);
  ZFillRR(D, C_PREVIEW_X + C_PREVIEW_W - 226, C_PREVIEW_Y + 12, 214, 28, 9,
    ZColA(ZHex(C_CANVAS_BG), 0.78));
  ZStrokeRR(D, C_PREVIEW_X + C_PREVIEW_W - 225.5, C_PREVIEW_Y + 12.5, 213, 27, 9,
    ZColA(DEColor(1, 1, 1, 1), 0.14), 1);
  ZTextC(D, FText, PreviewText, 11, C_PREVIEW_X + C_PREVIEW_W - 226,
    C_PREVIEW_Y + 12, 214, 28, SubInk, True);

  // ---- inspector panel
  ZFillRR(D, C_PANEL_X, C_PANEL_Y, C_PANEL_W, C_PANEL_H, 14, FPal.Surface);
  ZStrokeRR(D, C_PANEL_X + 0.5, C_PANEL_Y + 0.5, C_PANEL_W - 1, C_PANEL_H - 1,
    14, FPal.Border, 1);
  ZFillRRGradH(D, C_PANEL_X + 14, C_PANEL_Y + 10, 28, 28, 8, FPal.Accent, FPal.Violet);
  ZDrawIcon(D, icSettings, C_PANEL_X + 28, C_PANEL_Y + 24, 15, FPal.AccentInk, 1.9);
  ZTextL(D, FText, '输出参数', 13.5, C_PANEL_X + 50, C_PANEL_Y + 15, FPal.Text, True);
  ZBox(D, C_PANEL_X + 16, C_PANEL_Y + 46, C_PANEL_W - 32, 1, FPal.Border);

  // codec + container
  ZTextL(D, FText, '编码', 11.5, C_PANEL_X + 16, C_PANEL_Y + 61, FPal.TextMuted);
  PaintChips(D, C_PANEL_X + 78, C_PANEL_Y + 54, ['H.264', 'H.265'],
    CMD_CODEC_BASE, Ord(FOpt.Codec), 84);
  ZTextL(D, FText, '封装', 11.5, C_PANEL_X + 16, C_PANEL_Y + 101, FPal.TextMuted);
  PaintChips(D, C_PANEL_X + 78, C_PANEL_Y + 94, ['MP4', 'MKV'],
    CMD_CONTAINER_BASE, Ord(FOpt.Container), 84);

  // rotation
  ZTextL(D, FText, '旋转', 11.5, C_PANEL_X + 16, C_PANEL_Y + 141, FPal.TextMuted);
  PaintChips(D, C_PANEL_X + 78, C_PANEL_Y + 134, ['0°', '90°', '180°', '270°'],
    CMD_ROTATE_BASE, FOpt.Rotation div 90, 48);

  // size
  ZTextL(D, FText, '尺寸', 11.5, C_PANEL_X + 16, C_PANEL_Y + 181, FPal.TextMuted);
  PaintChips(D, C_PANEL_X + 78, C_PANEL_Y + 174, Sizes, CMD_SIZE_BASE, FSizePreset, 62);
  GetTargetSize(OutW, OutH);
  ZTextR(D, FText, Format('%d × %d px', [OutW, OutH]), 10.5, C_PANEL_X + C_PANEL_W - 154,
    C_PANEL_Y + 206, 138, 20, FPal.TextMuted, True);

  // bitrate
  ZTextL(D, FText, '码率', 11.5, C_PANEL_X + 16, C_PANEL_Y + 235, FPal.TextMuted);
  Caps[0] := '2M'; Caps[1] := '5M'; Caps[2] := '8M'; Caps[3] := '12M'; Caps[4] := '20M';
  X0 := C_PANEL_X + 78;
  for I := 0 to 4 do
    begin
      Cmd := CMD_BITRATE_BASE + I;
      if FOpt.BitrateKbps = Bitrates[I] then
        begin
          ZFillRR(D, X0, C_PANEL_Y + 228, 37, 30, 8, FPal.Accent);
          ZTextC(D, FText, Caps[I], 10.5, X0, C_PANEL_Y + 228, 37, 30, FPal.AccentInk, True);
        end
      else
        begin
          if Hover(Cmd) then
            begin
              ZFillRR(D, X0, C_PANEL_Y + 228, 37, 30, 8, FPal.Hover);
              ZStrokeRR(D, X0 + 0.5, C_PANEL_Y + 228.5, 36, 29, 8, FPal.BorderStrong, 1);
            end
          else
            begin
              ZFillRR(D, X0, C_PANEL_Y + 228, 37, 30, 8, FPal.Surface2);
              ZStrokeRR(D, X0 + 0.5, C_PANEL_Y + 228.5, 36, 29, 8, FPal.Border, 1);
            end;
          ZTextC(D, FText, Caps[I], 10.5, X0, C_PANEL_Y + 228, 37, 30, FPal.Text);
        end;
      AddHot(Cmd, X0, C_PANEL_Y + 228, 37, 30);
      X0 := X0 + 43;
    end;

  // audio toggle
  ZTextL(D, FText, '声音', 11.5, C_PANEL_X + 16, C_PANEL_Y + 277, FPal.TextMuted);
  if FOpt.AudioEnabled then
    begin
      ZFillRRGradH(D, C_PANEL_X + 78, C_PANEL_Y + 271, 46, 24, 12, FPal.Accent, FPal.Violet);
      ZCircleFill(D, C_PANEL_X + 78 + 34, C_PANEL_Y + 283, 8, FPal.Surface);
      ZCircleStroke(D, C_PANEL_X + 78 + 34, C_PANEL_Y + 283, 8,
        ZColA(FPal.Shadow, 0.55), 1);
    end
  else
    begin
      ZFillRR(D, C_PANEL_X + 78, C_PANEL_Y + 271, 46, 24, 12, FPal.SurfaceAlt);
      ZStrokeRR(D, C_PANEL_X + 78.5, C_PANEL_Y + 271.5, 45, 23, 12, FPal.BorderStrong, 1);
      ZCircleFill(D, C_PANEL_X + 78 + 12, C_PANEL_Y + 283, 7.5, FPal.TextMuted);
    end;
  AddHot(CMD_AUDIO, C_PANEL_X + 74, C_PANEL_Y + 266, 60, 34);
  if FInfo.HasAudio then
    ZTextL(D, FText, '系统声音 · AAC', 11.5, C_PANEL_X + 136, C_PANEL_Y + 276, FPal.Text, True)
  else
    ZTextL(D, FText, '输入没有音轨', 11.5, C_PANEL_X + 136, C_PANEL_Y + 276, FPal.TextFaint);

  // info footer inside panel
  ZBox(D, C_PANEL_X + 16, C_PANEL_Y + 310, C_PANEL_W - 32, 1, FPal.Border);
  ZTextL(D, FText, '纯 Pascal H.264 / H.265 重编码 · Z.MediaKit 封装', 10.5,
    C_PANEL_X + 16, C_PANEL_Y + 321, FPal.TextFaint);
  if FNote <> '' then
    begin
      D.PushClip(RectV2(C_PANEL_X + 14, C_PANEL_Y + 334, C_PANEL_X + C_PANEL_W - 10, C_PANEL_Y + C_PANEL_H - 4));
      ZTextL(D, FText, '提示：' + FNote, 10.5, C_PANEL_X + 16, C_PANEL_Y + 340, FPal.Warning);
      D.PopClip;
    end;

  // ---- timeline card
  ZFillRR(D, C_TIMELINE_X, C_TIMELINE_Y, C_TIMELINE_W, C_TIMELINE_H, 14, FPal.Surface);
  ZStrokeRR(D, C_TIMELINE_X + 0.5, C_TIMELINE_Y + 0.5, C_TIMELINE_W - 1,
    C_TIMELINE_H - 1, 14, FPal.Border, 1);
  ZFillRRGradH(D, C_TIMELINE_X + 14, C_TIMELINE_Y + 10, 28, 28, 8, FPal.Accent, FPal.Accent2);
  ZDrawIcon(D, icClock, C_TIMELINE_X + 28, C_TIMELINE_Y + 24, 15, FPal.AccentInk, 1.9);
  ZTextL(D, FText, '时间线', 14, C_TIMELINE_X + 50, C_TIMELINE_Y + 15, FPal.Text, True);
  SelW := Max(0, FOpt.TrimEndMs - FOpt.TrimStartMs);
  TrimDur := FInfo.DurationMs;
  if TrimDur <= 0 then TrimDur := 1;
  ZTextL(D, FText, Format('%s – %s / %s · 选中 %.1f 秒', [
    FmtMs(FOpt.TrimStartMs), FmtMs(FOpt.TrimEndMs), FmtMs(FInfo.DurationMs),
    SelW / 1000.0]), 11.5, C_TIMELINE_X + 112, C_TIMELINE_Y + 18, FPal.TextMuted);
  MetaText := SnapVideoCodecLabel(FOpt.Codec) + ' · ' + Copy(UpperCase(SnapVideoContainerExt(FOpt.Container)), 2, 8);
  ZTextR(D, FText, MetaText, 11.5, C_TIMELINE_X + C_TIMELINE_W - 180,
    C_TIMELINE_Y + 18, 162, 18, FPal.TextMuted, True);

  FTrackRect := Types.Rect(C_TIMELINE_X + 26, C_TIMELINE_Y + 52,
    C_TIMELINE_X + C_TIMELINE_W - 26, C_TIMELINE_Y + 52 + 50);
  TrackY := FTrackRect.Top;
  TrackH := FTrackRect.Bottom - FTrackRect.Top;
  ZFillRR(D, FTrackRect.Left, TrackY, FTrackRect.Right - FTrackRect.Left, TrackH, 9,
    FPal.SurfaceAlt);
  ZStrokeRR(D, FTrackRect.Left + 0.5, TrackY + 0.5, FTrackRect.Right - FTrackRect.Left - 1,
    TrackH - 1, 9, FPal.Border, 1);
  Ratio := (FTrackRect.Right - FTrackRect.Left) / TrimDur;

  // tick marks every second
  I := 0;
  while I * 1000 <= TrimDur do
    begin
      CX := FTrackRect.Left + I * 1000 * Ratio;
      ZBox(D, CX, TrackY + TrackH - 9, 1, 7, FPal.BorderStrong);
      Inc(I);
    end;

  SX := FTrackRect.Left + Max(0, Min(TrimDur, FOpt.TrimStartMs)) * Ratio;
  EX := FTrackRect.Left + Max(0, Min(TrimDur, FOpt.TrimEndMs)) * Ratio;
  if EX <= SX + 2 then EX := SX + 2;
  ZFillRR(D, SX, TrackY + 6, EX - SX, TrackH - 12, 7, FPal.AccentSoft);
  ZStrokeRR(D, SX + 0.5, TrackY + 6.5, EX - SX - 1, TrackH - 13, 7,
    ZColA(FPal.Accent, 0.45), 1);
  SelSpan := EX - SX - 4;
  if SelSpan < 1 then SelSpan := 1;
  ZFillRRGradH(D, SX + 2, TrackY + 25, SelSpan, 2.5, 1.2,
    FPal.Accent, FPal.Violet);

  // handles (gradient pills)
  ZFillRR(D, SX - 4, TrackY - 4, 8, TrackH + 8, 4, ZColA(FPal.Glow, 0.25));
  ZFillRRGradV(D, SX - 2.5, TrackY - 2, 5, TrackH + 4, 2.5, FPal.Accent, FPal.Violet);
  ZFillRR(D, EX - 4, TrackY - 4, 8, TrackH + 8, 4, ZColA(FPal.Glow, 0.25));
  ZFillRRGradV(D, EX - 2.5, TrackY - 2, 5, TrackH + 4, 2.5, FPal.Accent, FPal.Violet);

  // playhead
  CX := FTrackRect.Left + Max(0, Min(TrimDur, FPlayheadMs)) * Ratio;
  if CX < FTrackRect.Left then CX := FTrackRect.Left;
  if CX > FTrackRect.Right then CX := FTrackRect.Right;
  ZFillRR(D, CX - 1, TrackY - 8, 2, TrackH + 16, 1, FPal.Text);
  ZCircleFill(D, CX, TrackY - 8, 4.5, FPal.Text);
  ZCircleStroke(D, CX, TrackY - 8, 4.5, FPal.Surface, 1.5);

  ZTextL(D, FText, '拖动两端手柄裁剪起止 · 点击轨道定位预览帧 · 支持 H.264 / H.265 与 MP4 / MKV 重新导出',
    10.5, C_TIMELINE_X + 26, C_TIMELINE_Y + 114, FPal.TextFaint);

  // ---- footer bar
  FooterY := 612;
  ZBox(D, 0, FooterY, W, 1, FPal.Border);
  ZBox(D, 0, FooterY + 1, W, H - FooterY - 1, FPal.Surface);
  if FDone then
    begin
      ZCircleFill(D, 38, 648, 13, FPal.SuccessSoft);
      ZDrawIcon(D, icCheck, 38, 648, 16, FPal.Success, 2.2);
      ZTextL(D, FText, '导出完成 · ' + ExtractFileName(FOutFile), 12.5, 60, 638, FPal.Success, True);
      PaintButton(D, CMD_SHOTCUT, W - 378, 629, 134, 38, '高级编辑…', False, False);
      PaintButton(D, CMD_FOLDER, W - 228, 629, 116, 38, '打开文件夹', False, False);
      PaintButton(D, CMD_CLOSE, W - 100, 629, 76, 38, '完成', True, False);
    end
  else
    begin
      if FBusy then
        begin
          ZFillRR(D, 24, 633, W - 310, 8, 4, FPal.SurfaceAlt);
          if FProg > 0 then
              ZFillRRGradH(D, 24, 633, (W - 310) * FProg / 100.0, 8, 4,
                FPal.Accent, FPal.Accent2);
          ZTextL(D, FText, FStatus, 11.5, 24, 650, FPal.TextMuted, True);
          PaintButton(D, CMD_EXPORT, W - 148, 629, 124, 38, '正在导出…', True, True);
        end
      else
        begin
          ZTextL(D, FText, '裁剪、旋转、改分辨率与码率后直接重新导出；高级编辑交给 Z-Shotcut-LF 多轨剪辑并返回',
            11.5, 24, 641, FPal.TextMuted);
          PaintButton(D, CMD_SHOTCUT, W - 370, 629, 134, 38, '高级编辑…', False, False);
          PaintButton(D, CMD_CLOSE, W - 220, 629, 84, 38, '关闭', False, False);
          PaintButton(D, CMD_EXPORT, W - 126, 629, 102, 38, '导出视频', True, False);
        end;
    end;
end;

procedure TZSnapVideoEditForm.Repaint;
var
  D: TDrawEngine;
begin
  if (FPresenter = nil) or (Self = nil) then Exit;
  if (Surface.Width <= 0) or (Surface.Height <= 0) then Exit;
  if (FPresenter.Width <> Surface.Width) or (FPresenter.Height <> Surface.Height) then
      FPresenter.SetSize(Surface.Width, Surface.Height);
  FPresenter.BeginFrame;
  D := FPresenter.Engine;
  try
    PaintEditor(D);
  except
    on E: Exception do
      try
        D.FillBox(RectV2(0, 0, Surface.Width, Surface.Height), FPal.Bg);
        ZTextL(D, FText, '编辑器绘制异常：' + E.Message, 12, 24, 24, FPal.Danger);
      except
      end;
  end;
  FPresenter.Render;
end;

procedure TZSnapVideoEditForm.DoShotcutEdit;
var
  Host: TShotcutVideoHost;
  Exe, Stem, Base, OutPath, ProjectPath: string;
  Res: TShotcutReturnResult;
  Ok: Boolean;
  OldCodec: TSnapVideoCodec;
  OldContainer: TSnapVideoContainer;
  OldFps, OldBitrate: Integer;
  OldAudio: Boolean;
begin
  if FBusy or (FInput = '') then Exit;
  Exe := ResolveShotcutVideoExe(FShotcutConfigured);
  if Exe = '' then
    begin
      FNote := '未找到 Z-Shotcut-LF：请在设置页指定 shotcut.exe，或设置环境变量 ZSNAP_SHOTCUT_EXE';
      Repaint;
      Exit;
    end;
  Stem := ChangeFileExt(ExtractFileName(FInput), '');
  Base := IncludeTrailingPathDelimiter(ExtractFileDir(FInput)) + Stem +
    '_shotcut_' + FormatDateTime('yyyymmdd_hhnnss', Now);
  OutPath := Base + '.mp4';
  ProjectPath := Base + '.mlt';
  FBusy := True;
  FNote := '';
  FStatus := '正在打开 Z-Shotcut-LF 编辑器…';
  Repaint;
  Application.ProcessMessages;
  OldCodec := FOpt.Codec;
  OldContainer := FOpt.Container;
  OldFps := FInfo.FPS;
  OldBitrate := FOpt.BitrateKbps;
  OldAudio := FOpt.AudioEnabled;
  Host := TShotcutVideoHost.Create(Exe);
  try
    try
      if Visible then Hide;
      Ok := Host.EditFile(FInput, OutPath, ProjectPath, Res);
    except
      on E: Exception do
        begin
          Ok := False;
          Res.Status := svsFailed;
          Res.Success := False;
          Res.Message := E.Message;
          Res.OutputFile := '';
        end;
    end;
  finally
    Host.Free;
  end;
  FBusy := False;
  Show;
  BringToFront;
  SetForegroundWindow(Handle);
  if (not Ok) or (Res.Status = svsFailed) then
    begin
      if Length(Res.Message) > 22 then
        FNote := 'Z-Shotcut-LF 编辑未完成：' + Copy(Res.Message, 1, 22) + '…'
      else
        FNote := 'Z-Shotcut-LF 编辑未完成：' + Res.Message;
    end
  else if Res.Status = svsCancelled then
    FNote := '已取消 Z-Shotcut-LF 编辑，保留原视频'
  else
    begin
      LoadVideo(Res.OutputFile, OldCodec, OldContainer, OldFps, OldBitrate, OldAudio);
      FNote := '已应用 Z-Shotcut-LF 编辑结果';
      FOutFile := Res.OutputFile;
    end;
  Repaint;
end;

procedure TZSnapVideoEditForm.DoExport;
var
  Base, Stem, OutPath, Ext, Err, Note: string;
  N: Integer;
  W, H, ReqW, ReqH: Integer;
begin
  if FBusy or (FInput = '') then Exit;
  FBusy := True;
  FDone := False;
  FErrorText := '';
  FOutFile := '';
  FNote := '';
  FProg := 0;
  FStatus := '准备导出…';
  Repaint;
  Application.ProcessMessages;

  FOpt.TrimStartMs := FOpt.TrimStartMs;
  FOpt.TrimEndMs := FOpt.TrimEndMs;
  FOpt.OutputFile := '';
  FOpt.Width := 0;
  FOpt.Height := 0;
  case FSizePreset of
    1:
      begin
        FOpt.Width := Max(1, Round(NaturalW * 0.75));
        FOpt.Height := Max(1, Round(NaturalH * 0.75));
      end;
    2:
      begin
        FOpt.Width := Max(1, Round(NaturalW * 0.5));
        FOpt.Height := Max(1, Round(NaturalH * 0.5));
      end;
  end;
  Ext := SnapVideoContainerExt(FOpt.Container);
  Stem := ExtractFileName(FInput);
  Stem := ChangeFileExt(Stem, '');
  if (Stem <> '') and (Stem[Length(Stem)] = '.') then SetLength(Stem, Length(Stem) - 1);
  Base := IncludeTrailingPathDelimiter(ExtractFileDir(FInput)) + Stem +
    '_edit_' + FormatDateTime('yyyymmdd_hhnnss', Now);
  OutPath := Base + Ext;  // Ext already contains the leading dot
  N := 1;
  while FileExists(OutPath) do
    begin
      Inc(N);
      OutPath := Base + '_' + IntToStr(N) + Ext;
    end;
  FOpt.OutputFile := OutPath;

  try
    if SnapVideoEditExport(FInput, FOpt, ProgressProc, OutPath, Note, Err) then
      begin
        FOutFile := OutPath;
        FNote := Note;
        FDone := True;
        FStatus := '导出完成';
      end
    else
      begin
        FErrorText := Err;
        FStatus := '';
      end;
  finally
    FBusy := False;
    Repaint;
  end;
end;

procedure TZSnapVideoEditForm.ProgressProc(Pct: Integer; const Stage: string);
begin
  FProg := EnsureRange(Pct, 0, 100);
  FStatus := Stage;
  Repaint;
  Application.ProcessMessages;
end;

procedure TZSnapVideoEditForm.UpdateFromMouse(X: Integer);
var
  Ratio: Double;
  NewMs: Integer;
begin
  if FTrackRect.Right <= FTrackRect.Left then Exit;
  Ratio := (FInfo.DurationMs + 1.0) / (FTrackRect.Right - FTrackRect.Left);
  NewMs := Round((X - FTrackRect.Left) * Ratio);
  NewMs := EnsureRange(NewMs, 0, FInfo.DurationMs);
  case FDragging of
    1:
      begin
        if NewMs > FOpt.TrimEndMs - 100 then NewMs := Max(0, FOpt.TrimEndMs - 100);
        FOpt.TrimStartMs := NewMs;
        if FPlayheadMs < FOpt.TrimStartMs then FPlayheadMs := FOpt.TrimStartMs;
      end;
    2:
      begin
        if NewMs < FOpt.TrimStartMs + 100 then NewMs := Min(FInfo.DurationMs, FOpt.TrimStartMs + 100);
        FOpt.TrimEndMs := NewMs;
        if FPlayheadMs > FOpt.TrimEndMs then FPlayheadMs := FOpt.TrimEndMs;
      end;
    3:
      begin
        FPlayheadMs := NewMs;
      end;
  end;
  Repaint;
end;

procedure TZSnapVideoEditForm.SurfaceMouseDown(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  Cmd, StartX, EndX, MidX: Integer;
  Ratio: Double;
begin
  if Button <> mbLeft then Exit;
  if FBusy then Exit;
  Cmd := HitTest(X, Y);

  // timeline drag takes precedence inside the track area
  if (not FDone) and (Y >= FTrackRect.Top - 10) and (Y <= FTrackRect.Bottom + 10) and
     (X >= FTrackRect.Left - 8) and (X <= FTrackRect.Right + 8) and
     (FTrackRect.Right > FTrackRect.Left) then
    begin
      Ratio := (FTrackRect.Right - FTrackRect.Left) / Max(1, FInfo.DurationMs);
      StartX := Round(FTrackRect.Left + FOpt.TrimStartMs * Ratio);
      EndX := Round(FTrackRect.Left + FOpt.TrimEndMs * Ratio);
      if Abs(X - StartX) <= 10 then FDragging := 1
      else if Abs(X - EndX) <= 10 then FDragging := 2
      else
        begin
          MidX := (StartX + EndX) div 2;
          if (X > StartX) and (X < EndX) then FDragging := 3
          else if Abs(X - StartX) < Abs(X - EndX) then FDragging := 1
          else FDragging := 2;
        end;
      if FDragging = 3 then
        begin
          FPlayheadMs := EnsureRange(Round((X - FTrackRect.Left) / Ratio), 0, FInfo.DurationMs);
          RefreshPreview;
        end;
      UpdateFromMouse(X);
      Exit;
    end;

  if Cmd = 0 then Exit;
  if (Cmd >= CMD_ROTATE_BASE) and (Cmd < CMD_ROTATE_BASE + 4) then
    begin
      FOpt.Rotation := (Cmd - CMD_ROTATE_BASE) * 90;
      RebuildPreview;
      Exit;
    end;
  if (Cmd >= CMD_SIZE_BASE) and (Cmd < CMD_SIZE_BASE + 3) then
    begin
      FSizePreset := Cmd - CMD_SIZE_BASE;
      Repaint;
      Exit;
    end;
  if (Cmd >= CMD_CODEC_BASE) and (Cmd < CMD_CODEC_BASE + 2) then
    begin
      if Cmd = CMD_CODEC_BASE then FOpt.Codec := vcH264 else FOpt.Codec := vcH265;
      Repaint;
      Exit;
    end;
  if (Cmd >= CMD_CONTAINER_BASE) and (Cmd < CMD_CONTAINER_BASE + 2) then
    begin
      if Cmd = CMD_CONTAINER_BASE then FOpt.Container := vctMP4 else FOpt.Container := vctMKV;
      Repaint;
      Exit;
    end;
  if (Cmd >= CMD_BITRATE_BASE) and (Cmd < CMD_BITRATE_BASE + 5) then
    begin
      FOpt.BitrateKbps := Bitrates[Cmd - CMD_BITRATE_BASE];
      Repaint;
      Exit;
    end;
  case Cmd of
    CMD_AUDIO:
      begin
        if FInfo.HasAudio then FOpt.AudioEnabled := not FOpt.AudioEnabled;
        Repaint;
      end;
    CMD_EXPORT: DoExport;
    CMD_SHOTCUT: DoShotcutEdit;
    CMD_FOLDER:
      begin
        if FOutFile <> '' then
            ShellExecuteW(Handle, 'open', PWideChar(WideString(ExtractFileDir(FOutFile))),
              nil, nil, SW_SHOWNORMAL);
      end;
    CMD_CLOSE:
      begin
        if not FBusy then Close;
      end;
  end;
end;

procedure TZSnapVideoEditForm.SurfaceMouseMove(Sender: TObject; Shift: TShiftState;
  X, Y: Integer);
var
  C, Old: Integer;
begin
  if FBusy then Exit;
  if FDragging <> 0 then
    begin
      UpdateFromMouse(X);
      Exit;
    end;
  Old := FHoverCmd;
  C := HitTest(X, Y);
  if (C = 0) and (Y >= FTrackRect.Top - 10) and (Y <= FTrackRect.Bottom + 10) and
     (X >= FTrackRect.Left - 8) and (X <= FTrackRect.Right + 8) then
    begin
      FHoverCmd := 0;
      Repaint;
      Exit;
    end;
  if C <> Old then
    begin
      FHoverCmd := C;
      Repaint;
    end;
end;

procedure TZSnapVideoEditForm.SurfaceMouseUp(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  WasDrag: Integer;
begin
  if Button <> mbLeft then Exit;
  WasDrag := FDragging;
  FDragging := 0;
  if WasDrag = 1 then RefreshPreview
  else if WasDrag = 2 then
    begin
      if FPlayheadMs > FOpt.TrimEndMs then FPlayheadMs := FOpt.TrimEndMs;
      RefreshPreview;
    end;
  Repaint;
end;

procedure TZSnapVideoEditForm.FormKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
begin
  if (Key = VK_ESCAPE) and (not FBusy) then
    begin
      Key := 0;
      Close;
    end;
end;

end.

