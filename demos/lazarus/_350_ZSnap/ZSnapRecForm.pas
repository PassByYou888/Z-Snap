unit ZSnapRecForm;

{
  Z-Snap animated GIF recording HUD.

  A small always-on-top borderless window painted entirely by Z.DrawEngine
  (Surface TImage in ZSnapRecForm.lfm).  It owns the capture timer while a
  TSnapAnimRecorder is active, shows elapsed time / frame count / active
  backend (DXGI Desktop Duplication or GDI fallback), and offers Stop and
  Cancel actions.  SetWindowDisplayAffinity(WDA_EXCLUDEFROMCAPTURE) keeps the
  HUD out of the recorded pixels on Windows 10 2004+.
}

{$IFDEF FPC}{$MODE DELPHI}{$H+}{$ENDIF}

interface

uses
  SysUtils, Classes, Math, Types, Controls, Forms, Graphics, ExtCtrls,
  LCLType, Windows,
  Z.Core, Z.Geometry2D, Z.MemoryRaster, Z.DrawEngine, Z.DrawEngine.LCL.Image,
  Z.Snap.Types, Z.Snap.Core, Z.Snap.UI, Z.Snap.GDIText, Z.Snap.Anim, Z.Snap.Video;

type
  TZSnapRecForm = class(TForm)
    Surface: TImage;
    RecTimer: TTimer;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure RecTimerTimer(Sender: TObject);
    procedure SurfaceMouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure SurfaceMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
  private
    FPresenter: TDrawEngineLCLImage;
    FText: TGDITextRenderer;
    FPal: TZSPalette;
    FRecorder: TSnapAnimRecorder;
    FVideoRecorder: TSnapVideoRecorder;
    FStopRect: Types.TRect;
    FCancelRect: Types.TRect;
    FHoverStop: Boolean;
    FHoverCancel: Boolean;
    FFinishing: Boolean;
    FStatusText: string;
    FStartedTick: QWord;
    procedure PlaceNear(const Sel: Types.TRect);
    procedure ExcludeFromCapture;
    procedure PaintHUD(D: TDrawEngine);
    procedure UpdateHover(X, Y: Integer);
  public
    WasSaved: Boolean;
    SavedFile: string;
    SavedFrames: Integer;
    SavedBackend: TSnapAnimBackendUsed;
    SavedAudioStatus: string;
    SavedIsVideo: Boolean;
    ErrorText: string;
    procedure StartRecording(ARecorder: TSnapAnimRecorder; const Sel: Types.TRect);
    procedure StartVideoRecording(ARecorder: TSnapVideoRecorder; const Sel: Types.TRect);
    procedure StopRecording;
    procedure CancelRecording;
    procedure Repaint;
  end;

implementation

{$R *.lfm}

const
  C_HUD_W = 460;
  C_HUD_H = 158;
  C_BTN_STOP_W = 152;
  C_BTN_CANCEL_W = 92;

procedure TZSnapRecForm.FormCreate(Sender: TObject);
begin
  FText := TGDITextRenderer.Create('Microsoft YaHei UI');
  FPresenter := TDrawEngineLCLImage.Create(Surface);
  FPal := ZSPalette(True);
  DoubleBuffered := True;
  KeyPreview := True;
  WasSaved := False;
  SavedFile := '';
  SavedFrames := 0;
  SavedBackend := sabuNone;
  ErrorText := '';
  FStatusText := '';
  FFinishing := False;
  FRecorder := nil;
  FVideoRecorder := nil;
  SavedAudioStatus := '';
  SavedIsVideo := False;
  RecTimer.Enabled := False;
end;

procedure TZSnapRecForm.FormDestroy(Sender: TObject);
begin
  RecTimer.Enabled := False;
  if FText <> nil then FreeAndNil(FText);
  if FPresenter <> nil then FreeAndNil(FPresenter);
end;

procedure TZSnapRecForm.FormShow(Sender: TObject);
begin
  ExcludeFromCapture;
  if Handle <> 0 then SetForegroundWindow(Handle);
  Repaint;
end;

procedure TZSnapRecForm.ExcludeFromCapture;
type
  TSetWindowDisplayAffinityFn = function(hwnd: HWND; dwAffinity: DWORD): BOOL; stdcall;
var
  User32: HMODULE;
  P: Pointer;
  Buf: array[0..15] of AnsiChar;
  N: DWORD;
