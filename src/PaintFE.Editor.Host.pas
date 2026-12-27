unit PaintFE.Editor.Host;
(* ============================================================================
  PaintFE.Editor.Host - 宿主应用接入改版 PaintFE GUI 编辑器。

  设计目标
  --------
  * 宿主应用（Lazarus/FPC 或其它 Pascal 程序）调用本单元，把本地图片交给
    改版 PaintFE GUI 编辑：编辑器显示原生界面和“完成并返回”按钮。
  * 编辑器路径必须指向带 --return-output / --return-meta 支持的新版
    PaintFE（PaintFE-LF GUI fork）。
  * 编辑器返回后读取状态 JSON（PaintFE 写入）：
      { "version":1, "status":"ok"|"cancelled",
        "output":"...", "source":"...", "format":"png",
        "width":640, "height":480, "bytes":6033,
        "message":"", "unix_ms":... }
  * 支持两种宿主使用方式：
      1. 同步：RunAndWait(...) 一步完成拉起、等待、解析。
      2. 异步（推荐 GUI 主程序）：Launch(...) 后由宿主定时器轮询
         IsRunning / CheckCompleted(...)，主界面不阻塞。
  * 取消（用户直接关闭编辑器窗口）时状态为 cancelled，原图保持不变；
    失败时返回明确状态，宿主继续显示原图即可。

  依赖：FPC 3.2.2+ RTL（SysUtils, Classes, Process）与 fcl-json
        （fpjson, jsonparser）。Linux / Windows 通用。
  ============================================================================ *)
{$IFDEF FPC}
  {$MODE DELPHI}{$H+}
{$ENDIF}
{$CODEPAGE UTF8}

interface

uses
  SysUtils, Classes, Process, fpjson, jsonparser;

type
  TPaintFEHostStatus = (
    phsNone,           // 尚未完成/尚未启动
    phsOk,             // 编辑器导出成功，status=ok
    phsCancelled,      // 用户在编辑器中取消（关闭窗口），status=cancelled
    phsLaunchFailed,   // 编辑器进程无法启动
    phsMetaMissing,    // 编辑器退出但没有状态文件
    phsMetaInvalid,    // 状态文件损坏或字段不合法
    phsOutputMissing,  // status=ok 但输出图片不存在/为空
    phsError           // 其他错误（含编辑器返回未知 status）
  );

  TPaintFEReturnResult = record
    Status: TPaintFEHostStatus;
    Success: Boolean;
    StatusText: string;      // "ok" / "cancelled" / 宿主错误码
    OutputFile: string;      // 编辑后的输出图片（ok 时）
    SourceFile: string;      // 传入编辑器的原图
    Format: string;          // png / jpeg / webp ...
    Width: Integer;
    Height: Integer;
    Bytes: Int64;
    Message: string;
    ExitCode: Integer;       // 编辑器进程退出码，-1 表示尚未退出/未知
  end;

  TPaintFEEditorHost = class
  private
    FEditorExe: string;
    FInputFile: string;
    FOutputFile: string;
    FMetaFile: string;
    FProcess: TProcess;
    FLastError: string;
    FStarted: Boolean;
    FCompleted: Boolean;
    FExitCode: Integer;
    FFinalized: Boolean;
    FFinalResult: TPaintFEReturnResult;
    function GetIsRunning: Boolean;
    procedure ClearProcess;
    procedure FillDefaultResult(out AResult: TPaintFEReturnResult;
      AStatus: TPaintFEHostStatus; const AStatusText, AMessage: string);
    function EvaluateMetaFile(out AResult: TPaintFEReturnResult): Boolean;
  public
    constructor Create(const AEditorExe: string);
    destructor Destroy; override;

    // 启动编辑器（不阻塞）。InputImage / OutputImage 会转为绝对路径。
    // MetaJson 为空时默认 OutputImage + '.meta.json'。
    function Launch(const InputImage, OutputImage: string;
      const MetaJson: string = ''; const Format: string = '';
      Quality: Integer = 0; DeleteStaleFiles: Boolean = True): Boolean;

    // 异步轮询：进程已退出时返回 True 并填充 AResult（只评估一次）。
    function CheckCompleted(out AResult: TPaintFEReturnResult): Boolean;

    // 同步等待：等待进程退出并返回 True（若尚未启动返回 False）。
    function WaitForCompletion(out AResult: TPaintFEReturnResult): Boolean;

    // 同步便捷入口：Launch + WaitForCompletion。
    function RunAndWait(const InputImage, OutputImage: string;
      out AResult: TPaintFEReturnResult;
      const MetaJson: string = ''; const Format: string = '';
      Quality: Integer = 0; DeleteStaleFiles: Boolean = True): Boolean;

    property EditorExe: string read FEditorExe;
    property InputFile: string read FInputFile;
    property OutputFile: string read FOutputFile;
    property MetaFile: string read FMetaFile;
    property LastError: string read FLastError;
    property IsRunning: Boolean read GetIsRunning;
    property ExitCode: Integer read FExitCode;
  end;

