unit Z.Snap.UI;

{
  Z-Snap visual system: colour tokens, surface helpers, text helpers that
  route through the GDI renderer (CJK + crisp edges) and a compact vector
  icon set drawn straight into TDrawEngine.

  Pure drawing helpers only - no window handles, so both the hub window and
  the capture overlay share the same look.
}

{$IFDEF FPC}{$MODE DELPHI}{$H+}{$ENDIF}

interface

uses
  SysUtils, Classes, Math, Types,
  Z.Core, Z.Geometry2D, Z.MemoryRaster, Z.DrawEngine,
  Z.Snap.Types, Z.Snap.GDIText;

type
  TZSPalette = record
    Dark: Boolean;
    Bg, Surface, SurfaceAlt, SurfaceHover, Border, BorderStrong: TDEColor;
    Text, TextMuted, TextFaint: TDEColor;
    Accent, AccentHover, AccentInk, AccentSoft, AccentSoft2: TDEColor;
    Danger, DangerSoft, Success, SuccessSoft, Warning, WarningSoft: TDEColor;
    Focus: TDEColor;
    Shadow: TDEColor;
    Mask: TDEColor;
  end;

  TZSIcon = (icNone, icCamera, icHistory, icSettings, icMCP, icAbout, icMoon, icSun,
    icClose, icMinus, icFolder, icCopy, icSave, icPin, icTrash, icUndo, icRedo,
    icSelect, icRect, icEllipse, icArrow, icPen, icMarker, icMosaic, icText,
    icPlus, icMinusSmall, icCheck, icChevronLeft, icChevronRight, icEye,
    icSpark, icBrush, icClock, icGif, icVideo, icLine, icExternal);

function ZSPalette(Dark: Boolean): TZSPalette;
function ZHex(const HexRGB: string; A: Single = 1.0): TDEColor;
function ZColA(const C: TDEColor; A: Single): TDEColor;
function ZColMix(const A, B: TDEColor; T: Single): TDEColor;

procedure ZBox(D: TDrawEngine; X, Y, W, H: Double; const C: TDEColor);
procedure ZBorder(D: TDrawEngine; X, Y, W, H: Double; const C: TDEColor;
  T: Double = 1.0);
procedure ZFillRR(D: TDrawEngine; X, Y, W, H, R: Double; const C: TDEColor);
procedure ZStrokeRR(D: TDrawEngine; X, Y, W, H, R: Double; const C: TDEColor;
  T: Double = 1.0);
procedure ZCircleFill(D: TDrawEngine; CX, CY, R: Double; const C: TDEColor);
procedure ZCircleStroke(D: TDrawEngine; CX, CY, R: Double; const C: TDEColor;
  T: Double = 1.5);
procedure ZLine(D: TDrawEngine; X1, Y1, X2, Y2: Double; const C: TDEColor;
  W: Double = 1.5);

function ZTextW(Txt: TGDITextRenderer; const S: string; Size: Double): Double;
function ZTextH(Txt: TGDITextRenderer; const S: string; Size: Double): Double;
procedure ZTextL(D: TDrawEngine; Txt: TGDITextRenderer; const S: string;
  Size, X, Y: Double; const C: TDEColor);
procedure ZTextC(D: TDrawEngine; Txt: TGDITextRenderer; const S: string;
  Size, X, Y, W, H: Double; const C: TDEColor);
procedure ZTextR(D: TDrawEngine; Txt: TGDITextRenderer; const S: string;
  Size, X, Y, W, H: Double; const C: TDEColor);
function ZHit(const R: TRectF; X, Y: Double): Boolean;
function ZR(X, Y, W, H: Double): TRectF;

procedure ZDrawIcon(D: TDrawEngine; Kind: TZSIcon; CX, CY, Size: Double;
  const C: TDEColor; Weight: Double = 1.8);

implementation

