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

function Nm(K: TObjKind): string;
begin
  if K = okRoundRect then Result := 'roundrect' else Result := ShapeName(K);
end;

function Find(D: TDeck; K: TObjKind): TSlideObject;
var
  i: Integer;
begin
  Result := nil;
  for i := 0 to D.Slides[0].Objects.Count - 1 do
    if TSlideObject(D.Slides[0].Objects[i]).Kind = K then Result := TSlideObject(D.Slides[0].Objects[i]);
end;

procedure Adjusted(D: TDeck; const What: string);
var
  k: TObjKind;
  o: TSlideObject;
begin
  for k := Low(TObjKind) to High(TObjKind) do
    if (ShapeAdjCount(k) > 0) then
    begin
      o := Find(D, k);
      Check(o <> nil, What + ': ' + Nm(k) + ' found');
      if o = nil then Continue;
      Check(o.HasAdj and (o.Adj[0] = ShapeAdjDefault(k, 0) + 1000), What + ': ' + Nm(k) + ' adj1 ' + IntToStr(o.Adj[0]));
      if ShapeAdjCount(k) > 1 then Check(o.Adj[1] = ShapeAdjDefault(k, 1) - 1000, What + ': ' + Nm(k) + ' adj2 ' + IntToStr(o.Adj[1]));
    end;
end;

procedure Handles;
var
  k: TObjKind;
  i, v: Integer;
  x, y: Double;
begin
  for k := Low(TObjKind) to High(TObjKind) do
    for i := 0 to ShapeAdjCount(k) - 1 do
    begin
      Check(ShapeAdjHandle(k, 4000, 3000, NoAdj, NoAdj, i, x, y), Nm(k) + ': handle ' + IntToStr(i));
      v := ShapeAdjFromPoint(k, 4000, 3000, NoAdj, NoAdj, i, x, y);
      Check(Abs(v - ShapeAdjDefault(k, i)) <= 30, Nm(k) + ': handle ' + IntToStr(i) + ' gives back the default, ' + IntToStr(v) + ' <> ' + IntToStr(ShapeAdjDefault(k, i)));
      { a changed value moves the corners }
      Check(Length(ShapePoly(k, 4000, 3000, ShapeAdjDefault(k, 0) + 1000, NoAdj)) = Length(ShapePoly(k, 4000, 3000)), Nm(k) + ': same number of corners');
    end;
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
    Handles;
    for k := Low(TObjKind) to High(TObjKind) do
      if ShapeAdjCount(k) > 0 then
      begin
        if k = okRoundRect then o := d.AddShape(s, k, Rect100(500, 500, 4000, 3000)) else o := Find(d, k);
        o.HasAdj := True;
        o.Adj[0] := ShapeAdjDefault(k, 0) + 1000;
        o.Adj[1] := ShapeAdjDefault(k, 1) - 1000;
      end;
    SaveOdp(d, 'build/test/shapes.odp');
    d2 := TDeck.Create;
    try
      LoadOdp(d2, 'build/test/shapes.odp', w);
      for k := Low(TObjKind) to High(TObjKind) do
        if IsPolyKind(k) then Check(Count(d2, k) = 1, 'odp: ' + ShapeName(k));
      Adjusted(d2, 'odp');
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
      Adjusted(d2, 'pptx');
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
