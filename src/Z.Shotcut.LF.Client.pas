{
  Z-Shotcut-LF Pascal client
  Copyright (c) 2026 Z-Series contributors
  License: GPL-3.0-or-later (same as Z-Shotcut-LF)

  Calls a running Z-Shotcut-LF service (Shotcut with --lf-service) through
  the LingoFuse C ABI. Works with Free Pascal / Lazarus and Delphi 10.4+.

  Requirements:
    - lingofuse_import.pas + lingofuse_helper.pas (in .\lf next to this unit)
    - LingoFuse64.dll (+ z_ipc_64.dll, mimalloc64.dll, mimalloc-redirect.dll)
      next to the client executable or reachable through PATH.

  Protocol: UTF-8 JSON envelope over the LingoFuse "call" channel.
    request : any UTF-8 JSON bytes (the LF service reads them as JSON)
    response: ok-true / ok-false envelope with v, api, data or error, meta
              (see docs in the Z-Shotcut-LF repository for field details)

  This unit is deliberately dependency-free apart from the LingoFuse Pascal
  binding: no Z.Core, no JSON library. Responses are returned as raw UTF-8
  text (decoded to UnicodeString) and small helpers are provided to read the
  few fields a caller typically needs. Use a real JSON parser when you need
  to walk large results (timeline.clips, capabilities, ...).
}
unit Z.Shotcut.LF.Client;

{$IFDEF FPC}
{$MODE DELPHI}
{$ENDIF}

interface

uses
  SysUtils, Classes, SyncObjs,
  {$IFDEF MSWINDOWS}
  {$IFDEF FPC}Windows{$ELSE}Winapi.Windows{$ENDIF},
  {$ENDIF}
  lingofuse_import, lingofuse_helper;

const
  SHOTCUT_LF_DEFAULT_ENDPOINT = 'ipc:shotcut';
  SHOTCUT_LF_SERVICE_APP      = 'Shotcut';
  SHOTCUT_LF_TIMEOUT_INFO     = 15000;
  SHOTCUT_LF_TIMEOUT_INVOKE   = 60000;
  SHOTCUT_LF_TIMEOUT_EXPORT   = 620000;
  SHOTCUT_LF_TIMEOUT_EDIT     = 3600000; // interactive editing can take a long time

  SHOTCUT_LF_API_PING      = 'ping';
  SHOTCUT_LF_API_INFO      = 'info';
  SHOTCUT_LF_API_STATE     = 'state';
  SHOTCUT_LF_API_CAPAB     = 'capabilities';
  SHOTCUT_LF_API_INVOKE    = 'invoke';
  SHOTCUT_LF_API_OPEN      = 'open';
  SHOTCUT_LF_API_SAVE      = 'save';
  SHOTCUT_LF_API_EXPORT    = 'export';
  SHOTCUT_LF_API_EDIT      = 'edit';
  SHOTCUT_LF_API_SHUTDOWN  = 'shutdown';