function ZSPalette(Dark: Boolean): TZSPalette;
begin
  Result.Dark := Dark;
  if Dark then
    begin
      { Z-Studio 2.15 Flux Workbench midnight palette. }
      Result.Bg := ZHex('#0B1120');
      Result.Surface := ZHex('#111A2E');
      Result.SurfaceAlt := ZHex('#0D1526');
      Result.SurfaceHover := ZHex('#17233C');
      Result.Border := ZHex('#22314F');
      Result.BorderStrong := ZHex('#3A4D78');
      Result.Text := ZHex('#E8EEF9');
      Result.TextMuted := ZHex('#94A3B8');
      Result.TextFaint := ZHex('#64748B');
      Result.Accent := ZHex('#818CF8');
      Result.AccentHover := ZHex('#A5B4FC');
      Result.AccentInk := ZHex('#0B1120');
      Result.AccentSoft := ZHex('#1E2A4A');
      Result.AccentSoft2 := ZHex('#2A3A66');
      Result.Danger := ZHex('#F87171');
      Result.DangerSoft := ZHex('#3B1D24');
      Result.Success := ZHex('#34D399');
      Result.SuccessSoft := ZHex('#12352C');
      Result.Warning := ZHex('#FBBF24');
      Result.WarningSoft := ZHex('#3B2F14');
      Result.Focus := ZHex('#A5B4FC');
      Result.Shadow := ZHex('#000000', 0.45);
      Result.Mask := ZHex('#050912', 0.62);
    end
  else
    begin
      { Flux Workbench daylight palette: indigo accent + teal success. }
      Result.Bg := ZHex('#F3F6FC');
      Result.Surface := ZHex('#FFFFFF');
      Result.SurfaceAlt := ZHex('#EEF2FA');
      Result.SurfaceHover := ZHex('#E7EDF9');
      Result.Border := ZHex('#DCE4F2');
      Result.BorderStrong := ZHex('#B9C7E0');
      Result.Text := ZHex('#111C33');
      Result.TextMuted := ZHex('#5B6B85');
      Result.TextFaint := ZHex('#93A1B8');
      Result.Accent := ZHex('#4F46E5');
      Result.AccentHover := ZHex('#4338CA');
      Result.AccentInk := ZHex('#FFFFFF');
      Result.AccentSoft := ZHex('#ECEBFF');
      Result.AccentSoft2 := ZHex('#DDDCFE');
      Result.Danger := ZHex('#DC4C4C');
      Result.DangerSoft := ZHex('#FCE8E8');
      Result.Success := ZHex('#0F9D7A');
      Result.SuccessSoft := ZHex('#DDF5EF');
      Result.Warning := ZHex('#B7791F');
      Result.WarningSoft := ZHex('#FBF0D9');
      Result.Focus := ZHex('#4F46E5');
      Result.Shadow := ZHex('#1B2A41', 0.18);
      Result.Mask := ZHex('#081120', 0.55);
    end;
end;

function ZHex(const HexRGB: string; A: Single): TDEColor;
var
  S: string;
  R, G, B: Integer;
begin
  S := StringReplace(Trim(HexRGB), '#', '', []);
  if Length(S) >= 6 then
    begin
      R := StrToIntDef('$' + Copy(S, 1, 2), 0);
      G := StrToIntDef('$' + Copy(S, 3, 2), 0);
      B := StrToIntDef('$' + Copy(S, 5, 2), 0);
      Result := DEColor(R / 255, G / 255, B / 255, A);
    end
  else
      Result := DEColor(0, 0, 0, A);
end;

function ZColA(const C: TDEColor; A: Single): TDEColor;
begin
  Result := DEColor(C[0], C[1], C[2], A);
end;

function ZColMix(const A, B: TDEColor; T: Single): TDEColor;
begin
  Result := DEColor(A[0] + (B[0] - A[0]) * T, A[1] + (B[1] - A[1]) * T,
    A[2] + (B[2] - A[2]) * T, A[3] + (B[3] - A[3]) * T);
end;

