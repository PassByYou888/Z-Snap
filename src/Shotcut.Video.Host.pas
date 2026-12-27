unit Shotcut.Video.Host;

{
  Z-Snap host bridge for the Z-Shotcut-LF video editor.

  Launches the portable Z-Shotcut-LF runtime (shotcut.exe --lf-service) with
  an isolated endpoint and appdata directory, asks its embedded editor to open
  one input video, waits for "Finish, Export and Return" (Ctrl+Enter) or
  Cancel, then returns the exported file path and status to Z-Snap.
}

{$IFDEF FPC}{$MODE DELPHI}{$H+}{$ENDIF}

interface

uses
  SysUtils, Classes, Process,
  {$IFDEF MSWINDOWS}Windows,{$ENDIF}
  Z.Shotcut.LF.Client;

type
  TShotcutReturnStatus = (svsCompleted, svsCancelled, svsFailed);

  TShotcutReturnResult = record
    Status: TShotcutReturnStatus;
    Success: Boolean;
    OutputFile: string;
    ProjectFile: string;
    Message: string;
    RawJson: string;
  end;

  TShotcutVideoHost = class
  private
    FExe: string;
    FWorkDir: string;
    FEndpoint: string;
    FLastError: string;
    FProcess: TProcess;
    FClient: TShotcutLFClient;
    function ServiceAlive: Boolean;
    procedure StopService;
  public
    constructor Create(const AExe: string);
    destructor Destroy; override;
    { Runs one interactive edit session. Returns True if a definitive status
      (completed or cancelled) was received from Z-Shotcut-LF. False means the
      service could not be started or the call failed; LastError has details. }
    function EditFile(const InputFile, OutputFile, ProjectFile: string;
      out Res: TShotcutReturnResult): Boolean;
    property LastError: string read FLastError;
  end;

function ResolveShotcutVideoExe(const AConfigured: string): string;

implementation

function ResolveShotcutVideoExe(const AConfigured: string): string;
var
  Env, Dir, P: string;
  Cands: array of string;
  I: Integer;
procedure AddCand(const S: string);
begin
  if Trim(S) = '' then Exit;
  SetLength(Cands, Length(Cands) + 1);
  Cands[High(Cands)] := S;
end;
begin
  Result := '';
  if (Trim(AConfigured) <> '') and FileExists(Trim(AConfigured)) then
    Exit(Trim(AConfigured));
  Env := Trim(SysUtils.GetEnvironmentVariable('ZSNAP_SHOTCUT_EXE'));
  if (Env <> '') and FileExists(Env) then Exit(Env);
  Dir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
  AddCand(Dir + 'Shotcut\shotcut.exe');
  AddCand(Dir + 'Shotcut\app\shotcut.exe');
  AddCand(Dir + 'Z-Shotcut-LF\app\shotcut.exe');
  AddCand(Dir + 'shotcut.exe');
  AddCand(Dir + '..\Shotcut\shotcut.exe');
  AddCand(Dir + '..\Z-Shotcut-LF-Portable\app\shotcut.exe');
  AddCand(Dir + '..\..\Z-Shotcut-LF-Portable\app\shotcut.exe');
  AddCand(ExpandFileName(Dir + '..\..\..\..\Z-Shotcut-LF-Portable\app\shotcut.exe'));
  AddCand(ExpandFileName(Dir + '..\..\..\..\Z-Shotcut-LF\app\shotcut.exe'));
  AddCand(IncludeTrailingPathDelimiter(SysUtils.GetEnvironmentVariable('LOCALAPPDATA')) +
    'Z-Shotcut-LF\app\shotcut.exe');
  AddCand(IncludeTrailingPathDelimiter(SysUtils.GetEnvironmentVariable('ProgramFiles')) +
    'Z-Shotcut-LF\app\shotcut.exe');
  for I := 0 to High(Cands) do
    begin
      P := ExpandFileName(Cands[I]);
      if FileExists(P) then Exit(P);
    end;
end;

constructor TShotcutVideoHost.Create(const AExe: string);
begin
  inherited Create;
  FExe := AExe;
  FWorkDir := ExtractFilePath(AExe);
  FLastError := '';
  FProcess := nil;
  FClient := nil;
end;

destructor TShotcutVideoHost.Destroy;
begin
  StopService;
  inherited Destroy;
end;

function TShotcutVideoHost.ServiceAlive: Boolean;
begin
  Result := (FProcess <> nil) and FProcess.Running;
end;

procedure TShotcutVideoHost.StopService;
var
  Resp: string;
  I: Integer;
begin
  if FClient <> nil then
    begin
      try
        if FClient.Connected then FClient.ShutdownService(Resp);
      except
      end;
      try
        FreeAndNil(FClient);
      except
        FClient := nil;
      end;
    end;
  if FProcess <> nil then
    begin
      try
        for I := 1 to 30 do
          begin
            if not FProcess.Running then Break;
            Sleep(100);
          end;
        if FProcess.Running then
          begin
            try
              FProcess.Terminate(1);
            except
            end;
          end;
      except
      end;
      try
        FreeAndNil(FProcess);
      except
        FProcess := nil;
      end;
    end;
end;

function TShotcutVideoHost.EditFile(const InputFile, OutputFile,
  ProjectFile: string; out Res: TShotcutReturnResult): Boolean;
var
  Resp, StatusStr, OutStr, ErrMsg: string;
  AppDataDir, ExeDir: string;
  Ok: Boolean;
  Deadline: QWord;
