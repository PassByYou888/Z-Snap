unit Z.Snap.MCP;

{
  Z-Snap MCP server: JSON-RPC 2.0 core (stdio + Streamable HTTP) and tools.
  The JSON tree, JSON-RPC envelope and the small Winsock HTTP listener are
  shared with the Z tool family (Z-ImLang MCP 1.2) and keep the same wire
  contract; the tool set is Z-Snap specific.
}

{$IFDEF FPC}{$MODE DELPHI}{$H+}{$ENDIF}

interface

uses
  SysUtils, Classes, Math, Z.Core, Z.Geometry2D, Z.MemoryRaster,
  Z.Snap.Types, Z.Snap.Core;

const
  C_ZSnap_MCP_MAX_BODY = 8 * 1024 * 1024;

type
  TShellJsonKind = (jkNull, jkBool, jkNumber, jkString, jkArray, jkObject);

  TShellJson = class
  public
    Kind: TShellJsonKind;
    BoolVal: Boolean;
    NumVal: Double;
    StrVal: string;
    Keys: TStringList;
    Values: TList;
    constructor Create(AKind: TShellJsonKind);
    destructor Destroy; override;
    function AddArrayItem(AKind: TShellJsonKind): TShellJson;
    function AddObjectItem(const AKey: string; AKind: TShellJsonKind): TShellJson;
    function Find(const AKey: string): TShellJson;
    function Has(const AKey: string): Boolean;
    function GetString(const AKey, ADefault: string): string;
    function GetInt(const AKey: string; ADefault: Int64): Int64;
    function GetBool(const AKey: string; ADefault: Boolean): Boolean;
    function AsJson: string;
  end;

function JsonParse(const S: string; out Root: TShellJson; out Err: string): Boolean;
function JsonQuote(const S: string): string;
function JsonEscape(const S: string): string;
function JsonObj: TShellJson;
function JsonArr: TShellJson;
function JsonStrVal(const S: string): TShellJson;
function JsonIntVal(const N: Int64): TShellJson;
function JsonBoolVal(const B: Boolean): TShellJson;
function JsonNullVal: TShellJson;

type
  TZSnapMCPCore = class
  private
    FServerName: string;
    FWorkspace: string;
    FToolCallCount: Int64;
    FLastError: string;
    function MakeError(const AIdJson: string; ACode: Integer; const AMsg: string): string;
    function MakeResult(const AIdJson, AResult: string): string;
    function ResultEnvelope(const AText: string; AImageBase64: string; AIsError: Boolean): string;
    function ToolDefinitions: string;
    function ExecuteTool(const AName: string; Args: TShellJson; out AText: string;
      out AImageBase64: string; out AIsError: Boolean): Boolean;
    function ToolCapture(Args: TShellJson; out AText: string;
      out AImageBase64: string; out AIsError: Boolean): Boolean;
    function ToolListDisplays(Args: TShellJson; out AText: string; out AIsError: Boolean): Boolean;
    function ToolHistoryList(Args: TShellJson; out AText: string; out AIsError: Boolean): Boolean;
    function ToolHistoryGet(Args: TShellJson; out AText: string;
      out AImageBase64: string; out AIsError: Boolean): Boolean;
    function ToolHistoryDelete(Args: TShellJson; out AText: string; out AIsError: Boolean): Boolean;
    function ToolCapabilities(Args: TShellJson; out AText: string; out AIsError: Boolean): Boolean;
  public
    constructor Create(const AServerName, AWorkspace: string);
    function HandleJson(const AReqText: string; out ARespText: string): Boolean;
    function HandleHttp(const ABody: string; out AHttpStatus: Integer;
      out ARespBody: string): Boolean;
    property ServerName: string read FServerName;
    property Workspace: string read FWorkspace;
    property ToolCallCount: Int64 read FToolCallCount;
    property LastError: string read FLastError;
  end;

type
  TZSnapMCPHttpServer = class
  private
    FCore: TZSnapMCPCore;
    FBindHost: string;
    FPort: Integer;
    FPath: string;
    FToken: string;
    FListenSocket: Integer;
    FThread: TObject;
    FStarted: Boolean;
    FStopping: Boolean;
    FLastError: string;
    FRequestCount: Int64;
    procedure HandleClient(ASock: Integer);
  public
    constructor Create(ACore: TZSnapMCPCore; const ABindAddr: string;
      const APath: string = C_ZSNAP_MCP_HTTP_PATH; const AToken: string = '');
    destructor Destroy; override;
    function Start: Boolean;
    procedure Stop;
    property BindHost: string read FBindHost;
    property Port: Integer read FPort;
    property Path: string read FPath;
    property LastError: string read FLastError;
    property RequestCount: Int64 read FRequestCount;
  end;

var
  SnapMCPInteractiveCapture: function: TMRaster = nil;

implementation

uses
  {$IFDEF MSWINDOWS}Windows, Winsock{$ELSE}Sockets, BaseUnix{$ENDIF};

const
  C_TOOL_OK = 'ok';
// ---------------------------------------------------------------------------
// JSON tree
// ---------------------------------------------------------------------------

constructor TShellJson.Create(AKind: TShellJsonKind);
begin
  inherited Create;
  Kind := AKind;
  BoolVal := False;
  NumVal := 0;
  StrVal := '';
  Keys := nil;
  Values := nil;
  if AKind = jkObject then
    begin
      Keys := TStringList.Create;
      Values := TList.Create;
    end
  else if AKind = jkArray then
    Values := TList.Create;
end;

destructor TShellJson.Destroy;
var
  I: Integer;
begin
  if Values <> nil then
    begin
      for I := 0 to Values.Count - 1 do
        TShellJson(Values[I]).Free;
      FreeAndNil(Values);
    end;
  FreeAndNil(Keys);
  inherited Destroy;
end;

function TShellJson.AddArrayItem(AKind: TShellJsonKind): TShellJson;
begin
  Result := TShellJson.Create(AKind);
  Values.Add(Result);
end;

function TShellJson.AddObjectItem(const AKey: string; AKind: TShellJsonKind): TShellJson;
begin
  Result := TShellJson.Create(AKind);
  Keys.Add(AKey);
  Values.Add(Result);
end;

function TShellJson.Find(const AKey: string): TShellJson;
var
  I: Integer;
begin
  Result := nil;
  if (Kind <> jkObject) or (Keys = nil) then
    Exit;
  for I := 0 to Keys.Count - 1 do
    if Keys[I] = AKey then
      Exit(TShellJson(Values[I]));
end;

function TShellJson.Has(const AKey: string): Boolean;
begin
  Result := Find(AKey) <> nil;
end;

function TShellJson.GetString(const AKey, ADefault: string): string;
var
  N: TShellJson;
begin
  N := Find(AKey);
  if (N <> nil) and (N.Kind = jkString) then
    Result := N.StrVal
  else
    Result := ADefault;
end;

function TShellJson.GetInt(const AKey: string; ADefault: Int64): Int64;
var
  N: TShellJson;
