{
  Z-Snap video editing engine (pure Z stack / Pascal)
  - Probes Z-Snap MP4/MKV recordings
  - Trims by time, rotates, scales, changes codec/container/bitrate
  - Streams H.264/H.265 frames through the pure Pascal decoders and
    re-encodes them with Z.MediaKit.Container.Encode
  - Preserves AAC system-audio audio track (trimmed with the video)
}

unit Z.Snap.VideoEdit;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Math,
  Z.Core, Z.MemoryRaster,
  Z.Snap.Types, Z.Snap.Video;

type
  TSnapVideoInfo = record
    Width: Integer;
    Height: Integer;
    FPS: Integer;
    DurationMs: Integer;
    SampleCount: Integer;
    HasAudio: Boolean;
    VideoCodec: TSnapVideoCodec;
    AudioCodecName: string;
  end;

  TSnapVideoEditOptions = record
    TrimStartMs: Integer;
    TrimEndMs: Integer;      // <= TrimStartMs means to end
    Rotation: Integer;       // 0 / 90 / 180 / 270 clockwise
    Width: Integer;          // 0 = natural size after rotation
    Height: Integer;         // 0 = natural size after rotation
    Codec: TSnapVideoCodec;
    Container: TSnapVideoContainer;
    BitrateKbps: Integer;
    AudioEnabled: Boolean;
    OutputFile: string;
  end;

  TSnapVideoProgress = procedure(Pct: Integer; const Stage: string) of object;

function SnapVideoDefaultEditOptions(const Info: TSnapVideoInfo): TSnapVideoEditOptions;
function SnapVideoProbe(const FileName: string; out Info: TSnapVideoInfo;
  out AErr: string): Boolean;
procedure SnapVideoEditTargetSize(const Info: TSnapVideoInfo;
  ARotation, ReqW, ReqH: Integer; ACodec: TSnapVideoCodec;
  out OutW, OutH: Integer);
function SnapVideoEditExport(const InputFile: string;
  const Opt: TSnapVideoEditOptions; AProgress: TSnapVideoProgress;
  out OutFile: string; out Note: string; out AErr: string): Boolean;
function SnapVideoExtractFrame(const FileName: string; TimeMs: Integer;
  out Raster: TMRaster; out AErr: string): Boolean;
function SnapVideoMakePreview(const Src: TMRaster; ARotation, MaxW, MaxH: Integer;
  out Dst: TMRaster): Boolean;

implementation

uses
  Z.MediaKit.Container.Types, Z.MediaKit.Container.Codec,
  Z.MediaKit.Container.Base, Z.MediaKit.Container.MP4,
  Z.MediaKit.Container.MKV, Z.MediaKit.Container.FLAC,
  Z.MediaKit.Container.Encode, Z.MediaKit.Container,
  Z.h264.dec.Decoder, Z.h264.Image_LIB, Z.h264.Types,
  Z.h265.Types, Z.h265.Decoder, Z.h265.Image_LIB,
  Z.MiniAudio.Types, Z.MiniAudio.AAC;

const
  C_EDIT_AUDIO_MAX_SECONDS = 600;

function SnapVideoDefaultEditOptions(const Info: TSnapVideoInfo): TSnapVideoEditOptions;
begin
  Result.TrimStartMs := 0;
  Result.TrimEndMs := Info.DurationMs;
  Result.Rotation := 0;
  Result.Width := 0;
  Result.Height := 0;
  Result.Codec := Info.VideoCodec;
  Result.Container := vctMP4;
  Result.BitrateKbps := 5000;
  Result.AudioEnabled := Info.HasAudio;
  Result.OutputFile := '';
end;

function SnapVideoProbe(const FileName: string; out Info: TSnapVideoInfo;
  out AErr: string): Boolean;
var
  rd: TContainerReader;
  i, vIdx, aIdx, sc, fpsNum, fpsDen, delta, frameDur: Integer;
  ti, ati: TContainerTrackInfo;
  s0, s1, sl: TContainerSample;
  dur: Int64;
