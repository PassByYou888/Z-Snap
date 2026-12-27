unit Z.Snap.Annotate;

{
  Z-Snap annotation model rendering.

  Every annotation is a TSnapShape in selection-local coordinates (0..SelW,
  0..SelH). SnapDrawShape turns one shape into DrawEngine calls; the same
  routine paints the live overlay preview and flattens the final image, so
  what the user saw and what gets saved are identical pixels.

  Pen/arrow/ellipse strokes go through Z.Agg vector rasterization
  (TDrawEngine_Raster / Z.DrawEngine). Mosaic samples the original captured
  screenshot so it stays independent of the overlay preview path.
}

{$IFDEF FPC}{$MODE DELPHI}{$H+}{$ENDIF}

interface

uses
  SysUtils, Classes, Math,
  Z.Core, Z.Geometry2D, Z.MemoryRaster, Z.DrawEngine,
  Z.Snap.Types, Z.Snap.GDIText;

procedure SnapNormalizeRect(var X1, Y1, X2, Y2: Double);
function SnapDrawShape(D: TDrawEngine; Shot: TMRaster; OffsetX, OffsetY: Integer;
  DestX, DestY: Double; S: TSnapShape; Txt: TGDITextRenderer): Boolean;
procedure SnapDrawShapes(D: TDrawEngine; Shot: TMRaster; OffsetX, OffsetY: Integer;
  DestX, DestY: Double; const Shapes: TSnapShapeArray; Count: Integer;
  Txt: TGDITextRenderer);
function SnapFlatten(Shot: TMRaster; const SelX, SelY, SelW, SelH: Integer;
  const Shapes: TSnapShapeArray; Count: Integer; Txt: TGDITextRenderer): TMRaster;
function SnapTextExtent(Txt: TGDITextRenderer; const S: string; Px: Double): Integer;
procedure SnapShapeBounds(S: TSnapShape; Txt: TGDITextRenderer;
  out L, T, R, B: Double);
function SnapShapeHit(S: TSnapShape; Txt: TGDITextRenderer;
  PX, PY, Tol: Double): Boolean;
function SnapShapeControlCount(S: TSnapShape): Integer;
procedure SnapShapeControlPoint(S: TSnapShape; Txt: TGDITextRenderer; Index: Integer;
  out PX, PY: Double);

implementation

procedure SnapNormalizeRect(var X1, Y1, X2, Y2: Double);
var
  T: Double;
begin
  if X1 > X2 then begin T := X1; X1 := X2; X2 := T; end;
  if Y1 > Y2 then begin T := Y1; Y1 := Y2; Y2 := T; end;
end;

function SnapTextExtent(Txt: TGDITextRenderer; const S: string; Px: Double): Integer;
var
  W, InkH, InkTop: TDEFloat;
begin
  Result := 0;
  if Txt = nil then Exit;
  if Txt.Measure(S, Px, W, InkH, InkTop) then
      Result := Ceil(W);
end;

procedure SnapShapeBounds(S: TSnapShape; Txt: TGDITextRenderer;
  out L, T, R, B: Double);
var
  I: Integer;
  W: Double;
begin
  L := 0; T := 0; R := 0; B := 0;
  if S = nil then Exit;
  case S.Kind of
    skArrow, skLine, skMarker:
      begin
        L := Min(S.X1, S.X2);
        T := Min(S.Y1, S.Y2);
        R := Max(S.X1, S.X2);
        B := Max(S.Y1, S.Y2);
      end;
    skPen:
      begin
        if Length(S.Points) = 0 then
          begin
            L := S.X1; T := S.Y1; R := S.X2; B := S.Y2;
          end
        else
          begin
            L := S.Points[0][0]; T := S.Points[0][1];
            R := L; B := T;
            for I := 1 to High(S.Points) do
              begin
                L := Min(L, S.Points[I][0]); T := Min(T, S.Points[I][1]);
                R := Max(R, S.Points[I][0]); B := Max(B, S.Points[I][1]);
              end;
          end;
      end;
    skText:
      begin
        W := Max(SnapTextExtent(Txt, S.Text, S.FontPx), 8);
        L := S.X1; T := S.Y1;
        R := S.X1 + W;
        B := S.Y1 + Max(S.FontPx * 1.3, 10);
      end;
  else
    begin
      L := S.X1; T := S.Y1; R := S.X2; B := S.Y2;
      SnapNormalizeRect(L, T, R, B);
    end;
  end;
