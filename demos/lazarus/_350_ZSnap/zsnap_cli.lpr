program zsnap_cli;

{
  Z-Snap console companion (zsnap-cli.exe): stdio MCP server + CLI capture.
  Shares the same units as the GUI (ZSnap.exe) but is a console-subsystem
  binary so MCP clients and shell scripts can pipe stdin/stdout cleanly.
}

{$mode delphi}{$H+}
{$APPTYPE CONSOLE}

uses
  Windows, SysUtils, Classes, Math,
  Z.Core, Z.Geometry2D, Z.MemoryRaster, Z.Snap.Types, Z.Snap.Core, Z.Snap.MCP, Z.Snap.Anim,
  Z.Snap.Video, Z.Snap.VideoEdit, Z.Snap.WinCapture;
{$R *.res}

type
  TSnapCliProgress = class
    procedure Progress(Pct: Integer; const Stage: string);
  end;

var
  Core: TZSnapMCPCore;
  Line, Resp, Arg, OutPath: string;
  I, MonIdx: Integer;
  R: TMRaster;
  Item: TSnapHistoryItem;
  Ok: Boolean;
  Mode: string;
  SelW, SelH: Integer;
  Tmp: string;

procedure PrintHelp;
begin
  WriteLn('zsnap-cli ' + C_ZSnap_VERSION + ' - Z-Snap console companion');
  WriteLn('  zsnap-cli --stdio                 MCP server over stdin/stdout');
  WriteLn('  zsnap-cli --capture [N]           capture full screen or monitor N (1-based)');
  WriteLn('  zsnap-cli --capture-rect x,y,w,h  capture a screen rectangle');
  WriteLn('  zsnap-cli --list-windows          list visible top-level windows (hwnd, rect, title)');
  WriteLn('  zsnap-cli --capture-window <hwnd> capture one whole window, even if occluded');
  WriteLn('  zsnap-cli --out <path>            write the capture to <path> (.png/.jpg/.webp)');
  WriteLn('  zsnap-cli --no-history            with --capture*: do not add to the history index');
  WriteLn('  zsnap-cli --gif [N]               record an animated GIF of the virtual desktop or monitor N');
  WriteLn('  zsnap-cli --rect x,y,w,h          region for --gif (virtual-desktop pixels)');
  WriteLn('  zsnap-cli --seconds <s>           --gif duration, default 5 (max 600)');
  WriteLn('  zsnap-cli --fps <n>               --gif frame rate, default 12');
  WriteLn('  zsnap-cli --colors <n>            --gif palette size 64/128/256, default 256');
  WriteLn('  zsnap-cli --backend auto|dxgi|gdi --gif capture engine (default auto: DXGI then GDI)');
  WriteLn('  zsnap-cli --gif --out <path.gif>  write animated GIF');
  WriteLn('  zsnap-cli --video [N]             record MP4/MKV video of desktop or monitor N');
  WriteLn('  zsnap-cli --codec h264|h265       video codec for --video (default h264)');
  WriteLn('  zsnap-cli --container mp4|mkv     video container for --video (default mp4)');
  WriteLn('  zsnap-cli --bitrate <kbps>        target video bitrate, default 5000');
  WriteLn('  zsnap-cli --audio on|off          record system sound via MiniAudio loopback (default on)');
  WriteLn('  zsnap-cli --video --out <path>    write MP4/MKV video (uses --rect/--seconds/--fps/--backend)');
  WriteLn('  zsnap-cli --edit --in <file>      timeline/rotate/scale/transcode an MP4/MKV recording');
  WriteLn('  zsnap-cli --probe                 print source video info only (with --edit --in)');
  WriteLn('  zsnap-cli --trim-start <ms> --trim-end <ms>  trim range for --edit');
  WriteLn('  zsnap-cli --rotate <0|90|180|270> --width <n> --height <n>  transform for --edit');
  WriteLn('  zsnap-cli --edit --out <path>     exported file (uses --codec/--container/--bitrate/--audio)');
  WriteLn('  zsnap-cli --monitors              list monitors (index, bounds, primary flag)');
  WriteLn('  zsnap-cli --version');
  WriteLn('  zsnap-cli --help');