begin
  Result := False;
  FillChar(Info, SizeOf(Info), 0);
  AErr := '';
  if not FileExists(FileName) then
    begin
      AErr := '视频文件不存在';
      Exit;
    end;
  rd := TContainerReader.Create;
  try
    if not rd.OpenFile(FileName) then
      begin
        AErr := '打开视频失败: ' + rd.LastError;
        Exit;
      end;
    vIdx := -1;
    aIdx := -1;
    for i := 0 to rd.TrackCount - 1 do
      begin
        ti := rd.TrackInfo(i);
        if (ti.Kind = tkVideo) and (vIdx < 0) then vIdx := i
        else if (ti.Kind = tkAudio) and (aIdx < 0) then aIdx := i;
      end;
    if vIdx < 0 then
      begin
        AErr := '文件内没有视频轨道';
        Exit;
      end;
    ti := rd.TrackInfo(vIdx);
    sc := Integer(rd.SampleCount(vIdx));
    if sc <= 0 then
      begin
        AErr := '视频轨道没有可解码的样本';
        Exit;
      end;
    if not (ti.Codec in [ckH264, ckH265]) then
      begin
        AErr := '仅支持编辑 H.264 / H.265 视频';
        Exit;
      end;
    fpsNum := 15;
    fpsDen := 1;
    delta := 0;
    if (ti.Timescale > 0) and (sc > 1) then
      begin
        s0 := rd.SampleInfo(vIdx, 0);
        s1 := rd.SampleInfo(vIdx, 1);
        delta := Integer(s1.PTS - s0.PTS);
        if delta > 0 then
          begin
            fpsNum := Round(ti.Timescale / delta);
            if fpsNum < 1 then fpsNum := 1;
            if fpsNum > 120 then fpsNum := 120;
          end;
      end;
    if ti.Timescale > 0 then
      frameDur := Round(ti.Timescale / fpsNum)
    else
      frameDur := 1;
    sl := rd.SampleInfo(vIdx, sc - 1);
    if ti.Timescale > 0 then
      dur := Round((sl.PTS + frameDur) * 1000.0 / ti.Timescale)
    else
      dur := sc * 1000 div Max(1, fpsNum);

    Info.Width := ti.Width;
    Info.Height := ti.Height;
    Info.FPS := fpsNum;
    Info.SampleCount := sc;
    Info.DurationMs := Integer(Max(1, dur));
    if ti.Codec = ckH265 then Info.VideoCodec := vcH265
    else Info.VideoCodec := vcH264;
    Info.HasAudio := aIdx >= 0;
    if aIdx >= 0 then
      begin
        ati := rd.TrackInfo(aIdx);
        Info.AudioCodecName := CodecKindName(ati.Codec);
      end;
    Result := True;
  finally
    rd.Free;
  end;
end;

procedure SnapVideoEditTargetSize(const Info: TSnapVideoInfo;
  ARotation, ReqW, ReqH: Integer; ACodec: TSnapVideoCodec;
  out OutW, OutH: Integer);
var
  rot, natW, natH: Integer;
begin
  rot := ARotation mod 360;
  if rot < 0 then rot := rot + 360;
  rot := (rot div 90) * 90;
  if (rot = 90) or (rot = 270) then
    begin
      natW := Info.Height;
      natH := Info.Width;
    end
  else
    begin
      natW := Info.Width;
      natH := Info.Height;
    end;
  if ReqW > 0 then OutW := ReqW else OutW := natW;
  if ReqH > 0 then OutH := ReqH else
    begin
      if (ReqW > 0) and (natW > 0) then
        OutH := Round(ReqW * natH / natW)
      else
        OutH := natH;
    end;
  SnapVideoFitDimensions(OutW, OutH, ACodec, OutW, OutH);
end;

procedure TransformFrame(const Src: TMRaster; ARotation, OutW, OutH: Integer;
  Dst: TMRaster);
var
  rot, sw, sh, rw, rh, dx, dy, sx, sy: Integer;
  u, v, ox, oy: Double;
  c: TRasterColor;
  px, py: Integer;
begin
  sw := Src.Width;
  sh := Src.Height;
  rot := ARotation mod 360;
  if rot < 0 then rot := rot + 360;
  rot := (rot div 90) * 90;
  if (rot = 90) or (rot = 270) then
    begin
      rw := sh;
      rh := sw;
    end
  else
    begin
      rw := sw;
      rh := sh;
    end;
  Dst.SetSize(OutW, OutH, RasterColor(0, 0, 0, 255));
  for dy := 0 to OutH - 1 do
    begin
      v := (dy + 0.5) * rh / OutH;
      for dx := 0 to OutW - 1 do
        begin
          u := (dx + 0.5) * rw / OutW;
          case rot of
            90:
              begin
                ox := v;
                oy := sh - u;
              end;
            180:
              begin
                ox := sw - u;
                oy := sh - v;
              end;
            270:
              begin
                ox := sw - v;
                oy := u;
              end;
          else
            begin
              ox := u;
              oy := v;
            end;
          end;
          px := EnsureRange(Trunc(ox), 0, sw - 1);
          py := EnsureRange(Trunc(oy), 0, sh - 1);
          c := Src.Pixel[px, py];
          Dst.Pixel[dx, dy] := c;
        end;
    end;
