unit uGradient;
{$mode objfpc}{$H+}
{ Gradient fills: which colour a point of a box has, and a PNG of a box filled with a gradient (for the PDF export, which has no
  gradients of its own here). No GUI. }

interface

uses SysUtils, Classes, Math, StrUtils, FPImage, FPWritePNG, uSlide, uShapes;

type
  TCardinalArray = array of Cardinal;

function NoGradient: TGradient;
{ two colours, from A to B along the angle (degrees clockwise, 0 = left to right) }
function TwoColorGradient(A, B: Cardinal; Angle: Integer): TGradient;
{ the stops are put in order of position; at most eight are kept }
procedure GradientAddStop(var G: TGradient; Pos: Integer; Color: Cardinal; Slot: Integer);
{ a stop that is a colour of the theme takes the colour of the theme it is given }
procedure GradientApplyTheme(var G: TGradient; const Colors: array of Cardinal);
{ where a point of a W x H box lies on the gradient, 0 .. 1 }
function GradientT(const G: TGradient; X, Y, W, H: Double): Double;
function GradientColor(const G: TGradient; T: Double): Cardinal;
{ a flat colour that stands for the gradient (the middle of it) }
function GradientAverage(const G: TGradient): Cardinal;
{ the gradient as text for a file (ODP): 'angle;l or r;pos:RRGGBB:slot,pos:RRGGBB:slot' and back }
function GradientToStr(const G: TGradient): string;
function GradientFromStr(const S: string): TGradient;
{ the box W x H pixels filled with the gradient, only inside the shape (Kind: okRect for all of the box); alpha 0 outside }
function GradientPng(const G: TGradient; W, H: Integer; Kind: TObjKind; A1: Integer = NoAdj; A2: Integer = NoAdj): RawByteString;
{ the same as pixels, row by row, each $AARRGGBB (not premultiplied) }
function GradientPixels(const G: TGradient; W, H: Integer; Kind: TObjKind; A1: Integer = NoAdj; A2: Integer = NoAdj): TCardinalArray;

implementation

function NoGradient: TGradient;
begin
  Result := Default(TGradient);
end;

procedure GradientAddStop(var G: TGradient; Pos: Integer; Color: Cardinal; Slot: Integer);
var
  i: Integer;
begin
  if G.Count >= 8 then Exit;
  Pos := Max(0, Min(100000, Pos));
  i := G.Count;
  while (i > 0) and (G.Stops[i - 1].Pos > Pos) do
  begin
    G.Stops[i] := G.Stops[i - 1];
    Dec(i);
  end;
  G.Stops[i].Pos := Pos;
  G.Stops[i].Color := Color and $FFFFFF;
  G.Stops[i].Slot := Slot;
  Inc(G.Count);
  G.Active := G.Count >= 2;
end;

function TwoColorGradient(A, B: Cardinal; Angle: Integer): TGradient;
begin
  Result := NoGradient;
  Result.Angle := Angle;
  GradientAddStop(Result, 0, A, -1);
  GradientAddStop(Result, 100000, B, -1);
end;

procedure GradientApplyTheme(var G: TGradient; const Colors: array of Cardinal);
var
  i: Integer;
begin
  for i := 0 to G.Count - 1 do
    if (G.Stops[i].Slot >= 0) and (G.Stops[i].Slot <= High(Colors)) then G.Stops[i].Color := Colors[G.Stops[i].Slot];
end;

function GradientT(const G: TGradient; X, Y, W, H: Double): Double;
var
  a, dx, dy, ext, cx, cy: Double;
begin
  if (W <= 0) or (H <= 0) then Exit(0);
  cx := W / 2;
  cy := H / 2;
  if G.Radial then
  begin
    { the middle is the first colour; the corners of the box are the last }
    Result := Sqrt(Sqr((X - cx) / cx) + Sqr((Y - cy) / cy)) / Sqrt(2);
  end
  else
  begin
    a := G.Angle * Pi / 180;
    dx := Cos(a);
    dy := Sin(a);
    ext := Abs(W * dx) + Abs(H * dy);
    if ext < 1E-9 then Exit(0);
    Result := 0.5 + ((X - cx) * dx + (Y - cy) * dy) / ext;
  end;
  Result := Max(0, Min(1, Result));
end;

function GradientColor(const G: TGradient; T: Double): Cardinal;
var
  i: Integer;
  p, p0, p1, f: Double;
  c0, c1: Cardinal;
  function Mix(a, b: Integer): Integer;
  begin
    Result := Round(a + (b - a) * f);
  end;
begin
  if G.Count = 0 then Exit(0);
  p := T * 100000;
  if p <= G.Stops[0].Pos then Exit(G.Stops[0].Color);
  for i := 1 to G.Count - 1 do
    if p <= G.Stops[i].Pos then
    begin
      p0 := G.Stops[i - 1].Pos;
      p1 := G.Stops[i].Pos;
      if p1 > p0 then f := (p - p0) / (p1 - p0) else f := 1;
      c0 := G.Stops[i - 1].Color;
      c1 := G.Stops[i].Color;
      Exit((Mix((c0 shr 16) and $FF, (c1 shr 16) and $FF) shl 16) or (Mix((c0 shr 8) and $FF, (c1 shr 8) and $FF) shl 8) or
        Mix(c0 and $FF, c1 and $FF));
    end;
  Result := G.Stops[G.Count - 1].Color;
