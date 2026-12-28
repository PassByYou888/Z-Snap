unit ZSnapPinForm;

{
  Pinned screenshot ("sticky image") window: borderless, always on top,
  drag with left mouse button, double-click / right-click / Esc closes.
  The image is presented through Z.DrawEngine via TDrawEngineLCLImage on the
  Surface TImage declared in ZSnapPinForm.lfm.
}

{$IFDEF FPC}{$MODE DELPHI}{$H+}{$ENDIF}

interface

uses
  SysUtils, Classes, Math, Types, Controls, Forms, Graphics, ExtCtrls,
  LCLType, Windows, Z.Core, Z.Geometry2D, Z.MemoryRaster, Z.DrawEngine,
  Z.DrawEngine.LCL.Image, Z.Snap.Types, Z.Snap.GDIText, Z.Snap.UI;

type
  TZSnapPinForm = class(TForm)
    Surface: TImage;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure FormUTF8KeyPress(Sender: TObject; var UTF8Key: TUTF8Char);
    procedure SurfaceMouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure SurfaceMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure SurfaceMouseUp(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure SurfaceDblClick(Sender: TObject);
  private
    FPresenter: TDrawEngineLCLImage;
    FText: TGDITextRenderer;
    FRaster: TMRaster;
    FDragOffX, FDragOffY: Integer;
    FDragging: Boolean;
    FHover: Boolean;
    FDispW, FDispH: Integer;
  public
    procedure SetRaster(R: TMRaster);
    procedure Repaint;
  end;

implementation

{$R *.lfm}

procedure TZSnapPinForm.FormCreate(Sender: TObject);
begin
  DoubleBuffered := True;
  KeyPreview := True;
  FText := TGDITextRenderer.Create('Microsoft YaHei UI');
  FPresenter := TDrawEngineLCLImage.Create(Surface);
  FDragging := False;
  FHover := False;
  FRaster := nil;
end;

procedure TZSnapPinForm.FormDestroy(Sender: TObject);
begin
  if FPresenter <> nil then FreeAndNil(FPresenter);
  if FText <> nil then FreeAndNil(FText);
  if FRaster <> nil then FreeAndNil(FRaster);
end;

procedure TZSnapPinForm.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  CloseAction := caFree;
end;

procedure TZSnapPinForm.SetRaster(R: TMRaster);
var
  WA: TRect;
  SW, SH: Integer;
  S: Double;
begin
  if FRaster <> nil then FreeAndNil(FRaster);
  FRaster := R;
  if FRaster = nil then
    begin
      Close;
      Exit;
    end;
  if Screen.PrimaryMonitor <> nil then
    WA := Screen.PrimaryMonitor.WorkareaRect
  else
    WA := Types.Rect(0, 0, Screen.Width, Screen.Height);
  SW := WA.Right - WA.Left;
  SH := WA.Bottom - WA.Top;
  if SW < 100 then SW := 1024;
  if SH < 100 then SH := 768;
  S := SW * 0.82 / FRaster.Width;
  if SH * 0.82 / FRaster.Height < S then S := SH * 0.82 / FRaster.Height;
  if S > 1.0 then S := 1.0;
  FDispW := Max(1, Round(FRaster.Width * S));
  FDispH := Max(1, Round(FRaster.Height * S));
  SetBounds(WA.Left + (SW - FDispW) div 2 + 24,
    WA.Top + (SH - FDispH) div 2 + 24, FDispW, FDispH);
  Repaint;
end;

procedure TZSnapPinForm.Repaint;
var
  D: TDrawEngine;
  P: TZSPalette;
  Hint: string;
  TW: Double;
begin
  if FPresenter = nil then Exit;
  FPresenter.SetSize(Max(1, Surface.ClientWidth), Max(1, Surface.ClientHeight));
  FPresenter.BeginFrame;
  D := FPresenter.Engine;
  P := ZSPalette(True);
  ZBox(D, 0, 0, Surface.ClientWidth, Surface.ClientHeight, P.Bg);
  if FRaster <> nil then
    D.DrawPicture(FRaster, RectV2(0, 0, FRaster.Width, FRaster.Height),
      RectV2(0, 0, Surface.ClientWidth, Surface.ClientHeight), 1.0);
  ZBorder(D, 0.5, 0.5, Surface.ClientWidth - 1, Surface.ClientHeight - 1,
    ZColA(P.Accent, 0.60), 1.0);
  if FHover then
    begin
      Hint := '拖动移动 · 双击 / Esc 关闭';
      TW := ZTextW(FText, Hint, 11, True) + 22;
      ZFillRR(D, Surface.ClientWidth - TW - 8, Surface.ClientHeight - 32, TW, 24,
        12, ZColA(P.TopBar, 0.92));
      ZStrokeRR(D, Surface.ClientWidth - TW - 7.5, Surface.ClientHeight - 31.5,
        TW - 1, 23, 12, P.BorderStrong, 1);
      ZTextC(D, FText, Hint, 11, Surface.ClientWidth - TW - 8,
        Surface.ClientHeight - 32, TW, 24, P.Text, True);
    end;
  FPresenter.Render;
end;

procedure TZSnapPinForm.FormKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
begin
  if Key = VK_ESCAPE then
    begin
      Key := 0;
      Close;
    end;
end;

procedure TZSnapPinForm.FormUTF8KeyPress(Sender: TObject; var UTF8Key: TUTF8Char);
begin
  // swallow
end;

procedure TZSnapPinForm.SurfaceMouseDown(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
begin
  if Button = mbRight then
    begin
      Close;
      Exit;
    end;
  if Button = mbLeft then
    begin
      FDragging := True;
      FDragOffX := Left - Mouse.CursorPos.X;
      FDragOffY := Top - Mouse.CursorPos.Y;
    end;
end;

procedure TZSnapPinForm.SurfaceMouseMove(Sender: TObject; Shift: TShiftState;
  X, Y: Integer);
begin
  if FDragging then
    begin
      Left := Mouse.CursorPos.X + FDragOffX;
      Top := Mouse.CursorPos.Y + FDragOffY;
    end;
end;

procedure TZSnapPinForm.SurfaceMouseUp(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
begin
  if Button = mbLeft then FDragging := False;
end;

procedure TZSnapPinForm.SurfaceDblClick(Sender: TObject);
begin
  Close;
end;

end.