procedure ZBox(D: TDrawEngine; X, Y, W, H: Double; const C: TDEColor);
begin
  if (W > 0) and (H > 0) and (C[3] > 0.001) then
      D.FillBox(RectV2(X, Y, X + W, Y + H), C);
end;

procedure ZBorder(D: TDrawEngine; X, Y, W, H: Double; const C: TDEColor; T: Double);
begin
  if (W <= 0) or (H <= 0) then Exit;
  ZBox(D, X, Y, W, T, C);
  ZBox(D, X, Y + H - T, W, T, C);
  ZBox(D, X, Y + T, T, H - 2 * T, C);
  ZBox(D, X + W - T, Y + T, T, H - 2 * T, C);
end;

procedure ZFillRR(D: TDrawEngine; X, Y, W, H, R: Double; const C: TDEColor);
var
  RR: Double;
begin
  if (W <= 0) or (H <= 0) or (C[3] <= 0.001) then Exit;
  RR := R;
  if RR > W * 0.5 then RR := W * 0.5;
  if RR > H * 0.5 then RR := H * 0.5;
  if RR <= 0.5 then
    begin
      ZBox(D, X, Y, W, H, C);
      Exit;
    end;
  ZBox(D, X + RR, Y, W - 2 * RR, H, C);
  ZBox(D, X, Y + RR, W, H - 2 * RR, C);
  D.FillEllipse(RectV2(X, Y, X + 2 * RR, Y + 2 * RR), C);
  D.FillEllipse(RectV2(X + W - 2 * RR, Y, X + W, Y + 2 * RR), C);
  D.FillEllipse(RectV2(X, Y + H - 2 * RR, X + 2 * RR, Y + H), C);
  D.FillEllipse(RectV2(X + W - 2 * RR, Y + H - 2 * RR, X + W, Y + H), C);
end;

procedure ZStrokeRR(D: TDrawEngine; X, Y, W, H, R: Double; const C: TDEColor; T: Double);
var
  RR, MID: Double;
  I, N: Integer;
  A, CX, CY, PX, PY, QX, QY: Double;

  procedure Arc(AX, AY, AR, A0, A1: Double);
  var
    J: Integer;
    T0, X1, Y1, X2, Y2: Double;
  begin
    X1 := AX + Cos(A0) * AR; Y1 := AY + Sin(A0) * AR;
    for J := 1 to 10 do
      begin
        T0 := A0 + (A1 - A0) * (J / 10);
        X2 := AX + Cos(T0) * AR; Y2 := AY + Sin(T0) * AR;
        D.DrawLine(vec2(X1, Y1), vec2(X2, Y2), C, Max(0.8, T));
        X1 := X2; Y1 := Y2;
      end;
  end;

begin
  if (W <= 0) or (H <= 0) or (C[3] <= 0.001) then Exit;
  RR := R;
  if RR > W * 0.5 then RR := W * 0.5;
  if RR > H * 0.5 then RR := H * 0.5;
  if RR <= 0.5 then
    begin
      ZBorder(D, X, Y, W, H, C, T);
      Exit;
    end;
  ZBox(D, X + RR, Y, W - 2 * RR, T, C);
  ZBox(D, X + RR, Y + H - T, W - 2 * RR, T, C);
  ZBox(D, X, Y + RR, T, H - 2 * RR, C);
  ZBox(D, X + W - T, Y + RR, T, H - 2 * RR, C);
  MID := Max(0.1, RR - T * 0.5);
  Arc(X + RR, Y + RR, MID, Pi, 1.5 * Pi);
  Arc(X + W - RR, Y + RR, MID, 1.5 * Pi, 2 * Pi);
  Arc(X + W - RR, Y + H - RR, MID, 0, 0.5 * Pi);
  Arc(X + RR, Y + H - RR, MID, 0.5 * Pi, Pi);
end;

procedure ZCircleFill(D: TDrawEngine; CX, CY, R: Double; const C: TDEColor);
begin
  if (R <= 0) or (C[3] <= 0.001) then Exit;
  D.FillEllipse(RectV2(CX - R, CY - R, CX + R, CY + R), C);