end;

function DistToSeg(PX, PY, X1, Y1, X2, Y2: Double): Double;
var
  DX, DY, L2, T: Double;
begin
  DX := X2 - X1; DY := Y2 - Y1;
  L2 := DX * DX + DY * DY;
  if L2 <= 0.0001 then
      Exit(Hypot(PX - X1, PY - Y1));
  T := ((PX - X1) * DX + (PY - Y1) * DY) / L2;
  T := EnsureRange(T, 0.0, 1.0);
  Result := Hypot(PX - (X1 + T * DX), PY - (Y1 + T * DY));
end;

function SnapShapeHit(S: TSnapShape; Txt: TGDITextRenderer;
  PX, PY, Tol: Double): Boolean;
var
  L, T, R, B, Pad, A, Bv, C, D, EX, EY: Double;
  I: Integer;
begin
  Result := False;
  if S = nil then Exit;
  SnapShapeBounds(S, Txt, L, T, R, B);
  Pad := Tol + Max(2.0, S.StrokeW);
  if (PX < L - Pad) or (PX > R + Pad) or (PY < T - Pad) or (PY > B + Pad) then Exit;
  case S.Kind of
    skArrow, skLine:
      Result := DistToSeg(PX, PY, S.X1, S.Y1, S.X2, S.Y2) <= Max(Tol, S.StrokeW * 0.5 + 4);
    skMarker:
      Result := DistToSeg(PX, PY, S.X1, S.Y1, S.X2, S.Y2) <= Max(Tol, S.StrokeW * 2 + 2);
    skPen:
      begin
        for I := 1 to High(S.Points) do
          if DistToSeg(PX, PY, S.Points[I - 1][0], S.Points[I - 1][1],
            S.Points[I][0], S.Points[I][1]) <= Max(Tol, S.StrokeW * 0.5 + 2) then
              Exit(True);
        if Length(S.Points) = 1 then
            Result := Hypot(PX - S.Points[0][0], PY - S.Points[0][1]) <= Max(Tol, S.StrokeW);
      end;
    skEllipse:
      begin
        // accept clicks inside the ellipse and near its outline
        if (R - L < 1) or (B - T < 1) then Exit;
        A := (R - L) * 0.5; Bv := (B - T) * 0.5;
        EX := (PX - (L + R) * 0.5) / (A + Pad);
        EY := (PY - (T + B) * 0.5) / (Bv + Pad);
        C := EX * EX + EY * EY;
        Result := (C <= 1.0) or
          (Abs(Sqrt((PX - (L + R) * 0.5) * (PX - (L + R) * 0.5) / (A * A) +
           (PY - (T + B) * 0.5) * (PY - (T + B) * 0.5) / (Bv * Bv)) - 1.0) * Min(A, Bv) <= Pad);
      end;
  else
    Result := (PX >= L - Pad) and (PX <= R + Pad) and
      (PY >= T - Pad) and (PY <= B + Pad);
  end;
end;

function SnapShapeControlCount(S: TSnapShape): Integer;
begin
  if S = nil then Exit(0);
  case S.Kind of
    skArrow, skLine, skMarker: Result := 2;
  else
    Result := 8;
  end;
end;

procedure SnapShapeControlPoint(S: TSnapShape; Txt: TGDITextRenderer; Index: Integer;
  out PX, PY: Double);
var
  L, T, R, B: Double;
