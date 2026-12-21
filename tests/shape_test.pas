program shape_test;
{$mode objfpc}{$H+}
{ the polygon shapes: corners, ODP and PPTX round trips, PDF }
uses SysUtils, Classes, uSlide, uShapes, uOdp, uPptxOut, uPptxIn, uSlidePdf;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

const
  All: array[0..4] of TObjKind = (okTriangle, okDiamond, okRightArrow, okStar, okCross);
  Counts: array[0..4] of Integer = (3, 4, 7, 10, 12);

function KindsOf(D: TDeck): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to D.Slides[0].Objects.Count - 1 do
    if TSlideObject(D.Slides[0].Objects[i]).Kind in ShapeKinds then
      Result := Result + IntToStr(Ord(TSlideObject(D.Slides[0].Objects[i]).Kind)) + ',';
end;

var
  d, d2: TDeck;
  s: TSlide;
  o: TSlideObject;
  p: TPoly;
  i, j: Integer;
  w: TStringList;
  inside: Boolean;
begin
  ForceDirectories('build/test');
  for i := 0 to High(All) do
  begin
    p := ShapePoly(All[i], 4000, 2000);
    Check(Length(p) = Counts[i], 'corners of ' + ShapeName(All[i]) + ': ' + IntToStr(Length(p)));
    inside := True;
    for j := 0 to High(p) do
      if (p[j].X < -0.01) or (p[j].X > 4000.01) or (p[j].Y < -0.01) or (p[j].Y > 2000.01) then inside := False;
    Check(inside, 'corners of ' + ShapeName(All[i]) + ' lie in the box');
  end;
  d := TDeck.Create;
  w := TStringList.Create;
  try
    s := d.AddSlide('Default', 'Title and Body');
    for i := 0 to High(All) do
    begin
      o := d.AddShape(s, All[i], Rect100(1000 + i * 4000, 6000, 3500, 3500));
      o.HasFill := True; o.FillColor := $3D5A8A; o.FillSlot := -1;
      o.HasLine := True; o.LineColor := $202020; o.LineSlot := -1; o.LineWidth := 50;
    end;
    SaveOdp(d, 'build/test/shapes.odp');
    d2 := TDeck.Create;
    try
      LoadOdp(d2, 'build/test/shapes.odp', w);
      Check(KindsOf(d2) = KindsOf(d), 'odp: ' + KindsOf(d2) + ' vs ' + KindsOf(d));
    finally
      d2.Free;
    end;
    SavePptx(d, 'build/test/shapes.pptx', w);
    d2 := TDeck.Create;
    try
      LoadPptx(d2, 'build/test/shapes.pptx', w);
      Check(KindsOf(d2) = KindsOf(d), 'pptx: ' + KindsOf(d2) + ' vs ' + KindsOf(d));
    finally
      d2.Free;
    end;
    ExportDeckPdf(d, 'build/test/shapes.pdf');
    Check(FileExists('build/test/shapes.pdf'), 'pdf');
  finally
    w.Free;
    d.Free;
  end;
  if fails = 0 then WriteLn('shape_test: all passed') else begin WriteLn('shape_test: ', fails, ' FAILED'); Halt(1); end;
end.
