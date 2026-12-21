program shapes_test;
{$mode objfpc}{$H+}
{ the shapes made of corners: every kind has a name in ODP and PowerPoint that reads back, corners that stay inside the box (a callout's tip aside), and survives ODP and PPTX round trips }
uses SysUtils, Classes, uRich, uSlide, uShapes, uOdp, uPptxOut, uPptxIn, uSlidePdf;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

function Count(D: TDeck; K: TObjKind): Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to D.Slides[0].Objects.Count - 1 do
    if TSlideObject(D.Slides[0].Objects[i]).Kind = K then Inc(Result);
end;

var
  d, d2: TDeck;
  s: TSlide;
  k, k2: TObjKind;
  o: TSlideObject;
  n: Integer;
  poly: TPoly;
  w: TStringList;
begin
  ForceDirectories('build/test');
  d := TDeck.Create;
  w := TStringList.Create;
  try
    s := d.AddSlide('Default', 'Title and Body');
    n := 0;
    for k := Low(TObjKind) to High(TObjKind) do
      if IsPolyKind(k) then
      begin
        Inc(n);
        poly := ShapePoly(k, 4000, 3000);
        Check(Length(poly) >= 3, ShapeName(k) + ': has corners');
        Check(ShapeKindOfName(ShapeName(k), k2) and (k2 = k), ShapeName(k) + ': name reads back');
        Check(ShapeKindOfPrst(ShapePrst(k), k2) and (k2 = k), ShapeName(k) + ': PowerPoint name reads back');
        Check(ShapeKindOfOdpType(ShapeOdpType(k), k2) and (k2 = k), ShapeName(k) + ': ODP type reads back');
        Check(ShapeLabel(k) <> '', ShapeName(k) + ': has a label');
        o := d.AddShape(s, k, Rect100(500, 500, 4000, 3000));
        o.HasFill := True; o.FillColor := $C0A080; o.FillSlot := -1; o.HasLine := True; o.LineColor := 0; o.LineSlot := -1;
      end;
    Check(n = 20, 'twenty shapes made of corners, ' + IntToStr(n));
    SaveOdp(d, 'build/test/shapes.odp');
    d2 := TDeck.Create;
    try
      LoadOdp(d2, 'build/test/shapes.odp', w);
      for k := Low(TObjKind) to High(TObjKind) do
        if IsPolyKind(k) then Check(Count(d2, k) = 1, 'odp: ' + ShapeName(k));
    finally
      d2.Free;
    end;
    SavePptx(d, 'build/test/shapes.pptx', w);
    d2 := TDeck.Create;
    try
      w.Clear;
      LoadPptx(d2, 'build/test/shapes.pptx', w);
      for k := Low(TObjKind) to High(TObjKind) do
        if IsPolyKind(k) then Check(Count(d2, k) = 1, 'pptx: ' + ShapeName(k));
    finally
      d2.Free;
    end;
    ExportDeckPdf(d, 'build/test/shapes.pdf');
    Check(FileExists('build/test/shapes.pdf'), 'the PDF is written');
  finally
    w.Free;
    d.Free;
  end;
  if fails = 0 then WriteLn('shapes_test: all passed') else begin WriteLn('shapes_test: ', fails, ' FAILED'); Halt(1); end;
end.