begin
  PX := 0; PY := 0;
  if S = nil then Exit;
  case S.Kind of
    skArrow, skLine, skMarker:
      begin
        if Index = 0 then begin PX := S.X1; PY := S.Y1; end
        else begin PX := S.X2; PY := S.Y2; end;
      end;
  else
    begin
      SnapShapeBounds(S, Txt, L, T, R, B);
      case Index mod 8 of
        0: begin PX := L; PY := T; end;
        1: begin PX := (L + R) * 0.5; PY := T; end;
        2: begin PX := R; PY := T; end;
        3: begin PX := R; PY := (T + B) * 0.5; end;
        4: begin PX := R; PY := B; end;
        5: begin PX := (L + R) * 0.5; PY := B; end;
        6: begin PX := L; PY := B; end;
        7: begin PX := L; PY := (T + B) * 0.5; end;
      end;
    end;
  end;
end;

procedure SnapMosaicBlock(Shot: TMRaster; OffsetX, OffsetY, BX, BY, BlockSize: Integer;
  out Col: TDEColor);
var
  X0, Y0, X1, Y1, X, Y, N: Integer;
  L: PCardinal;
  V: Cardinal;
  SR, SG, SB: Int64;
begin
  X0 := OffsetX + BX;
  Y0 := OffsetY + BY;
  X1 := X0 + BlockSize;
  Y1 := Y0 + BlockSize;
  if X0 < 0 then X0 := 0;
  if Y0 < 0 then Y0 := 0;
  if X1 > Shot.Width then X1 := Shot.Width;
  if Y1 > Shot.Height then Y1 := Shot.Height;
  SR := 0; SG := 0; SB := 0; N := 0;
  if (X1 > X0) and (Y1 > Y0) then
    begin
      for Y := Y0 to Y1 - 1 do
        begin
          L := PCardinal(Shot.ScanLine[Y]);
          for X := X0 to X1 - 1 do
            begin
              V := L[X];
              Inc(SR, (V shr 16) and $FF);
              Inc(SG, (V shr 8) and $FF);
              Inc(SB, V and $FF);
              Inc(N);
            end;
        end;
    end;
  if N = 0 then
      Col := DEColor(0, 0, 0, 1)
  else
      Col := DEColor(SR / N / 255, SG / N / 255, SB / N / 255, 1);
end;

function SnapDrawShape(D: TDrawEngine; Shot: TMRaster; OffsetX, OffsetY: Integer;
  DestX, DestY: Double; S: TSnapShape; Txt: TGDITextRenderer): Boolean;
var
  X1, Y1, X2, Y2, W, H, CX, CY, RX, RY, A, Head, Len: Double;
  MX1, MY1, MX2, MY2, BX, BY: Double;
  Col: TDEColor;
  StepSize, N, I, Steps: Integer;
  Poly: TArrayVec2;
  P1, P2, P3: TVec2;