begin
  if Handle = 0 then Exit;
  // QA hook: automated UI screenshots need the HUD pixels visible in captures.
  FillChar(Buf, SizeOf(Buf), 0);
  N := Windows.GetEnvironmentVariable('ZSNAP_QA_NO_AFFINITY', @Buf[0], 15);
  if (N = 1) and (Buf[0] = '1') then Exit;
  User32 := GetModuleHandleW('user32.dll');
  if User32 = 0 then Exit;
  P := GetProcAddress(User32, 'SetWindowDisplayAffinity');
  if not Assigned(P) then Exit;
  // WDA_EXCLUDEFROMCAPTURE (0x11, Win10 2004+): window is invisible to both
  // DXGI Desktop Duplication and GDI BitBlt.  Older Windows only knows
  // WDA_MONITOR (0x01), which renders the window black in captures.
  if not TSetWindowDisplayAffinityFn(P)(Handle, $11) then
      TSetWindowDisplayAffinityFn(P)(Handle, $01);
end;

procedure TZSnapRecForm.PlaceNear(const Sel: Types.TRect);
var
  V: Windows.TRect;
  X, Y: Integer;
begin
  V := SnapVirtualScreen;
  X := Sel.Left + ((Sel.Right - Sel.Left) - Width) div 2;
  if X < V.Left + 10 then X := V.Left + 10;
  if X + Width > V.Right - 10 then X := V.Right - Width - 10;
  // Prefer sitting just outside the recorded region; fall back to inside the
  // bottom edge when the selection fills the screen (affinity hides the HUD).
  if Sel.Top - Height - 12 >= V.Top + 8 then
      Y := Sel.Top - Height - 12
  else if Sel.Bottom + 12 + Height <= V.Bottom - 8 then
      Y := Sel.Bottom + 12
  else
      Y := Sel.Bottom - Height - 12;
  if Y < V.Top + 8 then Y := V.Top + 8;
  if Y + Height > V.Bottom - 8 then Y := V.Bottom - Height - 8;
  SetBounds(X, Y, C_HUD_W, C_HUD_H);
end;

procedure TZSnapRecForm.StartRecording(ARecorder: TSnapAnimRecorder; const Sel: Types.TRect);
var
  Opt: TSnapAnimOptions;
begin
  FRecorder := ARecorder;
  FVideoRecorder := nil;
  Opt := FRecorder.Options;
  PlaceNear(Sel);
  Width := C_HUD_W;
  Height := C_HUD_H;
  FStartedTick := GetTickCount64;
  FFinishing := False;
  // Capture the first frame right away so a fast stop still yields a GIF.
  if not FRecorder.CaptureNext then
    begin
      ErrorText := FRecorder.LastError;
      if ErrorText = '' then ErrorText := '首帧捕获失败';
      FFinishing := True;
      Close;
      Exit;
    end;
  RecTimer.Interval := Max(15, Round(1000.0 / Opt.FPS));
  RecTimer.Enabled := True;
  Repaint;
end;

procedure TZSnapRecForm.StartVideoRecording(ARecorder: TSnapVideoRecorder;
  const Sel: Types.TRect);
var
  Opt: TSnapVideoOptions;
begin
  FRecorder := nil;
  FVideoRecorder := ARecorder;
  Opt := FVideoRecorder.Options;
  PlaceNear(Sel);
  Width := C_HUD_W;
  Height := C_HUD_H;
  FStartedTick := GetTickCount64;
  FFinishing := False;
  if not FVideoRecorder.Start then
    begin
      ErrorText := FVideoRecorder.LastError;
      if ErrorText = '' then ErrorText := '视频录制启动失败';
      FFinishing := True;
      Close;
      Exit;
    end;
  if not FVideoRecorder.CaptureNext then
    begin
      ErrorText := FVideoRecorder.LastError;
      if ErrorText = '' then ErrorText := '首帧捕获失败';
      FVideoRecorder.Cancel;
      FFinishing := True;
      Close;
      Exit;
    end;
  RecTimer.Interval := Max(10, Round(1000.0 / Max(1, Opt.FPS)));
  RecTimer.Enabled := True;
  Repaint;
end;

procedure TZSnapRecForm.Repaint;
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
    PaintHUD(D);
  except
    on E: Exception do
      begin
        ErrorText := E.Message;
        try
          D.FillBox(RectV2(0, 0, Surface.Width, Surface.Height), FPal.Bg);
          ZTextL(D, FText, 'HUD: ' + E.Message, 12, 16, 16, FPal.Danger);
        except
        end;
      end;
  end;
  FPresenter.Render;
