unit uRotate;
{$mode objfpc}{$H+}
{ Rotation of shapes and pictures: the box of an object (Geom) stays as it was drawn, Rotation turns it around its centre, in
  degrees, clockwise. Lines and arrows have their two ends instead; placeholders, tables and media are not rotated (a text box is). }

interface

uses SysUtils, Math, uSlide;

function Rotatable(O: TSlideObject): Boolean;
{ the point (X, Y) turned by Deg clockwise around (Cx, Cy) }
procedure RotatePoint(Cx, Cy, Deg, X, Y: Double; out RX, RY: Double);
{ the box that holds the rotated box }
function RotatedBounds(const R: TRect100; Deg: Integer): TRect100;
{ 0 .. 359 }
function NormAngle(Deg: Integer): Integer;

implementation

function Rotatable(O: TSlideObject): Boolean;
begin
  Result := (O.Kind = okPicture) or ((O.Kind = okText) and (O.Placeholder = '')) or ((O.Kind in ShapeKinds) and not (O.Kind in [okLine, okArrow]));
end;

procedure RotatePoint(Cx, Cy, Deg, X, Y: Double; out RX, RY: Double);
var
  s, c: Double;
begin
  s := Sin(Deg * Pi / 180);
  c := Cos(Deg * Pi / 180);
  RX := Cx + (X - Cx) * c - (Y - Cy) * s;
  RY := Cy + (X - Cx) * s + (Y - Cy) * c;
end;

function NormAngle(Deg: Integer): Integer;
begin
  Result := Deg mod 360;
  if Result < 0 then Inc(Result, 360);
end;

function RotatedBounds(const R: TRect100; Deg: Integer): TRect100;
var
  a, c, s, w, h, cx, cy: Double;
begin
  a := Deg * Pi / 180;
  c := Abs(Cos(a));
  s := Abs(Sin(a));
  w := R.W * c + R.H * s;
  h := R.W * s + R.H * c;
  cx := R.X + R.W / 2;
  cy := R.Y + R.H / 2;
  Result := Rect100(Round(cx - w / 2), Round(cy - h / 2), Round(w), Round(h));
end;

end.