begin
  Result := True;
  if S = nil then Exit;
  case S.Kind of
    skRect:
      begin
        X1 := DestX + S.X1; Y1 := DestY + S.Y1;
        X2 := DestX + S.X2; Y2 := DestY + S.Y2;
        SnapNormalizeRect(X1, Y1, X2, Y2);
        if (X2 - X1 < 1) or (Y2 - Y1 < 1) then Exit;
        D.DrawBox(RectV2(X1, Y1, X2, Y2), DEColor(S.Stroke), Max(1, S.StrokeW));
      end;
    skEllipse:
      begin
        X1 := DestX + S.X1; Y1 := DestY + S.Y1;
        X2 := DestX + S.X2; Y2 := DestY + S.Y2;
        SnapNormalizeRect(X1, Y1, X2, Y2);
        W := X2 - X1; H := Y2 - Y1;
        if (W < 2) or (H < 2) then Exit;
        CX := (X1 + X2) * 0.5; CY := (Y1 + Y2) * 0.5;
        RX := W * 0.5; RY := H * 0.5;
        Steps := EnsureRange(Round((RX + RY) * 0.5), 24, 96);
        SetLength(Poly, Steps + 1);
        for I := 0 to Steps do
          begin
            A := (I / Steps) * Pi * 2;
            Poly[I] := vec2(CX + Cos(A) * RX, CY + Sin(A) * RY);
          end;
        D.DrawPolygon(Poly, DEColor(S.Stroke), Max(1, S.StrokeW));
      end;
    skArrow:
      begin
        X1 := DestX + S.X1; Y1 := DestY + S.Y1;
        X2 := DestX + S.X2; Y2 := DestY + S.Y2;
        Len := Hypot(X2 - X1, Y2 - Y1);
        if Len < 2 then Exit;
        Col := DEColor(S.Stroke);
        Head := Max(10, S.StrokeW * 3.2);
        if Head > Len then Head := Len;
        D.DrawLine(vec2(X1, Y1), vec2(X2, Y2), Col, Max(1, S.StrokeW));
        // arrow head: a filled triangle whose tip is (X2, Y2)
        A := ArcTan2(Y2 - Y1, X2 - X1);
        P1 := vec2(X2, Y2);
        P2 := vec2(X2 - Head * Cos(A - 0.46), Y2 - Head * Sin(A - 0.46));
        P3 := vec2(X2 - Head * Cos(A + 0.46), Y2 - Head * Sin(A + 0.46));
        SetLength(Poly, 3);
        Poly[0] := P1; Poly[1] := P2; Poly[2] := P3;
        D.FillPolygon(Poly, Col);
      end;
    skLine:
      begin
        X1 := DestX + S.X1; Y1 := DestY + S.Y1;
        X2 := DestX + S.X2; Y2 := DestY + S.Y2;
        if Hypot(X2 - X1, Y2 - Y1) < 2 then Exit;
        D.DrawLine(vec2(X1, Y1), vec2(X2, Y2), DEColor(S.Stroke), Max(1, S.StrokeW));
        if S.StrokeW >= 2.0 then
          begin
            D.FillEllipse(RectV2(X1 - S.StrokeW * 0.5, Y1 - S.StrokeW * 0.5,
              X1 + S.StrokeW * 0.5, Y1 + S.StrokeW * 0.5), DEColor(S.Stroke));
            D.FillEllipse(RectV2(X2 - S.StrokeW * 0.5, Y2 - S.StrokeW * 0.5,
              X2 + S.StrokeW * 0.5, Y2 + S.StrokeW * 0.5), DEColor(S.Stroke));
          end;
      end;
    skPen:
      begin
        N := Length(S.Points);
        if N = 0 then Exit;
        Col := DEColor(S.Stroke);
        for I := 1 to N - 1 do
            D.DrawLine(vec2(DestX + S.Points[I - 1][0], DestY + S.Points[I - 1][1]),
              vec2(DestX + S.Points[I][0], DestY + S.Points[I][1]), Col,
              Max(1, S.StrokeW));
        // round joints and caps
        for I := 0 to N - 1 do
            D.FillEllipse(RectV2(DestX + S.Points[I][0] - S.StrokeW * 0.5,
              DestY + S.Points[I][1] - S.StrokeW * 0.5,
              DestX + S.Points[I][0] + S.StrokeW * 0.5,
              DestY + S.Points[I][1] + S.StrokeW * 0.5), Col);
      end;
    skMarker:
      begin
        X1 := DestX + S.X1; Y1 := DestY + S.Y1;
        X2 := DestX + S.X2; Y2 := DestY + S.Y2;
        if Hypot(X2 - X1, Y2 - Y1) < 2 then Exit;
        Col := DEColor(SnapColor(SnapColorR(S.Stroke), SnapColorG(S.Stroke),
          SnapColorB(S.Stroke), 110));
        D.DrawLine(vec2(X1, Y1), vec2(X2, Y2), Col, Max(6, S.StrokeW * 4));
        D.FillEllipse(RectV2(X1 - S.StrokeW * 2, Y1 - S.StrokeW * 2,
          X1 + S.StrokeW * 2, Y1 + S.StrokeW * 2), Col);
        D.FillEllipse(RectV2(X2 - S.StrokeW * 2, Y2 - S.StrokeW * 2,
          X2 + S.StrokeW * 2, Y2 + S.StrokeW * 2), Col);
      end;
    skMosaic:
      begin
        if Shot = nil then Exit;
        MX1 := S.X1; MY1 := S.Y1; MX2 := S.X2; MY2 := S.Y2;
        SnapNormalizeRect(MX1, MY1, MX2, MY2);
        // clip to the selection bounds in selection-local space
        MX1 := EnsureRange(MX1, 0, Shot.Width - OffsetX);
        MY1 := EnsureRange(MY1, 0, Shot.Height - OffsetY);
        MX2 := EnsureRange(MX2, 0, Shot.Width - OffsetX);
        MY2 := EnsureRange(MY2, 0, Shot.Height - OffsetY);
        if (MX2 - MX1 < 2) or (MY2 - MY1 < 2) then Exit;
        StepSize := EnsureRange(Round(S.StrokeW * 3), 8, 32);
        BY := Floor(MY1 / StepSize) * StepSize;
        while BY < MY2 do
          begin
            BX := Floor(MX1 / StepSize) * StepSize;
            while BX < MX2 do
              begin
                SnapMosaicBlock(Shot, OffsetX, OffsetY, Round(BX), Round(BY),
                  StepSize, Col);
                D.FillBox(RectV2(DestX + BX, DestY + BY, DestX + BX + StepSize,
                  DestY + BY + StepSize), Col);
                BX := BX + StepSize;
              end;
            BY := BY + StepSize;
          end;
      end;
    skText:
      begin
        if (Txt = nil) or (S.Text = '') then Exit;
        Txt.Draw(D, S.Text, S.FontPx, DestX + S.X1, DestY + S.Y1,
          DEColor(S.Stroke));
      end;
  end;