end;

procedure TZSnapRecForm.PaintHUD(D: TDrawEngine);
const
  StopCap = '停止并保存  Enter';
  CancelCap = '取消  Esc';
var
  W, H, Sec, Cs: Integer;
  Opt: TSnapAnimOptions;
  BackText, AudioTag: string;
  Col, Col2, BgBtn: TDEColor;
  Text, Title: string;
  ProgW, BarW, TW: Double;
  Pulse: Single;
  E: Int64;
  LP: TZSPalette;
begin
  W := Surface.Width;
  H := Surface.Height;
  LP := ZSPalette(False);
  ZFillGradV(D, 0, 0, W, H, FPal.TopBar, FPal.Bg);
  ZFillGradH(D, 0, 0, W, 3, FPal.Danger, FPal.Violet);
  ZBorder(D, 0.5, 0.5, W - 1, H - 1, FPal.BorderStrong, 1);

  // rec dot (gentle pulse) + bold title
  Pulse := 0.55 + 0.45 * Abs(Sin(Now * 6.0));
  ZCircleFill(D, 24, 30, 8.5, ZColA(FPal.Danger, 0.20));
  ZCircleFill(D, 24, 30, 4.5, ZColA(FPal.Danger, Pulse));
  if FVideoRecorder <> nil then Title := '正在录制视频'
  else Title := '正在录制动图';
  ZTextL(D, FText, Title, 14.5, 40, 17, FPal.Text, True);
  TW := ZTextW(FText, Title, 14.5, True);
  if FFinishing then
    begin
      if FVideoRecorder <> nil then
        ZTextL(D, FText, '正在封装 ' + Copy(UpperCase(SnapVideoContainerExt(FVideoRecorder.Options.Container)), 2, 8) + '…',
          11.5, 40 + TW + 12, 21, FPal.TextMuted, True)
      else
        ZTextL(D, FText, '正在写入 GIF…', 11.5, 40 + TW + 12, 21, FPal.TextMuted, True);
    end;

  if FVideoRecorder <> nil then
      BackText := SnapAnimBackendText(FVideoRecorder.BackendUsed)
  else if FRecorder <> nil then
      BackText := SnapAnimBackendText(FRecorder.BackendUsed)
  else
      BackText := '-';
  if BackText = 'DXGI' then
    begin
      ZFillRR(D, W - 18 - 112, 16, 112, 26, 13, FPal.SuccessSoft);
      ZStrokeRR(D, W - 18 - 111.5, 16.5, 111, 25, 12.5, ZColA(FPal.Success, 0.30), 1);
      ZTextC(D, FText, 'DXGI · 硬件加速', 11, W - 18 - 112, 16, 112, 26, FPal.Success, True);
    end
  else
    begin
      ZFillRR(D, W - 18 - 112, 16, 112, 26, 13, FPal.WarningSoft);
      ZStrokeRR(D, W - 18 - 111.5, 16.5, 111, 25, 12.5, ZColA(FPal.Warning, 0.30), 1);
      ZTextC(D, FText, 'GDI · 兼容模式', 11, W - 18 - 112, 16, 112, 26, FPal.Warning, True);
    end;

  // timer + metadata
  E := 0;
  if FVideoRecorder <> nil then E := FVideoRecorder.ElapsedMs
  else if FRecorder <> nil then E := FRecorder.ElapsedMs;
  Sec := Integer(E div 1000);
  Cs := Integer((E mod 1000) div 10);
  if Sec >= 600 then Sec := 599;
  Text := Format('%d:%02d.%d', [Sec div 60, Sec mod 60, Cs div 10]);
  ZTextL(D, FText, Text, 30, 22, 47, FPal.Text, True);

  if FVideoRecorder <> nil then
    begin
      if FVideoRecorder.AudioCaptured then AudioTag := '系统声音 已捕获'
      else if not FVideoRecorder.Options.AudioEnabled then AudioTag := '无音频'
      else if Pos('unavailable', LowerCase(FVideoRecorder.AudioStatus)) > 0 then
        AudioTag := '声音不可用'
      else
        AudioTag := '声音同步中';
      Text := Format('%s · %s · %d fps · %d×%d · %d 帧 · %s', [
        SnapVideoCodecLabel(FVideoRecorder.Options.Codec),
        Copy(UpperCase(SnapVideoContainerExt(FVideoRecorder.Options.Container)), 2, 8),
        FVideoRecorder.Options.FPS, FVideoRecorder.OutWidth, FVideoRecorder.OutHeight,
        FVideoRecorder.FrameCount, AudioTag]);
    end
  else if FRecorder <> nil then
    begin
      Opt := FRecorder.Options;
      Text := Format('%d fps · %d 色 · %d×%d · 已录 %d 帧', [Opt.FPS, Opt.Colors,
        FRecorder.Rect.Right - FRecorder.Rect.Left,
        FRecorder.Rect.Bottom - FRecorder.Rect.Top, FRecorder.FrameCount]);
    end
  else
      Text := '';
  ZTextC(D, FText, Text, 11.5, 150, 58, W - 184, 24, FPal.TextMuted);

  // elapsed / max-seconds progress bar
  if FVideoRecorder <> nil then
    begin
      if FVideoRecorder.Options.MaxSeconds > 0 then
        begin
          BarW := W - 44;
          ProgW := BarW * EnsureRange(E / (FVideoRecorder.Options.MaxSeconds * 1000.0), 0, 1);
          ZFillRR(D, 22, 86, BarW, 5, 2.5, FPal.SurfaceAlt);
          if ProgW > 1 then
            begin
              if ProgW < 6 then ProgW := 6;
              ZFillRRGradH(D, 22, 86, ProgW, 5, 2.5, FPal.Accent, FPal.Accent2);
            end;
          ZTextL(D, FText, Format('最长 %d 秒后自动停止 · 按 Esc 取消', [FVideoRecorder.Options.MaxSeconds]),
            10.5, 22, 94, FPal.TextFaint);
        end;
    end
  else if (FRecorder <> nil) and (FRecorder.Options.MaxSeconds > 0) then
    begin
      BarW := W - 44;
      ProgW := BarW * EnsureRange(E / (FRecorder.Options.MaxSeconds * 1000.0), 0, 1);
      ZFillRR(D, 22, 86, BarW, 5, 2.5, FPal.SurfaceAlt);
      if ProgW > 1 then
        begin
          if ProgW < 6 then ProgW := 6;
          ZFillRRGradH(D, 22, 86, ProgW, 5, 2.5, FPal.Danger, FPal.Violet);
        end;
      ZTextL(D, FText, Format('最长 %d 秒后自动停止 · 按 Esc 取消', [FRecorder.Options.MaxSeconds]),
        10.5, 22, 94, FPal.TextFaint);
    end;

  // buttons (bottom-right)
  FStopRect := Types.Rect(W - 18 - C_BTN_STOP_W, H - 46, W - 18, H - 14);
  FCancelRect := Types.Rect(FStopRect.Left - 10 - C_BTN_CANCEL_W, H - 46,
    FStopRect.Left - 10, H - 14);

  if FHoverStop then Col := ZColMix(LP.Danger, DEColor(1, 1, 1, 1), 0.10) else Col := LP.Danger;
  Col2 := ZColMix(LP.Danger, LP.Violet, 0.28);
  if FFinishing then
    begin
      Col := ZColA(Col, 0.50);
      Col2 := ZColA(Col2, 0.50);
    end;
  ZFillRRGradH(D, FStopRect.Left, FStopRect.Top, C_BTN_STOP_W, 32, 10, Col, Col2);
  ZTextC(D, FText, StopCap, 12.5, FStopRect.Left, FStopRect.Top, C_BTN_STOP_W, 32,
    DEColor(1, 1, 1, 1), True);

  if FHoverCancel then BgBtn := FPal.Hover else BgBtn := FPal.SurfaceAlt;
  ZFillRR(D, FCancelRect.Left, FCancelRect.Top, C_BTN_CANCEL_W, 32, 10, BgBtn);
  ZStrokeRR(D, FCancelRect.Left + 0.5, FCancelRect.Top + 0.5, C_BTN_CANCEL_W - 1, 31,
    10, FPal.BorderStrong, 1);
  ZTextC(D, FText, CancelCap, 11.5, FCancelRect.Left, FCancelRect.Top,
    C_BTN_CANCEL_W, 32, FPal.Text, True);
