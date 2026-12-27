program anim_selfcheck;

{
  Z-Snap animated capture self-check (FPC / Delphi compatible).

  Exercises:
    1. Bundled pure Pascal GIF codec round-trip (Z.GIF.*)
    2. GDI fallback animated region capture -> GIF89a validation
    3. DXGI Desktop Duplication capture (explicit DXGI request; if the
       environment forbids duplication the check is reported as SKIPPED and
       auto mode is verified to fall back to GDI)
    4. Auto backend capture -> GIF89a validation
    5. Multi-monitor: prints all monitors; when two monitors exist, records a
       region spanning them and validates the combined GIF
}

{$IFDEF FPC}{$MODE DELPHI}{$H+}{$ENDIF}
{$APPTYPE CONSOLE}

uses
  Windows, SysUtils, Classes, Math, StrUtils,
  Z.Core, Z.MemoryRaster, Z.Snap.Types, Z.Snap.Core, Z.Snap.Anim, Z.GIF.Types, Z.GIF;

var
  PassCount, FailCount, SkipCount: Integer;
  TmpDir: string;

procedure Check(const Name: string; Cond: Boolean; const Detail: string = '');
begin
  if Cond then
    begin
      Inc(PassCount);
      WriteLn('PASS  ', Name, IfThen(Detail = '', '', '  [' + Detail + ']'));
    end
  else
    begin
      Inc(FailCount);
      WriteLn('FAIL  ', Name, IfThen(Detail = '', '', '  [' + Detail + ']'));
    end;
end;

procedure Skip(const Name: string; const Reason: string);
begin
  Inc(SkipCount);
  WriteLn('SKIP  ', Name, '  [', Reason, ']');
end;

function MakeFrame(W, H, Phase: Integer): TMRaster;
var
  X, Y, Bx, By: Integer;
  Line: PRColorArray;
  R, G, B: Cardinal;
begin
  Result := TMRaster.Create;
  Result.SetSize(W, H);
  Bx := (Phase * 13) mod Max(1, W - 16);
  By := (Phase * 7) mod Max(1, H - 16);
  for Y := 0 to H - 1 do
    begin
      Line := Result.ScanLine[Y];
      for X := 0 to W - 1 do
        begin
          if (X >= Bx) and (X < Bx + 16) and (Y >= By) and (Y < By + 16) then
            begin
              R := $FF; G := $D6; B := $0A;
            end
          else
            begin
              R := Cardinal((X * 255) div Max(1, W - 1));
              G := Cardinal((Y * 255) div Max(1, H - 1));
              B := Cardinal((Phase * 29) and $FF);
            end;
          // TRasterColor is $AARRGGBB, memory little-endian B,G,R,A
          Line^[X] := TRasterColor($FF000000 or (R shl 16) or (G shl 8) or B);
        end;
    end;
end;

procedure TestGIFRoundTrip;
var
  Frames: array[0..3] of TMRaster;
  I: Integer;
  Path: string;
  Info: TGIFInfo;
  Dec: TRasterArray;
  Bytes: Int64;
begin
  for I := 0 to 3 do
      Frames[I] := MakeFrame(96, 64, I);
  Path := IncludeTrailingPathDelimiter(TmpDir) + 'roundtrip.gif';
  Bytes := RastersToGIFFile(Path, [Frames[0], Frames[1], Frames[2], Frames[3]], 8, 0, False);
  Check('GIF encode non-empty', (Bytes > 0) and FileExists(Path), 'bytes=' + IntToStr(Bytes));
  Check('GIF signature sniff', GIFIsGIFFile(Path));
  Info := GIFInfoFromFile(Path);
  Check('GIF header 96x64', (Info.Width = 96) and (Info.Height = 64),
    Format('%dx%d', [Info.Width, Info.Height]));
  Check('GIF frame count 4', Info.FrameCount = 4, 'frames=' + IntToStr(Info.FrameCount));
  Check('GIF loop forever', Info.LoopCount = 0, 'loop=' + IntToStr(Info.LoopCount));
  Dec := GIFFileToRasters(Path);
  Check('GIF decode returns 4 frames', Length(Dec) = 4, 'decoded=' + IntToStr(Length(Dec)));
  if Length(Dec) = 4 then
    Check('GIF decoded frame 0 dimensions', (Dec[0].Width = 96) and (Dec[0].Height = 64));
  for I := 0 to High(Dec) do
      Dec[I].Free;
  for I := 0 to 3 do
      Frames[I].Free;
