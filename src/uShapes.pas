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
function ShapeOutline(K: TObjKind; W, H: Double): TPoly;
function ShapePoly(K: TObjKind; W, H: Double): TPoly;       { corners, in a box from (0, 0) to (W, H) }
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

function ShapeOutline(K: TObjKind; W, H: Double): TPoly;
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
        rad := Min(W, H) * 0.16667;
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
    Result := ShapePoly(K, W, H);
  end;
end;

function ShapePoly(K: TObjKind; W, H: Double): TPoly;
var
  n: Integer;
  procedure P(X, Y: Double);
  begin
    Result[n].X := X * W;
    Result[n].Y := Y * H;
    Inc(n);
  end;
var
  i, c: Integer;
  ss, hx, ax, ay, a, r, minX, maxX, minY, maxY: Double;
  sx, sy: array[0..9] of Double;
begin
  n := 0;
  case K of
    okTriangle:
      begin
        SetLength(Result, 3);
        P(0.5, 0); P(1, 1); P(0, 1);
      end;
    okDiamond:
      begin
        SetLength(Result, 4);
        P(0.5, 0); P(1, 0.5); P(0.5, 1); P(0, 0.5);
      end;
    okRightArrow:
      begin
        { the head is half as long as the short side of the box, the shaft half as thick as the box }
        ss := Min(W, H);
        if W > 0 then hx := 1 - 0.5 * ss / W else hx := 0.5;
        if hx < 0 then hx := 0;
        SetLength(Result, 7);
        P(0, 0.25); P(hx, 0.25); P(hx, 0); P(1, 0.5); P(hx, 1); P(hx, 0.75); P(0, 0.75);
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
        ss := Min(W, H) * 0.25;      { PowerPoint "plus": each arm is inset by a quarter of the short side }
        if W > 0 then ax := ss / W else ax := 0.3;
        if H > 0 then ay := ss / H else ay := 0.3;
        SetLength(Result, 12);
        P(ax, 0); P(1 - ax, 0); P(1 - ax, ay); P(1, ay); P(1, 1 - ay); P(1 - ax, 1 - ay);
        P(1 - ax, 1); P(ax, 1); P(ax, 1 - ay); P(0, 1 - ay); P(0, ay); P(ax, ay);
      end;
    okLeftArrow:
      begin
        ss := Min(W, H);
        if W > 0 then hx := 0.5 * ss / W else hx := 0.5;
        if hx > 1 then hx := 1;
        SetLength(Result, 7);
        P(1, 0.25); P(hx, 0.25); P(hx, 0); P(0, 0.5); P(hx, 1); P(hx, 0.75); P(1, 0.75);
      end;
    okUpArrow:
      begin
        ss := Min(W, H);
        if H > 0 then hx := 0.5 * ss / H else hx := 0.5;
        if hx > 1 then hx := 1;
        SetLength(Result, 7);
        P(0.25, 1); P(0.25, hx); P(0, hx); P(0.5, 0); P(1, hx); P(0.75, hx); P(0.75, 1);
      end;
    okDownArrow:
      begin
        ss := Min(W, H);
        if H > 0 then hx := 1 - 0.5 * ss / H else hx := 0.5;
        if hx < 0 then hx := 0;
        SetLength(Result, 7);
        P(0.25, 0); P(0.75, 0); P(0.75, hx); P(1, hx); P(0.5, 1); P(0, hx); P(0.25, hx);
      end;
    okLeftRightArrow:
      begin
        ss := Min(W, H);
        if W > 0 then hx := 0.5 * ss / W else hx := 0.25;
        if hx > 0.5 then hx := 0.5;
        SetLength(Result, 10);
        P(0, 0.5); P(hx, 0); P(hx, 0.25); P(1 - hx, 0.25); P(1 - hx, 0); P(1, 0.5); P(1 - hx, 1); P(1 - hx, 0.75); P(hx, 0.75); P(hx, 1);
      end;
    okPentagon:
      begin
        SetLength(Result, 5);
        P(0.5, 0); P(1, 0.3819); P(0.809, 1); P(0.191, 1); P(0, 0.3819);
      end;
    okHexagon:
      begin
        ss := Min(W, H) * 0.25;
        if W > 0 then ax := ss / W else ax := 0.25;
        SetLength(Result, 6);
        P(0, 0.5); P(ax, 0); P(1 - ax, 0); P(1, 0.5); P(1 - ax, 1); P(ax, 1);
      end;
    okOctagon:
      begin
        ss := Min(W, H) * 0.29289;
        if W > 0 then ax := ss / W else ax := 0.29;
        if H > 0 then ay := ss / H else ay := 0.29;
        SetLength(Result, 8);
        P(0, ay); P(ax, 0); P(1 - ax, 0); P(1, ay); P(1, 1 - ay); P(1 - ax, 1); P(ax, 1); P(0, 1 - ay);
      end;
    okChevron:
      begin
        ss := Min(W, H) * 0.5;
        if W > 0 then ax := ss / W else ax := 0.5;
        SetLength(Result, 6);
        P(0, 0); P(1 - ax, 0); P(1, 0.5); P(1 - ax, 1); P(0, 1); P(ax, 0.5);
      end;
    okHomePlate:
      begin
        ss := Min(W, H) * 0.5;
        if W > 0 then ax := ss / W else ax := 0.5;
        SetLength(Result, 5);
        P(0, 0); P(1 - ax, 0); P(1, 0.5); P(1 - ax, 1); P(0, 1);
      end;
    okParallelogram:
      begin
        ss := Min(W, H) * 0.25;
        if W > 0 then ax := ss / W else ax := 0.25;
        SetLength(Result, 4);
        P(0, 1); P(ax, 0); P(1, 0); P(1 - ax, 1);
      end;
    okTrapezoid:
      begin
        ss := Min(W, H) * 0.25;
        if W > 0 then ax := ss / W else ax := 0.25;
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
        if K = okStar4 then begin c := 4; r := 0.25; end else begin c := 6; r := 0.577; end;
        SetLength(Result, 2 * c);
        for i := 0 to 2 * c - 1 do
        begin
          a := -Pi / 2 + i * Pi / c;
          if Odd(i) then ss := r else ss := 1;
          P(0.5 + 0.5 * ss * Cos(a), 0.5 + 0.5 * ss * Sin(a));
        end;
      end;
    okCallout:
      begin
        { a rectangle with a pointer below it (PowerPoint's default one): the tip is outside the box }
        SetLength(Result, 7);
        P(0, 0); P(1, 0); P(1, 1); P(5 / 12, 1); P(0.2917, 1.125); P(2 / 12, 1); P(0, 1);
      end;
  else
    SetLength(Result, 0);
  end;
end;

end.