end;

function DecodeAudioAac(const FileName: string; out Pcm: TmaSingleArray;
  out SampleRate, Channels: Integer; out AErr: string): Boolean;
var
  rd: TContainerReader;
  i, idx, sc, hdrLen: Integer;
  ti: TContainerTrackInfo;
  data: PByte;
  dataSize: Int64;
  raw: TByteBuffer;
  bytes: TBytes;
  hdr: array[0..6] of Byte;
  info: TmaAacStreamInfo;
  err: string;
begin
  Result := False;
  Pcm := nil;
  SampleRate := 0;
  Channels := 0;
  AErr := '';
  rd := TContainerReader.Create;
  try
    if not rd.OpenFile(FileName) then
      begin
        AErr := '打开音频所在容器失败: ' + rd.LastError;
        Exit;
      end;
    idx := -1;
    for i := 0 to rd.TrackCount - 1 do
      begin
        ti := rd.TrackInfo(i);
        if (ti.Kind = tkAudio) and (ti.Codec = ckAAC) then
          begin
            idx := i;
            Break;
          end;
      end;
    if idx < 0 then
      begin
        AErr := '没有可解码的 AAC 音轨';
        Exit;
      end;
    ti := rd.TrackInfo(idx);
    sc := Integer(rd.SampleCount(idx));
    if sc <= 0 then
      begin
        AErr := 'AAC 音轨没有样本';
        Exit;
      end;
    raw := TByteBuffer.Create;
    try
      for i := 0 to sc - 1 do
        begin
          if not rd.ReadSample(idx, i, data, dataSize) then
            begin
              AErr := '读取 AAC 样本失败: ' + rd.LastError;
              Exit;
            end;
          if dataSize <= 0 then Continue;
          hdrLen := ma_aac_write_adts_header(ti.SampleRate, ti.Channels,
            Integer(dataSize), @hdr[0]);
          if hdrLen <> 7 then
            begin
              AErr := 'AAC ADTS 头构建失败';
              Exit;
            end;
          raw.AddRaw(hdr[0], 7);
          raw.AddMemory(data, dataSize);
        end;
      bytes := raw.ToBytes;
    finally
      raw.Free;
    end;
    if Length(bytes) = 0 then
      begin
        AErr := 'AAC 数据为空';
        Exit;
      end;
    if not ma_aac_decode_stream(@bytes[0], Length(bytes), info, Pcm, err) then
      begin
        AErr := 'AAC 解码失败: ' + err;
        Exit;
      end;
    if (info.SampleRate <= 0) or (info.Channels <= 0) or (Length(Pcm) = 0) then
      begin
        AErr := 'AAC 解码器没有输出 PCM';
        Exit;
      end;
    SampleRate := info.SampleRate;
    Channels := info.Channels;
    Result := True;
  finally
    rd.Free;
  end;
end;

function SnapVideoEditExport(const InputFile: string;
  const Opt: TSnapVideoEditOptions; AProgress: TSnapVideoProgress;
  out OutFile: string; out Note: string; out AErr: string): Boolean;
var
  rd: TContainerReader;
  enc: TContainerEncoder;
  fmt: TContainerFormat;
  vCodec: TCodecKind;
  vIdx, aIdx, i, sc, firstIdx, lastIdx, selCount, nalLen, fpsNum, fpsDen: Integer;
  ti, ai: TContainerTrackInfo;
  sample: TContainerSample;
  data: PByte;
  dataSize: Int64;
  au: TByteBuffer;
  h264Dec: TH264Decoder;
  h265Dec: TH265Decoder;
  img264: Z.h264.Image_LIB.TPlanarImage;
  img265: Z.h265.Types.TPlanarImage;
  srcRaster, frameRaster: TMRaster;
  vSettings: TContainerVideoEncodeSettings;
  aSettings: TContainerAudioEncodeSettings;
  pcm, slice: TmaSingleArray;
  aRate, aCh, aFrames, aStart, aEnd, aCount, j: Integer;
  outW, outH, outFps, q: Integer;
  tMs, startMs, endMs: Int64;
  audioLoaded, audioNoteUsed: Boolean;
  aErrLocal: string;
  info: TSnapVideoInfo;
  probeErr: string;

  procedure Report(Pct: Integer; const Stage: string);
  begin
    if Assigned(AProgress) then
      AProgress(EnsureRange(Pct, 0, 100), Stage);
  end;