end;

procedure TZSnapRecForm.UpdateHover(X, Y: Integer);
begin
  FHoverStop := (X >= FStopRect.Left) and (X < FStopRect.Right) and
    (Y >= FStopRect.Top) and (Y < FStopRect.Bottom);
  FHoverCancel := (X >= FCancelRect.Left) and (X < FCancelRect.Right) and
    (Y >= FCancelRect.Top) and (Y < FCancelRect.Bottom);
end;

procedure TZSnapRecForm.RecTimerTimer(Sender: TObject);
var
  MaxSec: Integer;
begin
  if FFinishing then Exit;
  if (FRecorder = nil) and (FVideoRecorder = nil) then Exit;
  if FVideoRecorder <> nil then
    begin
      MaxSec := FVideoRecorder.Options.MaxSeconds;
      if (MaxSec > 0) and (FVideoRecorder.ElapsedMs >= Int64(MaxSec) * 1000) then
        begin
          StopRecording;
          Exit;
        end;
      // wall-clock catch-up happens inside CaptureNext
      if not FVideoRecorder.CaptureNext then
        begin
          ErrorText := FVideoRecorder.LastError;
          if ErrorText = '' then ErrorText := '捕获失败';
          FVideoRecorder.Cancel;
          FFinishing := True;
          RecTimer.Enabled := False;
          Close;
          Exit;
        end;
      Repaint;
      Exit;
    end;
  if FRecorder.ElapsedMs >= Int64(FRecorder.Options.MaxSeconds) * 1000 then
    begin
      StopRecording;
      Exit;
    end;
  if not FRecorder.CaptureNext then
    begin
      ErrorText := FRecorder.LastError;
      if ErrorText = '' then ErrorText := '捕获失败';
      FRecorder.Cancel;
      FFinishing := True;
      RecTimer.Enabled := False;
      Close;
      Exit;
    end;
  Repaint;