end;

procedure SnapDrawShapes(D: TDrawEngine; Shot: TMRaster; OffsetX, OffsetY: Integer;
  DestX, DestY: Double; const Shapes: TSnapShapeArray; Count: Integer;
  Txt: TGDITextRenderer);
var
  I: Integer;
begin
  if Count < 0 then Count := Length(Shapes);
  for I := 0 to Count - 1 do
      SnapDrawShape(D, Shot, OffsetX, OffsetY, DestX, DestY, Shapes[I], Txt);
end;

function SnapFlatten(Shot: TMRaster; const SelX, SelY, SelW, SelH: Integer;
  const Shapes: TSnapShapeArray; Count: Integer; Txt: TGDITextRenderer): TMRaster;
var
  Y, X, SX: Integer;
  DE: TDrawEngine_Raster;
  D: TDrawEngine;
  Src, Dst: PCardinal;
begin
  Result := nil;
  if (Shot = nil) or (SelW <= 0) or (SelH <= 0) then Exit;
  Result := TMRaster.Create;
  Result.SetSize(SelW, SelH, SnapColor(0, 0, 0, 255));
  for Y := 0 to SelH - 1 do
    begin
      if (SelY + Y < 0) or (SelY + Y >= Shot.Height) then Continue;
      Src := PCardinal(Shot.ScanLine[SelY + Y]);
      Dst := PCardinal(Result.ScanLine[Y]);
      for X := 0 to SelW - 1 do
        begin
          SX := SelX + X;
          if (SX >= 0) and (SX < Shot.Width) then
              Dst[X] := Src[SX] or $FF000000;
        end;
    end;
  if (Shapes <> nil) and (Count <> 0) then
    begin
      DE := TDrawEngine_Raster.Create;
      try
        DE.SetWorkMemory(Result);
        D := DE.Engine;
        D.SetSize(SelW, SelH);
        D.SetDrawBounds(SelW, SelH);
        SnapDrawShapes(D, Shot, SelX, SelY, 0, 0, Shapes, Count, Txt);
        D.Flush;
      finally
        DE.Free;
      end;
    end;
end;

end.