function PaintFEHostStatusText(AStatus: TPaintFEHostStatus): string;

implementation

function PaintFEHostStatusText(AStatus: TPaintFEHostStatus): string;
begin
  case AStatus of
    phsNone: Result := 'none';
    phsOk: Result := 'ok';
    phsCancelled: Result := 'cancelled';
    phsLaunchFailed: Result := 'launch-failed';
    phsMetaMissing: Result := 'meta-missing';
    phsMetaInvalid: Result := 'meta-invalid';
    phsOutputMissing: Result := 'output-missing';
  else
    Result := 'error';
  end;
end;

function AbsPath(const Path: string): string;
begin
  Result := ExpandFileName(Trim(Path));
end;

function JsonField(const Obj: TJSONObject; const Name: string): TJSONData;
begin
  Result := nil;
  if Obj <> nil then
    Result := Obj.Find(Name);
end;

function JsonText(const Obj: TJSONObject; const Name: string;
  const Default: string = ''): string;
var
  Data: TJSONData;
begin
  Data := JsonField(Obj, Name);
  if (Data <> nil) and (Data.JSONType = jtString) then
    Result := Data.AsString
  else
    Result := Default;
end;

function JsonInt64(const Obj: TJSONObject; const Name: string;
  Default: Int64 = 0): Int64;
var
  Data: TJSONData;
begin
  Data := JsonField(Obj, Name);
  if (Data <> nil) and (Data.JSONType = jtNumber) then
    Result := Data.AsInt64
  else
    Result := Default;
end;

function SamePathText(const A, B: string): Boolean;
begin
  {$IFDEF WINDOWS}
  Result := SameText(ExpandFileName(A), ExpandFileName(B));
  {$ELSE}
  Result := ExpandFileName(A) = ExpandFileName(B);
  {$ENDIF}
end;

function ReadAllText(const FileName: string; out Text: string;
  out Error: string): Boolean;
var
  FS: TFileStream;
  Buffer: TBytes;
  Count: Int64;
begin
  Result := False;
  Text := '';
  Error := '';
  if not FileExists(FileName) then
  begin
    Error := 'file not found: ' + FileName;
    Exit;
  end;
  try
    FS := TFileStream.Create(FileName, fmOpenRead or fmShareDenyWrite);
    try
      Count := FS.Size;
      if Count > 64 * 1024 * 1024 then
      begin
        Error := 'meta file too large: ' + FileName;
        Exit;
      end;
      SetLength(Buffer, Count);
      if Count > 0 then
        FS.ReadBuffer(Buffer[0], Count);
      if Count > 0 then
        SetString(Text, PAnsiChar(@Buffer[0]), Count)
      else
        Text := '';
      Result := True;
    finally
      FS.Free;
    end;
  except
    on E: Exception do
    begin
      Error := E.Message;
      Result := False;
    end;
  end;
end;

{ TPaintFEEditorHost }

constructor TPaintFEEditorHost.Create(const AEditorExe: string);
begin
  inherited Create;
  FEditorExe := '';
  if Trim(AEditorExe) <> '' then
    FEditorExe := AbsPath(AEditorExe);
  FInputFile := '';
  FOutputFile := '';
  FMetaFile := '';
  FProcess := nil;
  FLastError := '';
  FStarted := False;
  FCompleted := False;
  FExitCode := -1;
  FFinalized := False;
  FillDefaultResult(FFinalResult, phsNone, 'none', '');
end;

destructor TPaintFEEditorHost.Destroy;
begin
  ClearProcess;
  inherited Destroy;
end;

procedure TPaintFEEditorHost.ClearProcess;
begin
  if FProcess <> nil then
    FreeAndNil(FProcess);
end;

function TPaintFEEditorHost.GetIsRunning: Boolean;
begin
  Result := FStarted and (not FCompleted) and (FProcess <> nil);
  if Result then
  try
    Result := FProcess.Running;
  except
    Result := False;
  end;
end;

procedure TPaintFEEditorHost.FillDefaultResult(out AResult: TPaintFEReturnResult;
  AStatus: TPaintFEHostStatus; const AStatusText, AMessage: string);
begin
  AResult := Default(TPaintFEReturnResult);
  AResult.Status := AStatus;
  AResult.Success := AStatus = phsOk;
  AResult.StatusText := AStatusText;
  AResult.OutputFile := '';
  AResult.SourceFile := FInputFile;
  AResult.Format := '';
  AResult.Width := 0;
  AResult.Height := 0;
  AResult.Bytes := 0;
  AResult.Message := AMessage;
  AResult.ExitCode := FExitCode;
end;

