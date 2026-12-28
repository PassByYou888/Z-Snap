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
  Z.Snap.GDIText, Z.Snap.UI, Z.Snap.WinCapture;

type
  TSnapResultKind = (srNone, srCopy, srSave, srPin, srAnim, srVideo, srEdit);

  TZSnapOverlayForm = class(TForm)
    Surface: TImage;
    InlineEdit: TEdit;
    procedure InlineEditKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure InlineEditChange(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormShow(Sender: TObject);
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
    FDragMode: Integer;     // 0 none 1 new rect 2 move 3 resize 4 draw 5 move shape 6 shape handle
    FHandle: Integer;
    FDragStart: TPoint;
    FSelStart: TRect;
    FSelShape: Integer;
    FShapeOrig: TSnapShape;
    FShapeDragMoved: Boolean;
    FMouse: TPoint;
    FHoverCmd: Integer;
    FTool: TSnapToolKind;
    FColorIdx, FSizeIdx: Integer;
    FShapes: TSnapShapeArray;
    FShapeCount: Integer;
    FUndoStack: array of TSnapShapeArray;
    FUndoCount: Integer;
    FRedoStack: array of TSnapShapeArray;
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
    // window-pick mode (hover highlight while no region is selected)
    FHoverWin: HWND;
    FWinRect: TRect;
    FWinTitle: string;
    FWinRectValid: Boolean;
    FWinClickHwnd: HWND;
    FWinClickRect: TRect;
    FWinClickTitle: string;
    FWinDragging: Boolean;
    FWinNotice: string;
    FWinNoticeError: Boolean;
    procedure ClearHoverWindow;
    procedure UpdateHoverWindow(X, Y: Integer);
    procedure CaptureHoverWindow(HWnd: HWND; const WR: TRect;
      const WTitle: string);
    procedure SetWinNotice(const S: string; IsError: Boolean);
    procedure SetOverlayCursor(C: TCursor);
    function LayoutHover: Integer;
    procedure ClearShapes;
    procedure PushShape(S: TSnapShape);
    procedure PushUndoSnapshot;
    procedure FreeSnapshot(var A: TSnapShapeArray);
    function CloneShapes: TSnapShapeArray;
    procedure RestoreShapes(const A: TSnapShapeArray);
    procedure UndoShape;
    procedure RedoShape;
    procedure DeleteSelectedShape;
    procedure ApplyStyleToSelection(ColorChange, SizeChange: Boolean);
    function SelectedShape: TSnapShape;
    function HitShapeControl(X, Y: Integer): Integer;
    function HitShapeAt(X, Y: Integer): Integer;
    procedure PaintShapeSelection(D: TDrawEngine);
    procedure DragSelectedShape(X, Y: Integer);
    procedure DragShapeControl(X, Y: Integer);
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
    procedure PaintWinNotice(D: TDrawEngine);
    procedure ApplyTool(T: TSnapToolKind);
    procedure EnsureSurfaceSize;
    procedure RenderFrame(AWidth, AHeight: Integer);
    function CursorForXY(X, Y: Integer): TCursor;
    procedure DoDblClickEmpty;
  public
    ResultKind: TSnapResultKind;
    ResultRaster: TMRaster;
    ResultRect: Windows.TRect;
    procedure Prepare(Shot: TMRaster; const OrgX, OrgY: Integer);
    procedure RenderInitial;
    procedure Repaint;
  end;

var
  ZSnapLastOverlayError: string = '';

implementation

{$R *.lfm}

procedure ZOvlLog(const S: string); forward;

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
  CMD_EDIT = 356;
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
  FSelShape := -1;
  FHoverCmd := 0;
  ResultKind := srNone;
  ResultRaster := nil;
end;

procedure TZSnapOverlayForm.FormDestroy(Sender: TObject);
begin
  ClearShapes;
  if FShapeOrig <> nil then FreeAndNil(FShapeOrig);
  if FCurShape <> nil then FreeAndNil(FCurShape);
  if FPreview <> nil then FreeAndNil(FPreview);
  if FText <> nil then FreeAndNil(FText);
  if FPresenter <> nil then FreeAndNil(FPresenter);
  if FShot <> nil then FreeAndNil(FShot);
end;

procedure TZSnapOverlayForm.FormShow(Sender: TObject);
begin
  // The first frame is pre-rendered in Prepare while the window is hidden.
  // Repaint once on show in case the surface received its final DPI/client
  // size only when the window was created, then force an immediate paint so
  // the user never sees the black form background.
  Repaint;
  if Surface <> nil then
    begin
      Surface.Invalidate;
      Surface.Update;
    end;
  ZOvlLog('show');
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
  FSelShape := -1;
  if FShapeOrig <> nil then FreeAndNil(FShapeOrig);
  ClearHoverWindow;
  FWinClickHwnd := 0;
  FWinClickTitle := '';
  FWinDragging := False;
  FWinNotice := '';
  FWinNoticeError := False;
  SetBounds(FOrgX, FOrgY, FW, FH);
  KeyPreview := True;
  // Render the frozen screenshot before ShowModal: the form's Color is black,
  // so showing an empty Surface first made the whole screen go black until the
  // first mouse move/repaint.   Doing the heavy surface allocation + paint
  // while hidden makes the overlay appear already fully rendered.
  if Surface <> nil then
    Surface.SetBounds(0, 0, FW, FH);
  ZOvlLog(Format('prepare %dx%d at %d,%d', [FW, FH, FOrgX, FOrgY]));
  RenderInitial;
  ZOvlLog('prepare rendered');
end;

procedure TZSnapOverlayForm.ClearHoverWindow;
begin
  FHoverWin := 0;
  FWinRectValid := False;
  FWinTitle := '';
  FillChar(FWinRect, SizeOf(FWinRect), 0);
end;

procedure TZSnapOverlayForm.SetWinNotice(const S: string; IsError: Boolean);
begin
  FWinNotice := S;
  FWinNoticeError := IsError;
  Repaint;
end;

procedure TZSnapOverlayForm.UpdateHoverWindow(X, Y: Integer);
var
  SP: TPoint;
  H: HWND;
  WR: TRect;
  Cl: TRect;
  Title: string;
  Changed: Boolean;
begin
  if FHasSel or (FDragMode <> 0) or FTextActive then Exit;
  SP.X := FOrgX + X;
  SP.Y := FOrgY + Y;
  H := SnapWindowAtPoint(SP, GetCurrentProcessId);
  Changed := (H <> FHoverWin);
  if H <> 0 then
    begin
      WR := SnapWindowVisibleRect(H);
      Title := SnapWindowTitle(H);
      if Title = '' then Title := SnapWindowClassName(H);
      if Title = '' then Title := '窗口';
      Cl.Left := WR.Left - FOrgX;
      Cl.Top := WR.Top - FOrgY;
      Cl.Right := WR.Right - FOrgX;
      Cl.Bottom := WR.Bottom - FOrgY;
      if (H <> FHoverWin) or (Cl.Left <> FWinRect.Left) or
         (Cl.Top <> FWinRect.Top) or (Cl.Right <> FWinRect.Right) or
         (Cl.Bottom <> FWinRect.Bottom) or (Title <> FWinTitle) then
        Changed := True;
      FHoverWin := H;
      FWinRect := Cl;
      FWinTitle := Title;
      FWinRectValid := True;
    end
  else
    ClearHoverWindow;
  if Changed then Repaint;
end;

procedure TZSnapOverlayForm.CaptureHoverWindow(HWnd: HWND; const WR: TRect;
  const WTitle: string);
var
  Backend: TSnapWindowBackend;
  Cap: TMRaster;
  Err, Title: string;
  DX, DY, SX, SY, CW, CH, Y, CapW, CapH: Integer;
begin
  Cap := SnapCaptureWindow(HWnd, Backend, Err);
  if Cap = nil then
    begin
      SetWinNotice('窗口截图失败：' + Err, True);
      Exit;
    end;
  // Paste the whole-window capture into the frozen full-screen shot at the
  // window's on-screen position.  The overlay stays full-screen so the
  // annotation toolbar always has enough room and surrounding desktop context
  // remains visible.
  CapW := Cap.Width;
  CapH := Cap.Height;
  DX := WR.Left - FOrgX;
  DY := WR.Top - FOrgY;
  SX := Max(0, -DX);
  SY := Max(0, -DY);
  CW := Min(CapW - SX, FW - Max(0, DX));
  CH := Min(CapH - SY, FH - Max(0, DY));
  if (CW <= 0) or (CH <= 0) then
    begin
      Cap.Free;
      SetWinNotice('窗口截图失败：window is outside the captured desktop', True);
      Exit;
    end;
  for Y := 0 to CH - 1 do
      Move(PByte(Cap.ScanLine[SY + Y])[SX * 4],
        PByte(FShot.ScanLine[Max(0, DY) + Y])[Max(0, DX) * 4], CW * 4);
  Cap.Free;
  ClearShapes;
  FCurShape := nil;
  FSelShape := -1;
  if FShapeOrig <> nil then FreeAndNil(FShapeOrig);
  FSel := Types.Rect(Max(0, DX), Max(0, DY), Max(0, DX) + CW,
    Max(0, DY) + CH);
  FHasSel := True;
  FTool := stMove;
  FHandle := -1;
  FDragMode := 0;
  FHoverCmd := 0;
  ClearHoverWindow;
  Title := WTitle;
  if Title = '' then Title := '窗口';
  if Length(Title) > 38 then Title := Copy(Title, 1, 37) + '…';
  FWinNotice := '已捕获窗口：' + Title + ' · ' + IntToStr(CapW) + ' × ' +
    IntToStr(CapH) + ' · ' + SnapWindowBackendText(Backend);
  FWinNoticeError := False;
  Surface.Invalidate;
  Repaint;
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

procedure TZSnapOverlayForm.FreeSnapshot(var A: TSnapShapeArray);
var
  I: Integer;
begin
  for I := 0 to High(A) do
      A[I].Free;
  SetLength(A, 0);
end;

function TZSnapOverlayForm.CloneShapes: TSnapShapeArray;
var
  I: Integer;
begin
  SetLength(Result, FShapeCount);
  for I := 0 to FShapeCount - 1 do
      Result[I] := FShapes[I].Clone;
end;

procedure TZSnapOverlayForm.RestoreShapes(const A: TSnapShapeArray);
var
  I: Integer;
begin
  for I := 0 to FShapeCount - 1 do
      FShapes[I].Free;
  SetLength(FShapes, Length(A));
  FShapeCount := Length(A);
  for I := 0 to High(A) do
      FShapes[I] := A[I].Clone;
  FSelShape := -1;
end;

procedure TZSnapOverlayForm.ClearShapes;
var
  I: Integer;
begin
  for I := 0 to FShapeCount - 1 do
      FShapes[I].Free;
  FShapeCount := 0;
  SetLength(FShapes, 0);
  for I := 0 to FUndoCount - 1 do
      FreeSnapshot(FUndoStack[I]);
  FUndoCount := 0;
  SetLength(FUndoStack, 0);
  for I := 0 to FRedoCount - 1 do
      FreeSnapshot(FRedoStack[I]);
  FRedoCount := 0;
  SetLength(FRedoStack, 0);
  FSelShape := -1;
  if FShapeOrig <> nil then FreeAndNil(FShapeOrig);
end;

procedure TZSnapOverlayForm.PushUndoSnapshot;
var
  I: Integer;
const
  C_UNDO_LIMIT = 50;
begin
  if FUndoCount >= C_UNDO_LIMIT then
    begin
      FreeSnapshot(FUndoStack[0]);
      for I := 1 to FUndoCount - 1 do
          FUndoStack[I - 1] := FUndoStack[I];
      Dec(FUndoCount);
      SetLength(FUndoStack, FUndoCount);
    end;
  SetLength(FUndoStack, FUndoCount + 1);
  FUndoStack[FUndoCount] := CloneShapes;
  Inc(FUndoCount);
  for I := 0 to FRedoCount - 1 do
      FreeSnapshot(FRedoStack[I]);
  FRedoCount := 0;
  SetLength(FRedoStack, 0);
end;

procedure TZSnapOverlayForm.PushShape(S: TSnapShape);
begin
  PushUndoSnapshot;
  SetLength(FShapes, FShapeCount + 1);
  FShapes[FShapeCount] := S;
  Inc(FShapeCount);
  FSelShape := -1;
end;

procedure TZSnapOverlayForm.UndoShape;
var
  S: TSnapShapeArray;
begin
  if FUndoCount <= 0 then Exit;
  Dec(FUndoCount);
  S := FUndoStack[FUndoCount];
  SetLength(FUndoStack, FUndoCount);
  SetLength(FRedoStack, FRedoCount + 1);
  FRedoStack[FRedoCount] := CloneShapes;
  Inc(FRedoCount);
  RestoreShapes(S);
  FreeSnapshot(S);
end;

procedure TZSnapOverlayForm.RedoShape;
var
  S: TSnapShapeArray;
begin
  if FRedoCount <= 0 then Exit;
  Dec(FRedoCount);
  S := FRedoStack[FRedoCount];
  SetLength(FRedoStack, FRedoCount);
  SetLength(FUndoStack, FUndoCount + 1);
  FUndoStack[FUndoCount] := CloneShapes;
  Inc(FUndoCount);
  RestoreShapes(S);
  FreeSnapshot(S);
end;

function TZSnapOverlayForm.SelectedShape: TSnapShape;
begin
  Result := nil;
  if (FSelShape >= 0) and (FSelShape < FShapeCount) then
      Result := FShapes[FSelShape];
end;

procedure TZSnapOverlayForm.DeleteSelectedShape;
var
  I: Integer;
begin
  if (FSelShape < 0) or (FSelShape >= FShapeCount) then Exit;
  PushUndoSnapshot;
  FShapes[FSelShape].Free;
  for I := FSelShape to FShapeCount - 2 do
      FShapes[I] := FShapes[I + 1];
  Dec(FShapeCount);
  SetLength(FShapes, FShapeCount);
  FSelShape := -1;
  if FShapeOrig <> nil then FreeAndNil(FShapeOrig);
end;

procedure TZSnapOverlayForm.ApplyStyleToSelection(ColorChange, SizeChange: Boolean);
var
  S: TSnapShape;
begin
  S := SelectedShape;
  if S = nil then Exit;
  PushUndoSnapshot;
  if ColorChange then
      S.Stroke := CurrentColor;
  if SizeChange then
    begin
      if S.Kind = skText then
          S.FontPx := 15 + FSizeIdx * 4
      else
          S.StrokeW := CurrentStrokeW;
    end;
end;

function TZSnapOverlayForm.HitShapeControl(X, Y: Integer): Integer;
var
  S: TSnapShape;
  I, Cnt: Integer;
  PX, PY: Double;
begin
  Result := -1;
  S := SelectedShape;
  if S = nil then Exit;
  Cnt := SnapShapeControlCount(S);
  for I := 0 to Cnt - 1 do
    begin
      SnapShapeControlPoint(S, FText, I, PX, PY);
      if (Abs(X - (FSel.Left + PX)) <= 8) and (Abs(Y - (FSel.Top + PY)) <= 8) then
          Exit(I);
    end;
end;

function TZSnapOverlayForm.HitShapeAt(X, Y: Integer): Integer;
var
  I: Integer;
  LX, LY: Double;
begin
  Result := -1;
  LX := X - FSel.Left;
  LY := Y - FSel.Top;
  for I := FShapeCount - 1 downto 0 do
      if SnapShapeHit(FShapes[I], FText, LX, LY, 5) then
          Exit(I);
end;

procedure TZSnapOverlayForm.PaintShapeSelection(D: TDrawEngine);
var
  S: TSnapShape;
  P: TZSPalette;
  L, T, R, B, PX, PY: Double;
  I, Cnt: Integer;
begin
  S := SelectedShape;
  if S = nil then Exit;
  P := ZSPalette(True);
  SnapShapeBounds(S, FText, L, T, R, B);
  L := L + FSel.Left; T := T + FSel.Top;
  R := R + FSel.Left; B := B + FSel.Top;
  if S.Kind in [skArrow, skLine, skMarker] then
    begin
      // endpoints only: P1 start, P2 end
      for I := 0 to 1 do
        begin
          SnapShapeControlPoint(S, FText, I, PX, PY);
          ZCircleFill(D, FSel.Left + PX, FSel.Top + PY, 5.5, DEColor(1, 1, 1, 1));
          ZCircleStroke(D, FSel.Left + PX, FSel.Top + PY, 5.5, P.Accent, 2.0);
        end;
    end
  else
    begin
      if (R - L >= 2) or (B - T >= 2) then
          D.DrawBox(RectV2(L - 2, T - 2, R + 2, B + 2), ZColA(P.Accent, 0.95), 1.2);
      Cnt := SnapShapeControlCount(S);
      for I := 0 to Cnt - 1 do
        begin
          SnapShapeControlPoint(S, FText, I, PX, PY);
          PX := FSel.Left + PX; PY := FSel.Top + PY;
          ZFillRR(D, PX - 4.5, PY - 4.5, 9, 9, 2, DEColor(1, 1, 1, 1));
          ZStrokeRR(D, PX - 4.5, PY - 4.5, 9, 9, 2, P.Accent, 1.5);
        end;
    end;
end;

procedure TZSnapOverlayForm.DragSelectedShape(X, Y: Integer);
var
  S: TSnapShape;
  L, T, R, B, DX, DY, DW, DH: Double;
  SW, SH, I: Integer;
begin
  S := SelectedShape;
  if (S = nil) or (FShapeOrig = nil) then Exit;
  DX := X - FDragStart.X;
  DY := Y - FDragStart.Y;
  if (not FShapeDragMoved) and (Abs(DX) < 0.01) and (Abs(DY) < 0.01) then Exit;
  if not FShapeDragMoved then
    begin
      PushUndoSnapshot;
      FShapeDragMoved := True;
    end;
  SnapShapeBounds(FShapeOrig, FText, L, T, R, B);
  SW := FSel.Right - FSel.Left;
  SH := FSel.Bottom - FSel.Top;
  DW := R - L; DH := B - T;
  DX := EnsureRange(DX, -L, SW - R);
  DY := EnsureRange(DY, -T, SH - B);
  if DW > SW then DX := 0;
  if DH > SH then DY := 0;
  S.AssignFrom(FShapeOrig);
  S.X1 := FShapeOrig.X1 + DX;
  S.Y1 := FShapeOrig.Y1 + DY;
  S.X2 := FShapeOrig.X2 + DX;
  S.Y2 := FShapeOrig.Y2 + DY;
  for I := 0 to High(S.Points) do
    begin
      S.Points[I][0] := FShapeOrig.Points[I][0] + DX;
      S.Points[I][1] := FShapeOrig.Points[I][1] + DY;
    end;
end;

procedure TZSnapOverlayForm.DragShapeControl(X, Y: Integer);
var
  S: TSnapShape;
  PX, PY, L, T, R, B, NL, NT, NR, NB: Double;
  SW, SH, OW, OH, Ratio: Double;
  I: Integer;
begin
  S := SelectedShape;
  if (S = nil) or (FShapeOrig = nil) then Exit;
  if not FShapeDragMoved then
    begin
      PushUndoSnapshot;
      FShapeDragMoved := True;
    end;
  SW := FSel.Right - FSel.Left;
  SH := FSel.Bottom - FSel.Top;
  PX := EnsureRange(X - FSel.Left, 0, SW);
  PY := EnsureRange(Y - FSel.Top, 0, SH);
  S.AssignFrom(FShapeOrig);
  if S.Kind in [skArrow, skLine, skMarker] then
    begin
      if FHandle = 0 then
        begin S.X1 := PX; S.Y1 := PY; end
      else
        begin S.X2 := PX; S.Y2 := PY; end;
      Exit;
    end;
  SnapShapeBounds(FShapeOrig, FText, L, T, R, B);
  NL := L; NT := T; NR := R; NB := B;
  case FHandle mod 8 of
    0: begin NL := PX; NT := PY; end;
    1: begin NT := PY; end;
    2: begin NR := PX; NT := PY; end;
    3: begin NR := PX; end;
    4: begin NR := PX; NB := PY; end;
    5: begin NB := PY; end;
    6: begin NL := PX; NB := PY; end;
    7: begin NL := PX; end;
  end;
  if S.Kind <> skText then
    begin
      if NR - NL < 4 then
        begin
          if (FHandle = 0) or (FHandle = 6) or (FHandle = 7) then NL := NR - 4 else NR := NL + 4;
        end;
      if NB - NT < 4 then
        begin
          if (FHandle = 0) or (FHandle = 1) or (FHandle = 2) then NT := NB - 4 else NB := NT + 4;
        end;
    end;
  NL := EnsureRange(NL, 0, SW); NR := EnsureRange(NR, 0, SW);
  NT := EnsureRange(NT, 0, SH); NB := EnsureRange(NB, 0, SH);
  if NR < NL then begin Ratio := NL; NL := NR; NR := Ratio; end;
  if NB < NT then begin Ratio := NT; NT := NB; NB := Ratio; end;
  case S.Kind of
    skRect, skEllipse, skMosaic:
      begin
        S.X1 := NL; S.Y1 := NT; S.X2 := NR; S.Y2 := NB;
      end;
    skPen:
      begin
        OW := R - L; OH := B - T;
        if Length(S.Points) <> Length(FShapeOrig.Points) then
            SetLength(S.Points, Length(FShapeOrig.Points));
        for I := 0 to High(S.Points) do
          begin
            if OW > 0.01 then
                S.Points[I][0] := NL + (FShapeOrig.Points[I][0] - L) * (NR - NL) / OW
            else
                S.Points[I][0] := NL;
            if OH > 0.01 then
                S.Points[I][1] := NT + (FShapeOrig.Points[I][1] - T) * (NB - NT) / OH
            else
                S.Points[I][1] := NT;
          end;
        S.X1 := NL; S.Y1 := NT; S.X2 := NR; S.Y2 := NB;
      end;
    skText:
      begin
        OH := B - T;
        if OH < 1 then OH := 1;
        Ratio := (NB - NT) / OH;
        S.FontPx := EnsureRange(FShapeOrig.FontPx * Ratio, 8, 400);
        S.X1 := NL; S.Y1 := NT;
        S.X2 := S.X1; S.Y2 := S.Y1;
      end;
  end;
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
  if T <> stMove then
    begin
      FSelShape := -1;
      if FShapeOrig <> nil then FreeAndNil(FShapeOrig);
    end;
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
      if SelectedShape <> nil then
        begin
          H := HitShapeControl(X, Y);
          if H >= 0 then
            begin
              if FShapes[FSelShape].Kind in [skArrow, skLine, skMarker] then
                  Exit(crCross);
              case H mod 8 of
                0, 4: Exit(crSizeNWSE);
                2, 6: Exit(crSizeNESW);
                1, 5: Exit(crSizeNS);
                3, 7: Exit(crSizeWE);
              end;
            end;
        end;
      if HitShapeAt(X, Y) >= 0 then Exit(crSizeAll);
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
      // KeyPreview already routes every key to FormKeyDown. Do not call it
      // again here: LCL invokes both handlers and a repeated call would
      // apply Undo/Redo twice for a single chord.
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
  BtnW = 32.0;
  Gap = 3.0;
  SepW = 7.0;
  ColorW = 22.0;
  SizeW = 24.0;
  AnimW = 66.0;
  VideoW = 66.0;
  CopyW = 82.0;
  EditW = 76.0;
var
  Total, X, Y, SW, BX, BY: Double;
  I: Integer;
  Tools: array[0..8] of TSnapToolKind;
  Icons: array[0..8] of TZSIcon;
begin
  FBarCount := 0;
  SW := FSel.Right - FSel.Left;
  Tools[0] := stMove; Tools[1] := stRect; Tools[2] := stEllipse; Tools[3] := stArrow;
  Tools[4] := stPen; Tools[5] := stMarker; Tools[6] := stMosaic; Tools[7] := stText;
  Tools[8] := stLine;
  Icons[0] := icSelect; Icons[1] := icRect; Icons[2] := icEllipse; Icons[3] := icArrow;
  Icons[4] := icPen; Icons[5] := icMarker; Icons[6] := icMosaic; Icons[7] := icText;
  Icons[8] := icLine;

  // First lay out in bar-local coordinates, then shift the whole bar into place.
  X := 8; Y := 5;
  for I := 0 to 8 do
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
  AddBar(CMD_ANIM, X, Y - 1, AnimW, 36, icGif, '录制动图 GIF Ctrl+G');
  X := X + AnimW + Gap;
  AddBar(CMD_VIDEO, X, Y - 1, VideoW, 36, icVideo, '录制视频 MP4/MKV Ctrl+Shift+G');
  X := X + VideoW + Gap;
  AddBar(CMD_COPY, X, Y - 1, CopyW, 36, icCopy, '复制到剪贴板 Enter');
  X := X + CopyW + Gap;
  AddBar(CMD_EDIT, X, Y - 1, EditW, 36, icExternal, '用 PaintFE 深度编辑，完成后一键返回');
  X := X + EditW + Gap;
  AddBar(CMD_SAVE, X, Y, BtnW, BtnW, icSave, '保存 Ctrl+S');
  X := X + BtnW + Gap;
  AddBar(CMD_PIN, X, Y, BtnW, BtnW, icPin, '固定到屏幕');
  X := X + BtnW;
  Total := X + 8;

  BX := FSel.Left + (SW - Total) * 0.5;
  if BX < 8 then BX := 8;
  if BX + Total > FW - 8 then
    begin
      BX := FW - Total - 8;
      if BX < 8 then BX := 8;
    end;
  BY := FSel.Bottom + 12;
  if BY + 44 > FH - 8 then
      BY := FSel.Top - 44 - 12;
  if BY < 8 then
      BY := FSel.Bottom - 44 - 10;
  if BY < 8 then BY := 8;
  FBarRect := ZR(BX, BY, Total, 44);
  for I := 0 to FBarCount - 1 do
    begin
      FBar[I].R.Left := FBar[I].R.Left + BX;
      FBar[I].R.Top := FBar[I].R.Top + BY;
      FBar[I].R.Right := FBar[I].R.Right + BX;
      FBar[I].R.Bottom := FBar[I].R.Bottom + BY;
    end;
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
  PX, PY, TW: Double;
  S: string;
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

      // handles (move tool only): selected annotation controls take priority
      if (FTool = stMove) and (FDragMode <> 4) then
        begin
          if SelectedShape <> nil then
              PaintShapeSelection(D)
          else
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
        end;

      PaintBadge(D);
      PaintBar(D);
      // text is edited in the native InlineEdit child (full IME support)
    end
  else
    begin
      // full mask; bright or highlighted window under the cursor
      ZBox(D, 0, 0, FW, FH, P.Mask);
      if FWinRectValid and (not FTextActive) then
        begin
          R := FWinRect;
          if (R.Right > R.Left) and (R.Bottom > R.Top) then
            begin
              D.PushClip(RectV2(0, 0, FW, FH));
              D.PushClip(RectV2(R.Left, R.Top, R.Right, R.Bottom));
              D.DrawPicture(FShot, RectV2(0, 0, FW, FH),
                RectV2(0, 0, FW, FH), 1.0);
              D.PopClip;
              // outer dark halo + crisp accent border
              D.DrawBox(RectV2(R.Left - 1, R.Top - 1, R.Right + 1, R.Bottom + 1),
                ZColA(DEColor(0, 0, 0, 1), 0.55), 4.0);
              D.DrawBox(RectV2(R.Left, R.Top, R.Right, R.Bottom),
                ZColA(P.Accent, 1), 2.5);
              // title + size label just above the window
              I := R.Right - R.Left;
              if I < 1 then I := 1;
              PX := R.Left;
              PY := R.Top - 30;
              if PY < 6 then PY := R.Top + 8;
              if PX < 6 then PX := 6;
              S := FWinTitle + '   ' + IntToStr(R.Right - R.Left) + ' × ' +
                IntToStr(R.Bottom - R.Top);
              TW := ZTextW(FText, S, 12.5) + 22;
              if PX + TW > FW - 6 then PX := FW - TW - 6;
              if PX < 6 then PX := 6;
              ZFillRR(D, PX, PY, TW, 26, 8, ZColA(P.TopBar, 0.96));
              ZStrokeRR(D, PX + 0.5, PY + 0.5, TW - 1, 25, 8, P.Accent, 1.4);
              ZTextL(D, FText, S, 12.5, PX + 11, PY + 4, P.Text, True);
              D.PopClip;
            end;
        end
      else
        begin
          D.PushClip(RectV2(0, 0, FW, FH));
          PaintMagnifier(D);
          D.PopClip;
        end;
      // hint pill at bottom centre
      ZFillRR(D, FW / 2 - 340, FH - 62, 680, 38, 19, ZColA(P.TopBar, 0.94));
      ZStrokeRR(D, FW / 2 - 339.5, FH - 61.5, 679, 37, 19, P.BorderStrong, 1);
      ZTextC(D, FText,
        '移动鼠标高亮窗口，单击截整窗　·　拖动框选区域　·　右键 / Esc 取消　·　Enter 全屏复制',
        12.5, FW / 2 - 340, FH - 62, 680, 38, P.Text, True);
    end;
  PaintWinNotice(D);
end;

procedure TZSnapOverlayForm.PaintWinNotice(D: TDrawEngine);
var
  P: TZSPalette;
  S: string;
  TW, BX, BY: Double;
begin
  if FWinNotice = '' then Exit;
  P := ZSPalette(True);
  S := FWinNotice;
  if Length(S) > 76 then S := Copy(S, 1, 75) + '…';
  TW := ZTextW(FText, S, 12.5, True) + 32;
  if TW < 180 then TW := 180;
  if TW > FW - 16 then TW := Max(100, FW - 16);
  BX := (FW - TW) / 2;
  BY := 12;
  if FWinNoticeError then
    begin
      ZFillRR(D, BX, BY, TW, 34, 10, P.DangerSoft);
      ZStrokeRR(D, BX + 0.5, BY + 0.5, TW - 1, 33, 10, ZColA(P.Danger, 0.55), 1);
      ZTextC(D, FText, S, 12.5, BX + 12, BY, TW - 24, 34, P.Danger, True);
    end
  else
    begin
      ZFillRR(D, BX, BY, TW, 34, 10, P.SuccessSoft);
      ZStrokeRR(D, BX + 0.5, BY + 0.5, TW - 1, 33, 10, ZColA(P.Success, 0.55), 1);
      ZTextC(D, FText, S, 12.5, BX + 12, BY, TW - 24, 34, P.Success, True);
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
  TW := ZTextW(FText, S, 12, True) + 22;
  BX := FSel.Left;
  BY := FSel.Top - 32;
  if BY < 6 then BY := FSel.Top + 8;
  if BX + TW > FW - 6 then BX := FW - TW - 6;
  ZFillRR(D, BX, BY, TW, 24, 7, ZColA(P.TopBar, 0.94));
  ZStrokeRR(D, BX + 0.5, BY + 0.5, TW - 1, 23, 7, P.BorderStrong, 1);
  ZTextC(D, FText, S, 12, BX, BY, TW, 24, P.Text, True);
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
  if BY + 100 > FH - 8 then BY := MY - 18 - 100;
  if BX < 8 then BX := 8;
  if BY < 8 then BY := 8;
  ZFillRR(D, BX - 1, BY + 4, BSW + 2, 104, 13, ZColA(DEColor(0, 0, 0, 1), 0.35));
  ZFillRR(D, BX, BY, BSW, 100, 12, ZColA(P.TopBar, 0.96));
  ZStrokeRR(D, BX + 0.5, BY + 0.5, BSW - 1, 99, 12, P.BorderStrong, 1);

  SX := MX - 4.5; SY := MY - 4.5;
  SX2 := SX + 9; SY2 := SY + 9;
  D.PushClip(RectV2(BX + 8, BY + 6, BX + 8 + AREA, BY + 6 + AREA));
  D.DrawPicture(FShot, RectV2(SX, SY, SX2, SY2),
    RectV2(BX + 8, BY + 6, BX + 8 + AREA, BY + 6 + AREA), 1.0);
  D.PopClip;
  ZStrokeRR(D, BX + 8, BY + 6, AREA, AREA, 4, P.BorderStrong, 1);
  // centre crosshair
  CX := BX + 8 + AREA / 2; CY := BY + 6 + AREA / 2;
  ZLine(D, CX - 10, CY, CX + 10, CY, ZColA(DEColor(1, 1, 1, 1), 0.85), 1);
  ZLine(D, CX, CY - 10, CX, CY + 10, ZColA(DEColor(1, 1, 1, 1), 0.85), 1);

  Cl := DWord($FFFFFFFF);
  if (FShot <> nil) and (FMouse.X < FShot.Width) and (FMouse.Y < FShot.Height) then
      Cl := FShot.ScanLine[FMouse.Y]^[FMouse.X];
  R := Byte((Cl shr 16) and $FF);
  G := Byte((Cl shr 8) and $FF);
  B := Byte(Cl and $FF);
  ZFillRR(D, BX + 8, BY + AREA + 9, 13, 13, 4, DEColor(R / 255, G / 255, B / 255, 1));
  ZStrokeRR(D, BX + 8, BY + AREA + 9, 13, 13, 4, P.BorderStrong, 1);
  ZTextL(D, FText, Format('#%.2X%.2X%.2X', [R, G, B]), 11, BX + 27, BY + AREA + 9,
    P.Text, True);
  ZTextL(D, FText, Format('%d, %d', [FMouse.X + FOrgX, FMouse.Y + FOrgY]), 10.5,
    BX + 8, BY + AREA + 26, P.TextMuted);
end;

procedure TZSnapOverlayForm.PaintBar(D: TDrawEngine);
var
  P, LP: TZSPalette;
  I, Cmd, Tool: Integer;
  R: TRectF;
  Hover, Active: Boolean;
  Col, Col2: TDEColor;
  CX, CY, BarW, BarH: Double;
begin
  if not FHasSel then Exit;
  P := ZSPalette(True);
  LP := ZSPalette(False);
  BarW := FBarRect.Right - FBarRect.Left;
  BarH := FBarRect.Bottom - FBarRect.Top;
  // Floating dark glass command bar with brand hairline, matching Z-Snap shell.
  ZFillRR(D, FBarRect.Left - 2, FBarRect.Top + 2, BarW + 4, BarH + 5, 15,
    ZColA(DEColor(0, 0, 0, 1), 0.30));
  ZFillRR(D, FBarRect.Left, FBarRect.Top, BarW, BarH, 12, ZColA(P.TopBar, 0.97));
  ZStrokeRR(D, FBarRect.Left + 0.5, FBarRect.Top + 0.5, BarW - 1, BarH - 1, 12,
    P.BorderStrong, 1);
  ZFillGradH(D, FBarRect.Left + 12, FBarRect.Top + 2, BarW - 24, 2, P.Accent, P.Violet);

  for I := 0 to FBarCount - 1 do
    begin
      Cmd := FBar[I].Cmd;
      if Cmd < 0 then
        begin
          // separator
          R := FBar[I].R;
          ZBox(D, R.Left + 1, R.Top + 2, 1, R.Bottom - R.Top - 4, P.Border);
          Continue;
        end;
      R := FBar[I].R;
      Hover := (FHoverCmd = Cmd) and ZHit(R, FMouse.X, FMouse.Y);
      Active := False;
      if (Cmd >= CMD_TOOL_BASE) and (Cmd < CMD_TOOL_BASE + 9) then
          Active := Ord(FTool) = Cmd - CMD_TOOL_BASE;
      if (Cmd >= CMD_COLOR_BASE) and (Cmd < CMD_COLOR_BASE + 6) then
          Active := FColorIdx = Cmd - CMD_COLOR_BASE;
      if (Cmd >= CMD_SIZE_BASE) and (Cmd < CMD_SIZE_BASE + 3) then
          Active := FSizeIdx = Cmd - CMD_SIZE_BASE;
      if Cmd = CMD_ANIM then
        begin
          // animated GIF pill: deep red -> warm violet, white label
          if Hover then
            begin Col := ZColMix(LP.Danger, DEColor(1, 1, 1, 1), 0.12); Col2 := ZColMix(LP.Violet, DEColor(1, 1, 1, 1), 0.08); end
          else
            begin Col := LP.Danger; Col2 := ZColMix(LP.Danger, LP.Violet, 0.35); end;
          ZFillRRGradH(D, R.Left, R.Top, R.Right - R.Left, R.Bottom - R.Top, 9, Col, Col2);
          ZDrawIcon(D, icGif, R.Left + 17, (R.Top + R.Bottom) / 2, 15,
            DEColor(1, 1, 1, 1), 1.9);
          ZTextL(D, FText, '动图', 12.5, R.Left + 29, (R.Top + R.Bottom) / 2 - 8.5,
            DEColor(1, 1, 1, 1), True);
          Continue;
        end;
      if Cmd = CMD_VIDEO then
        begin
          // video recording pill: teal -> cobalt
          if Hover then
            begin Col := ZColMix(LP.Accent2, DEColor(1, 1, 1, 1), 0.12); Col2 := ZColMix(LP.Info, DEColor(1, 1, 1, 1), 0.10); end
          else
            begin Col := LP.Accent2; Col2 := LP.Info; end;
          ZFillRRGradH(D, R.Left, R.Top, R.Right - R.Left, R.Bottom - R.Top, 9, Col, Col2);
          ZDrawIcon(D, icVideo, R.Left + 17, (R.Top + R.Bottom) / 2, 15,
            DEColor(1, 1, 1, 1), 1.9);
          ZTextL(D, FText, '视频', 12.5, R.Left + 29, (R.Top + R.Bottom) / 2 - 8.5,
            DEColor(1, 1, 1, 1), True);
          Continue;
        end;
      if Cmd = CMD_EDIT then
        begin
          // external PaintFE deep-edit pill: violet -> indigo
          if Hover then
            begin Col := ZColMix(LP.Violet, DEColor(1, 1, 1, 1), 0.12); Col2 := ZColMix(LP.Accent, DEColor(1, 1, 1, 1), 0.10); end
          else
            begin Col := LP.Violet; Col2 := LP.Accent; end;
          ZFillRRGradH(D, R.Left, R.Top, R.Right - R.Left, R.Bottom - R.Top, 9, Col, Col2);
          ZDrawIcon(D, icExternal, R.Left + 17, (R.Top + R.Bottom) / 2, 15,
            DEColor(1, 1, 1, 1), 1.9);
          ZTextL(D, FText, '编辑', 12.5, R.Left + 29, (R.Top + R.Bottom) / 2 - 8.5,
            DEColor(1, 1, 1, 1), True);
          Continue;
        end;
      if Cmd = CMD_COPY then
        begin
          // primary action pill: indigo -> violet gradient
          if Hover then
            begin Col := ZColMix(LP.Accent, DEColor(1, 1, 1, 1), 0.10); Col2 := ZColMix(LP.Violet, DEColor(1, 1, 1, 1), 0.10); end
          else
            begin Col := LP.Accent; Col2 := LP.Violet; end;
          ZFillRRGradH(D, R.Left, R.Top, R.Right - R.Left, R.Bottom - R.Top, 9, Col, Col2);
          ZDrawIcon(D, icCopy, R.Left + 18, (R.Top + R.Bottom) / 2, 15,
            DEColor(1, 1, 1, 1), 1.9);
          ZTextL(D, FText, '复制', 12.5, R.Left + 30, (R.Top + R.Bottom) / 2 - 8.5,
            DEColor(1, 1, 1, 1), True);
          Continue;
        end;

      if Active then
        begin
          ZFillRR(D, R.Left, R.Top, R.Right - R.Left, R.Bottom - R.Top, 8, P.AccentSoft);
          ZStrokeRR(D, R.Left + 0.5, R.Top + 0.5, R.Right - R.Left - 1,
            R.Bottom - R.Top - 1, 8, ZColA(P.Accent, 0.55), 1);
        end
      else if Hover then
          ZFillRR(D, R.Left, R.Top, R.Right - R.Left, R.Bottom - R.Top, 8, P.Hover);

      CX := (R.Left + R.Right) / 2;
      CY := (R.Top + R.Bottom) / 2;

      if (Cmd >= CMD_TOOL_BASE) and (Cmd < CMD_TOOL_BASE + 9) then
        begin
          Col := P.Text;
          if Active then Col := P.Accent;
          ZDrawIcon(D, FBar[I].Icon, CX, CY, 18, Col, 2.0);
        end
      else if (Cmd = CMD_UNDO) then
        begin
          if FUndoCount > 0 then Col := P.Text
          else Col := ZColA(P.TextFaint, 0.45);
          ZDrawIcon(D, icUndo, CX, CY, 18, Col, 2.0);
        end
      else if (Cmd = CMD_REDO) then
        begin
          if FRedoCount > 0 then Col := P.Text
          else Col := ZColA(P.TextFaint, 0.45);
          ZDrawIcon(D, icRedo, CX, CY, 18, Col, 2.0);
        end
      else if (Cmd >= CMD_COLOR_BASE) and (Cmd < CMD_COLOR_BASE + 6) then
        begin
          Tool := Cmd - CMD_COLOR_BASE;
          ZCircleFill(D, CX, CY, 8.5, DEColor(ColorTable[Tool]));
          if Active then
              ZCircleStroke(D, CX, CY, 10.5, P.Accent, 2.0)
          else
              ZCircleStroke(D, CX, CY, 9.5, ZColA(P.BorderStrong, 1), 1.0);
        end
      else if (Cmd >= CMD_SIZE_BASE) and (Cmd < CMD_SIZE_BASE + 3) then
        begin
          Tool := Cmd - CMD_SIZE_BASE;
          ZCircleFill(D, CX, CY, 2.5 + Tool * 2.2, P.Text);
          if Active then
              ZCircleStroke(D, CX, CY, 10.5, P.Accent, 2.0);
        end
      else
        begin
          Col := P.TextMuted;
          if Cmd = CMD_CANCEL then Col := P.Danger;
          ZDrawIcon(D, FBar[I].Icon, CX, CY, 18, Col, 2.0);
        end;
    end;
end;

procedure TZSnapOverlayForm.RenderFrame(AWidth, AHeight: Integer);
var
  D: TDrawEngine;
begin
  if (FPresenter = nil) or (FShot = nil) then Exit;
  if (AWidth <= 0) or (AHeight <= 0) then Exit;
  FPresenter.SetSize(AWidth, AHeight);
  FPresenter.BeginFrame;
  D := FPresenter.Engine;
  D.FillBox(RectV2(0, 0, AWidth, AHeight), DEColor(0.05, 0.07, 0.11, 1));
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

procedure TZSnapOverlayForm.RenderInitial;
begin
  if (FPresenter = nil) or (FShot = nil) then Exit;
  if (FW <= 0) or (FH <= 0) then Exit;
  RenderFrame(FW, FH);
end;

procedure TZSnapOverlayForm.Repaint;
begin
  if (FPresenter = nil) or (FShot = nil) then Exit;
  EnsureSurfaceSize;
  if (FW <= 0) or (FH <= 0) then Exit;
  RenderFrame(FW, FH);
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
  if FHasSel and (FWinNotice <> '') then FWinNotice := '';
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
          if (Cmd >= CMD_TOOL_BASE) and (Cmd < CMD_TOOL_BASE + 9) then
            begin
              ApplyTool(TSnapToolKind(Cmd - CMD_TOOL_BASE));
              Exit;
            end;
          if (Cmd >= CMD_COLOR_BASE) and (Cmd < CMD_COLOR_BASE + 6) then
            begin
              FColorIdx := Cmd - CMD_COLOR_BASE;
              ApplyStyleToSelection(True, False);
              Repaint;
              Exit;
            end;
          if (Cmd >= CMD_SIZE_BASE) and (Cmd < CMD_SIZE_BASE + 3) then
            begin
              FSizeIdx := Cmd - CMD_SIZE_BASE;
              ApplyStyleToSelection(False, True);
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
            CMD_EDIT: begin FinishOverlay(srEdit); Exit; end;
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
      FWinClickHwnd := FHoverWin;
      FWinClickRect := FWinRect;
      FWinClickTitle := FWinTitle;
      FWinDragging := False;
      FWinNotice := '';
      FDragMode := 1;
      FDragStart := Types.Point(X, Y);
      FSel := Types.Rect(X, Y, X, Y);
      FHoverCmd := 0;
      Exit;
    end;

  if FTool = stMove then
    begin
      // 1. control handles of the selected annotation
      if SelectedShape <> nil then
        begin
          H := HitShapeControl(X, Y);
          if H >= 0 then
            begin
              FDragMode := 6;
              FHandle := H;
              FDragStart := Types.Point(X, Y);
              FShapeDragMoved := False;
              if FShapeOrig <> nil then FreeAndNil(FShapeOrig);
              FShapeOrig := FShapes[FSelShape].Clone;
              Exit;
            end;
        end;
      // 2. pick an annotation (topmost first) to move/edit
      I := HitShapeAt(X, Y);
      if I >= 0 then
        begin
          FSelShape := I;
          FDragMode := 5;
          FDragStart := Types.Point(X, Y);
          FShapeDragMoved := False;
          if FShapeOrig <> nil then FreeAndNil(FShapeOrig);
          FShapeOrig := FShapes[I].Clone;
          Repaint;
          Exit;
        end;
      if FSelShape >= 0 then
        begin
          FSelShape := -1;
          if FShapeOrig <> nil then FreeAndNil(FShapeOrig);
        end;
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
    stLine: S := TSnapShape.Create(skLine);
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
          if not FHasSel then
            begin
              UpdateHoverWindow(X, Y);
              if FHoverWin <> 0 then SetOverlayCursor(crHandPoint)
              else SetOverlayCursor(crCross);
            end
          else
              SetOverlayCursor(crCross);
        end;
      Exit;
    end;

  case FDragMode of
    1:
      begin
        if (not FWinDragging) and
           ((Abs(X - FDragStart.X) > 3) or (Abs(Y - FDragStart.Y) > 3)) then
          begin
            FWinDragging := True;
            FWinClickHwnd := 0;
            ClearHoverWindow;
          end;
        if not FWinDragging then Exit;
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
    5:
      begin
        DragSelectedShape(X, Y);
        Repaint;
      end;
    6:
      begin
        DragShapeControl(X, Y);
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
        if (not FWinDragging) and (FWinClickHwnd <> 0) then
          begin
            FDragMode := 0;
            FSel := Types.Rect(0, 0, 0, 0);
            FHasSel := False;
            CaptureHoverWindow(FWinClickHwnd, FWinClickRect, FWinClickTitle);
            FWinClickHwnd := 0;
            Exit;
          end;
        FWinClickHwnd := 0;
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
    5, 6:
      begin
        FDragMode := 0;
        FShapeDragMoved := False;
        if FShapeOrig <> nil then FreeAndNil(FShapeOrig);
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
        if FSelShape >= 0 then
          begin
            FSelShape := -1;
            if FShapeOrig <> nil then FreeAndNil(FShapeOrig);
            Repaint;
          end
        else if FTool <> stMove then
            ApplyTool(stMove)
        else
            CancelOverlay;
        Key := 0;
      end;
    VK_DELETE, VK_BACK:
      begin
        if FSelShape >= 0 then
          begin
            DeleteSelectedShape;
            Repaint;
            Key := 0;
          end;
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
    VK_E:
      if ssCtrl in Shift then
        begin
          if FHasSel then FinishOverlay(srEdit);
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