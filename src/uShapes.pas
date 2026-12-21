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
function ShapePoly(K: TObjKind; W, H: Double): TPoly;       { corners, in a box from (0, 0) to (W, H) }
function ShapeName(K: TObjKind): string;                    { the name in ODP (mkp:shape) }
function ShapeKindOfName(const N: string; out K: TObjKind): Boolean;
function ShapePrst(K: TObjKind): string;                    { PowerPoint's preset name }
function ShapeKindOfPrst(const N: string; out K: TObjKind): Boolean;
function ShapeOdpType(K: TObjKind): string;                 { draw:type, for LibreOffice }
function ShapeKindOfOdpType(const N: string; out K: TObjKind): Boolean;

implementation

const
  Kinds: array[0..4] of TObjKind = (okTriangle, okDiamond, okRightArrow, okStar, okCross);
  Names: array[0..4] of string = ('triangle', 'diamond', 'rightarrow', 'star', 'cross');
  Prsts: array[0..4] of string = ('triangle', 'diamond', 'rightArrow', 'star5', 'plus');
  Types: array[0..4] of string = ('isosceles-triangle', 'diamond', 'right-arrow', 'star5', 'cross');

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
  i: Integer;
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
  else
    SetLength(Result, 0);
  end;
end;

end.