begin
  Result := False;
  Res.Status := svsFailed;
  Res.Success := False;
  Res.OutputFile := '';
  Res.ProjectFile := ProjectFile;
  Res.Message := '';
  Res.RawJson := '';
  FLastError := '';

  if (FExe = '') or (not FileExists(FExe)) then
    begin
      FLastError := '未找到 Z-Shotcut-LF 的 shotcut.exe';
      Res.Message := FLastError;
      Exit;
    end;
  if (InputFile = '') or (not FileExists(InputFile)) then
    begin
      FLastError := '待编辑的视频文件不存在';
      Res.Message := FLastError;
      Exit;
    end;

  StopService;

  ExeDir := IncludeTrailingPathDelimiter(ExtractFilePath(FExe));
  AppDataDir := IncludeTrailingPathDelimiter(IncludeTrailingPathDelimiter(
    IncludeTrailingPathDelimiter(SysUtils.GetEnvironmentVariable('APPDATA')) + 'Z-Snap') + 'shotcut_appdata');
  ForceDirectories(AppDataDir);
  FEndpoint := 'ipc:shotcut_zsnap_' + IntToHex(GetCurrentProcessId, 4) + '_' +
    IntToHex(GetTickCount and $FFFF, 4);

  FProcess := TProcess.Create(nil);
  try
    FProcess.Executable := FExe;
    FProcess.Parameters.Add('--lf-service');
    FProcess.Parameters.Add('--lf-endpoint');
    FProcess.Parameters.Add(FEndpoint);
    FProcess.Parameters.Add('--lf-app');
    FProcess.Parameters.Add(SHOTCUT_LF_SERVICE_APP);
    FProcess.Parameters.Add('--noupgrade');
    FProcess.Parameters.Add('--appdata');
    FProcess.Parameters.Add(ExcludeTrailingPathDelimiter(AppDataDir));
    FProcess.CurrentDirectory := ExeDir;
    FProcess.Options := [poNoConsole];
    FProcess.Execute;
  except
    on E: Exception do
      begin
        FLastError := '启动 Z-Shotcut-LF 失败：' + E.Message;
        Res.Message := FLastError;
        StopService;
        Exit;
      end;
  end;

  FClient := TShotcutLFClient.Create(FEndpoint);
  try
    if not FClient.Connect then
      begin
        FLastError := '连接 Z-Shotcut-LF 服务失败：' + FClient.LastError;
        Res.Message := FLastError;
        StopService;
        Exit;
      end;
    if not FClient.WaitForService(60000) then
      begin
        if not ServiceAlive then
          FLastError := 'Z-Shotcut-LF 服务启动后提前退出'
        else
          FLastError := '等待 Z-Shotcut-LF 编辑器就绪超时';
        Res.Message := FLastError;
        StopService;
        Exit;
      end;
    Ok := False;
    Resp := '';
    Deadline := GetTickCount64 + 90000;
    repeat
      Ok := FClient.EditFile(InputFile, OutputFile, Resp, '', ProjectFile, 0);
      if not Ok then Break;
      if ShotcutLFReplyOk(Resp) then Break;
      { The LF service starts listening before Shotcut's main window is ready.
        Keep retrying while the editor reports it is still warming up. }
      if (ShotcutLFJsonString(Resp, 'code') = 'unavailable') or
         (Pos('still starting', ShotcutLFJsonString(Resp, 'message')) > 0) or
         (Pos('try again shortly', ShotcutLFJsonString(Resp, 'message')) > 0) then
        begin
          Sleep(500);
          Continue;
        end;
      Break;
    until GetTickCount64 > Deadline;
    Res.RawJson := Resp;
    if (not Ok) or (Resp = '') then
      begin
        FLastError := '调用 Z-Shotcut-LF 编辑失败：' + FClient.LastError;
        Res.Message := FLastError;
        StopService;
        Exit;
      end;
    if not ShotcutLFReplyOk(Resp) then
      begin
        ErrMsg := ShotcutLFJsonString(Resp, 'message');
        if ErrMsg = '' then ErrMsg := ShotcutLFJsonString(Resp, 'code');
        if ErrMsg = '' then ErrMsg := '服务返回错误';
        FLastError := ErrMsg;
        Res.Message := ErrMsg;
        StopService;
        Exit;
      end;
    if Pos('"cancelled":true', Resp) > 0 then
      StatusStr := 'cancelled'
    else if (Pos('"completed":true', Resp) > 0) or
      (Pos('"status":"completed"', Resp) > 0) then
      StatusStr := 'completed'
    else
      StatusStr := '';
    OutStr := ShotcutLFJsonString(Resp, 'output');
    OutStr := StringReplace(OutStr, '/', '\', [rfReplaceAll]);
    Result := True;
    if StatusStr = 'completed' then
      begin
        if OutStr = '' then OutStr := OutputFile;
        if not FileExists(OutStr) then
          begin
            Res.Status := svsFailed;
            Res.Success := False;
            Res.OutputFile := '';
            Res.Message := 'Z-Shotcut-LF 报告完成，但没有找到导出文件';
            FLastError := Res.Message;
          end
        else
          begin
            Res.Status := svsCompleted;
            Res.Success := True;
            Res.OutputFile := OutStr;
          end;
      end
    else if StatusStr = 'cancelled' then
      begin
        Res.Status := svsCancelled;
        Res.Success := False;
        Res.OutputFile := '';
      end
    else
      begin
        Res.Status := svsFailed;
        Res.Success := False;
        Res.Message := 'Z-Shotcut-LF 返回未知状态：' + StatusStr;
        FLastError := Res.Message;
      end;
  finally
    StopService;
  end;
end;

end.