begin
  N := Find(AKey);
  if (N <> nil) and (N.Kind = jkNumber) then
    Result := Trunc(N.NumVal)
  else
    Result := ADefault;
end;

function TShellJson.GetBool(const AKey: string; ADefault: Boolean): Boolean;
var
  N: TShellJson;
begin
  N := Find(AKey);
  if (N <> nil) and (N.Kind = jkBool) then
    Result := N.BoolVal
  else
    Result := ADefault;
end;

function JsonQuote(const S: string): string;
begin
  Result := '"' + JsonEscape(S) + '"';
end;

function FloatToJsonStr(V: Double): string;
var
  FS: TFormatSettings;
begin
  FS := DefaultFormatSettings;
  FS.DecimalSeparator := '.';
  FS.ThousandSeparator := #0;
  if Abs(V - Round(V)) < 1e-9 then
    Result := IntToStr(Round(V))
  else
    Result := FloatToStr(V, FS);
end;

function TShellJson.AsJson: string;
var
  I: Integer;
begin
  case Kind of
    jkNull: Result := 'null';
    jkBool: if BoolVal then Result := 'true' else Result := 'false';
    jkNumber: Result := FloatToJsonStr(NumVal);
    jkString: Result := JsonQuote(StrVal);
    jkArray:
      begin
        Result := '[';
        for I := 0 to Values.Count - 1 do
          begin
            if I > 0 then Result := Result + ',';
            Result := Result + TShellJson(Values[I]).AsJson;
          end;
        Result := Result + ']';
      end;
    jkObject:
      begin
        Result := '{';
        for I := 0 to Keys.Count - 1 do
          begin
            if I > 0 then Result := Result + ',';
            Result := Result + JsonQuote(Keys[I]) + ':' + TShellJson(Values[I]).AsJson;
          end;
        Result := Result + '}';
      end;
  end;
end;

function JsonObj: TShellJson;
begin
  Result := TShellJson.Create(jkObject);
end;

function JsonArr: TShellJson;
begin
  Result := TShellJson.Create(jkArray);
end;

function JsonStrVal(const S: string): TShellJson;
begin
  Result := TShellJson.Create(jkString);
  Result.StrVal := S;
end;

function JsonIntVal(const N: Int64): TShellJson;
begin
  Result := TShellJson.Create(jkNumber);
  Result.NumVal := N;
end;

function JsonBoolVal(const B: Boolean): TShellJson;
begin
  Result := TShellJson.Create(jkBool);
  Result.BoolVal := B;
end;

function JsonNullVal: TShellJson;
begin
  Result := TShellJson.Create(jkNull);
end;


type
  TJsonParser = class
  private
    S: string;
    P: Integer;
    Len: Integer;
    procedure SkipWs;
    function ParseValue(out Node: TShellJson; out Err: string): Boolean;
    function ParseString(out V: string; out Err: string): Boolean;
    function ParseNumber(out V: Double; out Err: string): Boolean;
    function ParseArray(out Node: TShellJson; out Err: string): Boolean;
    function ParseObject(out Node: TShellJson; out Err: string): Boolean;
    function ParseHex4(out Code: Cardinal): Boolean;
    procedure AppendUtf8(var Dst: string; Code: Cardinal);
  public
    function Parse(const Text: string; out Root: TShellJson; out Err: string): Boolean;
  end;

