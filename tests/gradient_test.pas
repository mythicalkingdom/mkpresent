program gradient_test;
{$mode objfpc}{$H+}
{ gradient fills, gradient and picture backgrounds, shapes that belong to one layout of a master: ODP and PPTX round trips, PDF }
uses SysUtils, Classes, uRich, uSlide, uGradient, uOdp, uPptxOut, uPptxIn, uSlidePdf;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

function Shape(D: TDeck; S: TSlide): TSlideObject;
var
  i: Integer;
  o: TSlideObject;
begin
  Result := nil;
  for i := 0 to S.Objects.Count - 1 do
  begin
    o := TSlideObject(S.Objects[i]);
    if (o.Kind in [okRect, okEllipse]) and o.HasFill then Result := o;
  end;
end;

procedure Same(D: TDeck; const What: string);
var
  m: TMaster;
  o: TSlideObject;
  i, nAll, nLay: Integer;
begin
  m := D.Masters[0];
  Check(m.BgGrad.Active, What + ': master gradient');
  if m.BgGrad.Active then
  begin
    Check(m.BgGrad.Count = 3, What + ': 3 stops, got ' + IntToStr(m.BgGrad.Count));
    Check(m.BgGrad.Angle = 90, What + ': angle ' + IntToStr(m.BgGrad.Angle));
    Check(m.BgGrad.Stops[1].Pos = 40000, What + ': middle stop at 40%');
    Check(m.BgGrad.Stops[2].Color = $203060, What + ': last colour ' + IntToHex(m.BgGrad.Stops[2].Color, 6));
  end;
  nAll := 0; nLay := 0;
  for i := 0 to m.Decor.Count - 1 do
  begin
    o := TSlideObject(m.Decor[i]);
    if o.DecorLayout = '' then Inc(nAll) else if o.DecorLayout = 'Title Only' then Inc(nLay);
  end;
  Check(nAll = 1, What + ': 1 shape on every layout, got ' + IntToStr(nAll));
  Check(nLay = 1, What + ': 1 shape on Title Only, got ' + IntToStr(nLay));
  o := Shape(D, D.Slides[0]);
  Check(o <> nil, What + ': shape found');
  if o <> nil then
  begin
    Check(o.Grad.Active, What + ': shape gradient');
    Check(o.Grad.Radial, What + ': radial');
  end;
  Check(D.Slides[1].HasBg and (D.Slides[1].BgImage <> ''), What + ': picture background');
end;

var
  d, d2: TDeck;
  s: TSlide;
  o: TSlideObject;
  w: TStringList;
  g: TGradient;
  png: RawByteString;
  pi_: Integer;
begin
  ForceDirectories('build/test');
  d := TDeck.Create;
  w := TStringList.Create;
  try
    g := NoGradient;
    g.Angle := 90;
    GradientAddStop(g, 0, $FFFFFF, -1);
    GradientAddStop(g, 40000, $A0C0E0, -1);
    GradientAddStop(g, 100000, $203060, -1);
    Check(GradientColor(g, 0.2) = $D0E0F0, 'mix halfway to the middle stop: ' + IntToHex(GradientColor(g, 0.2), 6));
    Check(GradientT(g, 50, 0, 100, 100) < 0.01, 'top is the start at 90 degrees');
    Check(GradientT(g, 50, 100, 100, 100) > 0.99, 'bottom is the end');
    Check(GradientFromStr(GradientToStr(g)).Count = 3, 'text round trip');
    d.Masters[0].AddLayout('Title Only');
    d.Masters[0].BgGrad := g;
    d.Masters[0].Background := $FFFFFF;
    d.Masters[0].BackgroundSlot := -1;
    o := TSlideObject.Create(okRect);
    o.HasGeom := True; o.Geom := Rect100(0, 0, 2000, 2000); o.HasFill := True; o.FillColor := $808080; o.FillSlot := -1;
    d.Masters[0].Decor.Add(o);
    o := TSlideObject.Create(okRect);
    o.HasGeom := True; o.Geom := Rect100(3000, 0, 2000, 2000); o.HasFill := True; o.FillColor := $0000C0; o.FillSlot := -1;
    o.DecorLayout := 'Title Only';
    d.Masters[0].Decor.Add(o);
    s := d.AddSlide('Default', 'Title and Body');
    o := d.AddShape(s, okEllipse, Rect100(4000, 6000, 8000, 5000));
    o.HasFill := True; o.FillColor := $FF0000; o.FillSlot := -1;
    o.Grad := TwoColorGradient($FFE08A, $C03030, 0);
    o.Grad.Radial := True;
    s := d.AddSlide('Default', 'Title Only');
    png := GradientPng(TwoColorGradient($FF0000, $0000FF, 0), 40, 20, okRect);
    Check(Length(png) > 50, 'a gradient as a PNG');
    s.HasBg := True; s.Bg := $FFFFFF; s.BgSlot := -1; s.BgImage := png; s.BgImageMime := 'image/png';
    Check(d.Masters[0].FindLayout('Title Only', pi_), 'layout exists');
    SaveOdp(d, 'build/test/grad.odp');
    d2 := TDeck.Create;
    try
      LoadOdp(d2, 'build/test/grad.odp', w);
      Same(d2, 'odp');
    finally
      d2.Free;
    end;
    SavePptx(d, 'build/test/grad.pptx', w);
    d2 := TDeck.Create;
    try
      LoadPptx(d2, 'build/test/grad.pptx', w);
      Same(d2, 'pptx');
    finally
      d2.Free;
    end;
    ExportDeckPdf(d, 'build/test/grad.pdf');
    Check(FileExists('build/test/grad.pdf'), 'pdf');
  finally
    w.Free;
    d.Free;
  end;
  if fails = 0 then WriteLn('gradient_test: all passed') else begin WriteLn('gradient_test: ', fails, ' FAILED'); Halt(1); end;
end.