type
  { Transport + JSON text pair returned by every high level call helper. }
  TShotcutLFReply = record
    TransportOk: Boolean;
    Json: string;        // raw response text ('' when transport failed)
    ErrorText: string;   // transport error when TransportOk is False
  end;

  TShotcutLFClient = class
  private
    FEndpoint: string;
    FAppName: string;
    FLock: SyncObjs.TCriticalSection;
    FConnected: Boolean;
    FPrepared: Boolean;
    FWarm: Boolean;
    FLastError: string;
    function CallBytes(const Api: string; const ReqBytes: TBytes; TimeoutMs: UInt64): string;
  public
    constructor Create(const AEndpoint: string = SHOTCUT_LF_DEFAULT_ENDPOINT;
      const AAppName: string = SHOTCUT_LF_SERVICE_APP);
    destructor Destroy; override;

    { Process-wide prepare of the LingoFuse client link. Idempotent. }
    function Connect: Boolean;
    { Pump the LingoFuse network loop (GUI programs: call from a TTimer). }
    procedure Sync;
    { Release this client's hold on the LingoFuse link. }
    procedure Disconnect;

    { Wait until the service publishes ApiName on the Shotcut app. }
    function WaitForApi(const ApiName: string; TimeoutMs: Integer = 15000): Boolean;
    { Wait until the service publishes any API (uses "info"). }
    function WaitForService(TimeoutMs: Integer = 30000): Boolean;
    { Non-blocking check: has the Shotcut app published its "info" API? }
    function ServicePublished: Boolean;

    { Raw JSON call. Returns False on transport failure (LastError set). }
    function CallApi(const Api: string; const ReqJson: string; out Resp: string;
      TimeoutMs: UInt64 = SHOTCUT_LF_TIMEOUT_INFO): Boolean;

    { Typed convenience wrappers built on CallApi / timeline.* Shotcut API. }
    function Ping(out Resp: string; TimeoutMs: UInt64 = SHOTCUT_LF_TIMEOUT_INFO): Boolean;
    function Info(out Resp: string; TimeoutMs: UInt64 = SHOTCUT_LF_TIMEOUT_INFO): Boolean;
    function State(out Resp: string; TimeoutMs: UInt64 = SHOTCUT_LF_TIMEOUT_INFO): Boolean;
    function ShutdownService(out Resp: string): Boolean;

    { Invoke any Shotcut scripting API path, e.g. 'timeline.addTrack'. }
    function InvokePath(const Path: string; const ArgsJson: string; out Resp: string;
      TimeoutMs: UInt64 = SHOTCUT_LF_TIMEOUT_INVOKE): Boolean;

    { --- Ready-made editing calls (Shotcut scripting API via invoke) --- }
    function AddTrack(const TrackType: string; const TrackName: string; out Resp: string): Boolean;
    function AppendClip(TrackIndex: Integer; const Resource: string; out Resp: string): Boolean;
    function SplitClip(const ClipId: string; Position: Integer; out Resp: string): Boolean;
    function SaveProject(const Path: string; out Resp: string): Boolean;
    function ExportVideo(const TargetPath: string; out Resp: string;
      const Preset: string = 'default'; WaitSec: Integer = 600): Boolean;
    { Open the interactive embedded Shotcut editor on InputsJson (a JSON array
      of absolute media paths), wait for the user to click "Finish, Export and Return"
      (or Cancel), and return the exported file in data.output. Preset '' lets
      the service infer from the output extension (.gif/.webp/.webm/default). }
    function Edit(const InputsJson, OutputPath: string; out Resp: string;
      const Preset: string = ''; const ProjectPath: string = '';
      WaitSec: Integer = 0; TimeoutMs: UInt64 = SHOTCUT_LF_TIMEOUT_EDIT): Boolean;
    { Convenience wrapper for a single input file. }
    function EditFile(const InputPath, OutputPath: string; out Resp: string;
      const Preset: string = ''; const ProjectPath: string = '';
      WaitSec: Integer = 0; TimeoutMs: UInt64 = SHOTCUT_LF_TIMEOUT_EDIT): Boolean;

    property Endpoint: string read FEndpoint;
    property AppName: string read FAppName;
    property Connected: Boolean read FConnected;
    property LastError: string read FLastError;
  end;

{ --- JSON helper functions (string level, good enough for envelope checks) --- }

function ShotcutLFJsonEscape(const S: string): string;
{ Finds "Key":"value" and returns the unescaped value ('' if absent). }
function ShotcutLFJsonString(const Json: string; const Key: string): string;
{ True when the top level envelope carries "ok":true (whitespace tolerated). }
function ShotcutLFReplyOk(const Json: string): Boolean;
{ Calls CallApi and fills a TShotcutLFReply record. }
function ShotcutLFCall(const Client: TShotcutLFClient; const Api: string;
  const ReqJson: string; TimeoutMs: UInt64 = SHOTCUT_LF_TIMEOUT_INFO): TShotcutLFReply;

implementation

function Utf8ToBytes(const S: string): TBytes;
var
  u: UTF8String;
begin
  u := UTF8String(S);
  SetLength(Result, Length(u));
  if Length(u) > 0 then
    Move(u[1], Result[0], Length(u));
end;

function BytesToUnicode(const B: TBytes): string;
var
  u: UTF8String;
begin
  SetLength(u, Length(B));
  if Length(B) > 0 then
    Move(B[0], u[1], Length(B));
  Result := UnicodeString(UTF8Decode(u));
end;

function ShotcutLFJsonEscape(const S: string): string;
var
  i: Integer;
  c: Char;
begin
  Result := '';
  for i := 1 to Length(S) do
  begin
    c := S[i];
    case c of
      '\': Result := Result + '\\';
      '"': Result := Result + '\"';
      #8: Result := Result + '\b';
      #9: Result := Result + '\t';
      #10: Result := Result + '\n';
      #12: Result := Result + '\f';
      #13: Result := Result + '\r';
    else
      if Ord(c) < 32 then
        Result := Result + '\u' + IntToHex(Ord(c), 4)
      else
        Result := Result + c;
    end;
  end;
end;

function ShotcutLFJsonString(const Json: string; const Key: string): string;
var
  needle: string;
  p, i: Integer;
  c: Char;
begin
  Result := '';
  needle := '"' + Key + '":';
  p := Pos(needle, Json);
  if p = 0 then
  begin
    needle := '"' + Key + '" :';
    p := Pos(needle, Json);
    if p = 0 then
      Exit;
  end;
  p := p + Length(needle);
  while (p <= Length(Json)) and (Json[p] <= ' ') do
    Inc(p);
  if (p > Length(Json)) or (Json[p] <> '"') then
    Exit;
  Inc(p);
  while p <= Length(Json) do
  begin
    c := Json[p];
    if c = '"' then
      Break;
    if c = '\' then
    begin
      Inc(p);
      if p > Length(Json) then
        Break;
      case Json[p] of
        'n': Result := Result + #10;
        'r': Result := Result + #13;
        't': Result := Result + #9;
        'u':
          begin
            // Keep \uXXXX escapes as-is; caller can decode if needed.
            Result := Result + '\u';
            for i := 1 to 4 do
              if p + i <= Length(Json) then
                Result := Result + Json[p + i];
            Inc(p, 4);
          end;
      else
        Result := Result + Json[p];
      end;
    end
    else
      Result := Result + c;
    Inc(p);
  end;
end;

function ShotcutLFReplyOk(const Json: string): Boolean;
var
  p: Integer;
begin
  Result := False;
  p := Pos('"ok"', Json);
  if p = 0 then
    Exit;
  p := p + 4;
  while (p <= Length(Json)) and (Json[p] <= ' ') do
    Inc(p);
  if (p <= Length(Json)) and (Json[p] = ':') then
    Inc(p);
  while (p <= Length(Json)) and (Json[p] <= ' ') do
    Inc(p);
  Result := Copy(Json, p, 4) = 'true';
end;

{ ------------------------------------------------------------------ client }

constructor TShotcutLFClient.Create(const AEndpoint: string; const AAppName: string);
begin
  inherited Create;
  if AEndpoint = '' then
    FEndpoint := SHOTCUT_LF_DEFAULT_ENDPOINT
  else
    FEndpoint := AEndpoint;
  if AAppName = '' then
    FAppName := SHOTCUT_LF_SERVICE_APP
  else
    FAppName := AAppName;
  FLock := SyncObjs.TCriticalSection.Create;
  FConnected := False;
  FPrepared := False;
  FWarm := True;
  FLastError := '';
end;

destructor TShotcutLFClient.Destroy;
begin
  if FConnected or FPrepared then
    Disconnect;
  FreeAndNil(FLock);
  inherited Destroy;
end;

function TShotcutLFClient.Connect: Boolean;
begin
  FLock.Enter;
  try
    if FConnected then
      Exit(True);
    // Quiet keeps the LF banner off the console. With
    // Wait_Connection_ReadyOk=False PrepareDone returns immediately and the
    // IPC link settles asynchronously; CallBytes only issues LF_Call after
    // CheckApi reports the API published, which avoids losing a call sent on
    // a half-open link.
    LF.Set_Opt_Quiet(True);
    LF.Set_Opt_Wait_Connection_ReadyOk(False);
    LF.Set_Opt_Wait_Connection_Timeout(5000);
    LF.ResetPrepare;
    FPrepared := True;
    if LF.PrepareClient(FEndpoint, nil) < 0 then
    begin
      FLastError := 'LF_PrepareClient rejected the address: ' + FEndpoint;
      FPrepared := False;
      Exit(False);
    end;
    if not LF.PrepareDone then
    begin
      FLastError := 'LF_PrepareDone failed (service not running?): ' + FEndpoint;
      try
        LF.ExitMainThread;
      except
      end;
      try
        LF.Shutdown;
      except
      end;
      FPrepared := False;
      Exit(False);
    end;
    FConnected := True;
    FWarm := True;
    FLastError := '';
    Result := True;
  finally
    FLock.Leave;
  end;
end;

procedure TShotcutLFClient.Sync;
begin
  if FConnected then
    LF.Sync;
end;

procedure TShotcutLFClient.Disconnect;
begin
  FLock.Enter;
  try
    if FConnected or FPrepared then
    begin
      try
        LF.ExitMainThread;
        LF.Shutdown;
      except
      end;
      FConnected := False;
      FPrepared := False;
      FWarm := True;
    end;
  finally
    FLock.Leave;
  end;
end;

function TShotcutLFClient.WaitForApi(const ApiName: string; TimeoutMs: Integer): Boolean;
var
  t0: UInt64;
begin
  Result := False;
  if not Connect then
    Exit;
  t0 := UInt64(GetTickCount64);
  repeat
    LF.Sync;
    if LF.CheckApi(FAppName, ApiName) then
      Exit(True);
    Sleep(50);
  until (UInt64(GetTickCount64) - t0) >= UInt64(TimeoutMs);
end;

function TShotcutLFClient.ServicePublished: Boolean;
begin
  Result := FConnected and LF.CheckApi(FAppName, SHOTCUT_LF_API_INFO);
end;

function TShotcutLFClient.WaitForService(TimeoutMs: Integer): Boolean;
begin
  Result := WaitForApi(SHOTCUT_LF_API_INFO, TimeoutMs);
end;

function TShotcutLFClient.CallBytes(const Api: string; const ReqBytes: TBytes;
  TimeoutMs: UInt64): string;
const
  WARM_RETRIES = 48;
  WARM_RETRY_DELAY_MS = 250;
var
  hnd, res: LF.TDataHandle;
  resBytes: TBytes;
  attempt, attempts: Integer;
  isLeaving, gotIt: Boolean;
begin
  Result := '';
  if not Connect then
    Exit;
  isLeaving := SameText(Api, SHOTCUT_LF_API_SHUTDOWN);
  FLock.Enter;
  try
    if FWarm and (not isLeaving) then
      attempts := WARM_RETRIES
    else
      attempts := 1;
    gotIt := False;
    for attempt := 1 to attempts do
    begin
      LF.Sync;
      if not LF.CheckApi(FAppName, Api) then
      begin
        if attempt < attempts then
          Sleep(WARM_RETRY_DELAY_MS);
        Continue;
      end;
      hnd := LF.TDataHandle.Create(Api);
      try
        hnd.WriteStringBytes(ReqBytes);
        res := LF.CallApp(FAppName, hnd, TimeoutMs);
        try
          if (res <> nil) and (res.Handle <> nil) then
          begin
            resBytes := res.ReadStringBytes();
            if Length(resBytes) > 0 then
            begin
              Result := BytesToUnicode(resBytes);
              gotIt := True;
            end;
          end;
        finally
          if res <> nil then
            res.Free;
        end;
      finally
        hnd.Free;
      end;
      if gotIt then
      begin
        FWarm := False;
        Break;
      end;
      if attempt < attempts then
        Sleep(WARM_RETRY_DELAY_MS);
    end;
    if gotIt then
      FLastError := ''
    else
      FLastError := 'Shotcut LF call timed out or service vanished: ' + Api;
  finally
    FLock.Leave;
  end;
end;

function TShotcutLFClient.CallApi(const Api: string; const ReqJson: string;
  out Resp: string; TimeoutMs: UInt64): Boolean;
begin
  Resp := CallBytes(Api, Utf8ToBytes(ReqJson), TimeoutMs);
  Result := Resp <> '';
end;

function TShotcutLFClient.Ping(out Resp: string; TimeoutMs: UInt64): Boolean;
begin
  Result := CallApi(SHOTCUT_LF_API_PING, '{}', Resp, TimeoutMs);
end;

function TShotcutLFClient.Info(out Resp: string; TimeoutMs: UInt64): Boolean;
begin
  Result := CallApi(SHOTCUT_LF_API_INFO, '{}', Resp, TimeoutMs);
end;

function TShotcutLFClient.State(out Resp: string; TimeoutMs: UInt64): Boolean;
begin
  Result := CallApi(SHOTCUT_LF_API_STATE, '{}', Resp, TimeoutMs);
end;

function TShotcutLFClient.ShutdownService(out Resp: string): Boolean;
begin
  Result := CallApi(SHOTCUT_LF_API_SHUTDOWN, '{}', Resp, 15000);
end;

function TShotcutLFClient.InvokePath(const Path: string; const ArgsJson: string;
  out Resp: string; TimeoutMs: UInt64): Boolean;
var
  req, args: string;
begin
  args := ArgsJson;
  if args = '' then
    args := '{}';
  req := '{"path":"' + ShotcutLFJsonEscape(Path) + '","args":' + args + '}';
  Result := CallApi(SHOTCUT_LF_API_INVOKE, req, Resp, TimeoutMs);
end;

function TShotcutLFClient.AddTrack(const TrackType, TrackName: string;
  out Resp: string): Boolean;
begin
  Result := InvokePath('timeline.addTrack',
    '{"type":"' + ShotcutLFJsonEscape(TrackType) +
    '","name":"' + ShotcutLFJsonEscape(TrackName) + '"}', Resp);
end;

function TShotcutLFClient.AppendClip(TrackIndex: Integer; const Resource: string;
  out Resp: string): Boolean;
begin
  Result := InvokePath('timeline.appendClip',
    '{"trackIndex":' + IntToStr(TrackIndex) +
    ',"resource":"' + ShotcutLFJsonEscape(Resource) + '"}', Resp);
end;

function TShotcutLFClient.SplitClip(const ClipId: string; Position: Integer;
  out Resp: string): Boolean;
begin
  Result := InvokePath('timeline.splitClip',
    '{"clipId":"' + ShotcutLFJsonEscape(ClipId) +
    '","position":' + IntToStr(Position) + '}', Resp);
end;

function TShotcutLFClient.SaveProject(const Path: string; out Resp: string): Boolean;
begin
  Result := CallApi(SHOTCUT_LF_API_SAVE,
    '{"path":"' + ShotcutLFJsonEscape(Path) + '"}', Resp, SHOTCUT_LF_TIMEOUT_INVOKE);
end;

function TShotcutLFClient.ExportVideo(const TargetPath: string; out Resp: string;
  const Preset: string; WaitSec: Integer): Boolean;
begin
  Result := CallApi(SHOTCUT_LF_API_EXPORT,
    '{"target":"' + ShotcutLFJsonEscape(TargetPath) +
    '","preset":"' + ShotcutLFJsonEscape(Preset) +
    '","overwrite":true,"wait":true,"timeout_s":' + IntToStr(WaitSec) + '}',
    Resp, SHOTCUT_LF_TIMEOUT_EXPORT);
end;

function TShotcutLFClient.Edit(const InputsJson, OutputPath: string;
  out Resp: string; const Preset, ProjectPath: string; WaitSec: Integer;
  TimeoutMs: UInt64): Boolean;
var
  req, inputs: string;
begin
  inputs := Trim(InputsJson);
  if inputs = '' then
  begin
    FLastError := 'Edit requires a JSON array of input paths';
    Result := False;
    Exit;
  end;
  req := '{"inputs":' + inputs +
    ',"output":"' + ShotcutLFJsonEscape(OutputPath) +
    '","overwrite":true,"timeout_s":' + IntToStr(WaitSec);
  if Preset <> '' then
    req := req + ',"preset":"' + ShotcutLFJsonEscape(Preset) + '"';
  if ProjectPath <> '' then
    req := req + ',"project":"' + ShotcutLFJsonEscape(ProjectPath) + '"';
  req := req + '}';
  Result := CallApi(SHOTCUT_LF_API_EDIT, req, Resp, TimeoutMs);
end;

function TShotcutLFClient.EditFile(const InputPath, OutputPath: string;
  out Resp: string; const Preset, ProjectPath: string; WaitSec: Integer;
  TimeoutMs: UInt64): Boolean;
begin
  Result := Edit('["' + ShotcutLFJsonEscape(InputPath) + '"]', OutputPath, Resp,
    Preset, ProjectPath, WaitSec, TimeoutMs);
end;

function ShotcutLFCall(const Client: TShotcutLFClient; const Api: string;
  const ReqJson: string; TimeoutMs: UInt64): TShotcutLFReply;
begin
  Result.Json := Client.CallBytes(Api, Utf8ToBytes(ReqJson), TimeoutMs);
  Result.TransportOk := Result.Json <> '';
  if Result.TransportOk then
    Result.ErrorText := ''
  else
    Result.ErrorText := Client.LastError;
end;

end.