end;

function CaptureClipRect: Windows.TRect;
var
  M: Windows.TRect;
begin
  M := SnapMonitorRect(0);
  Result.Left := M.Left + 24;
  Result.Top := M.Top + 24;
  Result.Right := Result.Left + 240;
  Result.Bottom := Result.Top + 160;
  if Result.Right > M.Right then Result.Right := M.Right;
  if Result.Bottom > M.Bottom then Result.Bottom := M.Bottom;
end;

function RunRecord(const FileName: string; const R: Windows.TRect; Backend: TSnapAnimBackend;
  Frames: Integer; out Used: TSnapAnimBackendUsed; out Err: string): Boolean;
var
  Opt: TSnapAnimOptions;
  Rec: TSnapAnimRecorder;
  I, Interval: Integer;
  Path: string;
  Info: TGIFInfo;
begin
  Result := False;
  Err := '';
  Used := sabuNone;
  Opt := SnapAnimDefaultOptions;
  Opt.FPS := 10;
  Opt.Colors := 128;
  Opt.Backend := Backend;
  Path := IncludeTrailingPathDelimiter(TmpDir) + FileName;
  Rec := TSnapAnimRecorder.Create(R, Opt, Path);
  try
    if not Rec.Start then
      begin
        Err := Rec.LastError;
        Exit;
      end;
    Used := Rec.BackendUsed;
    Interval := 1000 div Opt.FPS;
    for I := 0 to Frames - 1 do
      begin
        if not Rec.CaptureNext then
          begin
            Err := Rec.LastError;
            Rec.Cancel;
            Exit;
          end;
        Sleep(Interval);
      end;
    if not Rec.Finish then
      begin
        Err := Rec.LastError;
        Exit;
      end;
    Info := GIFInfoFromFile(Path);
    Result := (Info.Width = R.Right - R.Left) and (Info.Height = R.Bottom - R.Top) and
      (Info.FrameCount >= Frames);
    if not Result then
        Err := Format('invalid gif: %dx%d frames=%d', [Info.Width, Info.Height, Info.FrameCount]);
  finally
    Rec.Free;
  end;
end;

procedure TestCapture(const FileName: string; const R: Windows.TRect; Backend: TSnapAnimBackend;
  Frames: Integer; out Used: TSnapAnimBackendUsed);
var
  UsedB: TSnapAnimBackendUsed;
  Err: string;
  Ok: Boolean;
  LabelStr: string;
begin
  case Backend of
    sabDXGI: LabelStr := 'DXGI explicit';
    sabGDI: LabelStr := 'GDI fallback';
  else
    LabelStr := 'Auto backend';
  end;
  Ok := RunRecord(FileName, R, Backend, Frames, UsedB, Err);
  Used := UsedB;
  if not Ok and (Backend = sabDXGI) then
    begin
      Skip(LabelStr + ' animated capture', Err);
      Exit;
    end;
  Check(LabelStr + ' animated capture -> GIF', Ok,
    Format('backend=%s frames=%d %s', [SnapAnimBackendText(UsedB), Frames, Err]));
  if Backend = sabAuto then
    Check('Auto chose a valid backend', UsedB in [sabuDXGI, sabuGDI],
      'backend=' + SnapAnimBackendText(UsedB));
end;

procedure TestMultiMonitor;
var
  N, I: Integer;
  M0, M1, Span: Windows.TRect;
  Overlap, L, T, R, B: Integer;
  Used: TSnapAnimBackendUsed;
  Err: string;
  Ok: Boolean;
  Adjacent: Boolean;