end;

procedure ZCircleStroke(D: TDrawEngine; CX, CY, R: Double; const C: TDEColor; T: Double);
var
  I, N: Integer;
  A, PX, PY, QX, QY: Double;
begin
  if (R <= 0) or (C[3] <= 0.001) then Exit;
  N := EnsureRange(Round(R * 1.4), 20, 64);
  PX := CX + R; PY := CY;
  for I := 1 to N do
    begin
      A := (I / N) * Pi * 2;
      QX := CX + Cos(A) * R;
      QY := CY + Sin(A) * R;
      D.DrawLine(vec2(PX, PY), vec2(QX, QY), C, Max(0.8, T));
      PX := QX; PY := QY;
    end;
end;

procedure ZLine(D: TDrawEngine; X1, Y1, X2, Y2: Double; const C: TDEColor; W: Double);
begin
  if C[3] <= 0.001 then Exit;
  D.DrawLine(vec2(X1, Y1), vec2(X2, Y2), C, Max(0.8, W));
end;

function ZTextW(Txt: TGDITextRenderer; const S: string; Size: Double): Double;
var
  W, H, T: TDEFloat;
begin
  Result := 0;
  if (Txt = nil) or (S = '') then Exit;
  if Txt.Measure(S, Size, W, H, T) then
      Result := W;
end;

function ZTextH(Txt: TGDITextRenderer; const S: string; Size: Double): Double;
var
  W, H, T: TDEFloat;
begin
  Result := Size * 1.35;
  if (Txt = nil) or (S = '') then Exit;
  if Txt.Measure(S, Size, W, H, T) then
      Result := H;
end;

procedure ZTextL(D: TDrawEngine; Txt: TGDITextRenderer; const S: string;
  Size, X, Y: Double; const C: TDEColor);
begin
  if (Txt = nil) or (S = '') then Exit;
  Txt.Draw(D, S, Size, X, Y, C);
end;

procedure ZTextC(D: TDrawEngine; Txt: TGDITextRenderer; const S: string;
  Size, X, Y, W, H: Double; const C: TDEColor);
var
  TW, TH, InkH, InkTop: TDEFloat;
begin
  if (Txt = nil) or (S = '') then Exit;
  if Txt.Measure(S, Size, TW, InkH, InkTop) then
    begin
      TH := InkH;
      Txt.Draw(D, S, Size, X + (W - TW) * 0.5, Y + (H - TH) * 0.5, C);
    end;
end;

procedure ZTextR(D: TDrawEngine; Txt: TGDITextRenderer; const S: string;
  Size, X, Y, W, H: Double; const C: TDEColor);
var
  TW, InkH, InkTop: TDEFloat;
begin
  if (Txt = nil) or (S = '') then Exit;
  if Txt.Measure(S, Size, TW, InkH, InkTop) then
      Txt.Draw(D, S, Size, X + W - TW, Y + (H - InkH) * 0.5, C);
end;

function ZHit(const R: TRectF; X, Y: Double): Boolean;
begin
  Result := (X >= R.Left) and (X < R.Right) and (Y >= R.Top) and (Y < R.Bottom);
end;

function ZR(X, Y, W, H: Double): TRectF;
begin
  Result.Left := X; Result.Top := Y; Result.Right := X + W; Result.Bottom := Y + H;
end;

{ ---- icons: 24x24 grid, mapped into a Size box centred on CX,CY ---- }

procedure ZDrawIcon(D: TDrawEngine; Kind: TZSIcon; CX, CY, Size: Double;
  const C: TDEColor; Weight: Double);