end;

function FindArg(const Key: string): Integer;
var
  K: Integer;
begin
  Result := -1;
  for K := 1 to ParamCount do
    if SameText(ParamStr(K), Key) then
      begin
        Result := K;
        Exit;
      end;
end;

function ArgAfter(const Key: string): string;
var
  K: Integer;
begin
  Result := '';
  K := FindArg(Key);
  if (K > 0) and (K < ParamCount) then
      Result := ParamStr(K + 1);
end;

procedure RunStdio;
begin
  Core := TZSnapMCPCore.Create(C_ZSnap_MCP_SERVER, SnapHistoryDir);
  try
    while not EOF(Input) do
      begin
        ReadLn(Line);
        if Trim(Line) = '' then Continue;
        Core.HandleJson(Line, Resp);
        WriteLn(Resp);
        Flush(Output);
      end;
  finally
    Core.Free;
  end;
end;

procedure RunCapture;
var
  V: Windows.TRect;
  RectR: Windows.TRect;
begin
  R := nil;
  Ok := False;
  Mode := ArgAfter('--capture');
  OutPath := ArgAfter('--out');
  if FindArg('--capture-rect') > 0 then
    begin
      Arg := ArgAfter('--capture-rect') + ',';
      try
        Tmp := Copy(Arg, 1, Pos(',', Arg) - 1); Arg := Copy(Arg, Pos(',', Arg) + 1, MaxInt);
        RectR.Left := StrToInt(Tmp);
        Tmp := Copy(Arg, 1, Pos(',', Arg) - 1); Arg := Copy(Arg, Pos(',', Arg) + 1, MaxInt);
        RectR.Top := StrToInt(Tmp);
        Tmp := Copy(Arg, 1, Pos(',', Arg) - 1); Arg := Copy(Arg, Pos(',', Arg) + 1, MaxInt);
        SelW := StrToInt(Tmp);
        SelH := StrToInt(Copy(Arg, 1, Pos(',', Arg) - 1));
        RectR.Right := RectR.Left + SelW;
        RectR.Bottom := RectR.Top + SelH;
        R := SnapCaptureRect(RectR);
      except
        R := nil;
      end;
      Mode := '';
    end
  else if FindArg('--capture') > 0 then
    begin
      if TryStrToInt(Mode, MonIdx) and (MonIdx >= 1) then
          R := SnapCaptureMonitor(MonIdx - 1)
      else
          R := SnapCaptureFullScreen;
    end;
  if R = nil then
    begin
      WriteLn('capture failed');
      ExitCode := 2;
      Exit;
    end;
  if OutPath <> '' then
    begin
      Ok := SnapSaveRaster(R, OutPath, sfPNG, 100);
      if Ok then WriteLn(OutPath) else WriteLn('save failed');
    end;
  if (FindArg('--no-history') = 0) and
    SnapHistoryAdd(R, 'cli:capture', Item, C_ZSnap_HISTORY_LIMIT_DEFAULT) then
      WriteLn('history=' + Item.FullPath);
  WriteLn('size=' + IntToStr(R.Width) + 'x' + IntToStr(R.Height));
  R.Free;
  if (OutPath = '') and (not Ok) then ;
end;

procedure RunListWindows;
var
  L: TSnapWindowInfoArray;
  I: Integer;
  Title: string;