function TPaintFEEditorHost.Launch(const InputImage, OutputImage: string;
  const MetaJson: string; const Format: string;
  Quality: Integer; DeleteStaleFiles: Boolean): Boolean;
var
  MetaPath: string;
  P: TProcess;
begin
  Result := False;
  FLastError := '';
  FStarted := False;
  FCompleted := False;
  FFinalized := False;
  FExitCode := -1;
  ClearProcess;

  if FEditorExe = '' then
  begin
    FLastError := '编辑器路径为空（需要指向改版 PaintFE 可执行文件）';
    Exit;
  end;
  if not FileExists(FEditorExe) then
  begin
    FLastError := '编辑器不存在: ' + FEditorExe;
    Exit;
  end;
  if Trim(InputImage) = '' then
  begin
    FLastError := '输入图片路径为空';
    Exit;
  end;
  if Trim(OutputImage) = '' then
  begin
    FLastError := '输出图片路径为空';
    Exit;
  end;

  FInputFile := AbsPath(InputImage);
  FOutputFile := AbsPath(OutputImage);
  MetaPath := Trim(MetaJson);
  if MetaPath = '' then
    MetaPath := FOutputFile + '.meta.json';
  FMetaFile := AbsPath(MetaPath);

  if not FileExists(FInputFile) then
  begin
    FLastError := '输入图片不存在: ' + FInputFile;
    Exit;
  end;
  if SamePathText(FOutputFile, FInputFile) then
  begin
    FLastError := '输出路径不能与原图相同（请使用单独输出文件，保留原图）';
    Exit;
  end;
  if (Quality <> 0) and ((Quality < 1) or (Quality > 100)) then
  begin
    FLastError := '质量参数必须在 1..100 或为 0（默认）';
    Exit;
  end;

  if DeleteStaleFiles then
  begin
    if FileExists(FOutputFile) then
      DeleteFile(FOutputFile);
    if FileExists(FMetaFile) and (not SamePathText(FMetaFile, FInputFile)) then
      DeleteFile(FMetaFile);
  end;

  P := TProcess.Create(nil);
  try
    P.Executable := FEditorExe;
    P.Parameters.Add(FInputFile);
    P.Parameters.Add('--return-output');
    P.Parameters.Add(FOutputFile);
    P.Parameters.Add('--return-meta');
    P.Parameters.Add(FMetaFile);
    if Trim(Format) <> '' then
    begin
      P.Parameters.Add('--return-format');
      P.Parameters.Add(LowerCase(Trim(Format)));
    end;
    if Quality > 0 then
    begin
      P.Parameters.Add('--return-quality');
      P.Parameters.Add(IntToStr(Quality));
    end;
    // 不设 poWaitOnExit：宿主继续跑事件循环/轮询。
    P.Options := [];
    P.Execute;
  except
    on E: Exception do
    begin
      FLastError := '启动编辑器失败: ' + E.Message;
      FreeAndNil(P);
      Exit;
    end;
  end;
  FProcess := P;
  FStarted := True;
  Result := True;

end;

function TPaintFEEditorHost.EvaluateMetaFile(
  out AResult: TPaintFEReturnResult): Boolean;
var
  Text, Err, StatusText: string;
  Data: TJSONData;
  Obj: TJSONObject;
  OutFile: string;
  FileSize: Int64;