var
  U, OX, OY: Double;
  AP: array of Double;
  AA: Double;

  function PX(X: Double): Double; inline;
  begin
    Result := OX + X * U;
  end;

  function PY(Y: Double): Double; inline;
  begin
    Result := OY + Y * U;
  end;

  procedure Ln(X1, Y1, X2, Y2: Double);
  begin
    D.DrawLine(vec2(PX(X1), PY(Y1)), vec2(PX(X2), PY(Y2)), C, Weight);
  end;

  procedure Bx(X, Y, W, H: Double);
  begin
    D.FillBox(RectV2(PX(X), PY(Y), PX(X + W), PY(Y + H)), C);
  end;

  procedure OBx(X, Y, W, H: Double);
  begin
    Ln(X, Y, X + W, Y); Ln(X + W, Y, X + W, Y + H);
    Ln(X + W, Y + H, X, Y + H); Ln(X, Y + H, X, Y);
  end;

  procedure OCX(X, Y, R: Double);
  begin
    D.DrawEllipse(RectV2(PX(X - R), PY(Y - R), PX(X + R), PY(Y + R)), C, Weight);
  end;

  procedure FillCir(X, Y, R: Double);
  begin
    D.FillEllipse(RectV2(PX(X - R), PY(Y - R), PX(X + R), PY(Y + R)), C);
  end;

  procedure Arc(AX, AY, AR, A0, A1: Double);
  var
    J, N: Integer;
    T, PX1, PY1, PX2, PY2: Double;
  begin
    N := 24;
    PX1 := AX + Cos(A0) * AR; PY1 := AY + Sin(A0) * AR;
    for J := 1 to N do
      begin
        T := A0 + (A1 - A0) * (J / N);
        PX2 := AX + Cos(T) * AR; PY2 := AY + Sin(T) * AR;
        Ln(PX1, PY1, PX2, PY2);
        PX1 := PX2; PY1 := PY2;
      end;
  end;

  procedure Poly(const Pts: array of Double; Close: Boolean = True);
  var
    I, N: Integer;
    A: TArrayVec2;
  begin
    N := Length(Pts) div 2;
    if N < 2 then Exit;
    SetLength(A, N + Ord(Close));
    for I := 0 to N - 1 do
        A[I] := vec2(PX(Pts[I * 2]), PY(Pts[I * 2 + 1]));
    if Close then A[N] := A[0];
    D.DrawPolygon(A, C, Weight);
  end;

  procedure FillPoly(const Pts: array of Double);
  var
    I, N: Integer;
    A: TArrayVec2;
  begin
    N := Length(Pts) div 2;
    if N < 3 then Exit;
    SetLength(A, N);
    for I := 0 to N - 1 do
        A[I] := vec2(PX(Pts[I * 2]), PY(Pts[I * 2 + 1]));
    D.FillPolygon(A, C);
  end;

var
  I: Integer;
  A: Double;