begin
  L := SnapWindowList;
  WriteLn('windows=' + IntToStr(Length(L)));
  for I := 0 to High(L) do
    begin
      Title := StringReplace(L[I].Title, #13, ' ', [rfReplaceAll]);
      Title := StringReplace(Title, #10, ' ', [rfReplaceAll]);
      WriteLn(Format('hwnd=0x%x pid=%d rect=%d,%d,%d,%d min=%d cloak=%d class=%s title=%s',
        [PtrUInt(L[I].Hwnd), L[I].Pid, L[I].Rect.Left, L[I].Rect.Top,
         L[I].Rect.Right - L[I].Rect.Left, L[I].Rect.Bottom - L[I].Rect.Top,
         Ord(L[I].Minimized), Ord(L[I].Cloaked), L[I].ClassName, Title]));
    end;
end;

procedure RunCaptureWindow;
var
  Arg, OutPath, Err: string;
  HW: QWord;
  H: HWND;
  Backend: TSnapWindowBackend;
  WR: TRect;
begin
  Arg := ArgAfter('--capture-window');
  if Arg = '' then
    begin
      WriteLn('--capture-window requires a window handle');
      ExitCode := 2;
      Exit;
    end;
  try
    if (Length(Arg) > 2) and (Copy(Arg, 1, 2) = '0x') then
        HW := StrToQWord('$' + Copy(Arg, 3, MaxInt))
    else
        HW := StrToQWord(Arg);
  except
    WriteLn('invalid window handle');
    ExitCode := 2;
    Exit;
  end;
  H := HWND(HW);
  OutPath := ArgAfter('--out');
  R := SnapCaptureWindow(H, Backend, Err);
  if R = nil then
    begin
      WriteLn('capture-window failed: ' + Err);
      ExitCode := 2;
      Exit;
    end;
  if OutPath <> '' then
    begin
      Ok := SnapSaveRaster(R, OutPath, sfPNG, 100);
      if Ok then WriteLn(OutPath) else WriteLn('save failed');
    end;
  if (FindArg('--no-history') = 0) and
    SnapHistoryAdd(R, 'cli:window', Item, C_ZSnap_HISTORY_LIMIT_DEFAULT) then
      WriteLn('history=' + Item.FullPath);
  if GetWindowRect(H, WR) then
      WriteLn(Format('rect=%d,%d,%d,%d', [WR.Left, WR.Top,
        WR.Right - WR.Left, WR.Bottom - WR.Top]));
  WriteLn('backend=' + SnapWindowBackendText(Backend));
  if ZSnapWinCaptureDiag <> '' then WriteLn('diag=' + ZSnapWinCaptureDiag);
  WriteLn('size=' + IntToStr(R.Width) + 'x' + IntToStr(R.Height));
  R.Free;
end;
procedure RunMonitors;
var
  I, C: Integer;
  R: Windows.TRect;
begin
  C := SnapMonitorCount;
  WriteLn('monitors=' + IntToStr(C));
  for I := 0 to C - 1 do
    begin
      R := SnapMonitorRect(I);
      WriteLn(Format('monitor %d: x=%d y=%d w=%d h=%d primary=%d', [I + 1, R.Left, R.Top,
        R.Right - R.Left, R.Bottom - R.Top, Ord(SnapMonitorIsPrimary(I))]));
    end;
end;

function FileBytes(const P: string): Int64;
var
  FS: TFileStream;
begin
  Result := 0;
  if not FileExists(P) then Exit;
  try
    FS := TFileStream.Create(P, fmOpenRead or fmShareDenyNone);
    try
      Result := FS.Size;
    finally
      FS.Free;
    end;
  except
    Result := 0;
  end;
end;

procedure RunGif;
var
  R: Windows.TRect;
  Opt: TSnapAnimOptions;
  Rec: TSnapAnimRecorder;
  S, BackArg: string;
  N, Sec, Fps, Colors, MonIdx: Integer;
  Backend: TSnapGifBackend;
  Ok: Boolean;
  StartTick, NextTick: QWord;
begin
  SnapEnableDPIAwareness;
  R := SnapVirtualScreen;
  Sec := 5;
  Fps := 12;
  Colors := 256;
  Backend := gbAuto;
  S := ArgAfter('--seconds');
  if S <> '' then Sec := StrToIntDef(S, 5);
  S := ArgAfter('--fps');
  if S <> '' then Fps := StrToIntDef(S, 12);
  S := ArgAfter('--colors');
  if S <> '' then Colors := StrToIntDef(S, 256);
  BackArg := LowerCase(ArgAfter('--backend'));
  if BackArg = 'dxgi' then Backend := gbDXGI
  else if BackArg = 'gdi' then Backend := gbGDI;
  Sec := EnsureRange(Sec, 1, 600);
  Fps := EnsureRange(Fps, 1, 30);
  Colors := EnsureRange(Colors, 2, 256);
  if FindArg('--rect') > 0 then
    begin
      Arg := ArgAfter('--rect') + ',';
      try
        Tmp := Copy(Arg, 1, Pos(',', Arg) - 1); Arg := Copy(Arg, Pos(',', Arg) + 1, MaxInt);
        R.Left := StrToInt(Tmp);
        Tmp := Copy(Arg, 1, Pos(',', Arg) - 1); Arg := Copy(Arg, Pos(',', Arg) + 1, MaxInt);
        R.Top := StrToInt(Tmp);
        Tmp := Copy(Arg, 1, Pos(',', Arg) - 1); Arg := Copy(Arg, Pos(',', Arg) + 1, MaxInt);
        SelW := StrToInt(Tmp);
        SelH := StrToInt(Copy(Arg, 1, Pos(',', Arg) - 1));
        R.Right := R.Left + SelW;
        R.Bottom := R.Top + SelH;
      except
        WriteLn('invalid --rect');
        ExitCode := 2;
        Exit;
      end;
    end
  else
    begin
      Mode := ArgAfter('--gif');
      if TryStrToInt(Mode, MonIdx) and (MonIdx >= 1) and (MonIdx <= SnapMonitorCount) then
          R := SnapMonitorRect(MonIdx - 1);
    end;
  Opt := SnapAnimDefaultOptions;
  Opt.FPS := Fps;
  Opt.MaxSeconds := Sec;
  Opt.Colors := Colors;
  case Backend of
    gbDXGI: Opt.Backend := sabDXGI;
    gbGDI: Opt.Backend := sabGDI;
  else
    Opt.Backend := sabAuto;
  end;
  OutPath := ArgAfter('--out');
  if OutPath = '' then
      OutPath := IncludeTrailingPathDelimiter(SnapDefaultSaveDir) +
        'ZSnap_Anim_' + FormatDateTime('yyyymmdd_hhnnss', Now) + '.gif';
  Rec := TSnapAnimRecorder.Create(R, Opt, OutPath);
  try
    if not Rec.Start then
      begin
        WriteLn('gif failed: ' + Rec.LastError);
        ExitCode := 2;
        Exit;
      end;
    StartTick := GetTickCount64;
    NextTick := StartTick;
    Ok := True;
    repeat
      if not Rec.CaptureNext then
        begin
          Ok := False;
          Break;
        end;
      Inc(NextTick, Max(1, 1000 div Fps));
      if NextTick > GetTickCount64 then
          Sleep(NextTick - GetTickCount64);
    until GetTickCount64 - StartTick >= QWord(Sec) * 1000;
    if Ok and Rec.Finish then
      begin
        WriteLn('gif=' + OutPath);
        WriteLn('frames=' + IntToStr(Rec.FrameCount));
        WriteLn('backend=' + SnapAnimBackendText(Rec.BackendUsed));
        WriteLn(Format('size=%dx%d', [R.Right - R.Left, R.Bottom - R.Top]));
        WriteLn('bytes=' + IntToStr(FileBytes(OutPath)));
        WriteLn('elapsed_ms=' + IntToStr(Rec.ElapsedMs));
      end
    else
      begin
        WriteLn('gif failed: ' + Rec.LastError);
        ExitCode := 2;
      end;
  finally
    Rec.Free;
  end;
end;

procedure RunVideo;
var
  R: Windows.TRect;
  Opt: TSnapVideoOptions;
  Rec: TSnapVideoRecorder;
  S, BackArg, CodecArg, ContArg, AudioArg: string;
  N, Sec, Fps, Bitrate, MonIdx: Integer;
  Backend: TSnapAnimBackend;
  Ok, SavedOk: Boolean;
  StartTick, NextTick: QWord;
begin
  SnapEnableDPIAwareness;
  R := SnapVirtualScreen;
  Sec := 5;
  Fps := 15;
  Bitrate := 5000;
  Backend := sabAuto;
  Opt := SnapVideoDefaultOptions;
  S := ArgAfter('--seconds');
  if S <> '' then Sec := StrToIntDef(S, 5);
  S := ArgAfter('--fps');
  if S <> '' then Fps := StrToIntDef(S, 15);
  S := ArgAfter('--bitrate');
  if S <> '' then Bitrate := StrToIntDef(S, 5000);
  CodecArg := LowerCase(ArgAfter('--codec'));
  if (CodecArg = 'h265') or (CodecArg = 'hevc') then Opt.Codec := vcH265
  else Opt.Codec := vcH264;
  ContArg := LowerCase(ArgAfter('--container'));
  if ContArg = 'mkv' then Opt.Container := vctMKV
  else Opt.Container := vctMP4;
  AudioArg := LowerCase(ArgAfter('--audio'));
  Opt.AudioEnabled := AudioArg <> 'off';
  BackArg := LowerCase(ArgAfter('--backend'));
  if BackArg = 'dxgi' then Backend := sabDXGI
  else if BackArg = 'gdi' then Backend := sabGDI;
  Sec := EnsureRange(Sec, 1, 600);
  Fps := EnsureRange(Fps, 1, 30);
  Bitrate := EnsureRange(Bitrate, 500, 40000);
  if FindArg('--rect') > 0 then
    begin
      Arg := ArgAfter('--rect') + ',';
      try
        Tmp := Copy(Arg, 1, Pos(',', Arg) - 1); Arg := Copy(Arg, Pos(',', Arg) + 1, MaxInt);
        R.Left := StrToInt(Tmp);
        Tmp := Copy(Arg, 1, Pos(',', Arg) - 1); Arg := Copy(Arg, Pos(',', Arg) + 1, MaxInt);
        R.Top := StrToInt(Tmp);
        Tmp := Copy(Arg, 1, Pos(',', Arg) - 1); Arg := Copy(Arg, Pos(',', Arg) + 1, MaxInt);
        SelW := StrToInt(Tmp);
        SelH := StrToInt(Copy(Arg, 1, Pos(',', Arg) - 1));
        R.Right := R.Left + SelW;
        R.Bottom := R.Top + SelH;
      except
        WriteLn('invalid --rect');
        ExitCode := 2;
        Exit;
      end;
    end
  else
    begin
      Mode := ArgAfter('--video');
      if TryStrToInt(Mode, MonIdx) and (MonIdx >= 1) and (MonIdx <= SnapMonitorCount) then
          R := SnapMonitorRect(MonIdx - 1);
    end;
  Opt.FPS := Fps;
  Opt.MaxSeconds := Sec;
  Opt.BitrateKbps := Bitrate;
  case Backend of
    sabDXGI: Opt.Backend := sabDXGI;
    sabGDI: Opt.Backend := sabGDI;
  else
    Opt.Backend := sabAuto;
  end;
  OutPath := ArgAfter('--out');
  if OutPath = '' then
    begin
      if ContArg = 'mkv' then Tmp := '.mkv' else Tmp := '.mp4';
      OutPath := IncludeTrailingPathDelimiter(SnapDefaultSaveDir) +
        'ZSnap_Video_' + FormatDateTime('yyyymmdd_hhnnss', Now) + Tmp;
    end;
  if (ContArg = '') and (Lowercase(ExtractFileExt(OutPath)) = '.mkv') then
    Opt.Container := vctMKV;
  if (CodecArg = '') and (FindArg('--codec') = 0) then Opt.Codec := vcH264;
  Rec := TSnapVideoRecorder.Create(R, Opt, OutPath);
  try
    if not Rec.Start then
      begin
        WriteLn('video failed: ' + Rec.LastError);
        ExitCode := 2;
        Exit;
      end;
    StartTick := GetTickCount64;
    NextTick := StartTick;
    Ok := True;
    repeat
      if not Rec.CaptureNext then
        begin
          Ok := False;
          Break;
        end;
      Inc(NextTick, Max(1, 1000 div Fps));
      if NextTick > GetTickCount64 then
          Sleep(NextTick - GetTickCount64);
    until GetTickCount64 - StartTick >= QWord(Sec) * 1000;
    if Ok and Rec.Finish then
      begin
        WriteLn('video=' + OutPath);
        WriteLn('codec=' + SnapVideoCodecLabel(Opt.Codec));
        if Opt.Container = vctMKV then WriteLn('container=mkv') else WriteLn('container=mp4');
        WriteLn('frames=' + IntToStr(Rec.FrameCount));
        WriteLn('backend=' + SnapAnimBackendText(Rec.BackendUsed));
        WriteLn(Format('size=%dx%d', [Rec.OutWidth, Rec.OutHeight]));
        WriteLn('audio_status=' + Rec.AudioStatus);
        WriteLn('audio_captured=' + IntToStr(Ord(Rec.AudioCaptured)));
        WriteLn('elapsed_ms=' + IntToStr(Rec.ElapsedMs));
        SavedOk := True;
      end
    else
      begin
        WriteLn('video failed: ' + Rec.LastError);
        ExitCode := 2;
      end;
  finally
    Rec.Free;
  end;
  if SavedOk then WriteLn('bytes=' + IntToStr(FileBytes(OutPath)));
end;

procedure TSnapCliProgress.Progress(Pct: Integer; const Stage: string);
begin
  if Pct mod 10 = 0 then WriteLn(Format('progress=%d%% %s', [Pct, Stage]));
end;

procedure RunEdit;
var
  InFile, OutPath, S, Note, Err: string;
  Info: TSnapVideoInfo;
  Opt: TSnapVideoEditOptions;
  Pr: TSnapCliProgress;
begin
  InFile := ArgAfter('--in');
  if InFile = '' then
    begin
      WriteLn('edit failed: --in <file> is required');
      ExitCode := 2;
      Exit;
    end;
  if not SnapVideoProbe(InFile, Info, Err) then
    begin
      WriteLn('edit failed: ' + Err);
      ExitCode := 2;
      Exit;
    end;
  WriteLn(Format('input=%s', [InFile]));
  WriteLn(Format('source_size=%dx%d', [Info.Width, Info.Height]));
  WriteLn(Format('source_fps=%d', [Info.FPS]));
  WriteLn(Format('source_ms=%d', [Info.DurationMs]));
  WriteLn(Format('source_frames=%d', [Info.SampleCount]));
  WriteLn(Format('source_codec=%s', [SnapVideoCodecLabel(Info.VideoCodec)]));
  WriteLn(Format('source_audio=%s', [Info.AudioCodecName]));
  if FindArg('--probe') > 0 then Exit;

  Opt := SnapVideoDefaultEditOptions(Info);
  OutPath := ArgAfter('--out');
  S := LowerCase(ArgAfter('--codec'));
  if (S = 'h265') or (S = 'hevc') then Opt.Codec := vcH265
  else if (S = 'h264') or (S = 'avc') then Opt.Codec := vcH264;
  S := LowerCase(ArgAfter('--container'));
  if S = 'mkv' then Opt.Container := vctMKV
  else if S = 'mp4' then Opt.Container := vctMP4;
  if (OutPath = '') and (LowerCase(ExtractFileExt(ArgAfter('--out'))) = '.mkv') then
    Opt.Container := vctMKV;
  if OutPath = '' then
    begin
      if Opt.Container = vctMKV then S := '.mkv' else S := '.mp4';
      OutPath := IncludeTrailingPathDelimiter(ExtractFileDir(InFile)) +
        Copy(ExtractFileName(InFile), 1,
          Length(ExtractFileName(InFile)) - Length(ExtractFileExt(InFile))) +
        '_edit' + S;
    end;
  S := ArgAfter('--trim-start');
  if S <> '' then Opt.TrimStartMs := StrToIntDef(S, 0);
  S := ArgAfter('--trim-end');
  if S <> '' then Opt.TrimEndMs := StrToIntDef(S, Info.DurationMs);
  S := ArgAfter('--rotate');
  if S <> '' then Opt.Rotation := StrToIntDef(S, 0);
  S := ArgAfter('--width');
  if S <> '' then Opt.Width := StrToIntDef(S, 0);
  S := ArgAfter('--height');
  if S <> '' then Opt.Height := StrToIntDef(S, 0);
  S := ArgAfter('--bitrate');
  if S <> '' then Opt.BitrateKbps := StrToIntDef(S, 5000);
  S := LowerCase(ArgAfter('--audio'));
  if S = 'off' then Opt.AudioEnabled := False
  else if S = 'on' then Opt.AudioEnabled := True;
  Opt.OutputFile := OutPath;
  if (ExtractFileExt(OutPath) <> '') and (Lowercase(ArgAfter('--container')) = '') then
    begin
      if LowerCase(ExtractFileExt(OutPath)) = '.mkv' then Opt.Container := vctMKV;
    end;
  Pr := TSnapCliProgress.Create;
  try
    if SnapVideoEditExport(InFile, Opt, Pr.Progress, OutPath, Note, Err) then
      begin
        WriteLn('saved=' + OutPath);
        WriteLn('codec=' + SnapVideoCodecLabel(Opt.Codec));
        if Opt.Container = vctMKV then WriteLn('container=mkv') else WriteLn('container=mp4');
        WriteLn('trim=' + IntToStr(Opt.TrimStartMs) + '..' + IntToStr(Opt.TrimEndMs));
        WriteLn('rotate=' + IntToStr(Opt.Rotation));
        WriteLn('bytes=' + IntToStr(FileBytes(OutPath)));
        if Note <> '' then WriteLn('note=' + Note);
      end
    else
      begin
        WriteLn('edit failed: ' + Err);
        ExitCode := 2;
      end;
  finally
    Pr.Free;
  end;
end;

begin
  if FindArg('--version') > 0 then
    begin
      WriteLn('zsnap-cli ' + C_ZSnap_VERSION + ' (Z-Snap console companion, Z stack)');
      Exit;
    end;
  if (FindArg('--help') > 0) or (FindArg('-h') > 0) or (ParamCount = 0) then
    begin
      PrintHelp;
      Exit;
    end;
  if FindArg('--stdio') > 0 then
    begin
      RunStdio;
      Exit;
    end;
  if FindArg('--monitors') > 0 then
    begin
      RunMonitors;
      Exit;
    end;
  if FindArg('--list-windows') > 0 then
    begin
      RunListWindows;
      Exit;
    end;
  if FindArg('--capture-window') > 0 then
    begin
      RunCaptureWindow;
      Exit;
    end;
  if FindArg('--gif') > 0 then
    begin
      RunGif;
      Exit;
    end;
  if FindArg('--video') > 0 then
    begin
      RunVideo;
      Exit;
    end;
  if FindArg('--edit') > 0 then
    begin
      RunEdit;
      Exit;
    end;
  if (FindArg('--capture') > 0) or (FindArg('--capture-rect') > 0) then
    begin
      RunCapture;
      Exit;
    end;
  PrintHelp;
  I := 0;
  if I = 1 then ;
end.

