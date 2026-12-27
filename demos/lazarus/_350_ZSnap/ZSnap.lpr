program ZSnap;

{
  Z-Snap entry point.

  Modes:
    ZSnap.exe                 start the hub window (tray + global hotkey + MCP)
    ZSnap.exe --version       print version and exit
    ZSnap.exe --stdio         run MCP over stdin/stdout (for MCP clients)
    ZSnap.exe --capture       capture the full virtual screen, save + history
    ZSnap.exe --capture N     capture monitor N (1-based)
    ZSnap.exe --out <path>    with --capture: explicit output path
}

{$mode delphi}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Interfaces, Forms, SysUtils, Classes, Math,
  Z.Core, Z.Geometry2D, Z.MemoryRaster, Z.Snap.Types, Z.Snap.Core, Z.Snap.MCP,
  ZSnapMainForm, ZSnapOverlayForm, ZSnapPinForm, ZSnapVideoEditForm;
{$R *.res}

function ParamValue(const Key: string): string;
var
  I: Integer;
begin
  Result := '';
  for I := 1 to ParamCount - 1 do
    if SameText(ParamStr(I), Key) then
      begin
        Result := ParamStr(I + 1);
        Exit;
      end;
end;

function HasSwitch(const Key: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 1 to ParamCount do
    if SameText(ParamStr(I), Key) then
      begin
        Result := True;
        Exit;
      end;
end;

procedure RunStdio;
var
  Core: TZSnapMCPCore;
  Line, Resp: string;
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

procedure RunCliCapture;
var
  R: TMRaster;
  OutPath, MonArg: string;
  MonIdx: Integer;
  Item: TSnapHistoryItem;
  Ok: Boolean;
begin
  R := nil;
  MonArg := ParamValue('--capture');
  OutPath := ParamValue('--out');
  try
    if TryStrToInt(MonArg, MonIdx) and (MonIdx >= 1) then
        R := SnapCaptureMonitor(MonIdx - 1)
    else
        R := SnapCaptureFullScreen;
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
    if SnapHistoryAdd(R, 'cli:capture', Item, C_ZSnap_HISTORY_LIMIT_DEFAULT) then
        WriteLn('history: ' + Item.FullPath);
    R.Free;
  except
    on E: Exception do
      begin
        WriteLn('error: ' + E.Message);
        ExitCode := 1;
      end;
  end;
end;

var
  MainFrm: TZSnapMainForm;
  EditFrm: TZSnapVideoEditForm;

begin
  if HasSwitch('--version') then
    begin
      WriteLn(C_ZSnap_APP + ' ' + C_ZSnap_VERSION + ' (Windows, Z stack)');
      Exit;
    end;
  if HasSwitch('--help') or HasSwitch('-h') then
    begin
      WriteLn('Z-Snap ' + C_ZSnap_VERSION);
      WriteLn('  ZSnap.exe                 start the hub window');
      WriteLn('  ZSnap.exe --stdio         MCP over stdin/stdout');
      WriteLn('  ZSnap.exe --capture [N]   capture screen or monitor N, add to history');
      WriteLn('  ZSnap.exe --out <path>    output path for --capture');
      WriteLn('  ZSnap.exe --version       print version');
      Exit;
    end;
  if HasSwitch('--stdio') then
    begin
      RunStdio;
      Exit;
    end;
  if HasSwitch('--capture') then
    begin
      RunCliCapture;
      Exit;
    end;

  if HasSwitch('--edit-video') then
    begin
      SnapEnableDPIAwareness;
      RequireDerivedFormResource := True;
      Application.Scaled := True;
      Application.Initialize;
      Application.Title := 'Z-Snap 视频编辑';
      EditFrm := TZSnapVideoEditForm.Create(Application);
      EditFrm.ShotcutConfigured := SnapSettingsLoad.ShotcutExe;
      EditFrm.LoadVideo(ParamValue('--edit-video'), vcH264, vctMP4, 15, 5000, True);
      EditFrm.Show;
      Application.Run;
      Exit;
    end;

  SnapEnableDPIAwareness;
  if not ZSnapSingleInstanceCheck then
    Exit;
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := 'Z-Snap 截图';
  MainFrm := nil;
  Application.CreateForm(TZSnapMainForm, MainFrm);
  Application.Run;
end.