end;

procedure TZSnapRecForm.StopRecording;
begin
  if FFinishing then Exit;
  FFinishing := True;
  RecTimer.Enabled := False;
  if FVideoRecorder <> nil then
    begin
      FStatusText := '正在封装 ' + Copy(UpperCase(SnapVideoContainerExt(FVideoRecorder.Options.Container)), 2, 8) + '…';
      Repaint;
      if FVideoRecorder.Finish then
        begin
          WasSaved := True;
          SavedFile := FVideoRecorder.OutFile;
          SavedFrames := FVideoRecorder.FrameCount;
          SavedBackend := FVideoRecorder.BackendUsed;
          SavedAudioStatus := FVideoRecorder.AudioStatus;
          SavedIsVideo := True;
        end
      else
          ErrorText := FVideoRecorder.LastError;
      Close;
      Exit;
    end;
  FStatusText := '正在写入 GIF…';
  if FRecorder <> nil then
    begin
      if FRecorder.Finish then
        begin
          WasSaved := True;
          SavedFile := FRecorder.OutFile;
          SavedFrames := FRecorder.FrameCount;
          SavedBackend := FRecorder.BackendUsed;
        end
      else
          ErrorText := FRecorder.LastError;
    end
  else
      ErrorText := '录制器未初始化';
  Close;
end;

procedure TZSnapRecForm.CancelRecording;
begin
  if FFinishing then Exit;
  FFinishing := True;
  RecTimer.Enabled := False;
  if FVideoRecorder <> nil then FVideoRecorder.Cancel
  else if FRecorder <> nil then FRecorder.Cancel;
  WasSaved := False;
  Close;
end;

procedure TZSnapRecForm.FormKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
begin
  case Key of
    VK_ESCAPE:
      begin
        CancelRecording;
        Key := 0;
      end;
    VK_RETURN, VK_SPACE:
      begin
        if FFinishing then
          begin
            Key := 0;
            Exit;
          end;
        StopRecording;
        Key := 0;
      end;
  end;
end;

procedure TZSnapRecForm.SurfaceMouseMove(Sender: TObject; Shift: TShiftState;
  X, Y: Integer);
begin
  UpdateHover(X, Y);
  Repaint;
end;

procedure TZSnapRecForm.SurfaceMouseDown(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
begin
  if Button <> mbLeft then Exit;
  UpdateHover(X, Y);
  if FHoverStop then
    begin
      if not FFinishing then StopRecording;
    end
  else if FHoverCancel then
    begin
      if not FFinishing then CancelRecording;
    end;
end;

end.