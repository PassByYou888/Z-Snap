unit ZSnapOverlayForm;

{
  Full-screen capture overlay: frozen screenshot, dim mask, drag-select with
  handles, magnifier with pixel colour readout, inline annotation toolbar and
  text input. Every pixel is painted through Z.DrawEngine (software raster
  presented by TDrawEngineLCLImage on the Surface TImage declared in the
  .lfm); mouse/keyboard events are routed from the form to the overlay logic.
}

{$IFDEF FPC}{$MODE DELPHI}{$H+}{$ENDIF}

interface

uses
  SysUtils, Classes, Math, Types, Controls, Forms, Graphics, ExtCtrls, StdCtrls, Dialogs,
  LCLType, Windows, Z.Core, Z.Geometry2D, Z.MemoryRaster, Z.DrawEngine,
  Z.DrawEngine.LCL.Image, Z.Snap.Types, Z.Snap.Core, Z.Snap.Annotate,
  Z.Snap.GDIText, Z.Snap.UI;

type
  TSnapResultKind = (srNone, srCopy, srSave, srPin, srAnim, srVideo);

  TZSnapOverlayForm = class(TForm)
    Surface: TImage;
    InlineEdit: TEdit;
    procedure InlineEditKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure InlineEditChange(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure SurfaceMouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure SurfaceMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure SurfaceMouseUp(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure SurfaceDblClick(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure FormKeyPress(Sender: TObject; var Key: Char);
    procedure FormUTF8KeyPress(Sender: TObject; var UTF8Key: TUTF8Char);
    procedure FormMouseWheel(Sender: TObject; Shift: TShiftState;
      WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
  private
    FPresenter: TDrawEngineLCLImage;
    FText: TGDITextRenderer;
    FShot: TMRaster;
    FPreview: TMRaster;     // live preview while drawing a shape
    FOrgX, FOrgY: Integer;
    FW, FH: Integer;
    FSel: TRect;
    FHasSel: Boolean;
    FDragMode: Integer;     // 0 none 1 new rect 2 move 3 resize 4 shape
    FHandle: Integer;
    FDragStart: TPoint;
    FSelStart: TRect;
    FMouse: TPoint;
    FHoverCmd: Integer;
    FTool: TSnapToolKind;
    FColorIdx, FSizeIdx: Integer;
    FShapes: TSnapShapeArray;
    FShapeCount: Integer;
    FRedo: TSnapShapeArray;
    FRedoCount: Integer;
    FCurShape: TSnapShape;
    FTextActive: Boolean;
    FTextBuf: string;
    FTextX, FTextY: Double;
    FBar: array of record
      Cmd: Integer;
      R: TRectF;
      Icon: TZSIcon;
      Tip: string;
    end;
    FBarCount: Integer;
    FBarRect: TRectF;
    procedure SetOverlayCursor(C: TCursor);
    function LayoutHover: Integer;
    procedure ClearShapes;
    procedure PushShape(S: TSnapShape);
    procedure UndoShape;
    procedure RedoShape;
    procedure StartText(X, Y: Integer);
    procedure CommitText;
    procedure CancelTextEdit;
    procedure AddBar(Cmd: Integer; X, Y, W, H: Double; Icon: TZSIcon; const Tip: string);
    procedure BuildBar;
    function CurrentStrokeW: Double;
    function CurrentColor: TRasterColor;
    procedure CancelOverlay;
    procedure FinishOverlay(Kind: TSnapResultKind);
    function SelectionRect: TRect;
    function HitHandle(X, Y: Integer): Integer;
    procedure ClampSelection;
    procedure PaintOverlay(D: TDrawEngine);
    procedure PaintMagnifier(D: TDrawEngine);
    procedure PaintBar(D: TDrawEngine);
    procedure PaintBadge(D: TDrawEngine);
    procedure PaintTextEditor(D: TDrawEngine);
    procedure ApplyTool(T: TSnapToolKind);
    procedure EnsureSurfaceSize;
    function CursorForXY(X, Y: Integer): TCursor;
    procedure DoDblClickEmpty;
  public
    ResultKind: TSnapResultKind;
    ResultRaster: TMRaster;
    ResultRect: Windows.TRect;
    procedure Prepare(Shot: TMRaster; const OrgX, OrgY: Integer);
    procedure Repaint;
  end;

var
  ZSnapLastOverlayError: string = '';

implementation

{$R *.lfm}

const
  CMD_TOOL_BASE = 300;    // + Ord(TSnapToolKind)
  CMD_UNDO = 320;
  CMD_REDO = 321;
  CMD_COLOR_BASE = 330;   // + color index
  CMD_SIZE_BASE = 340;    // + size index
  CMD_CANCEL = 350;
  CMD_COPY = 351;
  CMD_SAVE = 352;
  CMD_PIN = 353;
  CMD_ANIM = 354;
  CMD_VIDEO = 355;
  ColorTable: array[0..5] of Cardinal = (
    $FFE5484D, $FFF76B15, $FFFFD60A, $FF30A46C, $FF0090FF, $FFFFFFFF);
  SizeTable: array[0..2] of Double = (2.5, 4.5, 7.5);

procedure TZSnapOverlayForm.FormCreate(Sender: TObject);
begin
  FText := TGDITextRenderer.Create('Microsoft YaHei UI');
  FPresenter := TDrawEngineLCLImage.Create(Surface);
  DoubleBuffered := True;
  FTool := stMove;
  FColorIdx := 0;
  FSizeIdx := 1;
  FHandle := -1;
  FHoverCmd := 0;
  ResultKind := srNone;
  ResultRaster := nil;
end;

procedure TZSnapOverlayForm.FormDestroy(Sender: TObject);
begin
  ClearShapes;
  if FCurShape <> nil then FreeAndNil(FCurShape);
  if FPreview <> nil then FreeAndNil(FPreview);
  if FText <> nil then FreeAndNil(FText);
  if FPresenter <> nil then FreeAndNil(FPresenter);
  if FShot <> nil then FreeAndNil(FShot);
end;

procedure TZSnapOverlayForm.Prepare(Shot: TMRaster; const OrgX, OrgY: Integer);
begin
  if FShot <> nil then FreeAndNil(FShot);
  FShot := Shot;
  FOrgX := OrgX;
  FOrgY := OrgY;
  FW := Shot.Width;
  FH := Shot.Height;
  FSel := Types.Rect(0, 0, 0, 0);
  FHasSel := False;
  FillChar(ResultRect, SizeOf(ResultRect), 0);
  FDragMode := 0;
  FMouse := Types.Point(FW div 2, FH div 2);
  FTool := stMove;
  SetBounds(FOrgX, FOrgY, FW, FH);
  KeyPreview := True;
end;

procedure TZSnapOverlayForm.EnsureSurfaceSize;
begin
  if (FPresenter <> nil) and ((FPresenter.Width <> Surface.ClientWidth) or
    (FPresenter.Height <> Surface.ClientHeight)) then
  begin
    FW := Max(1, Surface.ClientWidth);
    FH := Max(1, Surface.ClientHeight);
  end;
end;

function TZSnapOverlayForm.SelectionRect: TRect;
begin
  Result := FSel;
end;

procedure TZSnapOverlayForm.ClampSelection;
begin
  FSel.Left := EnsureRange(FSel.Left, 0, Max(0, FW - 1));
  FSel.Top := EnsureRange(FSel.Top, 0, Max(0, FH - 1));
  FSel.Right := EnsureRange(FSel.Right, 0, FW);
  FSel.Bottom := EnsureRange(FSel.Bottom, 0, FH);
  if FSel.Right <= FSel.Left then FSel.Right := Min(FW, FSel.Left + 1);
  if FSel.Bottom <= FSel.Top then FSel.Bottom := Min(FH, FSel.Top + 1);
end;

procedure TZSnapOverlayForm.ClearShapes;
var
  I: Integer;
begin
  for I := 0 to FShapeCount - 1 do
      FShapes[I].Free;
  FShapeCount := 0;
  SetLength(FShapes, 0);
  for I := 0 to FRedoCount - 1 do
      FRedo[I].Free;
  FRedoCount := 0;
  SetLength(FRedo, 0);
end;

procedure TZSnapOverlayForm.PushShape(S: TSnapShape);
var
  I: Integer;
begin
  SetLength(FShapes, FShapeCount + 1);
  FShapes[FShapeCount] := S;
  Inc(FShapeCount);
  for I := 0 to FRedoCount - 1 do
      FRedo[I].Free;
  FRedoCount := 0;
  SetLength(FRedo, 0);
end;

procedure TZSnapOverlayForm.UndoShape;
begin
  if FShapeCount <= 0 then Exit;
  Dec(FShapeCount);
  SetLength(FRedo, FRedoCount + 1);
  FRedo[FRedoCount] := FShapes[FShapeCount];
  Inc(FRedoCount);
  SetLength(FShapes, FShapeCount);
end;

procedure TZSnapOverlayForm.RedoShape;
begin
  if FRedoCount <= 0 then Exit;
  Dec(FRedoCount);
  SetLength(FShapes, FShapeCount + 1);
  FShapes[FShapeCount] := FRedo[FRedoCount];
  Inc(FShapeCount);
  SetLength(FRedo, FRedoCount);
end;

function TZSnapOverlayForm.CurrentStrokeW: Double;
begin
  Result := SizeTable[EnsureRange(FSizeIdx, 0, 2)];
end;

function TZSnapOverlayForm.CurrentColor: TRasterColor;
begin
  Result := TRasterColor(ColorTable[EnsureRange(FColorIdx, 0, 5)]);
end;

procedure TZSnapOverlayForm.ApplyTool(T: TSnapToolKind);
begin
  if FTextActive then CommitText;
  FTool := T;
  Self.Cursor := CursorForXY(FMouse.X, FMouse.Y);
  Surface.Cursor := Self.Cursor;
  Repaint;
end;

procedure TZSnapOverlayForm.SetOverlayCursor(C: TCursor);
begin
  if Self.Cursor <> C then
      Self.Cursor := C;
  if Surface.Cursor <> C then
      Surface.Cursor := C;
end;

function TZSnapOverlayForm.HitHandle(X, Y: Integer): Integer;
var
  R, H: TRect;
  CX, CY, I: Integer;
  HX, HY: array[0..7] of Integer;
begin
  Result := -1;
  if (not FHasSel) or (FTool <> stMove) then Exit;
  R := FSel;
  HX[0] := R.Left;       HY[0] := R.Top;
  HX[1] := (R.Left + R.Right) div 2; HY[1] := R.Top;
  HX[2] := R.Right;      HY[2] := R.Top;
  HX[3] := R.Right;      HY[3] := (R.Top + R.Bottom) div 2;
  HX[4] := R.Right;      HY[4] := R.Bottom;
  HX[5] := (R.Left + R.Right) div 2; HY[5] := R.Bottom;
  HX[6] := R.Left;       HY[6] := R.Bottom;
  HX[7] := R.Left;       HY[7] := (R.Top + R.Bottom) div 2;
  for I := 0 to 7 do
    begin
      CX := HX[I]; CY := HY[I];
      if (Abs(X - CX) <= 6) and (Abs(Y - CY) <= 6) then
        begin
          Result := I;
          Exit;
        end;
    end;
end;

function TZSnapOverlayForm.CursorForXY(X, Y: Integer): TCursor;
var
  H: Integer;
begin
  Result := crCross;
  if FHasSel and ZHit(FBarRect, X, Y) then Exit(crHandPoint);
  if not FHasSel then Exit(crCross);
  if FTool = stMove then
    begin
      H := HitHandle(X, Y);
      case H of
        0, 4: Exit(crSizeNWSE);
        2, 6: Exit(crSizeNESW);
        1, 5: Exit(crSizeNS);
        3, 7: Exit(crSizeWE);
      end;
      if (X > FSel.Left) and (X < FSel.Right) and (Y > FSel.Top) and
        (Y < FSel.Bottom) then
          Exit(crSizeAll);
      Exit(crCross);
    end
  else
    begin
      if (X > FSel.Left) and (X < FSel.Right) and (Y > FSel.Top) and
        (Y < FSel.Bottom) then
          Exit(crCross);
    end;
end;

procedure ZOvlLog(const S: string);
var
  F: TextFile;
  P: string;
begin
  if SysUtils.GetEnvironmentVariable('ZSNAP_DEBUG') = '' then Exit;
  P := SnapAppDataDir + '\overlay.log';
  try
    AssignFile(F, P);
    if FileExists(P) then Append(F) else Rewrite(F);
    WriteLn(F, FormatDateTime('hh:nn:ss.zzz', Now), ' ', S);
    CloseFile(F);
  except
  end;
end;

procedure TZSnapOverlayForm.CancelOverlay;
begin
  ZOvlLog('cancel');
  ResultKind := srNone;
  if ResultRaster <> nil then FreeAndNil(ResultRaster);
  Close;
end;

procedure TZSnapOverlayForm.FinishOverlay(Kind: TSnapResultKind);
var
  R: TMRaster;
begin
  ZOvlLog(Format('finish kind=%d hasSel=%d sel=%d,%d,%d,%d shapes=%d', [Ord(Kind), Ord(FHasSel),
    FSel.Left, FSel.Top, FSel.Right, FSel.Bottom, FShapeCount]));
  if not FHasSel then
    begin
      // whole screen as the capture
      FSel := Types.Rect(0, 0, FW, FH);
      FHasSel := True;
    end;
  ClampSelection;
  if (Kind = srAnim) or (Kind = srVideo) then
    begin
      // Animated capture records the live desktop region, not the frozen
      // annotated image; hand the selection rectangle back to the hub in
      // virtual-desktop coordinates.
      ResultRect.Left := FSel.Left + FOrgX;
      ResultRect.Top := FSel.Top + FOrgY;
      ResultRect.Right := FSel.Right + FOrgX;
      ResultRect.Bottom := FSel.Bottom + FOrgY;
      if ResultRaster <> nil then FreeAndNil(ResultRaster);
      ResultKind := Kind;
      Close;
      Exit;
    end;
  R := SnapFlatten(FShot, FSel.Left, FSel.Top, FSel.Right - FSel.Left,
    FSel.Bottom - FSel.Top, FShapes, FShapeCount, FText);
  if ResultRaster <> nil then FreeAndNil(ResultRaster);
  ResultRaster := R;
  ResultKind := Kind;
  Close;
end;

procedure TZSnapOverlayForm.StartText(X, Y: Integer);
var
  C: Cardinal;
  FH: Integer;
begin
  FTextX := X;
  FTextY := Y;
  FTextActive := True;
  FH := 15 + FSizeIdx * 4;
  C := CurrentColor;
  InlineEdit.Font.Height := -(FH + 2);
  InlineEdit.Font.Color := RGB((C shr 16) and $FF, (C shr 8) and $FF, C and $FF);
  InlineEdit.Color := $00261B12;  // deep slate matching the dark chrome
  InlineEdit.Left := FSel.Left + X - 6;
  InlineEdit.Top := FSel.Top + Y - 3;
  InlineEdit.Width := 260;
  InlineEdit.Height := FH + 14;
  InlineEdit.Text := '';
  InlineEdit.Visible := True;
  InlineEdit.BringToFront;
  InlineEdit.SetFocus;
  Repaint;
end;

procedure TZSnapOverlayForm.CancelTextEdit;
begin
  if not FTextActive then Exit;
  FTextActive := False;
  InlineEdit.Visible := False;
  FTextBuf := '';
  ActiveControl := nil;
  Self.SetFocus;
end;

procedure TZSnapOverlayForm.CommitText;
var
  S: TSnapShape;
  T: string;
begin
  if not FTextActive then Exit;
  T := InlineEdit.Text;
  FTextActive := False;
  InlineEdit.Visible := False;
  ActiveControl := nil;
  Self.SetFocus;
  if Trim(T) = '' then Exit;
  S := TSnapShape.Create(skText);
  S.X1 := FTextX;
  S.Y1 := FTextY;
  S.Text := T;
  S.Stroke := CurrentColor;
  S.FontPx := 15 + FSizeIdx * 4;
  PushShape(S);
end;

procedure TZSnapOverlayForm.InlineEditKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
begin
  if not FTextActive then
    begin
      // hidden editor still owns the focus: route keys to the overlay handler
      FormKeyDown(Sender, Key, Shift);
      Exit;
    end;
  if Key = VK_RETURN then
    begin
      CommitText;
      Repaint;
      Key := 0;
    end
  else if Key = VK_ESCAPE then
    begin
      CancelTextEdit;
      Repaint;
      Key := 0;
    end;
end;

procedure TZSnapOverlayForm.InlineEditChange(Sender: TObject);
begin
  // grow the inline editor with its content
  if FTextActive then
    begin
      InlineEdit.Width := Round(ZTextW(FText, InlineEdit.Text, 15 + FSizeIdx * 4) + 56);
      if InlineEdit.Width < 120 then InlineEdit.Width := 120;
    end;
end;

// ---------------------------------------------------------------- bar layout

procedure TZSnapOverlayForm.AddBar(Cmd: Integer; X, Y, W, H: Double;
  Icon: TZSIcon; const Tip: string);
begin
  if FBarCount >= Length(FBar) then
      SetLength(FBar, FBarCount + 16);
  FBar[FBarCount].Cmd := Cmd;
  FBar[FBarCount].R := ZR(X, Y, W, H);
  FBar[FBarCount].Icon := Icon;
  FBar[FBarCount].Tip := Tip;
  Inc(FBarCount);
end;

procedure TZSnapOverlayForm.BuildBar;
const
  BtnW = 34.0;
  Gap = 4.0;
  SepW = 9.0;
  ColorW = 24.0;
  SizeW = 26.0;
var
  Total, X, Y, SW, SH: Double;
  I: Integer;
  Tools: array[0..7] of TSnapToolKind;
  Icons: array[0..7] of TZSIcon;
begin
  FBarCount := 0;
  SW := FSel.Right - FSel.Left;
  SH := FSel.Bottom - FSel.Top;
  Tools[0] := stMove; Tools[1] := stRect; Tools[2] := stEllipse; Tools[3] := stArrow;
  Tools[4] := stPen; Tools[5] := stMarker; Tools[6] := stMosaic; Tools[7] := stText;
  Icons[0] := icSelect; Icons[1] := icRect; Icons[2] := icEllipse; Icons[3] := icArrow;
  Icons[4] := icPen; Icons[5] := icMarker; Icons[6] := icMosaic; Icons[7] := icText;

  Total := 8 + 8 * BtnW + 7 * Gap + SepW + Gap * 2 + 2 * BtnW + Gap +
    SepW + Gap * 2 + 6 * ColorW + 5 * 2 + Gap + SepW + Gap * 2 + 3 * SizeW + 2 * 2 +
    Gap + SepW + Gap * 2 + BtnW + Gap + 70 + Gap + 70 + Gap + 88 + Gap + BtnW + Gap + BtnW + 8;

  X := FSel.Left + (SW - Total) * 0.5;
  if X < 8 then X := 8;
  if X + Total > FW - 8 then
    begin
      X := FW - Total - 8;
      if X < 8 then X := 8;
    end;
  Y := FSel.Bottom + 12;
  if Y + 44 > FH - 8 then
      Y := FSel.Top - 44 - 12;
  if Y < 8 then
      Y := FSel.Bottom - 44 - 10;
  if Y < 8 then Y := 8;
  FBarRect := ZR(X, Y, Total, 44);
  X := X + 8;
  Y := Y + 5;
  for I := 0 to 7 do
    begin
      AddBar(CMD_TOOL_BASE + Ord(Tools[I]), X, Y, BtnW, BtnW, Icons[I],
        SnapToolCaption(Tools[I]));
      X := X + BtnW + Gap;
    end;
  X := X - Gap + 2;
  AddBar(-1, X, Y + 4, SepW - 4, BtnW - 8, icNone, '');
  X := X + SepW;
  AddBar(CMD_UNDO, X, Y, BtnW, BtnW, icUndo, '撤销 Ctrl+Z');
  X := X + BtnW + Gap;
  AddBar(CMD_REDO, X, Y, BtnW, BtnW, icRedo, '重做 Ctrl+Y');
  X := X + BtnW + Gap + 2;
  AddBar(-1, X, Y + 4, SepW - 4, BtnW - 8, icNone, '');
  X := X + SepW;
  for I := 0 to 5 do
    begin
      AddBar(CMD_COLOR_BASE + I, X, Y + 4, ColorW, ColorW, icNone, '颜色');
      X := X + ColorW + 2;
    end;
  X := X - 2 + Gap + 2;
  AddBar(-1, X, Y + 4, SepW - 4, BtnW - 8, icNone, '');
  X := X + SepW;
  for I := 0 to 2 do
    begin
      AddBar(CMD_SIZE_BASE + I, X, Y + 4, SizeW, SizeW, icNone, '粗细');
      X := X + SizeW + 2;
    end;
  X := X - 2 + Gap + 2;
  AddBar(-1, X, Y + 4, SepW - 4, BtnW - 8, icNone, '');
  X := X + SepW;
  AddBar(CMD_CANCEL, X, Y, BtnW, BtnW, icClose, '取消 Esc');
  X := X + BtnW + Gap;
  AddBar(CMD_ANIM, X, Y - 1, 70, 36, icGif, '录制动图 GIF Ctrl+G');
  X := X + 70 + Gap;
  AddBar(CMD_VIDEO, X, Y - 1, 70, 36, icVideo, '录制视频 MP4/MKV Ctrl+Shift+G');
  X := X + 70 + Gap;
  AddBar(CMD_COPY, X, Y - 1, 88, 36, icCopy, '复制到剪贴板 Enter');
  X := X + 88 + Gap;
  AddBar(CMD_SAVE, X, Y, BtnW, BtnW, icSave, '保存 Ctrl+S');
  X := X + BtnW + Gap;
  AddBar(CMD_PIN, X, Y, BtnW, BtnW, icPin, '固定到屏幕');
end;

function TZSnapOverlayForm.LayoutHover: Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to FBarCount - 1 do
      if (FBar[I].Cmd >= 0) and ZHit(FBar[I].R, FMouse.X, FMouse.Y) then
          Exit(FBar[I].Cmd);
end;

// ---------------------------------------------------------------- painting

procedure TZSnapOverlayForm.PaintOverlay(D: TDrawEngine);
var
  P: TZSPalette;
  R: TRect;
  I: Integer;
  PX, PY: Double;
begin
  P := ZSPalette(True);
  // 1. frozen screenshot
  if FShot <> nil then
      D.DrawPicture(FShot, RectV2(0, 0, FShot.Width, FShot.Height),
        RectV2(0, 0, FW, FH), 1.0);

  // 2. dim outside the selection
  if FHasSel then
    begin
      R := FSel;
      ZBox(D, 0, 0, FW, R.Top, P.Mask);
      ZBox(D, 0, R.Bottom, FW, FH - R.Bottom, P.Mask);
      ZBox(D, 0, R.Top, R.Left, R.Bottom - R.Top, P.Mask);
      ZBox(D, R.Right, R.Top, FW - R.Right, R.Bottom - R.Top, P.Mask);
      // bright crop inside the selection
      D.PushClip(RectV2(R.Left, R.Top, R.Right, R.Bottom));
      D.DrawPicture(FShot, RectV2(R.Left, R.Top, R.Right, R.Bottom),
        RectV2(R.Left, R.Top, R.Right, R.Bottom), 1.0);
      // annotations (selection-local coordinates -> screen)
      if FShapeCount > 0 then
          SnapDrawShapes(D, FShot, R.Left, R.Top, R.Left, R.Top, FShapes,
            FShapeCount, FText);
      if FCurShape <> nil then
          SnapDrawShape(D, FShot, R.Left, R.Top, R.Left, R.Top, FCurShape, FText);
      D.PopClip;

      // selection border
      D.DrawBox(RectV2(R.Left, R.Top, R.Right, R.Bottom), ZColA(P.Accent, 1), 2.0);

      // handles (move tool only)
      if (FTool = stMove) and (FDragMode <> 4) then
        begin
          for I := 0 to 7 do
            begin
              case I of
                0: begin PX := R.Left; PY := R.Top; end;
                1: begin PX := (R.Left + R.Right) / 2; PY := R.Top; end;
                2: begin PX := R.Right; PY := R.Top; end;
                3: begin PX := R.Right; PY := (R.Top + R.Bottom) / 2; end;
                4: begin PX := R.Right; PY := R.Bottom; end;
                5: begin PX := (R.Left + R.Right) / 2; PY := R.Bottom; end;
                6: begin PX := R.Left; PY := R.Bottom; end;
              else
                begin PX := R.Left; PY := (R.Top + R.Bottom) / 2; end;
              end;
              ZFillRR(D, PX - 4.5, PY - 4.5, 9, 9, 2, DEColor(1, 1, 1, 1));
              ZStrokeRR(D, PX - 4.5, PY - 4.5, 9, 9, 2, P.Accent, 1.5);
            end;
        end;

      PaintBadge(D);
      PaintBar(D);
      // text is edited in the native InlineEdit child (full IME support)
    end
  else
    begin
      // full mask + crosshair
      ZBox(D, 0, 0, FW, FH, P.Mask);
      D.PushClip(RectV2(0, 0, FW, FH));
      PaintMagnifier(D);
      D.PopClip;
      // hint pill at bottom centre
      ZFillRR(D, FW / 2 - 250, FH - 62, 500, 38, 19, ZColA(P.Bg, 0.88));
      ZStrokeRR(D, FW / 2 - 250, FH - 62, 500, 38, 19, P.BorderStrong, 1);
      ZTextC(D, FText, '拖动鼠标框选区域　·　右键 / Esc 取消　·　Enter 全屏复制',
        12.5, FW / 2 - 250, FH - 62, 500, 38, DEColor(1, 1, 1, 1));
    end;
end;

procedure TZSnapOverlayForm.PaintBadge(D: TDrawEngine);
var
  P: TZSPalette;
  S: string;
  TW: Double;
  BX, BY: Double;
begin
  P := ZSPalette(True);
  S := IntToStr(FSel.Right - FSel.Left) + ' × ' + IntToStr(FSel.Bottom - FSel.Top);
  TW := ZTextW(FText, S, 12) + 18;
  BX := FSel.Left;
  BY := FSel.Top - 28;
  if BY < 6 then BY := FSel.Top + 8;
  if BX + TW > FW - 6 then BX := FW - TW - 6;
  ZFillRR(D, BX, BY, TW, 22, 6, ZColA(P.Bg, 0.85));
  ZTextC(D, FText, S, 12, BX, BY, TW, 22, DEColor(1, 1, 1, 1));
end;

procedure TZSnapOverlayForm.PaintTextEditor(D: TDrawEngine);
var
  P: TZSPalette;
  TW, BW: Double;
  SX, SY: Double;
begin
  if not FTextActive then Exit;
  P := ZSPalette(True);
  SX := FSel.Left + FTextX;
  SY := FSel.Top + FTextY;
  TW := ZTextW(FText, FTextBuf, 15 + FSizeIdx * 4);
  BW := TW + 14;
  if BW < 26 then BW := 26;
  ZFillRR(D, SX - 4, SY - 6, BW, 30 + FSizeIdx * 2, 4, ZColA(P.Bg, 0.72));
  ZTextL(D, FText, FTextBuf, 15 + FSizeIdx * 4, SX, SY, DEColor(CurrentColor));
  // caret
  ZBox(D, SX + TW + 1, SY, 1.5, 18 + FSizeIdx * 2, DEColor(CurrentColor));
end;

procedure TZSnapOverlayForm.PaintMagnifier(D: TDrawEngine);
var
  P: TZSPalette;
  MX, MY, BX, BY, BSW, AREA: Double;
  SX, SY, SX2, SY2, CX, CY: Double;
  Cl: Cardinal;
  CR, R, G, B: Byte;
begin
  if (FMouse.X < 0) or (FMouse.Y < 0) or (FMouse.X >= FW) or (FMouse.Y >= FH) then Exit;
  P := ZSPalette(True);
  BSW := 124; AREA := 92;
  MX := FMouse.X; MY := FMouse.Y;
  BX := MX + 18; BY := MY + 18;
  if BX + BSW > FW - 8 then BX := MX - 18 - BSW;
  if BY + 96 > FH - 8 then BY := MY - 18 - 96;
  if BX < 8 then BX := 8;
  if BY < 8 then BY := 8;
  ZFillRR(D, BX, BY, BSW, 100, 10, ZColA(P.Bg, 0.94));
  ZStrokeRR(D, BX, BY, BSW, 100, 10, P.BorderStrong, 1);

  SX := MX - 4.5; SY := MY - 4.5;
  SX2 := SX + 9; SY2 := SY + 9;
  D.PushClip(RectV2(BX + 8, BY + 6, BX + 8 + AREA, BY + 6 + AREA));
  D.DrawPicture(FShot, RectV2(SX, SY, SX2, SY2),
    RectV2(BX + 8, BY + 6, BX + 8 + AREA, BY + 6 + AREA), 1.0);
  D.PopClip;
  ZStrokeRR(D, BX + 8, BY + 6, AREA, AREA, 3, P.Border, 1);
  // centre crosshair
  CX := BX + 8 + AREA / 2; CY := BY +6 + AREA / 2;
  ZLine(D, CX - 10, CY, CX + 10, CY, ZColA(DEColor(1, 1, 1, 1), 0.85), 1);
  ZLine(D, CX, CY - 10, CX, CY + 10, ZColA(DEColor(1, 1, 1, 1), 0.85), 1);

  Cl := DWord($FFFFFFFF);
  if (FShot <> nil) and (FMouse.X < FShot.Width) and (FMouse.Y < FShot.Height) then
      Cl := FShot.ScanLine[FMouse.Y]^[FMouse.X];
  R := Byte((Cl shr 16) and $FF);
  G := Byte((Cl shr 8) and $FF);
  B := Byte(Cl and $FF);
  ZFillRR(D, BX + 8, BY + AREA + 11, 13, 13, 3, DEColor(R / 255, G / 255, B / 255, 1));
  ZStrokeRR(D, BX + 8, BY + AREA + 11, 13, 13, 3, P.BorderStrong, 1);
  ZTextL(D, FText, Format('#%.2X%.2X%.2X', [R, G, B]), 11, BX + 26, BY + AREA + 11,
    DEColor(1, 1, 1, 1));
  ZTextL(D, FText, Format('%d, %d', [FMouse.X + FOrgX, FMouse.Y + FOrgY]), 11,
    BX + 8, BY + AREA + 27, DEColor(1, 1, 1, 0.72));
end;

procedure TZSnapOverlayForm.PaintBar(D: TDrawEngine);
var
  P: TZSPalette;
  I, Cmd, Tool: Integer;
  R: TRectF;
  Hover, Active: Boolean;
  Col: TDEColor;
  CX, CY: Double;
begin
  if not FHasSel then Exit;
  P := ZSPalette(True);
  // bar surface
  ZFillRR(D, FBarRect.Left, FBarRect.Top, FBarRect.Right - FBarRect.Left,
    FBarRect.Bottom - FBarRect.Top, 12, ZColA(P.Bg, 0.95));
  ZStrokeRR(D, FBarRect.Left, FBarRect.Top, FBarRect.Right - FBarRect.Left,
    FBarRect.Bottom - FBarRect.Top, 12, P.BorderStrong, 1);

  for I := 0 to FBarCount - 1 do
    begin
      Cmd := FBar[I].Cmd;
      if Cmd < 0 then
        begin
          // separator
          R := FBar[I].R;
          ZBox(D, R.Left + 1, R.Top + 2, 1, R.Bottom - R.Top - 4, P.BorderStrong);
          Continue;
        end;
      R := FBar[I].R;
      Hover := (FHoverCmd = Cmd) and ZHit(R, FMouse.X, FMouse.Y);
      Active := False;
      if (Cmd >= CMD_TOOL_BASE) and (Cmd < CMD_TOOL_BASE + 8) then
          Active := Ord(FTool) = Cmd - CMD_TOOL_BASE;
      if (Cmd >= CMD_COLOR_BASE) and (Cmd < CMD_COLOR_BASE + 6) then
          Active := FColorIdx = Cmd - CMD_COLOR_BASE;
      if (Cmd >= CMD_SIZE_BASE) and (Cmd < CMD_SIZE_BASE + 3) then
          Active := FSizeIdx = Cmd - CMD_SIZE_BASE;
      if Cmd = CMD_ANIM then
        begin
          // animated GIF recording pill: warm red so it stands apart from copy
          Col := ZHex('#E5484D');
          if Hover then Col := ZHex('#F26368');
          ZFillRR(D, R.Left, R.Top, R.Right - R.Left, R.Bottom - R.Top, 9, Col);
          ZDrawIcon(D, icGif, R.Left + 17, (R.Top + R.Bottom) / 2, 15,
            DEColor(1, 1, 1, 1), 1.7);
          ZTextL(D, FText, '动图', 12.5, R.Left + 29, (R.Top + R.Bottom) / 2 - 8.5,
            DEColor(1, 1, 1, 1));
          Continue;
        end;
      if Cmd = CMD_VIDEO then
        begin
          // video recording pill: blue so it pairs visually with the red GIF pill
          Col := ZHex('#2F6FED');
          if Hover then Col := ZHex('#4C86F5');
          ZFillRR(D, R.Left, R.Top, R.Right - R.Left, R.Bottom - R.Top, 9, Col);
          ZDrawIcon(D, icVideo, R.Left + 17, (R.Top + R.Bottom) / 2, 15,
            DEColor(1, 1, 1, 1), 1.7);
          ZTextL(D, FText, '视频', 12.5, R.Left + 29, (R.Top + R.Bottom) / 2 - 8.5,
            DEColor(1, 1, 1, 1));
          Continue;
        end;
      if Cmd = CMD_COPY then
        begin
          // primary action pill
          Col := P.Accent;
          if Hover then Col := P.AccentHover;
          ZFillRR(D, R.Left, R.Top, R.Right - R.Left, R.Bottom - R.Top, 9, Col);
          ZDrawIcon(D, icCopy, R.Left + 18, (R.Top + R.Bottom) / 2, 15,
            DEColor(1, 1, 1, 1), 1.7);
          ZTextL(D, FText, '复制', 12.5, R.Left + 30, (R.Top + R.Bottom) / 2 - 8.5,
            DEColor(1, 1, 1, 1));
          Continue;
        end;

      if Active then
          ZFillRR(D, R.Left, R.Top, R.Right - R.Left, R.Bottom - R.Top, 8, P.AccentSoft)
      else if Hover then
          ZFillRR(D, R.Left, R.Top, R.Right - R.Left, R.Bottom - R.Top, 8, P.SurfaceHover);

      CX := (R.Left + R.Right) / 2;
      CY := (R.Top + R.Bottom) / 2;

      if (Cmd >= CMD_TOOL_BASE) and (Cmd < CMD_TOOL_BASE + 8) then
        begin
          Col := DEColor(1, 1, 1, 0.88);
          if Active then Col := P.Accent;
          ZDrawIcon(D, FBar[I].Icon, CX, CY, 18, Col, 1.8);
        end
      else if (Cmd = CMD_UNDO) then
        begin
          if FShapeCount > 0 then Col := DEColor(1, 1, 1, 0.88)
          else Col := DEColor(1, 1, 1, 0.28);
          ZDrawIcon(D, icUndo, CX, CY, 18, Col, 1.8);
        end
      else if (Cmd = CMD_REDO) then
        begin
          if FRedoCount > 0 then Col := DEColor(1, 1, 1, 0.88)
          else Col := DEColor(1, 1, 1, 0.28);
          ZDrawIcon(D, icRedo, CX, CY, 18, Col, 1.8);
        end
      else if (Cmd >= CMD_COLOR_BASE) and (Cmd < CMD_COLOR_BASE + 6) then
        begin
          Tool := Cmd - CMD_COLOR_BASE;
          ZCircleFill(D, CX, CY, 8.5, DEColor(ColorTable[Tool]));
          if Active then
              ZCircleStroke(D, CX, CY, 10.5, P.Accent, 2.0)
          else
              ZCircleStroke(D, CX, CY, 9.5, ZColA(DEColor(0, 0, 0, 1), 0.35), 1.0);
        end
      else if (Cmd >= CMD_SIZE_BASE) and (Cmd < CMD_SIZE_BASE + 3) then
        begin
          Tool := Cmd - CMD_SIZE_BASE;
          ZCircleFill(D, CX, CY, 2.5 + Tool * 2.2,
            ZColA(DEColor(1, 1, 1, 1), 0.92));
          if Active then
              ZCircleStroke(D, CX, CY, 10.5, P.Accent, 2.0);
        end
      else
        begin
          Col := DEColor(1, 1, 1, 0.86);
          if Cmd = CMD_CANCEL then Col := ZColA(P.Danger, 1);
          if Cmd = CMD_COPY then Col := P.Accent;
          ZDrawIcon(D, FBar[I].Icon, CX, CY, 18, Col, 1.8);
        end;
    end;
end;

procedure TZSnapOverlayForm.Repaint;
var
  D: TDrawEngine;
begin
  if (FPresenter = nil) or (FShot = nil) then Exit;
  EnsureSurfaceSize;
  if (FW <= 0) or (FH <= 0) then Exit;
  FPresenter.SetSize(FW, FH);
  FPresenter.BeginFrame;
  D := FPresenter.Engine;
  D.FillBox(RectV2(0, 0, FW, FH), DEColor(0.05, 0.07, 0.11, 1));
  if FHasSel then BuildBar;
  try
    PaintOverlay(D);
  except
    on E: Exception do
      begin
        ZSnapLastOverlayError := E.ClassName + ': ' + E.Message;
        try
          ZTextL(D, FText, 'overlay paint error: ' + E.Message, 14, 20, 20,
            DEColor(1, 0.5, 0.5, 1));
        except
        end;
      end;
  end;
  FPresenter.Render;
end;

// ---------------------------------------------------------------- input

procedure TZSnapOverlayForm.SurfaceMouseDown(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  Cmd, H, I: Integer;
  Tool: TSnapToolKind;
  S: TSnapShape;
  CX, CY: Double;
begin
  ZOvlLog(Format('down %d,%d btn=%d hasSel=%d tool=%d', [X, Y, Ord(Button), Ord(FHasSel), Ord(FTool)]));
  FMouse := Types.Point(X, Y);
  if Button = mbRight then
    begin
      if FHasSel then
        begin
          // right click: drop the current tool; if already on move, cancel
          if FTextActive then
              CancelTextEdit
          else if FTool <> stMove then
              ApplyTool(stMove)
          else
              CancelOverlay;
        end
      else
          CancelOverlay;
      Repaint;
      Exit;
    end;
  if Button <> mbLeft then Exit;

  if FHasSel then
    begin
      Cmd := LayoutHover;
      if Cmd > 0 then
        begin
          if (Cmd >= CMD_TOOL_BASE) and (Cmd < CMD_TOOL_BASE + 8) then
            begin
              ApplyTool(TSnapToolKind(Cmd - CMD_TOOL_BASE));
              Exit;
            end;
          if (Cmd >= CMD_COLOR_BASE) and (Cmd < CMD_COLOR_BASE + 6) then
            begin
              FColorIdx := Cmd - CMD_COLOR_BASE;
              Repaint;
              Exit;
            end;
          if (Cmd >= CMD_SIZE_BASE) and (Cmd < CMD_SIZE_BASE + 3) then
            begin
              FSizeIdx := Cmd - CMD_SIZE_BASE;
              Repaint;
              Exit;
            end;
          case Cmd of
            CMD_UNDO: begin UndoShape; Repaint; Exit; end;
            CMD_REDO: begin RedoShape; Repaint; Exit; end;
            CMD_CANCEL: begin CancelOverlay; Exit; end;
            CMD_COPY: begin FinishOverlay(srCopy); Exit; end;
            CMD_ANIM: begin FinishOverlay(srAnim); Exit; end;
            CMD_VIDEO: begin FinishOverlay(srVideo); Exit; end;
            CMD_SAVE: begin FinishOverlay(srSave); Exit; end;
            CMD_PIN: begin FinishOverlay(srPin); Exit; end;
          end;
          Exit;
        end;
    end;

  if FTextActive then
    begin
      CommitText;
      Repaint;
      Exit;
    end;

  if not FHasSel then
    begin
      FDragMode := 1;
      FDragStart := Types.Point(X, Y);
      FSel := Types.Rect(X, Y, X, Y);
      FHoverCmd := 0;
      Exit;
    end;

  if FTool = stMove then
    begin
      H := HitHandle(X, Y);
      if H >= 0 then
        begin
          FDragMode := 3;
          FHandle := H;
          FDragStart := Types.Point(X, Y);
          FSelStart := FSel;
          Exit;
        end;
      if (X > FSel.Left) and (X < FSel.Right) and (Y > FSel.Top) and (Y < FSel.Bottom) then
        begin
          FDragMode := 2;
          FDragStart := Types.Point(X, Y);
          FSelStart := FSel;
          Exit;
        end;
      // start a new selection outside the current one
      ClearShapes;
      FDragMode := 1;
      FDragStart := Types.Point(X, Y);
      FSel := Types.Rect(X, Y, X, Y);
      FHasSel := False;
      Repaint;
      Exit;
    end;

  // annotation tools: must start inside the selection
  if not ((X > FSel.Left) and (X < FSel.Right) and (Y > FSel.Top) and
    (Y < FSel.Bottom)) then Exit;

  CX := X - FSel.Left;
  CY := Y - FSel.Top;
  Tool := FTool;
  if Tool = stText then
    begin
      StartText(Round(CX), Round(CY));
      Exit;
    end;

  if FCurShape <> nil then FreeAndNil(FCurShape);
  case Tool of
    stRect: S := TSnapShape.Create(skRect);
    stEllipse: S := TSnapShape.Create(skEllipse);
    stArrow: S := TSnapShape.Create(skArrow);
    stPen: S := TSnapShape.Create(skPen);
    stMarker: S := TSnapShape.Create(skMarker);
    stMosaic: S := TSnapShape.Create(skMosaic);
  else
    S := nil;
  end;
  if S = nil then Exit;
  S.X1 := CX; S.Y1 := CY; S.X2 := CX; S.Y2 := CY;
  S.Stroke := CurrentColor;
  S.StrokeW := CurrentStrokeW;
  if Tool = stPen then S.AddPoint(CX, CY);
  FCurShape := S;
  FDragMode := 4;
  FDragStart := Types.Point(X, Y);
  Repaint;
end;

procedure TZSnapOverlayForm.SurfaceMouseMove(Sender: TObject;
  Shift: TShiftState; X, Y: Integer);
var
  NX, NY, DX, DY: Integer;
  L, T, R, B: Integer;
  HC: Integer;
begin
  FMouse := Types.Point(X, Y);
  if FDragMode = 0 then
    begin
      HC := LayoutHover;
      if FHasSel and (not (FTextActive)) then
        begin
          if HC <> FHoverCmd then
            begin
              FHoverCmd := HC;
              Repaint;
            end;
          SetOverlayCursor(CursorForXY(X, Y));
        end
      else
        begin
          SetOverlayCursor(crCross);
          if not FHasSel then Repaint;
        end;
      Exit;
    end;

  case FDragMode of
    1:
      begin
        FSel.Left := Min(FDragStart.X, X);
        FSel.Top := Min(FDragStart.Y, Y);
        FSel.Right := Max(FDragStart.X, X);
        FSel.Bottom := Max(FDragStart.Y, Y);
        FSel.Left := EnsureRange(FSel.Left, 0, FW);
        FSel.Top := EnsureRange(FSel.Top, 0, FH);
        FSel.Right := EnsureRange(FSel.Right, 0, FW);
        FSel.Bottom := EnsureRange(FSel.Bottom, 0, FH);
        Repaint;
      end;
    2:
      begin
        DX := X - FDragStart.X;
        DY := Y - FDragStart.Y;
        L := FSelStart.Left + DX; T := FSelStart.Top + DY;
        R := FSelStart.Right + DX; B := FSelStart.Bottom + DY;
        if L < 0 then begin R := R - L; L := 0; end;
        if T < 0 then begin B := B - T; T := 0; end;
        if R > FW then begin L := L - (R - FW); R := FW; end;
        if B > FH then begin T := T - (B - FH); B := FH; end;
        FSel := Types.Rect(L, T, R, B);
        Repaint;
      end;
    3:
      begin
        L := FSelStart.Left; T := FSelStart.Top; R := FSelStart.Right; B := FSelStart.Bottom;
        NX := EnsureRange(X, 0, FW);
        NY := EnsureRange(Y, 0, FH);
        case FHandle of
          0: begin L := NX; T := NY; end;
          1: T := NY;
          2: begin R := NX; T := NY; end;
          3: R := NX;
          4: begin R := NX; B := NY; end;
          5: B := NY;
          6: begin L := NX; B := NY; end;
          7: L := NX;
        end;
        if R - L < 8 then
          begin
            if (FHandle = 0) or (FHandle = 6) or (FHandle = 7) then L := R - 8 else R := L + 8;
          end;
        if B - T < 8 then
          begin
            if (FHandle = 0) or (FHandle = 1) or (FHandle = 2) then T := B - 8 else B := T + 8;
          end;
        FSel := Types.Rect(EnsureRange(L, 0, FW), EnsureRange(T, 0, FH),
          EnsureRange(R, 0, FW), EnsureRange(B, 0, FH));
        Repaint;
      end;
    4:
      if FCurShape <> nil then
        begin
          FCurShape.X2 := X - FSel.Left;
          FCurShape.Y2 := Y - FSel.Top;
          if FCurShape.Kind = skPen then
            begin
              if (Length(FCurShape.Points) = 0) or
                (Abs(FCurShape.Points[High(FCurShape.Points)][0] - FCurShape.X2) +
                 Abs(FCurShape.Points[High(FCurShape.Points)][1] - FCurShape.Y2) >= 2.0) then
                  FCurShape.AddPoint(FCurShape.X2, FCurShape.Y2);
            end;
          Repaint;
        end;
  end;
end;

procedure TZSnapOverlayForm.SurfaceMouseUp(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  S: TSnapShape;
  W, H: Integer;
  NeedClip: Boolean;
begin
  FMouse := Types.Point(X, Y);
  if Button <> mbLeft then Exit;
  case FDragMode of
    1:
      begin
        FDragMode := 0;
        W := FSel.Right - FSel.Left;
        H := FSel.Bottom - FSel.Top;
        if (W >= 6) and (H >= 6) then
          begin
            FHasSel := True;
            ClampSelection;
            FTool := stMove;
            FHoverCmd := 0;
          end
        else
          begin
            FSel := Types.Rect(0, 0, 0, 0);
            FHasSel := False;
          end;
        SetOverlayCursor(CursorForXY(X, Y));
        Repaint;
      end;
    2, 3:
      begin
        FDragMode := 0;
        ClampSelection;
        Repaint;
      end;
    4:
      begin
        FDragMode := 0;
        S := FCurShape;
        FCurShape := nil;
        NeedClip := False;
        if S <> nil then
          begin
            if S.Kind <> skPen then
              begin
                S.X1 := EnsureRange(S.X1, 0, FSel.Right - FSel.Left);
                S.Y1 := EnsureRange(S.Y1, 0, FSel.Bottom - FSel.Top);
                S.X2 := EnsureRange(S.X2, 0, FSel.Right - FSel.Left);
                S.Y2 := EnsureRange(S.Y2, 0, FSel.Bottom - FSel.Top);
              end;
            if (Abs(S.X2 - S.X1) >= 3) or (Abs(S.Y2 - S.Y1) >= 3) then
                NeedClip := True;
          end;
        if NeedClip then
            PushShape(S)
        else if S <> nil then
            S.Free;
        Repaint;
      end;
  end;
end;

procedure TZSnapOverlayForm.SurfaceDblClick(Sender: TObject);
begin
  ZOvlLog(Format('dblclick hasSel=%d tool=%d', [Ord(FHasSel), Ord(FTool)]));
  if not FHasSel then
    begin
      // double click without drag: full-screen capture + copy
      FSel := Types.Rect(0, 0, FW, FH);
      FHasSel := True;
      FinishOverlay(srCopy);
      Exit;
    end;
  if FTool = stMove then
    begin
      FinishOverlay(srCopy);
      Exit;
    end;
end;

procedure TZSnapOverlayForm.DoDblClickEmpty;
begin
  SurfaceDblClick(nil);
end;

procedure TZSnapOverlayForm.FormKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
begin
  ZOvlLog(Format('key=%d textActive=%d', [Key, Ord(FTextActive)]));
  if FTextActive then
    begin
      if Key = VK_RETURN then
        begin
          CommitText;
          Repaint;
        end
      else if Key = VK_ESCAPE then
        begin
          CancelTextEdit;
          Repaint;
        end;
      Key := 0;
      Exit;
    end;

  case Key of
    VK_ESCAPE:
      begin
        if FTool <> stMove then
            ApplyTool(stMove)
        else
            CancelOverlay;
        Key := 0;
      end;
    VK_RETURN:
      begin
        if ssCtrl in Shift then
          begin
            if FHasSel then FinishOverlay(srPin);
          end
        else
            FinishOverlay(srCopy);
        Key := 0;
      end;
    VK_S:
      if ssCtrl in Shift then
        begin
          if FHasSel then FinishOverlay(srSave);
          Key := 0;
        end;
    VK_C:
      if ssCtrl in Shift then
        begin
          if FHasSel then FinishOverlay(srCopy);
          Key := 0;
        end;
    VK_Z:
      if ssCtrl in Shift then
        begin
          if ssShift in Shift then RedoShape else UndoShape;
          Repaint;
          Key := 0;
        end;
    VK_Y:
      if ssCtrl in Shift then
        begin
          RedoShape;
          Repaint;
          Key := 0;
        end;
    VK_G:
      if ssCtrl in Shift then
        begin
          if FHasSel then
            begin
              if ssShift in Shift then FinishOverlay(srVideo)
              else FinishOverlay(srAnim);
            end;
          Key := 0;
        end;
  end;
end;

procedure TZSnapOverlayForm.FormKeyPress(Sender: TObject; var Key: Char);
begin
  // UTF-8 text arrives through OnUTF8KeyPress; swallow the ANSI pass while editing
  if FTextActive and (Key in [#8, #13, #27]) then
      Key := #0;
end;

procedure TZSnapOverlayForm.FormUTF8KeyPress(Sender: TObject; var UTF8Key: TUTF8Char);
begin
  // while editing, characters go to the native InlineEdit child
  if FTextActive then Exit;
end;

procedure TZSnapOverlayForm.FormMouseWheel(Sender: TObject; Shift: TShiftState;
  WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
begin
  Handled := True;
end;

end.