end;

function GradientAverage(const G: TGradient): Cardinal;
begin
  Result := GradientColor(G, 0.5);
end;

function GradientToStr(const G: TGradient): string;
var
  i: Integer;
begin
  Result := IntToStr(G.Angle) + ';' + IfThen(G.Radial, 'r', 'l') + ';';
  for i := 0 to G.Count - 1 do
  begin
    if i > 0 then Result := Result + ',';
    Result := Result + IntToStr(G.Stops[i].Pos) + ':' + IntToHex(G.Stops[i].Color, 6) + ':' + IntToStr(G.Stops[i].Slot);
  end;
end;

function GradientFromStr(const S: string): TGradient;
var
  p1, p2, i: Integer;
  lst, one: TStringList;
  v: Int64;
begin
  Result := NoGradient;
  p1 := Pos(';', S);
  if p1 = 0 then Exit;
  p2 := Pos(';', Copy(S, p1 + 1, MaxInt));
  if p2 = 0 then Exit;
  p2 := p1 + p2;
  Result.Angle := StrToIntDef(Copy(S, 1, p1 - 1), 0);
  Result.Radial := Copy(S, p1 + 1, p2 - p1 - 1) = 'r';
  lst := TStringList.Create;
  one := TStringList.Create;
  try
    lst.Delimiter := ',';
    lst.StrictDelimiter := True;
    lst.DelimitedText := Copy(S, p2 + 1, MaxInt);
    for i := 0 to lst.Count - 1 do
    begin
      one.Delimiter := ':';
      one.StrictDelimiter := True;
      one.DelimitedText := lst[i];
      if (one.Count = 3) and TryStrToInt64('$' + one[1], v) then
        GradientAddStop(Result, StrToIntDef(one[0], 0), Cardinal(v), StrToIntDef(one[2], -1));
    end;
  finally
    one.Free;
    lst.Free;
  end;
end;

function InPoly(const P: TPoly; X, Y: Double): Boolean;
var
  i, j: Integer;
begin
  Result := False;
  j := High(P);
  for i := 0 to High(P) do
  begin
    if ((P[i].Y > Y) <> (P[j].Y > Y)) and (X < (P[j].X - P[i].X) * (Y - P[i].Y) / (P[j].Y - P[i].Y) + P[i].X) then Result := not Result;
    j := i;
  end;
end;

function GradientPixels(const G: TGradient; W, H: Integer; Kind: TObjKind; A1: Integer; A2: Integer): TCardinalArray;
var
  poly: TPoly;
  lut: array[0..255] of Cardinal;
  x, y, sx, sy, hit, i: Integer;
  full: Boolean;
begin
  Result := nil;
  if (W < 1) or (H < 1) or not G.Active then Exit;
  for i := 0 to 255 do lut[i] := GradientColor(G, i / 255);
  full := Kind in [okRect, okText, okPicture, okTable];
  poly := nil;
  if not full then poly := ShapeOutline(Kind, W, H, A1, A2);
  SetLength(Result, W * H);
  for y := 0 to H - 1 do
    for x := 0 to W - 1 do
    begin
      if full then hit := 4
      else
      begin
        hit := 0;
        for sy := 0 to 1 do
          for sx := 0 to 1 do
            if InPoly(poly, x + 0.25 + sx * 0.5, y + 0.25 + sy * 0.5) then Inc(hit);
      end;
      if hit = 0 then Result[y * W + x] := 0
      else
        Result[y * W + x] := (Cardinal(Min(255, hit * 64)) shl 24) or
          lut[Round(GradientT(G, x + 0.5, y + 0.5, W, H) * 255)];
    end;
end;

function GradientPng(const G: TGradient; W, H: Integer; Kind: TObjKind; A1: Integer; A2: Integer): RawByteString;
var
  img: TFPMemoryImage;
  wr: TFPWriterPNG;
  ms: TMemoryStream;
  px: TCardinalArray;
  x, y: Integer;
  c: Cardinal;
  col: TFPColor;
begin
  Result := '';
  px := GradientPixels(G, W, H, Kind, A1, A2);
  if px = nil then Exit;
  img := TFPMemoryImage.Create(W, H);
  try
    img.UsePalette := False;
    for y := 0 to H - 1 do
      for x := 0 to W - 1 do
      begin
        c := px[y * W + x];
        col.Red := ((c shr 16) and $FF) * 257;
        col.Green := ((c shr 8) and $FF) * 257;
        col.Blue := (c and $FF) * 257;
        col.Alpha := ((c shr 24) and $FF) * 257;
        img.Colors[x, y] := col;
      end;
    wr := TFPWriterPNG.Create;
    ms := TMemoryStream.Create;
    try
      wr.UseAlpha := True;
      wr.WordSized := False;
      img.SaveToStream(ms, wr);
      SetLength(Result, ms.Size);
      if ms.Size > 0 then Move(ms.Memory^, Result[1], ms.Size);
    finally
      ms.Free;
      wr.Free;
    end;
  finally
    img.Free;
  end;
end;

end.