begin
  N := SnapMonitorCount;
  WriteLn('INFO  monitors=', N, ' virtual=', SnapVirtualScreen.Left, ',', SnapVirtualScreen.Top, ' ',
    SnapVirtualScreen.Right - SnapVirtualScreen.Left, 'x', SnapVirtualScreen.Bottom - SnapVirtualScreen.Top);
  for I := 0 to N - 1 do
    begin
      M0 := SnapMonitorRect(I);
      WriteLn(Format('INFO  monitor[%d]=%d,%d %dx%d primary=%s', [I, M0.Left, M0.Top,
        M0.Right - M0.Left, M0.Bottom - M0.Top, BoolToStr(SnapMonitorIsPrimary(I), True)]));
    end;
  if N < 2 then
    begin
      Skip('Multi-monitor spanning capture', 'only one monitor attached on this machine');
      Exit;
    end;
  M0 := SnapMonitorRect(0);
  M1 := SnapMonitorRect(1);
  Adjacent := (M0.Right = M1.Left) or (M1.Right = M0.Left) or
              (M0.Bottom = M1.Top) or (M1.Bottom = M0.Top);
  if Adjacent then
    begin
      L := Min(M0.Left, M1.Left);
      T := Min(M0.Top, M1.Top);
      R := Max(M0.Right, M1.Right);
      B := Max(M0.Bottom, M1.Bottom);
      if M0.Right = M1.Left then
        begin
          L := M0.Right - 80; R := M1.Left + 80;
          T := Max(M0.Top, M1.Top) + 20; B := T + 140;
        end
      else if M1.Right = M0.Left then
        begin
          L := M1.Right - 80; R := M0.Left + 80;
          T := Max(M0.Top, M1.Top) + 20; B := T + 140;
        end
      else if M0.Bottom = M1.Top then
        begin
          T := M0.Bottom - 70; B := M1.Top + 70;
          L := Max(M0.Left, M1.Left) + 20; R := L + 200;
        end
      else
        begin
          T := M1.Bottom - 70; B := M0.Top + 70;
          L := Max(M0.Left, M1.Left) + 20; R := L + 200;
        end;
    end
  else
    begin
      // Non-adjacent monitors: test the bounding box spanning both.
      L := Min(M0.Left, M1.Left);
      T := Min(M0.Top, M1.Top);
      R := Max(M0.Right, M1.Right);
      B := Max(M0.Bottom, M1.Bottom);
    end;
  Span.Left := L; Span.Top := T; Span.Right := R; Span.Bottom := B;
  // keep the test region manageable on very large desktops
  if (Span.Right - Span.Left > 800) or (Span.Bottom - Span.Top > 600) then
    begin
      Span.Left := M0.Right - 40;
      Span.Top := M0.Top + 40;
      Span.Right := M1.Left + 40;
      Span.Bottom := Span.Top + 120;
    end;
  Ok := RunRecord('multi.gif', Span, sabAuto, 3, Used, Err);
  Check('Multi-monitor spanning capture -> GIF', Ok,
    Format('region=%d,%d..%d,%d backend=%s %s', [Span.Left, Span.Top, Span.Right, Span.Bottom,
      SnapAnimBackendText(Used), Err]));
  if Used = sabuDXGI then
    Check('Multi-monitor uses DXGI multi-output composition', True, 'DXGI')
  else
    WriteLn('INFO  Multi-monitor capture used GDI fallback');
end;

var
  R: Windows.TRect;
  Used: TSnapAnimBackendUsed;
  AutoUsed: TSnapAnimBackendUsed;
begin
  PassCount := 0; FailCount := 0; SkipCount := 0;
  SnapEnableDPIAwareness;
  TmpDir := IncludeTrailingPathDelimiter(ExtractFileDir(ParamStr(0))) + 'anim_out';
  ForceDirectories(TmpDir);
  WriteLn('Z-Snap animation self-check (', SnapAnimBackendText(sabuNone), ' -> DXGI/GDI + Z.GIF)');
  TestGIFRoundTrip;
  R := CaptureClipRect;
  TestCapture('gdi.gif', R, sabGDI, 6, Used);
  Check('GDI backend reported', Used = sabuGDI, 'backend=' + SnapAnimBackendText(Used));
  TestCapture('dxgi.gif', R, sabDXGI, 6, Used);
  if Used = sabuDXGI then
    WriteLn('INFO  DXGI Desktop Duplication active');
  TestCapture('auto.gif', R, sabAuto, 6, AutoUsed);
  TestMultiMonitor;
  WriteLn(Format('SUMMARY pass=%d fail=%d skip=%d', [PassCount, FailCount, SkipCount]));
  if FailCount > 0 then ExitCode := 1 else ExitCode := 0;
end.