begin
  Result := False;
  if not FileExists(FMetaFile) then
  begin
    FillDefaultResult(AResult, phsMetaMissing, 'meta-missing',
      '编辑器已退出，但没有生成状态文件: ' + FMetaFile);
    Exit;
  end;
  if not ReadAllText(FMetaFile, Text, Err) then
  begin
    FillDefaultResult(AResult, phsMetaInvalid, 'meta-invalid',
      '无法读取状态文件: ' + Err);
    Exit;
  end;
  Data := nil;
  try
    try
      Data := GetJSON(Text);
    except
      on E: Exception do
      begin
        FillDefaultResult(AResult, phsMetaInvalid, 'meta-invalid',
          '状态文件 JSON 无效: ' + E.Message);
        Exit;
      end;
    end;
    if (Data = nil) or (Data.JSONType <> jtObject) then
    begin
      FillDefaultResult(AResult, phsMetaInvalid, 'meta-invalid',
        '状态文件根节点不是 JSON 对象');
      Exit;
    end;
    Obj := TJSONObject(Data);
    StatusText := LowerCase(Trim(JsonText(Obj, 'status')));
    FillDefaultResult(AResult, phsError, StatusText, JsonText(Obj, 'message'));
    AResult.SourceFile := JsonText(Obj, 'source', FInputFile);
    AResult.Format := JsonText(Obj, 'format');
    AResult.Width := Integer(JsonInt64(Obj, 'width', 0));
    AResult.Height := Integer(JsonInt64(Obj, 'height', 0));
    AResult.Bytes := JsonInt64(Obj, 'bytes', 0);
    AResult.ExitCode := FExitCode;

    if StatusText = 'ok' then
    begin
      OutFile := Trim(JsonText(Obj, 'output'));
      if OutFile = '' then
        OutFile := FOutputFile
      else
        OutFile := AbsPath(OutFile);
      AResult.OutputFile := OutFile;
      if not FileExists(OutFile) then
      begin
        AResult.Status := phsOutputMissing;
        AResult.StatusText := 'output-missing';
        AResult.Success := False;
        AResult.Message := '编辑器返回成功，但输出图片不存在: ' + OutFile;
        Exit;
      end;
      FileSize := 0;
      try
        with TFileStream.Create(OutFile, fmOpenRead or fmShareDenyNone) do
          try
            FileSize := Size;
          finally
            Free;
          end;
      except
        FileSize := 0;
      end;
      if FileSize <= 0 then
      begin
        AResult.Status := phsOutputMissing;
        AResult.StatusText := 'output-missing';
        AResult.Success := False;
        AResult.Bytes := 0;
        AResult.Message := '输出图片为空: ' + OutFile;
        Exit;
      end;
      if AResult.Bytes <= 0 then
        AResult.Bytes := FileSize;
      AResult.Status := phsOk;
      AResult.StatusText := 'ok';
      AResult.Success := True;
      Result := True;
      Exit;
    end
    else if StatusText = 'cancelled' then
    begin
      AResult.Status := phsCancelled;
      AResult.StatusText := 'cancelled';
      AResult.Success := False;
      if AResult.Message = '' then
        AResult.Message := '用户在编辑器中取消了编辑';
      Result := True;
      Exit;
    end
    else
    begin
      AResult.Status := phsError;
      if AResult.StatusText = '' then
        AResult.StatusText := 'unknown-status';
      AResult.Success := False;
      if AResult.Message = '' then
        AResult.Message := '编辑器返回了未知状态: ' + JsonText(Obj, 'status');
      Result := False;
      Exit;
    end;
  finally
    Data.Free;
  end;
end;

function TPaintFEEditorHost.CheckCompleted(
  out AResult: TPaintFEReturnResult): Boolean;
begin
  Result := False;
  AResult := Default(TPaintFEReturnResult);
  if FFinalized then
  begin
    AResult := FFinalResult;
    Exit(True);
  end;
  if (not FStarted) or (FProcess = nil) then
    Exit(False);
  try
    if FProcess.Running then
      Exit(False);
    FProcess.WaitOnExit;
    FExitCode := FProcess.ExitStatus;
  except
    on E: Exception do
    begin
      FExitCode := -1;
      FillDefaultResult(AResult, phsError, 'process-error',
        '等待编辑器进程失败: ' + E.Message);
      FCompleted := True;
      FFinalized := True;
      FFinalResult := AResult;
      Exit(True);
    end;
  end;
  FCompleted := True;
  if EvaluateMetaFile(AResult) then
  begin
    // EvaluateMetaFile already filled fields; if status ok/cancelled it
    // returns True. Unknown status returns False but still has error record.
  end;
  AResult.ExitCode := FExitCode;
  FFinalized := True;
  FFinalResult := AResult;
  Result := True;
end;

function TPaintFEEditorHost.WaitForCompletion(
  out AResult: TPaintFEReturnResult): Boolean;
begin
  Result := False;
  AResult := Default(TPaintFEReturnResult);
  if (not FStarted) or (FProcess = nil) then
  begin
    FillDefaultResult(AResult, phsLaunchFailed, 'not-started',
      '编辑器尚未启动: ' + FLastError);
    Exit;
  end;
  try
    FProcess.WaitOnExit;
    FExitCode := FProcess.ExitStatus;
  except
    on E: Exception do
    begin
      FillDefaultResult(AResult, phsError, 'process-error',
        '等待编辑器进程失败: ' + E.Message);
      FFinalized := True;
      FFinalResult := AResult;
      Exit(False);
    end;
  end;
  FCompleted := True;
  EvaluateMetaFile(AResult);
  AResult.ExitCode := FExitCode;
  FFinalized := True;
  FFinalResult := AResult;
  Result := True;
end;

function TPaintFEEditorHost.RunAndWait(const InputImage, OutputImage: string;
  out AResult: TPaintFEReturnResult;
  const MetaJson: string; const Format: string;
  Quality: Integer; DeleteStaleFiles: Boolean): Boolean;
begin
  AResult := Default(TPaintFEReturnResult);
  if not Launch(InputImage, OutputImage, MetaJson, Format, Quality,
    DeleteStaleFiles) then
  begin
    FillDefaultResult(AResult, phsLaunchFailed, 'launch-failed', FLastError);
    Exit(False);
  end;
  Result := WaitForCompletion(AResult);
end;

initialization
end.