begin
  Result := False;
  OutFile := Opt.OutputFile;
  Note := '';
  AErr := '';
  enc := nil;
  h264Dec := nil;
  h265Dec := nil;
  rd := nil;

  startMs := Max(0, Opt.TrimStartMs);
  endMs := Opt.TrimEndMs;
  if endMs <= startMs then endMs := MaxInt;
  if not SnapVideoProbe(InputFile, info, probeErr) then
    begin
      AErr := probeErr;
      Exit;
    end;
  if (endMs = MaxInt) or (endMs > info.DurationMs) then endMs := info.DurationMs;
  if endMs <= startMs then
    begin
      AErr := '裁剪区间无效（结束时间必须大于开始时间）';
      Exit;
    end;
  if Opt.OutputFile = '' then
    begin
      AErr := '未指定输出文件';
      Exit;
    end;

  fmt := cfMP4;
  if Opt.Container = vctMKV then fmt := cfMKV;
  if Opt.Codec = vcH265 then vCodec := ckH265 else vCodec := ckH264;

  outW := 0;
  outH := 0;
  SnapVideoEditTargetSize(info, Opt.Rotation, Opt.Width, Opt.Height, Opt.Codec,
    outW, outH);
  if (outW <= 0) or (outH <= 0) then
    begin
      AErr := '输出分辨率无效';
      Exit;
    end;
  outFps := EnsureRange(info.FPS, 1, 60);

  Report(2, '打开输入视频…');
  rd := TContainerReader.Create;
  try
    if not rd.OpenFile(InputFile) then
      begin
        AErr := '打开视频失败: ' + rd.LastError;
        Exit;
      end;
    vIdx := -1;
    aIdx := -1;
    for i := 0 to rd.TrackCount - 1 do
      begin
        ti := rd.TrackInfo(i);
        if (ti.Kind = tkVideo) and (vIdx < 0) then vIdx := i
        else if (ti.Kind = tkAudio) and (aIdx < 0) then aIdx := i;
      end;
    if vIdx < 0 then
      begin
        AErr := '输入文件没有视频轨道';
        Exit;
      end;
    ti := rd.TrackInfo(vIdx);
    if not (ti.Codec in [ckH264, ckH265]) then
      begin
        AErr := '仅支持 H.264 / H.265 输入';
        Exit;
      end;
    sc := Integer(rd.SampleCount(vIdx));
    if sc <= 0 then
      begin
        AErr := '视频轨道没有样本';
        Exit;
      end;

    fpsNum := outFps;
    fpsDen := 1;
    if (ti.Timescale > 0) and (sc > 1) then
      begin
        tMs := Integer(rd.SampleInfo(vIdx, 1).PTS - rd.SampleInfo(vIdx, 0).PTS);
        if tMs > 0 then
          begin
            fpsNum := Round(ti.Timescale / tMs);
            if (fpsNum < 1) or (fpsNum > 120) then fpsNum := outFps;
          end;
      end;

    firstIdx := 0;
    lastIdx := sc - 1;
    for i := 0 to sc - 1 do
      begin
        tMs := Round(rd.SampleInfo(vIdx, i).PTS * 1000.0 / Max(1, ti.Timescale));
        if tMs >= startMs then
          begin
            firstIdx := i;
            Break;
          end;
      end;
    for i := firstIdx to sc - 1 do
      begin
        tMs := Round(rd.SampleInfo(vIdx, i).PTS * 1000.0 / Max(1, ti.Timescale));
        if tMs >= endMs then
          begin
            lastIdx := i - 1;
            Break;
          end;
      end;
    if lastIdx < firstIdx then
      begin
        AErr := '裁剪区间内没有视频帧';
        Exit;
      end;
    selCount := lastIdx - firstIdx + 1;

    enc := TContainerEncoder.Create(fmt, Opt.OutputFile);
    audioLoaded := False;
    audioNoteUsed := False;

    // ---- audio first (encoder requires audio configured before video)
    if Opt.AudioEnabled and (aIdx >= 0) then
      begin
        ai := rd.TrackInfo(aIdx);
        if ai.Codec = ckAAC then
          begin
            Report(5, '解码 AAC 系统声音…');
            if DecodeAudioAac(InputFile, pcm, aRate, aCh, aErrLocal) then
              begin
                aFrames := Length(pcm) div Max(1, aCh);
                if (aFrames / Max(1, aRate)) > C_EDIT_AUDIO_MAX_SECONDS then
                  begin
                    AErr := Format('音轨超过 %d 秒上限，暂不支持导出', [C_EDIT_AUDIO_MAX_SECONDS]);
                    Exit;
                  end;
                aStart := Round(startMs / 1000.0 * aRate);
                aEnd := Round(endMs / 1000.0 * aRate);
                aStart := EnsureRange(aStart, 0, aFrames);
                aEnd := EnsureRange(aEnd, aStart, aFrames);
                aCount := aEnd - aStart;
                if aCount > 0 then
                  begin
                    SetLength(slice, aCount * aCh);
                    Move(pcm[aStart * aCh], slice[0], aCount * aCh * SizeOf(Single));
                    aSettings := DefaultContainerAudioEncodeSettings(ckAAC, aRate,
                      EnsureRange(aCh, 1, 2), 192);
                    if not enc.LoadAudio(aSettings, @slice[0], aCount) then
                      begin
                        AErr := '音频编码初始化失败: ' + enc.LastError;
                        Exit;
                      end;
                    audioLoaded := True;
                  end;
              end
            else
              begin
                // keep the video export usable, but tell the user audio was dropped
                Note := '系统声音解码失败，已导出无声视频: ' + aErrLocal;
                audioNoteUsed := True;
              end;
          end
        else
          begin
            Note := '输入音轨为 ' + CodecKindName(ai.Codec) + '，仅 AAC 音轨可保留，已导出无声视频';
            audioNoteUsed := True;
          end;
      end;

    // ---- video settings
    q := SnapVideoQParamForBitrate(EnsureRange(Opt.BitrateKbps, 500, 40000),
      outW, outH, outFps);
    vSettings := DefaultContainerVideoEncodeSettings(vCodec);
    vSettings.Width := outW;
    vSettings.Height := outH;
    vSettings.FPSNum := fpsNum;
    vSettings.FPSDen := fpsDen;
    vSettings.QParam := q;
    vSettings.Gop := Max(1, fpsNum * 2);
    vSettings.TotalFrames := selCount;
    vSettings.ABRBitrate := EnsureRange(Opt.BitrateKbps, 500, 40000);
    if (vSettings.ThreadCount <= 0) and (not vSettings.AutoThreads) then
      vSettings.AutoThreads := True;
    if not enc.OpenVideo(vSettings) then
      begin
        AErr := '视频编码初始化失败: ' + enc.LastError;
        Exit;
      end;

    if ti.Codec = ckH264 then
      begin
        h264Dec := TH264Decoder.Create;
        h264Dec.LoopFilterEnable := True;
      end
    else
      h265Dec := TH265Decoder.Create;

    srcRaster := TMRaster.Create;
    frameRaster := TMRaster.Create;
    try
      for i := 0 to lastIdx do
        begin
          if not rd.ReadSample(vIdx, i, data, dataSize) then
            begin
              AErr := Format('读取视频样本 %d 失败: %s', [i, rd.LastError]);
              Exit;
            end;
          if dataSize <= 0 then Continue;
          au := TByteBuffer.Create;
          try
            if not AppendCodecPrivateAnnexB(au, ti.Codec, ti.CodecPrivate, nalLen) then
              begin
                AErr := '编解码私有数据缺少参数集（SPS/PPS/VPS）';
                Exit;
              end;
            if not AppendSampleAnnexB(au, data, dataSize, nalLen) then
              begin
                AErr := Format('视频样本 %d 的 NAL 长度前缀损坏', [i]);
                Exit;
              end;
            if au.Size <= 0 then Continue;

            if h264Dec <> nil then
              begin
                if not h264Dec.DecodeBuffer(uint8_p(au.Data), au.Size) then
                  begin
                    AErr := Format('H.264 解码失败（样本 %d）: %s', [i, h264Dec.Error]);
                    Exit;
                  end;
                if h264Dec.PictureCount <= 0 then Continue;
                img264 := h264Dec.TakePicture(h264Dec.PictureCount - 1);
                h264Dec.ReleasePictures;
                if img264 = nil then Continue;
                try
                  img264.SaveToRaster(srcRaster);
                finally
                  DisposeObject(img264);
                end;
              end
            else
              begin
                img265 := nil;
                try
                  img265 := h265Dec.DecodeBuffer(au.Data, au.Size);
                except
                  on E: Core_Exception do
                    begin
                      AErr := Format('H.265 解码失败（样本 %d）: %s', [i, E.Message]);
                      Exit;
                    end;
                end;
                if img265 = nil then Continue;
                try
                  PlanarToRaster(img265, srcRaster);
                finally
                  img265.Free;
                end;
              end;

            if i < firstIdx then
              Continue;

            if (Opt.Rotation mod 360 = 0) and
               (srcRaster.Width = outW) and (srcRaster.Height = outH) then
              begin
                if not enc.AddVideoFrame(srcRaster) then
                  begin
                    AErr := Format('视频帧 %d 编码失败: %s', [i, enc.LastError]);
                    Exit;
                  end;
              end
            else
              begin
                TransformFrame(srcRaster, Opt.Rotation, outW, outH, frameRaster);
                if not enc.AddVideoFrame(frameRaster) then
                  begin
                    AErr := Format('视频帧 %d 编码失败: %s', [i, enc.LastError]);
                    Exit;
                  end;
              end;
          finally
            au.Free;
          end;

          if (i = firstIdx) or (((i - firstIdx) mod 5) = 0) or (i = lastIdx) then
            Report(10 + Round((i - firstIdx + 1) / selCount * 82),
              Format('重编码 %d / %d 帧', [i - firstIdx + 1, selCount]));
        end;
    finally
      frameRaster.Free;
      srcRaster.Free;
    end;

    Report(95, '封装输出容器…');
    if not enc.Finish then
      begin
        AErr := '封装输出失败: ' + enc.LastError;
        Exit;
      end;
    Result := FileExists(Opt.OutputFile);
    if not Result then AErr := '编码器未生成输出文件';
    if Result and (not audioLoaded) and (not audioNoteUsed) and Opt.AudioEnabled and (aIdx < 0) then
      Note := '输入视频没有音轨，已导出无声视频';
    if Result and (not audioLoaded) and (not audioNoteUsed) and (not Opt.AudioEnabled) then
      Note := '已按选项关闭系统声音，导出无声视频';
    if Result then Report(100, '导出完成');
  finally
    if h264Dec <> nil then h264Dec.Free;
    if h265Dec <> nil then h265Dec.Free;
    if enc <> nil then enc.Free;
    if rd <> nil then rd.Free;
  end;