procedure TJsonParser.SkipWs;
begin
  while (P <= Len) and (S[P] in [' ', #9, #10, #13]) do
    Inc(P);
end;

procedure TJsonParser.AppendUtf8(var Dst: string; Code: Cardinal);
begin
  if Code <= $7F then
    Dst := Dst + Chr(Code)
  else if Code <= $7FF then
    Dst := Dst + Chr($C0 or (Code shr 6)) + Chr($80 or (Code and $3F))
  else if Code <= $FFFF then
    Dst := Dst + Chr($E0 or (Code shr 12)) + Chr($80 or ((Code shr 6) and $3F)) +
      Chr($80 or (Code and $3F))
  else
    Dst := Dst + Chr($F0 or (Code shr 18)) + Chr($80 or ((Code shr 12) and $3F)) +
      Chr($80 or ((Code shr 6) and $3F)) + Chr($80 or (Code and $3F));
end;

function TJsonParser.ParseHex4(out Code: Cardinal): Boolean;
var
  I: Integer;
  Ch: Char;
  V: Integer;
begin
  Code := 0;
  Result := False;
  if P + 3 > Len then
    Exit;
  for I := 0 to 3 do
    begin
      Ch := S[P + I];
      case Ch of
        '0'..'9': V := Ord(Ch) - Ord('0');
        'a'..'f': V := Ord(Ch) - Ord('a') + 10;
        'A'..'F': V := Ord(Ch) - Ord('A') + 10;
      else
        Exit;
      end;
      Code := (Code shl 4) or Cardinal(V);
    end;
  Inc(P, 4);
  Result := True;
end;

function TJsonParser.ParseString(out V: string; out Err: string): Boolean;
var
  Ch: Char;
  Code, Low: Cardinal;
begin
  V := '';
  Err := '';
  Result := False;
  if (P > Len) or (S[P] <> '"') then
    begin
      Err := 'expected string';
      Exit;
    end;
  Inc(P);
  while P <= Len do
    begin
      Ch := S[P];
      if Ch = '"' then
        begin
          Inc(P);
          Exit(True);
        end;
      if Ch = '\' then
        begin
          Inc(P);
          if P > Len then
            begin
              Err := 'unterminated escape';
              Exit;
            end;
          Ch := S[P];
          Inc(P);
          case Ch of
            '"': V := V + '"';
            '\': V := V + '\';
            '/': V := V + '/';
            'b': V := V + #8;
            'f': V := V + #12;
            'n': V := V + #10;
            'r': V := V + #13;
            't': V := V + #9;
            'u':
              begin
                if not ParseHex4(Code) then
                  begin
                    Err := 'bad unicode escape';
                    Exit;
                  end;
                if (Code >= $D800) and (Code <= $DBFF) and (P + 1 <= Len) and
                  (S[P] = '\') and (S[P + 1] = 'u') then
                  begin
                    Inc(P, 2);
                    if not ParseHex4(Low) then
                      begin
                        Err := 'bad surrogate escape';
                        Exit;
                      end;
                    Code := $10000 + ((Code - $D800) shl 10) + (Low - $DC00);
                  end;
                AppendUtf8(V, Code);
              end;
          else
            begin
              Err := 'bad escape';
              Exit;
            end;
          end;
        end
      else
        begin
          V := V + Ch;
          Inc(P);
        end;
    end;
  Err := 'unterminated string';
end;

function TJsonParser.ParseNumber(out V: Double; out Err: string): Boolean;
var
  StartP: Integer;
  Txt: string;
  FS: TFormatSettings;
begin
  StartP := P;
  while (P <= Len) and (S[P] in ['-', '+', '0'..'9', '.', 'e', 'E']) do
    Inc(P);
  Txt := Copy(S, StartP, P - StartP);
  FS := DefaultFormatSettings;
  FS.DecimalSeparator := '.';
  FS.ThousandSeparator := #0;
  Result := TryStrToFloat(Txt, V, FS);
  if not Result then
    Err := 'bad number: ' + Txt
  else
    Err := '';
end;

function TJsonParser.ParseArray(out Node: TShellJson; out Err: string): Boolean;
var
  Item: TShellJson;
begin
  Node := nil;
  Result := False;
  Inc(P);
  SkipWs;
  if (P <= Len) and (S[P] = ']') then
    begin
      Inc(P);
      Node := JsonArr;
      Exit(True);
    end;
  while True do
    begin
      SkipWs;
      if not ParseValue(Item, Err) then
        Exit;
      if Node = nil then
        Node := JsonArr;
      Node.Values.Add(Item);
      SkipWs;
      if P > Len then
        begin
          Err := 'unterminated array';
          Exit;
        end;
      if S[P] = ',' then
        Inc(P)
      else if S[P] = ']' then
        begin
          Inc(P);
          Exit(True);
        end
      else
        begin
          Err := 'expected , or ]';
          Exit;
        end;
    end;
end;

function TJsonParser.ParseObject(out Node: TShellJson; out Err: string): Boolean;
var
  Key: string;
  Item: TShellJson;
begin
  Node := nil;
  Result := False;
  Inc(P);
  SkipWs;
  if (P <= Len) and (S[P] = '}') then
    begin
      Inc(P);
      Node := JsonObj;
      Exit(True);
    end;
  while True do
    begin
      SkipWs;
      if not ParseString(Key, Err) then
        Exit;
      SkipWs;
      if (P > Len) or (S[P] <> ':') then
        begin
          Err := 'expected :';
          Exit;
        end;
      Inc(P);
      SkipWs;
      if not ParseValue(Item, Err) then
        Exit;
      if Node = nil then
        Node := JsonObj;
      Node.Keys.Add(Key);
      Node.Values.Add(Item);
      SkipWs;
      if P > Len then
        begin
          Err := 'unterminated object';
          Exit;
        end;
      if S[P] = ',' then
        Inc(P)
      else if S[P] = '}' then
        begin
          Inc(P);
          Exit(True);
        end
      else
        begin
          Err := 'expected , or }';
          Exit;
        end;
    end;
end;

function TJsonParser.ParseValue(out Node: TShellJson; out Err: string): Boolean;
var
  V: Double;
begin
  Node := nil;
  Err := '';
  SkipWs;
  if P > Len then
    begin
      Err := 'unexpected end of JSON';
      Exit(False);
    end;
  case S[P] of
    '{': Result := ParseObject(Node, Err);
    '[': Result := ParseArray(Node, Err);
    '"':
      begin
        Node := TShellJson.Create(jkString);
        if not ParseString(Node.StrVal, Err) then
          begin
            FreeAndNil(Node);
            Exit(False);
          end;
        Result := True;
      end;
    't':
      begin
        if Copy(S, P, 4) = 'true' then
          begin
            Inc(P, 4);
            Node := TShellJson.Create(jkBool);
            Node.BoolVal := True;
            Result := True;
          end
        else
          begin
            Err := 'bad literal';
            Result := False;
          end;
      end;
    'f':
      begin
        if Copy(S, P, 5) = 'false' then
          begin
            Inc(P, 5);
            Node := TShellJson.Create(jkBool);
            Node.BoolVal := False;
            Result := True;
          end
        else
          begin
            Err := 'bad literal';
            Result := False;
          end;
      end;
    'n':
      begin
        if Copy(S, P, 4) = 'null' then
          begin
            Inc(P, 4);
            Node := TShellJson.Create(jkNull);
            Result := True;
          end
        else
          begin
            Err := 'bad literal';
            Result := False;
          end;
      end;
    '-', '0'..'9':
      begin
        if not ParseNumber(V, Err) then
          Exit(False);
        Node := TShellJson.Create(jkNumber);
        Node.NumVal := V;
        Result := True;
      end;
  else
    Err := 'unexpected character: ' + S[P];
    Result := False;
  end;
end;

function TJsonParser.Parse(const Text: string; out Root: TShellJson; out Err: string): Boolean;
begin
  S := Text;
  P := 1;
  Len := Length(S);
  Root := nil;
  Result := ParseValue(Root, Err);
  if not Result then
    begin
      FreeAndNil(Root);
      Exit;
    end;
  SkipWs;
  if P <= Len then
    begin
      Err := 'trailing characters';
      FreeAndNil(Root);
      Exit(False);
    end;
end;

function JsonParse(const S: string; out Root: TShellJson; out Err: string): Boolean;
var
  Parser: TJsonParser;
begin
  Parser := TJsonParser.Create;
  try
    Result := Parser.Parse(S, Root, Err);
  finally
    Parser.Free;
  end;
end;


function JsonEscape(const S: string): string;
var
  I: Integer;
  C: Char;
begin
  Result := '';
  for I := 1 to Length(S) do
    begin
      C := S[I];
      case C of
        '"': Result := Result + '\"';
        '\': Result := Result + '\\';
        #8: Result := Result + '\b';
        #9: Result := Result + '\t';
        #10: Result := Result + '\n';
        #12: Result := Result + '\f';
        #13: Result := Result + '\r';
      else
        if Ord(C) < 32 then
          Result := Result + '\u' + IntToHex(Ord(C), 4)
        else
          Result := Result + C;
      end;
    end;
end;

// ---------------------------------------------------------------------------
// Small cross-platform socket layer (Windows Winsock / POSIX sockets)
// ---------------------------------------------------------------------------

function McpBufPtr(const Buf): Pointer; inline;
begin
  Result := @Buf;
end;

function McpSockStartup: Boolean;
begin
  {$IFDEF MSWINDOWS}
  Result := True;
  {$ELSE}
  Result := True;
  {$ENDIF}
end;

{$IFDEF MSWINDOWS}
var
  GMcpWsaReady: Boolean = False;
  GMcpWsaData: TWSAData;
{$ENDIF}

function McpNewSocket: Integer;
begin
  {$IFDEF MSWINDOWS}
  if not GMcpWsaReady then
    begin
      if WSAStartup($0101, GMcpWsaData) <> 0 then
          Exit(-1);
      GMcpWsaReady := True;
    end;
  Result := Integer(socket(AF_INET, SOCK_STREAM, 0));
  {$ELSE}
  Result := fpSocket(AF_INET, SOCK_STREAM, 0);
  {$ENDIF}
end;

function McpReadable(Sock, TimeoutMS: Integer): Boolean;
var
  tv: TTimeVal;
  fd: TFDSet;
begin
  Result := False;
  FillChar(fd, SizeOf(fd), 0);
  if Sock < 0 then
      Exit;
  tv.tv_sec := TimeoutMS div 1000;
  tv.tv_usec := (TimeoutMS mod 1000) * 1000;
  {$IFDEF MSWINDOWS}
  FD_ZERO(fd);
  FD_SET(Sock, fd);
  Result := select(0, @fd, nil, nil, @tv) > 0;
  {$ELSE}
  fpFD_ZERO(fd);
  fpFD_SET(Sock, fd);
  Result := fpSelect(Sock + 1, @fd, nil, nil, @tv) > 0;
  {$ENDIF}
end;

function McpSendBuf(Sock: Integer; const Buf; Len: Integer): Integer;
begin
  if Len <= 0 then
      Exit(0);
  {$IFDEF MSWINDOWS}
  Result := send(Sock, Buf, Len, 0);
  {$ELSE}
  Result := fpSend(Sock, @Buf, Len, 0);
  {$ENDIF}
end;

function McpRecvBuf(Sock: Integer; var Buf; Len: Integer): Integer;
begin
  {$IFDEF MSWINDOWS}
  Result := recv(Sock, Buf, Len, 0);
  {$ELSE}
  Result := fpRecv(Sock, @Buf, Len, 0);
  {$ENDIF}
end;

procedure McpCloseSock(Sock: Integer);
begin
  if Sock < 0 then
      Exit;
  {$IFDEF MSWINDOWS}
  closesocket(Sock);
  {$ELSE}
  fpClose(Sock);
  {$ENDIF}
end;

function ZSnapMCPPortParse(const Addr: string; out Host: string; out Port: Integer): Boolean;
var
  Txt: string;
  Q: Integer;
begin
  Result := False;
  Host := '';
  Port := 0;
  Txt := Trim(Addr);
  if Pos('http://', LowerCase(Txt)) = 1 then
      Delete(Txt, 1, 7);
  Q := LastDelimiter(':', Txt);
  if Q <= 1 then
      Exit;
  Host := Copy(Txt, 1, Q - 1);
  if (Host <> '') and (Host[1] = '[') and (Host[Length(Host)] = ']') then
      Host := Copy(Host, 2, Length(Host) - 2);
  Port := StrToIntDef(Copy(Txt, Q + 1, MaxInt), 0);
  Result := (Host <> '') and (Port > 0) and (Port <= 65535);
end;

{$IFDEF MSWINDOWS}
type TMcpInetAddr = sockaddr_in;
{$ELSE}
type TMcpInetAddr = TInetSockAddr;
{$ENDIF}

function McpBindSocket(Sock: Integer; const Host: string; Port: Integer): Boolean;
var
  Addr: TMcpInetAddr;
  Opt: Integer;
begin
  Opt := 1;
  {$IFDEF MSWINDOWS}
  setsockopt(Sock, SOL_SOCKET, SO_REUSEADDR, @Opt, SizeOf(Opt));
  {$ELSE}
  fpSetSockOpt(Sock, SOL_SOCKET, SO_REUSEADDR, @Opt, SizeOf(Opt));
  {$ENDIF}
  FillChar(Addr, SizeOf(Addr), 0);
  Addr.sin_family := AF_INET;
  Addr.sin_port := htons(Port);
  {$IFDEF MSWINDOWS}
  Addr.sin_addr.s_addr := inet_addr(PAnsiChar(AnsiString(Host)));
  {$ELSE}
  Addr.sin_addr := StrToNetAddr(Host);
  {$ENDIF}
  {$IFDEF MSWINDOWS}
  Result := bind(Sock, @Addr, SizeOf(Addr)) = 0;
  {$ELSE}
  Result := fpBind(Sock, @Addr, SizeOf(Addr)) = 0;
  {$ENDIF}
end;

function McpListenSocket(Sock: Integer): Boolean;
begin
  {$IFDEF MSWINDOWS}
  Result := listen(Sock, 16) = 0;
  {$ELSE}
  Result := fpListen(Sock, 16) = 0;
  {$ENDIF}
end;

function McpAcceptSocket(Sock: Integer): Integer;
begin
  {$IFDEF MSWINDOWS}
  Result := accept(Sock, nil, nil);
  {$ELSE}
  Result := fpAccept(Sock, nil, nil);
  {$ENDIF}
end;

// ---------------------------------------------------------------------------
// Streamable HTTP listener (single JSON response per POST, GET /health)
// ---------------------------------------------------------------------------

type
  TZSnapMCPHttpThread = class(TThread)
  private
    FServer: TZSnapMCPHttpServer;
  protected
    procedure Execute; override;
  public
    constructor Create(AServer: TZSnapMCPHttpServer);
  end;

constructor TZSnapMCPHttpThread.Create(AServer: TZSnapMCPHttpServer);
begin
  FServer := AServer;
  FreeOnTerminate := False;
  inherited Create(False);
end;

procedure TZSnapMCPHttpThread.Execute;
var
  Sock: Integer;
begin
  while (not FServer.FStopping) and (FServer.FListenSocket >= 0) do
    begin
      if not McpReadable(FServer.FListenSocket, 100) then
          Continue;
      Sock := McpAcceptSocket(FServer.FListenSocket);
      if Sock < 0 then
        begin
          if FServer.FStopping then
              Break;
          Sleep(20);
          Continue;
        end;
      try
        FServer.HandleClient(Sock);
      except
      end;
      McpCloseSock(Sock);
    end;
end;

constructor TZSnapMCPHttpServer.Create(ACore: TZSnapMCPCore; const ABindAddr,
  APath: string; const AToken: string);
var
  HostPart, PathPart, Txt: string;
  PortNum: Integer;
begin
  inherited Create;
  FCore := ACore;
  FBindHost := '127.0.0.1';
  FPort := 19893;
  FPath := C_ZSNAP_MCP_HTTP_PATH;
  if Trim(APath) <> '' then
      FPath := Trim(APath);
  FToken := AToken;
  Txt := Trim(ABindAddr);
  if Pos('http://', LowerCase(Txt)) = 1 then
      Delete(Txt, 1, 7);
  if Pos('/', Txt) > 0 then
    begin
      PathPart := Copy(Txt, Pos('/', Txt), MaxInt);
      Txt := Copy(Txt, 1, Pos('/', Txt) - 1);
      if PathPart <> '' then
          FPath := PathPart;
    end;
  PortNum := FPort;
  if ZSnapMCPPortParse(Txt, HostPart, PortNum) then
    begin
      FBindHost := HostPart;
      FPort := PortNum;
    end;
  FListenSocket := -1;
  FThread := nil;
  FStarted := False;
  FStopping := False;
  FLastError := '';
  FRequestCount := 0;
end;

destructor TZSnapMCPHttpServer.Destroy;
begin
  Stop;
  inherited Destroy;
end;

function TZSnapMCPHttpServer.Start: Boolean;
var
  Sock: Integer;
begin
  Result := False;
  FLastError := '';
  if FStarted then
      Exit(True);
  try
    Sock := McpNewSocket;
    if Sock < 0 then
      begin
        FLastError := 'socket() failed';
        Exit;
      end;
    if not McpBindSocket(Sock, FBindHost, FPort) then
      begin
        FLastError := Format('bind %s:%d failed', [FBindHost, FPort]);
        McpCloseSock(Sock);
        Exit;
      end;
    if not McpListenSocket(Sock) then
      begin
        FLastError := Format('listen %s:%d failed', [FBindHost, FPort]);
        McpCloseSock(Sock);
        Exit;
      end;
    FListenSocket := Sock;
    FStopping := False;
    FThread := TZSnapMCPHttpThread.Create(Self);
    FStarted := True;
    Result := True;
  except
    on E: Exception do
      begin
        FLastError := E.Message;
        Result := False;
      end;
  end;
end;

procedure TZSnapMCPHttpServer.Stop;
begin
  if not FStarted then
      Exit;
  FStopping := True;
  FStarted := False;
  if FListenSocket >= 0 then
    begin
      try
        McpCloseSock(FListenSocket);
      except
      end;
      FListenSocket := -1;
    end;
  if FThread <> nil then
    begin
      try
        TZSnapMCPHttpThread(FThread).WaitFor;
      except
      end;
      FreeAndNil(FThread);
    end;
end;

function HeaderValue(const Headers, AName: string): string;
var
  Lines: TStringList;
  I, C: Integer;
  L: string;
begin
  Result := '';
  Lines := TStringList.Create;
  try
    Lines.Text := Headers;
    for I := 0 to Lines.Count - 1 do
      begin
        L := Lines[I];
        C := Pos(':', L);
        if C > 0 then
          if LowerCase(Trim(Copy(L, 1, C - 1))) = LowerCase(AName) then
              Exit(Trim(Copy(L, C + 1, MaxInt)));
      end;
  finally
    Lines.Free;
  end;
end;

procedure SendHttpResponse(ASock: Integer; AStatus: Integer; const AContentType, ABody: string);
var
  Reason, Head, Resp: string;
begin
  case AStatus of
    200: Reason := 'OK';
    202: Reason := 'Accepted';
    204: Reason := 'No Content';
    400: Reason := 'Bad Request';
    401: Reason := 'Unauthorized';
    404: Reason := 'Not Found';
    405: Reason := 'Method Not Allowed';
  else
    Reason := 'Error';
  end;
  Head := 'HTTP/1.1 ' + IntToStr(AStatus) + ' ' + Reason + #13#10 +
    'Content-Type: ' + AContentType + #13#10 +
    'Content-Length: ' + IntToStr(Length(ABody)) + #13#10 +
    'Connection: close' + #13#10 + #13#10;
  Resp := Head + ABody;
  if Length(Resp) > 0 then
      McpSendBuf(ASock, Resp[1], Length(Resp));
end;

procedure TZSnapMCPHttpServer.HandleClient(ASock: Integer);
var
  Data, Header, Body, RespBody, Auth, TokenGot, Line: string;
  Buf: array[0..8191] of Char;
  N, HeaderEnd, ContentLen, I, Status, LineEnd: Integer;
  Method, Target, PathOnly: string;
  Guard: Integer;
  AuthOk: Boolean;
begin
  Inc(FRequestCount);
  Data := '';
  HeaderEnd := 0;
  Guard := 0;
  while (HeaderEnd <= 0) and (Length(Data) < 65536) and (Guard < 200) do
    begin
      if not McpReadable(ASock, 3000) then
          Break;
      N := McpRecvBuf(ASock, Buf[0], SizeOf(Buf));
      if N <= 0 then
          Break;
      SetLength(Line, N);
      Move(Buf[0], Line[1], N);
      Data := Data + Line;
      HeaderEnd := Pos(#13#10#13#10, Data);
      Inc(Guard);
    end;
  if HeaderEnd <= 0 then
    begin
      SendHttpResponse(ASock, 400, 'application/json', '{"ok":false,"error":"bad request"}');
      Exit;
    end;
  Header := Copy(Data, 1, HeaderEnd - 1);
  Body := Copy(Data, HeaderEnd + 4, MaxInt);

  LineEnd := Pos(#13#10, Header);
  if LineEnd > 0 then
      Line := Copy(Header, 1, LineEnd - 1)
  else
      Line := Header;
  I := Pos(' ', Line);
  Method := Copy(Line, 1, I - 1);
  if I > 0 then
    begin
      Target := Copy(Line, I + 1, MaxInt);
      I := Pos(' ', Target);
      if I > 0 then
          Target := Copy(Target, 1, I - 1);
    end
  else
      Target := '';

  PathOnly := Target;
  if Pos('?', PathOnly) > 0 then
      PathOnly := Copy(PathOnly, 1, Pos('?', PathOnly) - 1);
  if PathOnly = '' then
      PathOnly := '/';

  ContentLen := StrToIntDef(HeaderValue(Header, 'Content-Length'), 0);
  if ContentLen > C_ZSnap_MCP_MAX_BODY then
    begin
      SendHttpResponse(ASock, 400, 'application/json', '{"ok":false,"error":"body too large"}');
      Exit;
    end;
  Guard := 0;
  while (Length(Body) < ContentLen) and (Guard < 500) do
    begin
      if not McpReadable(ASock, 5000) then
          Break;
      N := McpRecvBuf(ASock, Buf[0], SizeOf(Buf));
      if N <= 0 then
          Break;
      SetLength(Line, N);
      Move(Buf[0], Line[1], N);
      Body := Body + Line;
      Inc(Guard);
    end;
  if Length(Body) > ContentLen then
      Body := Copy(Body, 1, ContentLen);

  if (Method = 'GET') and ((PathOnly = '/health') or (PathOnly = '/')) then
    begin
      RespBody := '{"ok":true,"service":' + JsonQuote(FCore.ServerName) +
        ',"transport":"streamable-http","mcp_path":' + JsonQuote(FPath) +
        ',"auth":' + BoolToStr(FToken <> '', 'true', 'false') +
        ',"tools":' + IntToStr(6) +
        ',"version":' + JsonQuote(C_ZSnap_VERSION) + '}';
      SendHttpResponse(ASock, 200, 'application/json', RespBody);
      Exit;
    end;

  if Method = 'OPTIONS' then
    begin
      SendHttpResponse(ASock, 204, 'text/plain', '');
      Exit;
    end;

  if Method <> 'POST' then
    begin
      SendHttpResponse(ASock, 405, 'application/json', '{"ok":false,"error":"use POST /mcp"}');
      Exit;
    end;

  if PathOnly <> FPath then
    begin
      SendHttpResponse(ASock, 404, 'application/json', '{"ok":false,"error":"unknown path"}');
      Exit;
    end;

  if FToken <> '' then
    begin
      Auth := HeaderValue(Header, 'Authorization');
      TokenGot := HeaderValue(Header, 'X-MCP-Token');
      AuthOk := False;
      if (Pos('Bearer ', Auth) = 1) and (Trim(Copy(Auth, 8, MaxInt)) = FToken) then
          AuthOk := True;
      if (TokenGot <> '') and (TokenGot = FToken) then
          AuthOk := True;
      if not AuthOk then
        begin
          RespBody := '{"jsonrpc":"2.0","id":null,"error":{"code":-32001,"message":"unauthorized"}}';
          SendHttpResponse(ASock, 401, 'application/json', RespBody);
          Exit;
        end;
    end;

  if not FCore.HandleHttp(Body, Status, RespBody) then
    begin
      if RespBody = '' then
        begin
          RespBody := '{"jsonrpc":"2.0","id":null,"error":{"code":-32700,"message":"parse error"}}';
          Status := 200;
        end;
      SendHttpResponse(ASock, Status, 'application/json', RespBody);
      Exit;
    end;
  if Status = 202 then
      SendHttpResponse(ASock, 202, 'application/json', '')
  else
      SendHttpResponse(ASock, Status, 'application/json', RespBody);
end;


// ---------------------------------------------------------------------------
// Z-Snap MCP core: JSON-RPC methods and the six snap_* tools
// ---------------------------------------------------------------------------

// SnapMCPInteractiveCapture is declared in the interface section.

function IdText(Root: TShellJson): string;
var
  V: TShellJson;
begin
  V := Root.Find('id');
  if V = nil then Exit('null');
  case V.Kind of
    jkString: Result := JsonQuote(V.StrVal);
    jkNumber: Result := IntToStr(Round(V.NumVal));
    jkBool: if V.BoolVal then Result := 'true' else Result := 'false';
  else
    Result := 'null';
  end;
end;

constructor TZSnapMCPCore.Create(const AServerName, AWorkspace: string);
begin
  inherited Create;
  if Trim(AServerName) = '' then
      FServerName := C_ZSnap_MCP_SERVER
  else
      FServerName := AServerName;
  FWorkspace := AWorkspace;
  FToolCallCount := 0;
  FLastError := '';
end;

function TZSnapMCPCore.MakeError(const AIdJson: string; ACode: Integer;
  const AMsg: string): string;
begin
  Result := '{"jsonrpc":"2.0","id":' + AIdJson + ',"error":{"code":' +
    IntToStr(ACode) + ',"message":' + JsonQuote(AMsg) + '}}';
end;

function TZSnapMCPCore.MakeResult(const AIdJson, AResult: string): string;
begin
  Result := '{"jsonrpc":"2.0","id":' + AIdJson + ',"result":' + AResult + '}';
end;

function TZSnapMCPCore.ResultEnvelope(const AText: string; AImageBase64: string;
  AIsError: Boolean): string;
var
  S: string;
begin
  S := '{"content":[{"type":"text","text":' + JsonQuote(AText) + '}';
  if AImageBase64 <> '' then
      S := S + ',{"type":"image","data":"' + AImageBase64 +
        '","mimeType":"image/png"}';
  S := S + '],"isError":' +
    BoolToStr(AIsError, 'true', 'false') + '}';
  Result := S;
end;

function TZSnapMCPCore.ToolDefinitions: string;
begin
  Result :=
    '[' +
    '{"name":"zsnap_capture","description":"Capture a screen region on Windows with Z-Snap. ' +
    'mode=full captures the whole virtual desktop, monitor captures one display, ' +
    'rect captures an explicit x,y,w,h rectangle, region opens the interactive ' +
    'overlay in the running desktop app. The capture is saved to PNG/JPEG/WebP and ' +
    'appended to Z-Snap history; returns path, size and (by default) a PNG image block.",' +
    '"inputSchema":{"type":"object","properties":{' +
    '"mode":{"type":"string","enum":["full","monitor","rect","region"],"default":"full"},' +
    '"x":{"type":"integer"},"y":{"type":"integer"},' +
    '"w":{"type":"integer"},"h":{"type":"integer"},' +
    '"monitor":{"type":"integer","default":0},' +
    '"save":{"type":"boolean","default":true},' +
    '"path":{"type":"string","description":"Optional output file path; extension selects the format."},' +
    '"copy":{"type":"boolean","default":false,"description":"Also copy the image to the Windows clipboard."},' +
    '"format":{"type":"string","enum":["png","jpeg","webp"],"default":"png"},' +
    '"quality":{"type":"integer","minimum":40,"maximum":100,"default":92},' +
    '"include_image":{"type":"boolean","default":true}' +
    '}}},' +
    '{"name":"zsnap_list_displays","description":"List monitors (index, pixel bounds, primary flag) and the virtual desktop bounds.",' +
    '"inputSchema":{"type":"object","properties":{}}},' +
    '{"name":"zsnap_history_list","description":"List recent Z-Snap captures, newest first.",' +
    '"inputSchema":{"type":"object","properties":{"limit":{"type":"integer","default":20},"offset":{"type":"integer","default":0}}}},' +
    '{"name":"zsnap_history_get","description":"Get one history item by id: metadata plus the PNG image.",' +
    '"inputSchema":{"type":"object","properties":{"id":{"type":"string"}},"required":["id"]}},' +
    '{"name":"zsnap_history_delete","description":"Delete one history item by id (file and index entry).",' +
    '"inputSchema":{"type":"object","properties":{"id":{"type":"string"}},"required":["id"]}},' +
    '{"name":"zsnap_capabilities","description":"Describe the Z-Snap MCP server: version, supported modes, formats, hotkey, save and history folders.",' +
    '"inputSchema":{"type":"object","properties":{}}}' +
    ']';
end;

function TZSnapMCPCore.ToolCapture(Args: TShellJson; out AText: string;
  out AImageBase64: string; out AIsError: Boolean): Boolean;
var
  Mode, Path, Src, Ext: string;
  R: TMRaster;
  X, Y, W, H, Mon, Quality: Integer;
  Save, Copy, IncludeImage: Boolean;
  Fmt: TSnapSaveFormat;
  Item: TSnapHistoryItem;
  S: TSnapSettings;
  Json: string;
  RR: Windows.TRect;
begin
  Result := True;
  AIsError := False;
  AText := '';
  AImageBase64 := '';
  R := nil;
  S := SnapSettingsLoad;
  Mode := LowerCase(Args.GetString('mode', 'full'));
  Save := Args.GetBool('save', True);
  Copy := Args.GetBool('copy', False);
  IncludeImage := Args.GetBool('include_image', True);
  Quality := EnsureRange(Args.GetInt('quality', 92), 40, 100);
  Fmt := sfPNG;
  if SameText(Args.GetString('format', 'png'), 'jpeg') or
    SameText(Args.GetString('format', 'jpg'), 'jpeg') then
      Fmt := sfJPEG
  else if SameText(Args.GetString('format', 'png'), 'webp') then
      Fmt := sfWebP;
  Path := Args.GetString('path', '');
  try
    if Mode = 'full' then
      begin
        R := SnapCaptureFullScreen;
        Src := 'mcp:full';
      end
    else if Mode = 'monitor' then
      begin
        Mon := Args.GetInt('monitor', 0);
        R := SnapCaptureMonitor(Mon);
        Src := 'mcp:monitor:' + IntToStr(Mon);
      end
    else if Mode = 'rect' then
      begin
        X := Args.GetInt('x', 0); Y := Args.GetInt('y', 0);
        W := Args.GetInt('w', 0); H := Args.GetInt('h', 0);
        if (W <= 0) or (H <= 0) then
          begin
            AIsError := True;
            AText := '{"ok":false,"error":"rect mode needs positive w and h"}';
            Exit;
          end;
        RR.Left := X; RR.Top := Y; RR.Right := X + W; RR.Bottom := Y + H;
        R := SnapCaptureRect(RR);
        Src := 'mcp:rect';
      end
    else if Mode = 'region' then
      begin
        if not Assigned(SnapMCPInteractiveCapture) then
          begin
            AIsError := True;
            AText := '{"ok":false,"error":"interactive region capture is not available in this process; use the running Z-Snap desktop app or mode=rect/full"}';
            Exit;
          end;
        R := SnapMCPInteractiveCapture();
        Src := 'mcp:region';
      end
    else
      begin
        AIsError := True;
        AText := '{"ok":false,"error":"unknown mode; use full, monitor, rect or region"}';
        Exit;
      end;

    if R = nil then
      begin
        AIsError := True;
        AText := '{"ok":false,"error":"screen capture returned no pixels"}';
        Exit;
      end;

    // explicit path: let its extension pick the encoder
    if Path <> '' then
      begin
        Ext := LowerCase(ExtractFileExt(Path));
        if Ext = '' then
            Path := Path + SnapFormatExt(Fmt)
        else if (Ext = '.jpg') or (Ext = '.jpeg') then
            Fmt := sfJPEG
        else if Ext = '.webp' then
            Fmt := sfWebP
        else
            Fmt := sfPNG;
        if not Save then Save := True;
      end;

    Result := SnapHistoryAdd(R, Src, Item, S.HistoryLimit);
    if (Path <> '') and Save then
      begin
        if not SnapSaveRaster(R, Path, Fmt, Quality) then
          begin
            AIsError := True;
            AText := '{"ok":false,"error":"failed to write "}' +
              ',"path":' + JsonQuote(Path) + '}';
            Exit;
          end;
      end
    else if Item.FullPath <> '' then
        Path := Item.FullPath;

    if Copy then
        SnapSetClipboardImage(R);

    if IncludeImage then
        AImageBase64 := SnapRasterPngBase64(R);

    Json := '{"ok":true,"path":' + JsonQuote(Path) +
      ',"width":' + IntToStr(R.Width) +
      ',"height":' + IntToStr(R.Height) +
      ',"source":' + JsonQuote(Src) +
      ',"history_id":' + JsonQuote(Item.Id) +
      ',"copied":' + BoolToStr(Copy, 'true', 'false') +
      ',"saved":' + BoolToStr(Save, 'true', 'false') +
      ',"image_included":' + BoolToStr(AImageBase64 <> '', 'true', 'false') + '}';
    AText := Json;
  except
    on E: Exception do
      begin
        AIsError := True;
        AText := '{"ok":false,"error":' + JsonQuote(E.ClassName + ': ' + E.Message) + '}';
      end;
  end;
  if R <> nil then R.Free;
end;

function TZSnapMCPCore.ToolListDisplays(Args: TShellJson; out AText: string;
  out AIsError: Boolean): Boolean;
var
  I, N: Integer;
  R, V: Windows.TRect;
  S: string;
begin
  Result := True;
  AIsError := False;
  V := SnapVirtualScreen;
  S := '{"ok":true,"virtual_screen":{"x":' + IntToStr(V.Left) + ',"y":' +
    IntToStr(V.Top) + ',"width":' + IntToStr(V.Right - V.Left) +
    ',"height":' + IntToStr(V.Bottom - V.Top) + '},"displays":[';
  N := SnapMonitorCount;
  for I := 0 to N - 1 do
    begin
      R := SnapMonitorRect(I);
      if I > 0 then S := S + ',';
      S := S + '{"index":' + IntToStr(I) + ',"primary":' +
        BoolToStr(SnapMonitorIsPrimary(I), 'true', 'false') +
        ',"bounds":{"x":' + IntToStr(R.Left) + ',"y":' + IntToStr(R.Top) +
        ',"width":' + IntToStr(R.Right - R.Left) + ',"height":' +
        IntToStr(R.Bottom - R.Top) + '}}';
    end;
  S := S + ']}';
  AText := S;
end;

function TZSnapMCPCore.ToolHistoryList(Args: TShellJson; out AText: string;
  out AIsError: Boolean): Boolean;
var
  Items: TSnapHistoryArray;
  I, Limit, Offset: Integer;
  S: string;
begin
  Result := True;
  AIsError := False;
  Items := SnapHistoryList;
  Limit := EnsureRange(Args.GetInt('limit', 20), 1, 200);
  Offset := Max(0, Args.GetInt('offset', 0));
  S := '{"ok":true,"total":' + IntToStr(Length(Items)) + ',"items":[';
  for I := Offset to Min(High(Items), Offset + Limit - 1) do
    begin
      if I > Offset then S := S + ',';
      S := S + '{"id":' + JsonQuote(Items[I].Id) +
        ',"path":' + JsonQuote(Items[I].FullPath) +
        ',"width":' + IntToStr(Items[I].Width) +
        ',"height":' + IntToStr(Items[I].Height) +
        ',"bytes":' + IntToStr(Items[I].Bytes) +
        ',"created":' + JsonQuote(Items[I].Created) +
        ',"source":' + JsonQuote(Items[I].Source) + '}';
    end;
  S := S + ']}';
  AText := S;
end;

function TZSnapMCPCore.ToolHistoryGet(Args: TShellJson; out AText: string;
  out AImageBase64: string; out AIsError: Boolean): Boolean;
var
  Id: string;
  Items: TSnapHistoryArray;
  I: Integer;
  R: TMRaster;
begin
  Result := True;
  AIsError := False;
  AText := '';
  AImageBase64 := '';
  Id := Args.GetString('id', '');
  if Id = '' then
    begin
      AIsError := True;
      AText := '{"ok":false,"error":"id is required"}';
      Exit;
    end;
  Items := SnapHistoryList;
  for I := 0 to High(Items) do
    if Items[I].Id = Id then
      begin
        R := SnapHistoryLoad(Items[I]);
        if R = nil then
          begin
            AIsError := True;
            AText := '{"ok":false,"error":"history image could not be loaded"}';
            Exit;
          end;
        try
          AText := '{"ok":true,"id":' + JsonQuote(Items[I].Id) +
            ',"path":' + JsonQuote(Items[I].FullPath) +
            ',"width":' + IntToStr(Items[I].Width) +
            ',"height":' + IntToStr(Items[I].Height) +
            ',"bytes":' + IntToStr(Items[I].Bytes) +
            ',"created":' + JsonQuote(Items[I].Created) +
            ',"source":' + JsonQuote(Items[I].Source) + '}';
          AImageBase64 := SnapRasterPngBase64(R);
        finally
          R.Free;
        end;
        Exit;
      end;
  AIsError := True;
  AText := '{"ok":false,"error":"history item not found","id":' + JsonQuote(Id) + '}';
end;

function TZSnapMCPCore.ToolHistoryDelete(Args: TShellJson; out AText: string;
  out AIsError: Boolean): Boolean;
var
  Id: string;
  Items: TSnapHistoryArray;
  I: Integer;
begin
  Result := True;
  AIsError := False;
  Id := Args.GetString('id', '');
  Items := SnapHistoryList;
  for I := 0 to High(Items) do
    if Items[I].Id = Id then
      begin
        SnapHistoryDelete(Id);
        AText := '{"ok":true,"deleted":' + JsonQuote(Id) + '}';
        Exit;
      end;
  AIsError := True;
  AText := '{"ok":false,"error":"history item not found","id":' + JsonQuote(Id) + '}';
end;

function TZSnapMCPCore.ToolCapabilities(Args: TShellJson; out AText: string;
  out AIsError: Boolean): Boolean;
var
  S: TSnapSettings;
  Hk: TSnapHotkeyDef;
begin
  Result := True;
  AIsError := False;
  S := SnapSettingsLoad;
  Hk := SnapHotkeyDef(S.HotkeyIndex);
  AText := '{"ok":true,"server":' + JsonQuote(FServerName) +
    ',"version":' + JsonQuote(C_ZSnap_VERSION) +
    ',"protocol":' + JsonQuote(C_ZSnap_MCP_PROTOCOL) +
    ',"hotkey":' + JsonQuote(Hk.LabelText) +
    ',"save_dir":' + JsonQuote(S.SaveDir) +
    ',"history_dir":' + JsonQuote(SnapHistoryDir) +
    ',"http_port":' + IntToStr(S.MCPPort) +
    ',"modes":["full","monitor","rect","region"],' +
    '"formats":["png","jpeg","webp"],' +
    '"tools":["zsnap_capture","zsnap_list_displays","zsnap_history_list",' +
    '"zsnap_history_get","zsnap_history_delete","zsnap_capabilities"]}';
end;

function TZSnapMCPCore.ExecuteTool(const AName: string; Args: TShellJson;
  out AText: string; out AImageBase64: string; out AIsError: Boolean): Boolean;
begin
  Result := True;
  AIsError := False;
  AText := '';
  AImageBase64 := '';
  Inc(FToolCallCount);
  if AName = 'zsnap_capture' then
      Result := ToolCapture(Args, AText, AImageBase64, AIsError)
  else if AName = 'zsnap_list_displays' then
      Result := ToolListDisplays(Args, AText, AIsError)
  else if AName = 'zsnap_history_list' then
      Result := ToolHistoryList(Args, AText, AIsError)
  else if AName = 'zsnap_history_get' then
      Result := ToolHistoryGet(Args, AText, AImageBase64, AIsError)
  else if AName = 'zsnap_history_delete' then
      Result := ToolHistoryDelete(Args, AText, AIsError)
  else if AName = 'zsnap_capabilities' then
      Result := ToolCapabilities(Args, AText, AIsError)
  else
    begin
      Result := False;
      AIsError := True;
      FLastError := 'unknown tool: ' + AName;
      AText := '{"ok":false,"error":' + JsonQuote(FLastError) + '}';
    end;
end;

function TZSnapMCPCore.HandleJson(const AReqText: string;
  out ARespText: string): Boolean;
var
  Root, Params, PName: TShellJson;
  Err, Id, Method, ToolName, AText, AImg, ResultJson, Proto: string;
  AIsError: Boolean;
begin
  Result := True;
  ARespText := '';
  if not JsonParse(AReqText, Root, Err) then
    begin
      ARespText := '{"jsonrpc":"2.0","id":null,"error":{"code":-32700,"message":"parse error"}}';
      FLastError := Err;
      Result := False;
      Exit;
    end;
  try
    if (Root = nil) or (Root.Kind <> jkObject) then
      begin
        ARespText := '{"jsonrpc":"2.0","id":null,"error":{"code":-32600,"message":"invalid request"}}';
        Result := False;
        Exit;
      end;
    Id := IdText(Root);
    Method := Root.GetString('method', '');
    if Method = '' then
      begin
        ARespText := MakeError(Id, -32600, 'missing method');
        Exit;
      end;

    // notifications have no response
    if (Pos('notifications/', Method) = 1) then
      begin
        ARespText := '';
        Exit;
      end;

    if Method = 'initialize' then
      begin
        Params := Root.Find('params');
        Proto := C_ZSnap_MCP_PROTOCOL;
        if (Params <> nil) and (Params.Kind = jkObject) then
          begin
            PName := Params.Find('protocolVersion');
            if (PName <> nil) and (PName.Kind = jkString) and (PName.StrVal <> '') then
                Proto := PName.StrVal;
          end;
        ResultJson := '{"protocolVersion":' + JsonQuote(Proto) +
          ',"capabilities":{"tools":{"listChanged":false}}' +
          ',"serverInfo":{"name":' + JsonQuote(FServerName) + ',"version":' +
          JsonQuote(C_ZSnap_VERSION) + '},' +
          '"instructions":"Z-Snap screen capture: use zsnap_capture for full/monitor/rect ' +
          'captures (mode=region opens the interactive overlay in the desktop app), ' +
          'zsnap_list_displays for monitor bounds, and zsnap_history_* for past captures."}';
        ARespText := MakeResult(Id, ResultJson);
        Exit;
      end;

    if Method = 'ping' then
      begin
        ARespText := MakeResult(Id, '{}');
        Exit;
      end;

    if Method = 'tools/list' then
      begin
        ARespText := MakeResult(Id, '{"tools":' + ToolDefinitions + '}');
        Exit;
      end;

    if Method = 'tools/call' then
      begin
        Params := Root.Find('params');
        ToolName := '';
        if (Params <> nil) and (Params.Kind = jkObject) then
            ToolName := Params.GetString('name', '');
        if ToolName = '' then
          begin
            ARespText := MakeError(Id, -32602, 'tools/call needs params.name');
            Exit;
          end;
        AText := '';
        if Params <> nil then
            Params := Params.Find('arguments')
        else
            Params := nil;
        if (Params = nil) or (Params.Kind <> jkObject) then
          begin
            // allow omitted arguments
            Params := TShellJson.Create(jkObject);
            try
              if not ExecuteTool(ToolName, Params, AText, AImg, AIsError) then
                begin
                  ARespText := MakeError(Id, -32602, FLastError);
                  Exit;
                end;
            finally
              Params.Free;
            end;
          end
        else
          begin
            if not ExecuteTool(ToolName, Params, AText, AImg, AIsError) then
              begin
                ARespText := MakeError(Id, -32602, FLastError);
                Exit;
              end;
          end;
        ARespText := MakeResult(Id, ResultEnvelope(AText, AImg, AIsError));
        Exit;
      end;

    ARespText := MakeError(Id, -32601, 'method not found: ' + Method);
  finally
    Root.Free;
  end;
end;

function TZSnapMCPCore.HandleHttp(const ABody: string; out AHttpStatus: Integer;
  out ARespBody: string): Boolean;
begin
  AHttpStatus := 200;
  ARespBody := '';
  Result := HandleJson(ABody, ARespBody);
  if (not Result) and (ARespBody = '') then
    begin
      ARespBody := '{"jsonrpc":"2.0","id":null,"error":{"code":-32700,"message":"parse error"}}';
      Result := True;
    end;
  if ARespBody = '' then
      AHttpStatus := 202;
end;

end.