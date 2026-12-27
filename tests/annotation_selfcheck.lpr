program annotation_selfcheck;

{
  Z-Snap annotation geometry self-check:
  - shape bounds for every kind
  - hit testing for arrows, lines, ellipses, pen strokes
  - control-point layout for endpoints vs 8-handle bounding boxes
  - flatten rendering of the new straight line shape
}

{$mode objfpc}{$H+}

uses
  SysUtils, Math,
  Z.Core, Z.Geometry2D, Z.MemoryRaster,
  Z.Snap.Types, Z.Snap.Annotate;

var
  Fails: Integer = 0;

procedure Check(Cond: Boolean; const Name: string);
begin
  if Cond then
    WriteLn('PASS ', Name)
  else
    begin
      WriteLn('FAIL ', Name);
      Inc(Fails);
    end;
end;

procedure CheckNear(A, B, Tol: Double; const Name: string);
begin
  Check(Abs(A - B) <= Tol, Format('%s (got %.2f, want %.2f)', [Name, A, B]));
end;

function MakeShot: TMRaster;
var
  X, Y: Integer;
  Line: PCardinal;
begin
  Result := TMRaster.Create;
  Result.SetSize(120, 80, SnapColor(255, 255, 255, 255));
  for Y := 0 to 79 do
    begin
      Line := PCardinal(Result.ScanLine[Y]);
      for X := 0 to 119 do
          Line[X] := SnapColor(255, 255, 255, 255);
    end;
end;

var
  S: TSnapShape;
  L, T, R, B, PX, PY: Double;
  Shot, OutR: TMRaster;
  Arr: TSnapShapeArray;
  P: Cardinal;
  I, Changed: Integer;
begin
  // rectangle bounds are normalized
  S := TSnapShape.Create(skRect);
  S.X1 := 90; S.Y1 := 70; S.X2 := 10; S.Y2 := 20;
  SnapShapeBounds(S, nil, L, T, R, B);
  CheckNear(L, 10, 0.01, 'rect L');
  CheckNear(T, 20, 0.01, 'rect T');
  CheckNear(R, 90, 0.01, 'rect R');
  CheckNear(B, 70, 0.01, 'rect B');
  Check(SnapShapeControlCount(S) = 8, 'rect 8 handles');
  SnapShapeControlPoint(S, nil, 4, PX, PY);
  CheckNear(PX, 90, 0.01, 'rect handle 4 X');
  CheckNear(PY, 70, 0.01, 'rect handle 4 Y');
  Check(SnapShapeHit(S, nil, 50, 50, 5), 'rect hit inside');
  Check(not SnapShapeHit(S, nil, 5, 5, 5), 'rect miss outside');
  S.Free;

  // arrow endpoints and hit testing
  S := TSnapShape.Create(skArrow);
  S.X1 := 10; S.Y1 := 10; S.X2 := 100; S.Y2 := 60; S.StrokeW := 4;
  Check(SnapShapeControlCount(S) = 2, 'arrow 2 endpoint handles');
  SnapShapeControlPoint(S, nil, 0, PX, PY);
  CheckNear(PX, 10, 0.01, 'arrow P1 X');
  CheckNear(PY, 10, 0.01, 'arrow P1 Y');
  SnapShapeControlPoint(S, nil, 1, PX, PY);
  CheckNear(PX, 100, 0.01, 'arrow P2 X');
  CheckNear(PY, 60, 0.01, 'arrow P2 Y');
  Check(SnapShapeHit(S, nil, 55, 35, 5), 'arrow hit on shaft');
  Check(not SnapShapeHit(S, nil, 10, 60, 5), 'arrow miss');
  S.Free;

  // straight line
  S := TSnapShape.Create(skLine);
  S.X1 := 20; S.Y1 := 60; S.X2 := 20; S.Y2 := 10; S.StrokeW := 4;
  SnapShapeBounds(S, nil, L, T, R, B);
  CheckNear(L, 20, 0.01, 'line L');
  CheckNear(T, 10, 0.01, 'line T');
  CheckNear(R, 20, 0.01, 'line R');
  CheckNear(B, 60, 0.01, 'line B');
  Check(SnapShapeHit(S, nil, 22, 30, 5), 'line hit vertical');
  S.Free;

  // ellipse hit inside and outside corners
  S := TSnapShape.Create(skEllipse);
  S.X1 := 10; S.Y1 := 10; S.X2 := 110; S.Y2 := 70; S.StrokeW := 4;
  Check(SnapShapeHit(S, nil, 60, 40, 5), 'ellipse hit center');
  Check(not SnapShapeHit(S, nil, 12, 12, 5), 'ellipse miss corner');
  S.Free;

  // pen polyline bounds/hit
  S := TSnapShape.Create(skPen);
  S.AddPoint(10, 10);
  S.AddPoint(40, 10);
  S.AddPoint(40, 50);
  S.StrokeW := 4;
  SnapShapeBounds(S, nil, L, T, R, B);
  CheckNear(R, 40, 0.01, 'pen R');
  CheckNear(B, 50, 0.01, 'pen B');
  Check(SnapShapeHit(S, nil, 25, 12, 5), 'pen hit horizontal');
  Check(SnapShapeHit(S, nil, 42, 30, 5), 'pen hit vertical');
  Check(not SnapShapeHit(S, nil, 10, 50, 5), 'pen miss');
  S.Free;

  // flatten renders a line with the stroke colour
  Shot := MakeShot;
  S := TSnapShape.Create(skLine);
  S.X1 := 10; S.Y1 := 10; S.X2 := 110; S.Y2 := 70;
  S.Stroke := SnapColor(229, 48, 77, 255);
  S.StrokeW := 5;
  SetLength(Arr, 1);
  Arr[0] := S;
  OutR := SnapFlatten(Shot, 0, 0, 120, 80, Arr, 1, nil);
  Changed := 0;
  for I := 0 to 79 do
    begin
      P := PCardinal(OutR.ScanLine[I])[60];
      if P <> SnapColor(255, 255, 255, 255) then Inc(Changed);
    end;
  Check(OutR <> nil, 'flatten line created raster');
  Check(Changed > 0, 'flatten line painted pixels');
  OutR.Free;
  S.Free;
  SetLength(Arr, 0);
  Shot.Free;

  if Fails = 0 then
    begin
      WriteLn('ANNOTATION_SELFCHECK OK');
      Halt(0);
    end
  else
    begin
      WriteLn('ANNOTATION_SELFCHECK FAILED: ', Fails);
      Halt(1);
    end;
end.