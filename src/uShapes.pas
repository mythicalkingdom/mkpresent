unit uShapes;
{$mode objfpc}{$H+}
{ The shapes that are drawn as one closed polygon (triangle, diamond, block arrow, star, cross): the corners in a box of W x H, and
  the names the formats use for them. }

interface

uses SysUtils, Math, uSlide;

type
  TPolyPt = record
    X, Y: Double;
  end;
  TPoly = array of TPolyPt;

function IsPolyKind(K: TObjKind): Boolean;
{ the outline of any closed shape (a rectangle, an ellipse and a rounded rectangle too) as corners, in a box from (0, 0) to (W, H) }
function ShapeOutline(K: TObjKind; W, H: Double; A1: Integer = NoAdj; A2: Integer = NoAdj): TPoly;
function ShapePoly(K: TObjKind; W, H: Double; A1: Integer = NoAdj; A2: Integer = NoAdj): TPoly;       { corners, in a box from (0, 0) to (W, H) }
{ the radius of a rounded rectangle's corners }
function ShapeRadius(W, H: Double; A1: Integer = NoAdj): Double;
{ adjust handles: how many a shape has (0 .. 2), the default value, where handle I is in the box, and the value that puts it at a point }
function ShapeAdjCount(K: TObjKind): Integer;
function ShapeAdjDefault(K: TObjKind; I: Integer): Integer;
function ShapeAdjHandle(K: TObjKind; W, H: Double; A1, A2, I: Integer; out X, Y: Double): Boolean;
function ShapeAdjFromPoint(K: TObjKind; W, H: Double; A1, A2, I: Integer; X, Y: Double): Integer;
{ the PowerPoint names of the adjust values of a shape ('adj' or 'adj1', 'adj2') }
function ShapeAdjName(K: TObjKind; I: Integer): string;
function ShapeLabel(K: TObjKind): string;                   { for the shape chooser }
function ShapeName(K: TObjKind): string;                    { the name in ODP (mkp:shape) }
function ShapeKindOfName(const N: string; out K: TObjKind): Boolean;
function ShapePrst(K: TObjKind): string;                    { PowerPoint's preset name }
function ShapeKindOfPrst(const N: string; out K: TObjKind): Boolean;
function ShapeOdpType(K: TObjKind): string;                 { draw:type, for LibreOffice }
function ShapeKindOfOdpType(const N: string; out K: TObjKind): Boolean;

implementation

const
  Kinds: array[0..19] of TObjKind = (okTriangle, okDiamond, okRightArrow, okStar, okCross,
    okLeftArrow, okUpArrow, okDownArrow, okLeftRightArrow, okPentagon, okHexagon, okOctagon, okChevron, okHomePlate, okParallelogram, okTrapezoid, okRightTriangle, okStar4, okStar6, okCallout);
  Names: array[0..19] of string = ('triangle', 'diamond', 'rightarrow', 'star', 'cross',
    'leftarrow', 'uparrow', 'downarrow', 'leftrightarrow', 'pentagon', 'hexagon', 'octagon', 'chevron', 'homeplate', 'parallelogram', 'trapezoid', 'rtriangle', 'star4', 'star6', 'callout');
  Prsts: array[0..19] of string = ('triangle', 'diamond', 'rightArrow', 'star5', 'plus',
    'leftArrow', 'upArrow', 'downArrow', 'leftRightArrow', 'pentagon', 'hexagon', 'octagon', 'chevron', 'homePlate', 'parallelogram', 'trapezoid', 'rtTriangle', 'star4', 'star6', 'wedgeRectCallout');
  Labels: array[0..19] of string = ('Triangle', 'Diamond', 'Block Arrow', 'Star', 'Cross',
    'Left Arrow', 'Up Arrow', 'Down Arrow', 'Left-Right Arrow', 'Pentagon', 'Hexagon', 'Octagon', 'Chevron', 'Pentagon Arrow', 'Parallelogram', 'Trapezoid', 'Right Triangle', '4-Point Star', '6-Point Star', 'Callout');
  Types: array[0..19] of string = ('isosceles-triangle', 'diamond', 'right-arrow', 'star5', 'cross',
    'left-arrow', 'up-arrow', 'down-arrow', 'left-right-arrow', 'pentagon', 'hexagon', 'octagon', 'chevron', 'pentagon-right', 'parallelogram', 'trapezoid', 'right-triangle', 'star4', 'star6', 'rectangular-callout');

function Idx(K: TObjKind): Integer;
begin
  for Result := 0 to High(Kinds) do if Kinds[Result] = K then Exit;
  Result := -1;
end;

function Find(const A: array of string; const N: string; out K: TObjKind): Boolean;
var
  i: Integer;
begin
  for i := 0 to High(A) do
    if A[i] = N then begin K := Kinds[i]; Exit(True); end;
  Result := False;
end;

function IsPolyKind(K: TObjKind): Boolean;
begin
  Result := Idx(K) >= 0;
end;

function ShapeLabel(K: TObjKind): string;
begin
  Result := Labels[Idx(K)];
end;

function ShapeName(K: TObjKind): string;
begin
  Result := Names[Idx(K)];
end;

function ShapePrst(K: TObjKind): string;
begin
  Result := Prsts[Idx(K)];
end;

function ShapeOdpType(K: TObjKind): string;
begin
  Result := Types[Idx(K)];
end;

function ShapeKindOfName(const N: string; out K: TObjKind): Boolean;
begin
  Result := Find(Names, N, K);
end;

function ShapeKindOfPrst(const N: string; out K: TObjKind): Boolean;
begin
  Result := Find(Prsts, N, K);
end;

function ShapeKindOfOdpType(const N: string; out K: TObjKind): Boolean;
begin
  Result := Find(Types, N, K);
end;

function ShapeOutline(K: TObjKind; W, H: Double; A1: Integer; A2: Integer): TPoly;
const
  Steps = 10;
var
  i, c, n: Integer;
  rad, a, cx, cy: Double;
begin
  case K of
    okEllipse:
      begin
        SetLength(Result, 72);
        for i := 0 to 71 do
        begin
          Result[i].X := W / 2 + W / 2 * Cos(i * Pi / 36);
          Result[i].Y := H / 2 + H / 2 * Sin(i * Pi / 36);
        end;
      end;
    okRoundRect:
      begin
        rad := ShapeRadius(W, H, A1);
        SetLength(Result, 4 * (Steps + 1));
        n := 0;
        for c := 0 to 3 do
        begin
          case c of
            0: begin cx := W - rad; cy := rad; end;
            1: begin cx := W - rad; cy := H - rad; end;
            2: begin cx := rad; cy := H - rad; end;
          else begin cx := rad; cy := rad; end;
          end;
          for i := 0 to Steps do
          begin
            a := (c * 90 - 90 + i * 90 / Steps) * Pi / 180;
            Result[n].X := cx + rad * Cos(a);
            Result[n].Y := cy + rad * Sin(a);
            Inc(n);
          end;
        end;
      end;
    okRect:
      begin
        SetLength(Result, 4);
        Result[0].X := 0; Result[0].Y := 0;
        Result[1].X := W; Result[1].Y := 0;
        Result[2].X := W; Result[2].Y := H;
        Result[3].X := 0; Result[3].Y := H;
      end;
  else
    Result := ShapePoly(K, W, H, A1, A2);
  end;
end;

function DefaultOf(K: TObjKind; I: Integer): Integer;
begin
  case K of
    okRoundRect: Result := 16667;
    okTriangle, okRightArrow, okLeftArrow, okUpArrow, okDownArrow, okLeftRightArrow, okChevron, okHomePlate: Result := 50000;
    okParallelogram, okTrapezoid, okHexagon, okCross: Result := 25000;
    okOctagon: Result := 29289;
    okStar4: Result := 12500;
    okStar6: Result := 28868;
    okCallout: if I = 0 then Result := -20833 else Result := 62500;
  else
    Result := 0;
  end;
  { the arrows' second value is the head length, the first the thickness of the shaft: both 50000 }
end;

function ShapeAdjDefault(K: TObjKind; I: Integer): Integer;
begin
  Result := DefaultOf(K, I);
end;

function ShapeAdjCount(K: TObjKind): Integer;
begin
  case K of
    okRoundRect, okTriangle, okChevron, okHomePlate, okParallelogram, okTrapezoid, okHexagon, okOctagon, okStar4, okStar6, okCross: Result := 1;
    okRightArrow, okLeftArrow, okUpArrow, okDownArrow, okLeftRightArrow, okCallout: Result := 2;
  else
    Result := 0;
  end;
end;

function ShapeAdjName(K: TObjKind; I: Integer): string;
begin
  if ShapeAdjCount(K) = 1 then Result := 'adj' else Result := 'adj' + IntToStr(I + 1);
end;

{ the value in use: the one given, else the default; kept in its range }
function Res(K: TObjKind; I: Integer; W, H: Double; A1, A2: Integer): Double;
var
  v: Integer;
  ss, hi, lo: Double;
begin
  if I = 0 then v := A1 else v := A2;
  if v = NoAdj then v := DefaultOf(K, I);
  ss := Min(W, H);
  if ss <= 0 then ss := 1;
  lo := 0;
  hi := 100000;
  case K of
    okRoundRect, okOctagon, okStar4, okStar6, okCross: hi := 50000;
    okRightArrow, okLeftArrow: if I = 1 then hi := 100000 * W / ss;
    okUpArrow, okDownArrow: if I = 1 then hi := 100000 * H / ss;
    okLeftRightArrow: if I = 1 then hi := 50000 * W / ss;
    okChevron, okHomePlate, okParallelogram: hi := 100000 * W / ss;
    okTrapezoid, okHexagon: hi := 50000 * W / ss;
    okCallout: begin lo := -200000; hi := 300000; end;
  end;
  Result := Max(lo, Min(hi, v));
end;

function ShapeRadius(W, H: Double; A1: Integer): Double;
begin
  Result := Min(W, H) * Res(okRoundRect, 0, W, H, A1, NoAdj) / 100000;
end;

function ShapePoly(K: TObjKind; W, H: Double; A1: Integer; A2: Integer): TPoly;
var
  n: Integer;
  procedure P(X, Y: Double);
  begin
    Result[n].X := X * W;
    Result[n].Y := Y * H;
    Inc(n);
  end;
  function V(I: Integer): Double;
  begin
    Result := Res(K, I, W, H, A1, A2);
  end;
var
  i, c: Integer;
  ss, hx, ax, ay, a, r, t, minX, maxX, minY, maxY, tx, ty, dq, x1, x2, y1, y2: Double;
  sx, sy: array[0..9] of Double;
begin
  n := 0;
  ss := Min(W, H);
  if W <= 0 then W := 0.0001;
  if H <= 0 then H := 0.0001;
  case K of
    okTriangle:
      begin
        SetLength(Result, 3);
        P(V(0) / 100000, 0); P(1, 1); P(0, 1);
      end;
    okDiamond:
      begin
        SetLength(Result, 4);
        P(0.5, 0); P(1, 0.5); P(0.5, 1); P(0, 0.5);
      end;
    okRightArrow:
      begin
        t := V(0) / 200000;
        hx := Max(0, 1 - ss * V(1) / 100000 / W);
        SetLength(Result, 7);
        P(0, 0.5 - t); P(hx, 0.5 - t); P(hx, 0); P(1, 0.5); P(hx, 1); P(hx, 0.5 + t); P(0, 0.5 + t);
      end;
    okLeftArrow:
      begin
        t := V(0) / 200000;
        hx := Min(1, ss * V(1) / 100000 / W);
        SetLength(Result, 7);
        P(1, 0.5 - t); P(hx, 0.5 - t); P(hx, 0); P(0, 0.5); P(hx, 1); P(hx, 0.5 + t); P(1, 0.5 + t);
      end;
    okUpArrow:
      begin
        t := V(0) / 200000;
        hx := Min(1, ss * V(1) / 100000 / H);
        SetLength(Result, 7);
        P(0.5 - t, 1); P(0.5 - t, hx); P(0, hx); P(0.5, 0); P(1, hx); P(0.5 + t, hx); P(0.5 + t, 1);
      end;
    okDownArrow:
      begin
        t := V(0) / 200000;
        hx := Max(0, 1 - ss * V(1) / 100000 / H);
        SetLength(Result, 7);
        P(0.5 - t, 0); P(0.5 + t, 0); P(0.5 + t, hx); P(1, hx); P(0.5, 1); P(0, hx); P(0.5 - t, hx);
      end;
    okLeftRightArrow:
      begin
        t := V(0) / 200000;
        hx := Min(0.5, ss * V(1) / 100000 / W);
        SetLength(Result, 10);
        P(0, 0.5); P(hx, 0); P(hx, 0.5 - t); P(1 - hx, 0.5 - t); P(1 - hx, 0); P(1, 0.5); P(1 - hx, 1); P(1 - hx, 0.5 + t); P(hx, 0.5 + t); P(hx, 1);
      end;
    okStar:
      begin
        { a regular five-pointed star that fills the box }
        minX := 1e9; maxX := -1e9; minY := 1e9; maxY := -1e9;
        for i := 0 to 9 do
        begin
          a := -Pi / 2 + i * Pi / 5;
          if Odd(i) then r := 0.382 else r := 1;
          sx[i] := r * Cos(a);
          sy[i] := r * Sin(a);
          minX := Min(minX, sx[i]); maxX := Max(maxX, sx[i]);
          minY := Min(minY, sy[i]); maxY := Max(maxY, sy[i]);
        end;
        SetLength(Result, 10);
        for i := 0 to 9 do P((sx[i] - minX) / (maxX - minX), (sy[i] - minY) / (maxY - minY));
      end;
    okCross:
      begin
        { PowerPoint "plus": each arm is inset by a part of the short side }
        ax := ss * V(0) / 100000 / W;
        ay := ss * V(0) / 100000 / H;
        SetLength(Result, 12);
        P(ax, 0); P(1 - ax, 0); P(1 - ax, ay); P(1, ay); P(1, 1 - ay); P(1 - ax, 1 - ay);
        P(1 - ax, 1); P(ax, 1); P(ax, 1 - ay); P(0, 1 - ay); P(0, ay); P(ax, ay);
      end;
    okPentagon:
      begin
        SetLength(Result, 5);
        P(0.5, 0); P(1, 0.3819); P(0.809, 1); P(0.191, 1); P(0, 0.3819);
      end;
    okHexagon:
      begin
        ax := ss * V(0) / 100000 / W;
        SetLength(Result, 6);
        P(0, 0.5); P(ax, 0); P(1 - ax, 0); P(1, 0.5); P(1 - ax, 1); P(ax, 1);
      end;
    okOctagon:
      begin
        ax := ss * V(0) / 100000 / W;
        ay := ss * V(0) / 100000 / H;
        SetLength(Result, 8);
        P(0, ay); P(ax, 0); P(1 - ax, 0); P(1, ay); P(1, 1 - ay); P(1 - ax, 1); P(ax, 1); P(0, 1 - ay);
      end;
    okChevron:
      begin
        ax := ss * V(0) / 100000 / W;
        SetLength(Result, 6);
        P(0, 0); P(1 - ax, 0); P(1, 0.5); P(1 - ax, 1); P(0, 1); P(ax, 0.5);
      end;
    okHomePlate:
      begin
        ax := ss * V(0) / 100000 / W;
        SetLength(Result, 5);
        P(0, 0); P(1 - ax, 0); P(1, 0.5); P(1 - ax, 1); P(0, 1);
      end;
    okParallelogram:
      begin
        ax := ss * V(0) / 100000 / W;
        SetLength(Result, 4);
        P(0, 1); P(ax, 0); P(1, 0); P(1 - ax, 1);
      end;
    okTrapezoid:
      begin
        ax := ss * V(0) / 100000 / W;
        SetLength(Result, 4);
        P(0, 1); P(ax, 0); P(1 - ax, 0); P(1, 1);
      end;
    okRightTriangle:
      begin
        SetLength(Result, 3);
        P(0, 1); P(0, 0); P(1, 1);
      end;
    okStar4, okStar6:
      begin
        { a star that fills the box: outer points on the ellipse, inner ones at a fraction of it }
        if K = okStar4 then c := 4 else c := 6;
        r := V(0) / 50000;
        SetLength(Result, 2 * c);
        for i := 0 to 2 * c - 1 do
        begin
          a := -Pi / 2 + i * Pi / c;
          if Odd(i) then t := r else t := 1;
          P(0.5 + 0.5 * t * Cos(a), 0.5 + 0.5 * t * Sin(a));
        end;
      end;
    okCallout:
      begin
        { a rectangle with a pointer; the base of the pointer is on the side the tip is nearest to }
        tx := 0.5 + V(0) / 100000;
        ty := 0.5 + V(1) / 100000;
        dq := (tx - 0.5) * H / W;
        if Abs(ty - 0.5) > Abs(dq) then
        begin
          if tx > 0.5 then begin x1 := 7 / 12; x2 := 10 / 12; end else begin x1 := 2 / 12; x2 := 5 / 12; end;
          SetLength(Result, 7);
          if ty > 0.5 then begin P(0, 0); P(1, 0); P(1, 1); P(x2, 1); P(tx, ty); P(x1, 1); P(0, 1); end
          else begin P(0, 0); P(x1, 0); P(tx, ty); P(x2, 0); P(1, 0); P(1, 1); P(0, 1); end;
        end
        else
        begin
          if ty > 0.5 then begin y1 := 7 / 12; y2 := 10 / 12; end else begin y1 := 2 / 12; y2 := 5 / 12; end;
          SetLength(Result, 7);
          if tx > 0.5 then begin P(0, 0); P(1, 0); P(1, y1); P(tx, ty); P(1, y2); P(1, 1); P(0, 1); end
          else begin P(0, 0); P(1, 0); P(1, 1); P(0, 1); P(0, y2); P(tx, ty); P(0, y1); end;
        end;
      end;
  else
    SetLength(Result, 0);
  end;
end;

function ShapeAdjHandle(K: TObjKind; W, H: Double; A1, A2, I: Integer; out X, Y: Double): Boolean;
var
  ss, t, hl, v0, v1: Double;
begin
  Result := (I >= 0) and (I < ShapeAdjCount(K));
  X := 0; Y := 0;
  if not Result then Exit;
  ss := Min(W, H);
  v0 := Res(K, 0, W, H, A1, A2);
  v1 := Res(K, 1, W, H, A1, A2);
  t := v0 / 200000;
  hl := ss * v1 / 100000;
  case K of
    okRoundRect: begin X := ss * v0 / 100000; Y := 0; end;
    okTriangle: begin X := W * v0 / 100000; Y := 0; end;
    okRightArrow: if I = 0 then begin X := W - hl; Y := H * (0.5 - t); end else begin X := W - hl; Y := 0; end;
    okLeftArrow, okLeftRightArrow: if I = 0 then begin X := hl; Y := H * (0.5 - t); end else begin X := hl; Y := 0; end;
    okUpArrow: if I = 0 then begin X := W * (0.5 - t); Y := hl; end else begin X := 0; Y := hl; end;
    okDownArrow: if I = 0 then begin X := W * (0.5 - t); Y := H - hl; end else begin X := 0; Y := H - hl; end;
    okChevron, okHomePlate: begin X := W - ss * v0 / 100000; Y := 0; end;
    okParallelogram, okTrapezoid, okHexagon, okOctagon, okCross: begin X := ss * v0 / 100000; Y := 0; end;
    okStar4, okStar6: begin X := W / 2; Y := H / 2 * (1 - v0 / 50000); end;
    okCallout: begin X := W * (0.5 + v0 / 100000); Y := H * (0.5 + v1 / 100000); end;
  end;
end;

function ClampAdj(K: TObjKind; I: Integer; W, H: Double; V: Integer): Integer;
begin
  if I = 0 then Result := Round(Res(K, 0, W, H, V, NoAdj)) else Result := Round(Res(K, 1, W, H, NoAdj, V));
end;

function ShapeAdjFromPoint(K: TObjKind; W, H: Double; A1, A2, I: Integer; X, Y: Double): Integer;
var
  ss, v: Double;
begin
  ss := Min(W, H);
  if ss <= 0 then ss := 1;
  if W <= 0 then W := 1;
  if H <= 0 then H := 1;
  v := 0;
  case K of
    okRoundRect, okParallelogram, okTrapezoid, okHexagon, okOctagon, okCross: v := X / ss * 100000;
    okTriangle: v := X / W * 100000;
    okRightArrow:
      if I = 0 then v := (H / 2 - Y) * 2 / H * 100000 else v := (W - X) / ss * 100000;
    okLeftArrow, okLeftRightArrow:
      if I = 0 then v := (H / 2 - Y) * 2 / H * 100000 else v := X / ss * 100000;
    okUpArrow:
      if I = 0 then v := (W / 2 - X) * 2 / W * 100000 else v := Y / ss * 100000;
    okDownArrow:
      if I = 0 then v := (W / 2 - X) * 2 / W * 100000 else v := (H - Y) / ss * 100000;
    okChevron, okHomePlate: v := (W - X) / ss * 100000;
    okStar4, okStar6: v := (H / 2 - Y) / (H / 2) * 50000;
    okCallout:
      if I = 0 then v := (X / W - 0.5) * 100000 else v := (Y / H - 0.5) * 100000;
  end;
  { kept in the range of the value: put it into the shape's own limits by asking for it back }
  Result := ClampAdj(K, I, W, H, Round(v));
end;

end.
