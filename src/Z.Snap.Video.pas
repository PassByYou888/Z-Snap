unit Z.Snap.Video;

{
  Z-Snap video recording engine (MP4 / MKV, H.264 / H.265) with synchronized
  system-sound capture.

  Video : frames come from the same DXGI Desktop Duplication / GDI capture
          path used by the GIF recorder, and are encoded on the fly by the
          bundled pure Pascal Z-MediaKit (Z.h264 / Z.h265 encoders) into an
          MP4 or MKV container.
  Audio : system playback is captured through MiniAudio's WASAPI loopback
          device (ma_device_type_loopback), resampled to float32 stereo by
          the MiniAudio device layer, and encoded on the fly as AAC-LC.
          Recording never blocks video if the host has no audio endpoint:
          the video is still written and AudioStatus explains why it is mute.
  Sync  : video frame slots follow the wall clock. When a UI stall skips a
          nominal frame interval, the last frame is repeated so the video
          track keeps the same duration as the loopback audio track.

  All encoding and muxing is in-process pure Pascal (no FFmpeg, no DLLs).
}

{$IFDEF FPC}{$MODE DELPHI}{$H+}{$ENDIF}

interface

uses
  Windows, SysUtils, Classes, SyncObjs, Math,
  Z.Core, Z.MemoryRaster, Z.Snap.Types, Z.Snap.Anim, Z.Snap.Core,
  Z.MediaKit.Container.Types, Z.MediaKit.Container.Encode,
  Z.MiniAudio.Types, Z.MiniAudio.Device;