end;

function SnapVideoExtractFrame(const FileName: string; TimeMs: Integer;
  out Raster: TMRaster; out AErr: string): Boolean;
var
  rd: TContainerReader;
  i, vIdx, sc, idx, nalLen: Integer;
  ti: TContainerTrackInfo;
  data: PByte;
  dataSize: Int64;
  au: TByteBuffer;
  h264Dec: TH264Decoder;
  h265Dec: TH265Decoder;
  img264: Z.h264.Image_LIB.TPlanarImage;
  img265: Z.h265.Types.TPlanarImage;
  tMs: Int64;
  DecodedAny: Boolean;
begin
  Result := False;
  Raster := nil;
  AErr := '';
  if not FileExists(FileName) then
    begin
      AErr := '视频文件不存在';
      Exit;
    end;
  rd := TContainerReader.Create;
  h264Dec := nil;
  h265Dec := nil;
  try
    if not rd.OpenFile(FileName) then
      begin
        AErr := '打开视频失败: ' + rd.LastError;
        Exit;
      end;
    vIdx := -1;
    for i := 0 to rd.TrackCount - 1 do
      begin
        ti := rd.TrackInfo(i);
        if ti.Kind = tkVideo then
          begin
            vIdx := i;
            Break;
          end;
      end;
    if vIdx < 0 then
      begin
        AErr := '文件内没有视频轨道';
        Exit;
      end;
    ti := rd.TrackInfo(vIdx);
    if not (ti.Codec in [ckH264, ckH265]) then
      begin
        AErr := '仅支持 H.264 / H.265 预览';
        Exit;
      end;
    sc := Integer(rd.SampleCount(vIdx));
    if sc <= 0 then
      begin
        AErr := '视频轨道没有样本';
        Exit;
      end;
    idx := 0;
    for i := 0 to sc - 1 do
      begin
        tMs := Round(rd.SampleInfo(vIdx, i).PTS * 1000.0 / Max(1, ti.Timescale));
        idx := i;
        if tMs >= TimeMs then Break;
      end;
    // Decode from the first sample up to idx so reference frames are intact.
    if ti.Codec = ckH264 then
      begin
        h264Dec := TH264Decoder.Create;
        h264Dec.LoopFilterEnable := True;
      end
    else
      h265Dec := TH265Decoder.Create;

    DecodedAny := False;
    for i := 0 to idx do
      begin
        if not rd.ReadSample(vIdx, i, data, dataSize) then Continue;
        if dataSize <= 0 then Continue;
        au := TByteBuffer.Create;
        try
          if not AppendCodecPrivateAnnexB(au, ti.Codec, ti.CodecPrivate, nalLen) then
            begin
              AErr := '缺少编解码私有数据';
              Break;
            end;
          if not AppendSampleAnnexB(au, data, dataSize, nalLen) then
            begin
              AErr := Format('视频样本 %d NAL 前缀损坏', [i]);
              Break;
            end;
          if au.Size <= 0 then Continue;
          if h264Dec <> nil then
            begin
              if not h264Dec.DecodeBuffer(uint8_p(au.Data), au.Size) then
                begin
                  AErr := 'H.264 预览解码失败: ' + h264Dec.Error;
                  Continue;
                end;
              if h264Dec.PictureCount <= 0 then Continue;
              img264 := h264Dec.TakePicture(h264Dec.PictureCount - 1);
              h264Dec.ReleasePictures;
              if img264 = nil then Continue;
              try
                if Raster = nil then Raster := TMRaster.Create;
                img264.SaveToRaster(Raster);
                DecodedAny := True;
                AErr := '';
              finally
                DisposeObject(img264);
              end;
            end
          else
            begin
              img265 := nil;
              try
                img265 := h265Dec.DecodeBuffer(au.Data, au.Size);
              except
                on E: Exception do
                  begin
                    AErr := 'H.265 预览解码失败: ' + E.Message;
                    Continue;
                  end;
              end;
              if img265 = nil then Continue;
              try
                if Raster = nil then Raster := TMRaster.Create;
                PlanarToRaster(img265, Raster);
                DecodedAny := True;
                AErr := '';
              finally
                img265.Free;
              end;
            end;
        finally
          au.Free;
        end;
      end;
    Result := DecodedAny and (Raster <> nil) and (Raster.Width > 0);
    if not Result then
      begin
        if AErr = '' then AErr := '预览解码没有输出画面';
        FreeAndNil(Raster);
      end;
  finally
    if h264Dec <> nil then h264Dec.Free;
    if h265Dec <> nil then h265Dec.Free;
    rd.Free;
  end;
end;

function SnapVideoMakePreview(const Src: TMRaster; ARotation, MaxW, MaxH: Integer;
  out Dst: TMRaster): Boolean;
var
  rot, rw, rh, dw, dh: Integer;
begin
  Result := False;
  Dst := nil;
  if (Src = nil) or (MaxW <= 0) or (MaxH <= 0) then Exit;
  rot := ARotation mod 360;
  if rot < 0 then rot := rot + 360;
  rot := (rot div 90) * 90;
  if (rot = 90) or (rot = 270) then
    begin
      rw := Src.Height;
      rh := Src.Width;
    end
  else
    begin
      rw := Src.Width;
      rh := Src.Height;
    end;
  if (rw <= 0) or (rh <= 0) then Exit;
  if (rw <= MaxW) and (rh <= MaxH) then
    begin
      dw := rw;
      dh := rh;
    end
  else if rw / rh > MaxW / MaxH then
    begin
      dw := MaxW;
      dh := Max(1, Round(MaxW * rh / rw));
    end
  else
    begin
      dh := MaxH;
      dw := Max(1, Round(MaxH * rw / rh));
    end;
  Dst := TMRaster.Create;
  TransformFrame(Src, rot, dw, dh, Dst);
  Result := True;
end;

end.