begin
  if Kind = icNone then Exit;
  U := Size / 24;
  OX := CX - Size * 0.5;
  OY := CY - Size * 0.5;
  case Kind of
    icCamera:
      begin
        OBx(3, 7, 18, 12);
        FillPoly([8.5, 7, 10, 4.5, 14, 4.5, 15.5, 7]);
        OCX(12, 13, 3.6);
      end;
    icHistory:
      begin
        Arc(12, 12, 8.4, 0.62 * Pi, 2.42 * Pi);
        Ln(12, 7, 12, 12.5);
        Ln(12, 12.5, 15.5, 14.5);
      end;
    icSettings:
      begin
        OCX(12, 12, 3.2);
        for I := 0 to 7 do
          begin
            A := I * Pi / 4;
            Ln(12 + Cos(A) * 5.6, 12 + Sin(A) * 5.6, 12 + Cos(A) * 8.4,
              12 + Sin(A) * 8.4);
          end;
      end;
    icMCP:
      begin
        OBx(4, 8, 16, 11);
        Ln(12, 8, 12, 4.5);
        FillCir(12, 3.6, 1.1);
        FillCir(8.6, 13, 1.2);
        FillCir(15.4, 13, 1.2);
      end;
    icAbout:
      begin
        OCX(12, 12, 9);
        FillCir(12, 7.6, 1.15);
        Ln(12, 11, 12, 17);
      end;
    icMoon:
      begin
        SetLength(AP, 0);
        AA := DegToRad(29.5);
        while AA <= DegToRad(263.2) + 1e-9 do
          begin
            SetLength(AP, Length(AP) + 2);
            AP[High(AP) - 1] := 11 + Cos(AA) * 8.4;
            AP[High(AP)] := 12 + Sin(AA) * 8.4;
            AA := AA + DegToRad(6);
          end;
        AA := DegToRad(65.9);
        while AA <= DegToRad(226.8) + 1e-9 do
          begin
            SetLength(AP, Length(AP) + 2);
            AP[High(AP) - 1] := 15.2 + Cos(AA) * 7.6;
            AP[High(AP)] := 9.2 + Sin(AA) * 7.6;
            AA := AA + DegToRad(6);
          end;
        if Length(AP) >= 6 then FillPoly(AP);
      end;
    icSun:
      begin
        OCX(12, 12, 4.4);
        for I := 0 to 7 do
          begin
            A := I * Pi / 4;
            Ln(12 + Cos(A) * 7, 12 + Sin(A) * 7, 12 + Cos(A) * 9.6,
              12 + Sin(A) * 9.6);
          end;
      end;
    icClose:
      begin
        Ln(6.5, 6.5, 17.5, 17.5); Ln(17.5, 6.5, 6.5, 17.5);
      end;
    icMinus:
      Ln(6, 12, 18, 12);
    icFolder:
      begin
        Poly([3, 6.5, 10, 6.5, 12, 8.5, 21, 8.5, 21, 18.5, 3, 18.5]);
      end;
    icCopy:
      begin
        OBx(8.5, 8.5, 12, 12);
        Ln(5.5, 15.5, 4.2, 15.5); Ln(4.2, 15.5, 4.2, 4.2);
        Ln(4.2, 4.2, 15.5, 4.2); Ln(15.5, 4.2, 15.5, 5.6);
      end;
    icSave:
      begin
        Ln(12, 4, 12, 14.5);
        Ln(7.6, 10.6, 12, 15); Ln(12, 15, 16.4, 10.6);
        Ln(4.5, 19.5, 19.5, 19.5);
      end;
    icPin:
      begin
        OCX(12, 8, 4.2);
        Ln(7.4, 14, 16.6, 14);
        Ln(9.2, 14, 12, 12.2);
        Ln(14.8, 14, 12, 12.2);
        Ln(12, 14, 12, 20.6);
      end;
    icTrash:
      begin
        Ln(4.5, 6.8, 19.5, 6.8);
        Ln(9.4, 6.8, 10, 4.4); Ln(10, 4.4, 14, 4.4); Ln(14, 4.4, 14.6, 6.8);
        Ln(6.6, 6.8, 7.4, 20); Ln(17.4, 6.8, 16.6, 20);
        Ln(7.4, 20, 16.6, 20);
        Ln(10.4, 10, 10.8, 17); Ln(13.6, 10, 13.2, 17);
      end;
    icUndo:
      begin
        Arc(12, 13, 7.6, -2.2 * Pi, -0.45 * Pi * 2);
        Ln(6.2, 4.6, 4, 8.4); Ln(6.2, 4.6, 10, 6);
      end;
    icRedo:
      begin
        Arc(12, 13, 7.6, -0.2 * Pi, 1.3 * Pi);
        Ln(17.8, 4.6, 20, 8.4); Ln(17.8, 4.6, 14, 6);
      end;
    icSelect:
      begin
        Poly([5, 3.5, 5, 18.5, 9.6, 14.4, 13, 21, 15.8, 19.6, 12.4, 13.2, 18.4, 12.8]);
      end;
    icRect:
      OBx(4.5, 6.5, 15, 11);
    icEllipse:
      begin
        D.DrawEllipse(RectV2(PX(3.5), PY(6.5), PX(20.5), PY(17.5)), C, Weight);
      end;
    icArrow:
      begin
        Ln(5, 19, 18, 6);
        Ln(11.5, 5.5, 18.5, 5.5); Ln(18.5, 5.5, 18.5, 12.5);
      end;
    icPen:
      begin
        Poly([4, 20, 5.4, 15.2, 15.8, 4.8, 19.2, 8.2, 8.8, 18.6]);
        Ln(13.4, 7.2, 16.8, 10.6);
      end;
    icMarker:
      begin
        Ln(5, 18.5, 16.5, 7);
        Ln(13.6, 4.4, 19.6, 10.4);
        Ln(14.2, 4.6, 19.2, 9.6);
        Ln(4, 20.5, 9, 20.5);
      end;
    icMosaic:
      begin
        Bx(4, 4, 6.5, 6.5); Bx(13.5, 4, 6.5, 6.5);
        Bx(8.8, 8.8, 6.5, 6.5);
        Bx(4, 13.5, 6.5, 6.5); Bx(13.5, 13.5, 6.5, 6.5);
      end;
    icText:
      begin
        Ln(5, 5.2, 19, 5.2);
        Ln(12, 5.2, 12, 19);
        Ln(8.6, 19, 15.4, 19);
      end;
    icPlus:
      begin
        Ln(12, 5.5, 12, 18.5); Ln(5.5, 12, 18.5, 12);
      end;
    icMinusSmall:
      Ln(5.5, 12, 18.5, 12);
    icCheck:
      Poly([4.8, 12.6, 9.8, 17.6, 19.4, 6.8], False);
    icChevronLeft:
      Poly([14.5, 5.5, 8, 12, 14.5, 18.5], False);
    icChevronRight:
      Poly([9.5, 5.5, 16, 12, 9.5, 18.5], False);
    icEye:
      begin
        D.DrawEllipse(RectV2(PX(3), PY(7), PX(21), PY(17)), C, Weight);
        FillCir(12, 12, 2.2);
      end;
    icSpark:
      begin
        Poly([12, 3.5, 14.4, 9.6, 20.5, 12, 14.4, 14.4, 12, 20.5, 9.6, 14.4,
          3.5, 12, 9.6, 9.6]);
      end;
    icBrush:
      begin
        Ln(6, 18, 16, 8);
        FillCir(6, 18, 2.0);
        Poly([13.5, 4.8, 19.2, 10.5, 16.4, 12.6, 11.4, 7.6]);
      end;
    icClock:
      begin
        OCX(12, 12, 8.6);
        Ln(12, 12, 12, 7.2);
        Ln(12, 12, 15.4, 14.2);
      end;
    icGif:
      begin
        // film frame with a play triangle
        OBx(3.5, 5, 17, 14);
        Ln(7, 5, 7, 19);
        Ln(17, 5, 17, 19);
        Ln(7, 9.2, 5.2, 9.2); Ln(7, 12, 5.2, 12); Ln(7, 14.8, 5.2, 14.8);
        Ln(17, 9.2, 18.8, 9.2); Ln(17, 12, 18.8, 12); Ln(17, 14.8, 18.8, 14.8);
        Poly([10.2, 8.8, 10.2, 15.2, 15.2, 12]);
      end;
    icVideo:
      begin
        // camcorder body with side lens cone
        OBx(3, 6.5, 12, 11);
        Poly([15.5, 10, 21, 6.5, 21, 17.5, 15.5, 14]);
        FillCir(9, 12, 2.2);
      end;
    icLine:
      begin
        // diagonal stroke with round endpoint dots
        Ln(5.5, 18.5, 18.5, 5.5);
        FillCir(5.5, 18.5, 2.2);
        FillCir(18.5, 5.5, 2.2);
      end;
    icExternal:
      begin
        // open in external editor: window frame with outward arrow
        Poly([11, 4.5, 4.5, 4.5, 4.5, 19.5, 19.5, 19.5, 19.5, 13], False);
        Ln(11.5, 12.5, 20, 4);
        Ln(14.4, 4, 20, 4); Ln(20, 4, 20, 9.6);
      end;
  end;
end;

end.