type
  TSnapVideoOptions = record
    Codec: TSnapVideoCodec;
    Container: TSnapVideoContainer;
    FPS: Integer;              // 1..30
    MaxSeconds: Integer;       // 1..600
    BitrateKbps: Integer;      // 500..40000
    AudioBitrateKbps: Integer; // AAC bitrate, default 192
    AudioEnabled: Boolean;     // request system-sound loopback capture
    Backend: TSnapAnimBackend;
  end;

  { WASAPI loopback capture through MiniAudio. The device callback runs on
    MiniAudio's worker thread and appends float32 stereo frames to a
    thread-safe buffer; the recorder drains it on the UI thread. }
  TSnapSystemAudioCapture = class
  private
    FContext: TmaContext;
    FDevice: TmaDevice;
    FLock: TCriticalSection;
    FBuffer: array of Single;
    FCount: Integer;
    FError: string;
    FActive: Boolean;
    FOverflowed: Boolean;
    procedure OnData(AInput: Pointer; AFrames: Cardinal);
  public
    constructor Create;
    destructor Destroy; override;
    function Start: Boolean;
    procedure Stop;
    function Drain(out AData: TmaSingleArray; out AFrames: Integer): Boolean;
    property Active: Boolean read FActive;
    property Error: string read FError;
    property Overflowed: Boolean read FOverflowed;
  end;

  TSnapVideoRecorder = class
  private
    FRect: Windows.TRect;
    FOptions: TSnapVideoOptions;
    FOutFile: string;
    FDX: TSnapDXDuplicator;
    FUseDX: Boolean;
    FBackendUsed: TSnapAnimBackendUsed;
    FEncoder: TContainerEncoder;
    FAudio: TSnapSystemAudioCapture;
    FAudioOpened: Boolean;
    FAudioCaptured: Boolean;
    FAudioStatus: string;
    FLastFrame: TMRaster;
    FFrameCount: Integer;
    FOutW, FOutH: Integer;
    FStartTick: QWord;
    FElapsedMs: Int64;
    FLastCaptureMs: Integer;
    FLastError: string;
    FStarted: Boolean;
    FFinished: Boolean;
    FFramePumpError: Boolean;
    function Grab(out R: TMRaster; out Err: string): Boolean;
    procedure UseGDIFallback;
    function FeedAudio: Boolean;
    function SubmitFrame(R: TMRaster; NowTick: QWord): Boolean;
  public
    constructor Create(const ARect: Windows.TRect; const AOptions: TSnapVideoOptions;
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
    property OutWidth: Integer read FOutW;
    property OutHeight: Integer read FOutH;
    property AudioStatus: string read FAudioStatus;
    property AudioCaptured: Boolean read FAudioCaptured;
    property LastCaptureMs: Integer read FLastCaptureMs;
    property LastError: string read FLastError;
    property Options: TSnapVideoOptions read FOptions;
    property Rect: Windows.TRect read FRect;
  end;

function SnapVideoDefaultOptions: TSnapVideoOptions;
function SnapVideoFitDimensions(AW, AH: Integer; ACodec: TSnapVideoCodec;
  out AOutW, AOutH: Integer): Boolean;
function SnapVideoQParamForBitrate(AKbps, AW, AH, AFPS: Integer): Integer;

implementation

const
  C_SNAP_AUDIO_RATE = 48000;
  C_SNAP_AUDIO_CHANNELS = 2;
  C_SNAP_AUDIO_MAX_FRAMES = 60 * 60 * C_SNAP_AUDIO_RATE; // 60 min safety cap
  C_SNAP_VIDEO_MAX_CATCHUP = 12;

procedure SnapLoopbackDataProc(aUserData: Pointer; aOutput, aInput: Pointer;
  aFrameCount: ma_uint32);
begin
  if aUserData <> nil then
    TSnapSystemAudioCapture(aUserData).OnData(aInput, aFrameCount);
end;

function SnapVideoDefaultOptions: TSnapVideoOptions;
begin
  Result.Codec := vcH264;
  Result.Container := vctMP4;
  Result.FPS := 15;
  Result.MaxSeconds := 30;
  Result.BitrateKbps := 5000;
  Result.AudioBitrateKbps := 192;
  Result.AudioEnabled := True;
  Result.Backend := sabAuto;
end;

function SnapVideoFitDimensions(AW, AH: Integer; ACodec: TSnapVideoCodec;
  out AOutW, AOutH: Integer): Boolean;
begin
  if ACodec = vcH265 then
    begin
      AOutW := (AW div 16) * 16;
      AOutH := (AH div 16) * 16;
    end
  else
    begin
      AOutW := (AW div 2) * 2;
      AOutH := (AH div 2) * 2;
    end;
  Result := (AOutW >= 16) and (AOutH >= 16);
end;

function SnapVideoQParamForBitrate(AKbps, AW, AH, AFPS: Integer): Integer;
var
  Bpp, RefBpp, Q: Double;
begin
  if AKbps < 200 then AKbps := 200;
  if AW < 16 then AW := 16;
  if AH < 16 then AH := 16;
  if AFPS < 1 then AFPS := 1;
  { Normalise bits-per-pixel-per-frame against a 5 Mbps / 720p15 reference
    (0.36 bpp -> QP 26).  Lower bitrate raises QP; higher lowers it. }
  Bpp := (AKbps * 1000.0) / (AW * AH * AFPS);
  RefBpp := 0.36;
  Q := 26.0 - 6.0 * (Ln(Max(0.01, Bpp) / RefBpp) / Ln(2.0));
  Result := EnsureRange(Round(Q), 14, 44);
end;

{ ============================================================ audio capture }

constructor TSnapSystemAudioCapture.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FCount := 0;
  FActive := False;
end;

destructor TSnapSystemAudioCapture.Destroy;
begin
  Stop;
  FreeAndNil(FLock);
  inherited Destroy;
end;

function TSnapSystemAudioCapture.Start: Boolean;
var
  CtxCfg: ma_context_config;
  Cfg: ma_device_config;
  R: ma_result;
begin
  Result := False;
  FError := '';
  FOverflowed := False;
  if FActive then Exit(True);
  CtxCfg := ma_context_config_init;
  R := ma_context_init(CtxCfg, FContext);
  if (R <> MA_SUCCESS) or (FContext = nil) then
    begin
      FError := Format('MiniAudio context init failed (%d)', [Integer(R)]);
      Exit;
    end;
  Cfg := ma_device_config_init(ma_device_type_loopback);
  Cfg.SampleRate := C_SNAP_AUDIO_RATE;
  Cfg.PeriodSizeInMilliseconds := 10;
  Cfg.Capture.Format := ma_format_f32;
  Cfg.Capture.Channels := C_SNAP_AUDIO_CHANNELS;
  Cfg.DataProc := @SnapLoopbackDataProc;
  Cfg.UserData := Pointer(Self);
  R := ma_device_init(FContext, Cfg, FDevice);
  if (R <> MA_SUCCESS) or (FDevice = nil) then
    begin
      FError := Format('MiniAudio loopback device open failed (%d)', [Integer(R)]);
      ma_context_uninit(FContext);
      Exit;
    end;
  { The Null backend always opens; only real WASAPI loopback produces the
    system mix. Reject Null so callers never write a silent "success". }
  if not SameText(FDevice.BackendName, 'WASAPI') then
    begin
      FError := 'WASAPI loopback unavailable (no active audio output device)';
      ma_device_uninit(FDevice);
      ma_context_uninit(FContext);
      Exit;
    end;
  R := ma_device_start(FDevice);
  if R <> MA_SUCCESS then
    begin
      FError := Format('MiniAudio loopback start failed (%d)', [Integer(R)]);
      ma_device_uninit(FDevice);
      ma_context_uninit(FContext);
      Exit;
    end;
  FActive := True;
  Result := True;
end;

procedure TSnapSystemAudioCapture.Stop;
begin
  FActive := False;
  if FDevice <> nil then
    ma_device_uninit(FDevice);
  if FContext <> nil then
    ma_context_uninit(FContext);
end;

procedure TSnapSystemAudioCapture.OnData(AInput: Pointer; AFrames: Cardinal);
var
  Src: PSingle;
  AddSamples, OldCap, NewCap, I: Integer;
begin
  if not FActive then Exit;
  AddSamples := Integer(AFrames) * C_SNAP_AUDIO_CHANNELS;
  if AddSamples <= 0 then Exit;
  FLock.Acquire;
  try
    if FCount + AddSamples > C_SNAP_AUDIO_MAX_FRAMES * C_SNAP_AUDIO_CHANNELS then
      begin
        FOverflowed := True;
        Exit;
      end;
    if FCount + AddSamples > Length(FBuffer) then
      begin
        OldCap := Length(FBuffer);
        NewCap := OldCap;
        if NewCap < 4096 then NewCap := 4096;
        while NewCap < FCount + AddSamples do NewCap := NewCap * 2;
        SetLength(FBuffer, NewCap);
      end;
    if AInput <> nil then
      begin
        Src := PSingle(AInput);
        for I := 0 to AddSamples - 1 do
          FBuffer[FCount + I] := Src[I];
      end
    else
      for I := 0 to AddSamples - 1 do
        FBuffer[FCount + I] := 0;
    Inc(FCount, AddSamples);
  finally
    FLock.Release;
  end;
end;

function TSnapSystemAudioCapture.Drain(out AData: TmaSingleArray;
  out AFrames: Integer): Boolean;
begin
  AData := nil;
  AFrames := 0;
  FLock.Acquire;
  try
    if FCount > 0 then
      begin
        SetLength(AData, FCount);
        Move(FBuffer[0], AData[0], NativeUInt(FCount) * SizeOf(Single));
        AFrames := FCount div C_SNAP_AUDIO_CHANNELS;
      end;
    FCount := 0;
  finally
    FLock.Release;
  end;
  Result := AFrames > 0;
end;

{ ============================================================ video recorder }

constructor TSnapVideoRecorder.Create(const ARect: Windows.TRect;
  const AOptions: TSnapVideoOptions; const AOutFile: string);
begin
  inherited Create;
  FRect := ARect;
  FOptions := AOptions;
  FOptions.FPS := EnsureRange(FOptions.FPS, 1, 30);
  FOptions.MaxSeconds := EnsureRange(FOptions.MaxSeconds, 1, 600);
  FOptions.BitrateKbps := EnsureRange(FOptions.BitrateKbps, 500, 40000);
  if FOptions.AudioBitrateKbps <= 0 then FOptions.AudioBitrateKbps := 192;
  FOutFile := AOutFile;
  FBackendUsed := sabuNone;
end;

destructor TSnapVideoRecorder.Destroy;
begin
  if not FFinished then Cancel;
  FreeAndNil(FEncoder);
  FreeAndNil(FAudio);
  FreeAndNil(FLastFrame);
  FreeAndNil(FDX);
  inherited Destroy;
end;

procedure TSnapVideoRecorder.UseGDIFallback;
begin
  FUseDX := False;
  FBackendUsed := sabuGDI;
  FreeAndNil(FDX);
end;

function TSnapVideoRecorder.Start: Boolean;
var
  Dir: string;
  Fmt: TContainerFormat;
  V: TContainerVideoEncodeSettings;
  A: TContainerAudioEncodeSettings;
  Q: Integer;
begin
  Result := False;
  FLastError := '';
  FAudioStatus := '';
  FAudioCaptured := False;
  FAudioOpened := False;
  FFramePumpError := False;
  if FStarted then Exit(False);
  if (FRect.Right <= FRect.Left) or (FRect.Bottom <= FRect.Top) then
    begin
      FLastError := 'capture region is empty';
      Exit;
    end;
  if not SnapVideoFitDimensions(FRect.Right - FRect.Left, FRect.Bottom - FRect.Top,
    FOptions.Codec, FOutW, FOutH) then
    begin
      FLastError := 'capture region is too small for the selected video codec (minimum 16x16)';
      Exit;
    end;
  Dir := ExtractFileDir(FOutFile);
  if Dir <> '' then SnapEnsureDir(Dir);
  if FileExists(FOutFile) then DeleteFile(FOutFile);

  if FOptions.Container = vctMKV then Fmt := cfMKV else Fmt := cfMP4;
  try
    FEncoder := TContainerEncoder.Create(Fmt, FOutFile);
  except
    on E: Exception do
      begin
        FLastError := 'video encoder create failed: ' + E.Message;
        FreeAndNil(FEncoder);
        Exit;
      end;
  end;

  { Audio must be opened before the first video frame. }
  if FOptions.AudioEnabled then
    begin
      FAudio := TSnapSystemAudioCapture.Create;
      if FAudio.Start then
        begin
          A := DefaultContainerAudioEncodeSettings(ckAAC, C_SNAP_AUDIO_RATE,
            C_SNAP_AUDIO_CHANNELS, FOptions.AudioBitrateKbps);
          if FEncoder.OpenAudio(A) then
            begin
              FAudioOpened := True;
              FAudioStatus := 'on';
            end
          else
            begin
              FAudioStatus := 'unavailable: ' + FEncoder.LastError;
              FAudio.Stop;
            end;
        end
      else
        FAudioStatus := 'unavailable: ' + FAudio.Error;
    end
  else
    FAudioStatus := 'off';

  if FOptions.Codec = vcH265 then
    V := DefaultContainerVideoEncodeSettings(ckH265)
  else
    V := DefaultContainerVideoEncodeSettings(ckH264);
  V.Width := FOutW;
  V.Height := FOutH;
  V.FPSNum := FOptions.FPS;
  V.FPSDen := 1;
  Q := SnapVideoQParamForBitrate(FOptions.BitrateKbps, FOutW, FOutH, FOptions.FPS);
  V.QParam := Q;
  if FOptions.Codec = vcH264 then
    begin
      V.Gop := Max(1, FOptions.FPS * 2);
      V.ABRBitrate := 0; // total frame count is unknown while recording
      V.TotalFrames := 0;
    end;
  if not FEncoder.OpenVideo(V) then
    begin
      FLastError := 'video encoder init failed: ' + FEncoder.LastError;
      if FAudio <> nil then FAudio.Stop;
      FreeAndNil(FEncoder);
      Exit;
    end;

  FUseDX := False;
  FBackendUsed := sabuNone;
  if FOptions.Backend = sabGDI then
    FBackendUsed := sabuGDI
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
              FLastError := 'DXGI Desktop Duplication unavailable: ' + FLastError;
              if FAudio <> nil then FAudio.Stop;
              FreeAndNil(FEncoder);
              Exit;
            end;
          FBackendUsed := sabuGDI;
          FLastError := '';
        end;
    end;

  FStartTick := GetTickCount64;
    FElapsedMs := 0;
  FLastCaptureMs := 0;
  FFrameCount := 0;
  FLastFrame := nil;
  FStarted := True;
  FFinished := False;
  Result := True;
end;

function TSnapVideoRecorder.Grab(out R: TMRaster; out Err: string): Boolean;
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

function TSnapVideoRecorder.FeedAudio: Boolean;
var
  Pcm: TmaSingleArray;
  Frames: Integer;
begin
  Result := True;
  if (not FAudioOpened) or (FAudio = nil) or (FEncoder = nil) then Exit;
  while FAudio.Drain(Pcm, Frames) do
    begin
      if Frames > 0 then
        if not FEncoder.AddAudioPcm(@Pcm[0], Frames) then
          begin
            FLastError := 'audio encode submit failed: ' + FEncoder.LastError;
            Result := False;
            Exit;
          end;
    end;
end;

function TSnapVideoRecorder.SubmitFrame(R: TMRaster; NowTick: QWord): Boolean;
var
  FrameMs, Desired, I: Integer;
begin
  Result := False;
  FrameMs := Max(1, Round(1000.0 / FOptions.FPS));
  Desired := Integer((NowTick - FStartTick) div QWord(FrameMs)) + 1;
  if Desired < FFrameCount + 1 then Desired := FFrameCount + 1;
  if Desired > FFrameCount + C_SNAP_VIDEO_MAX_CATCHUP + 1 then
    Desired := FFrameCount + C_SNAP_VIDEO_MAX_CATCHUP + 1;
  { Repeat the held frame for any missed nominal slots, keeping video time
    aligned with the continuous loopback audio clock. }
  while (FLastFrame <> nil) and (FFrameCount < Desired - 1) do
    begin
      if not FEncoder.AddVideoFrame(FLastFrame) then
        begin
          FLastError := 'video frame submit failed: ' + FEncoder.LastError;
          Exit;
        end;
      Inc(FFrameCount);
    end;
  if not FEncoder.AddVideoFrame(R) then
    begin
      FLastError := 'video frame submit failed: ' + FEncoder.LastError;
      Exit;
    end;
  Inc(FFrameCount);
  FreeAndNil(FLastFrame);
  FLastFrame := R;
  Result := True;
end;

function TSnapVideoRecorder.CaptureNext: Boolean;
var
  T0, Now: QWord;
  R: TMRaster;
  Err: string;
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
  if not FeedAudio then
    begin
      R.Free;
      Exit;
    end;
  Now := GetTickCount64;
  try
    if not SubmitFrame(R, Now) then
      begin
        R.Free;
        Exit;
      end;
  except
    on E: Exception do
      begin
        FLastError := 'video encode failed: ' + E.Message;
        R.Free;
        Exit;
      end;
  end;
  if not FEncoder.Pump then
    begin
      FLastError := 'video mux pump failed: ' + FEncoder.LastError;
      FFramePumpError := True;
      Exit;
    end;
  FLastCaptureMs := Integer(GetTickCount64 - T0);
  Result := True;
end;

function TSnapVideoRecorder.Finish: Boolean;
var
  Pcm: TmaSingleArray;
  Frames: Integer;
begin
  Result := False;
  if (not FStarted) or FFinished then Exit;
  FElapsedMs := Int64(GetTickCount64 - FStartTick);
  FFinished := True;
  FStarted := False;

  if (FAudio <> nil) and FAudio.Active then
    FAudio.Stop;
  if FAudioOpened and (FEncoder <> nil) then
    begin
      { One last drain after stopping the worker thread. }
      if FAudio.Drain(Pcm, Frames) and (Frames > 0) then
        FEncoder.AddAudioPcm(@Pcm[0], Frames);
      FAudioCaptured := True;
    end;

  if FFrameCount <= 0 then
    begin
      FLastError := 'no frames captured';
      if FileExists(FOutFile) then DeleteFile(FOutFile);
      Exit;
    end;
  if FLastError <> '' then
    begin
      if FileExists(FOutFile) then DeleteFile(FOutFile);
      Exit;
    end;
  try
    if not FEncoder.Finish then
      begin
        FLastError := 'video finalize failed: ' + FEncoder.LastError;
        if FileExists(FOutFile) then DeleteFile(FOutFile);
        Exit;
      end;
  except
    on E: Exception do
      begin
        FLastError := 'video finalize failed: ' + E.Message;
        if FileExists(FOutFile) then DeleteFile(FOutFile);
        Exit;
      end;
  end;
  FreeAndNil(FLastFrame);
  Result := FileExists(FOutFile);
  if not Result then FLastError := 'video file was not created';
end;

procedure TSnapVideoRecorder.Cancel;
begin
  FreeAndNil(FLastFrame);
  if FAudio <> nil then FAudio.Stop;
  FStarted := False;
  FFinished := True;
  FreeAndNil(FEncoder);
  if (FOutFile <> '') and FileExists(FOutFile) then
    DeleteFile(FOutFile);
end;

function TSnapVideoRecorder.ElapsedMs: Int64;
begin
  if FStarted then
    Result := Int64(GetTickCount64 - FStartTick)
  else
    Result := FElapsedMs;
end;

end.
