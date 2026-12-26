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
  Z.Core, Z.Geometry2D, Z.MemoryRaster, Z.Snap.Types, Z.Snap.Core, Z.Snap.MCP;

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
  WriteLn('  zsnap-cli --out <path>            write the capture to <path> (.png/.jpg/.webp)');
  WriteLn('  zsnap-cli --no-history            with --capture*: do not add to the history index');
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
  if (FindArg('--capture') > 0) or (FindArg('--capture-rect') > 0) then
    begin
      RunCapture;
      Exit;
    end;
  PrintHelp;
  I := 0;
  if I = 1 then ;
end.