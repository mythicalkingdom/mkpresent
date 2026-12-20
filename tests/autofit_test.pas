program autofit_test;
{$mode objfpc}{$H+}
{ Shrink text on overflow: the scale found makes the text fit, short text is left alone, the setting survives ODP. }
uses SysUtils, Classes, uRich, uLayout, uSlide, uOdp, uAutofit, uFontMeasure;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin WriteLn('FAIL: ', msg); Inc(fails); end;
end;

function HeightAt(Doc: TRichDoc; Base: TTextMeasurer; Scale: Double): Integer;
var
  m: TScaledMeasurer;
  lay: TLayout;
begin
  m := TScaledMeasurer.Create(Base, Scale);
  lay := TLayout.Create(Doc, m);
  try
    lay.Flat := True;
    lay.SpaceScale := Scale;
    lay.Run;
    Result := lay.PageH;
  finally
    lay.Free;
    m.Free;
  end;
end;

var
  d, d2: TDeck;
  s: TSlide;
  body, b2: TSlideObject;
  fonts: TPdfFonts;
  meas: TPdfMeasurer;
  ps: TPageSetup;
  r: TRect100;
  avail, i: Integer;
  txt: string;
  sc: Double;
  fn: string;
  w: TStringList;
begin
  d := TDeck.Create;
  fonts := TPdfFonts.Create;
  meas := TPdfMeasurer.Create(fonts);
  try
    s := d.AddSlide('Default', 'Title and Body');
    body := s.FindPlaceholder('body', 0);
    Check(body.Autofit, 'placeholders shrink by default');
    r := d.RectOf(s, body);
    ps := body.Text.PageSetup;
    ps.Width := Mm100ToTwips(r.W - 2 * body.Inset);
    body.Text.SetPageQuiet(ps);
    avail := Round((r.H - 2 * body.Inset) * 96 / 2540);

    d.SetText(body, 'Short'#10'text', 'Body 1');
    Check(FitScale(body.Text, meas, avail) = 1.0, 'short text keeps its size');

    txt := '';
    for i := 1 to 16 do txt := txt + 'Line number ' + IntToStr(i) + ' of the long list'#10;
    d.SetText(body, Copy(txt, 1, Length(txt) - 1), 'Body 1');
    Check(HeightAt(body.Text, meas, 1.0) > avail, 'the long text overflows at full size');
    sc := FitScale(body.Text, meas, avail);
    Check((sc < 1.0) and (sc >= MinFitScale), 'it gets a scale below 1: ' + FloatToStr(sc));
    Check(HeightAt(body.Text, meas, sc) <= avail, 'and fits at that scale');
    Check(HeightAt(body.Text, meas, sc + 0.1) > avail, 'but not much bigger (the scale is near the largest that fits)');

    { the setting is saved in ODP }
    fn := GetCurrentDir + '/build/test/autofit.odp';
    ForceDirectories(ExtractFilePath(fn));
    body.Autofit := False;
    s.FindPlaceholder('title', 0).Autofit := True;
    SaveOdp(d, fn);
    d2 := TDeck.Create;
    w := TStringList.Create;
    try
      LoadOdp(d2, fn, w);
      b2 := d2.Slides[0].FindPlaceholder('body', 0);
      Check((b2 <> nil) and not b2.Autofit, 'off survives a round trip');
      Check(d2.Slides[0].FindPlaceholder('title', 0).Autofit, 'on survives a round trip');
    finally
      w.Free;
      d2.Free;
    end;
  finally
    meas.Free;
    fonts.Free;
    d.Free;
  end;
  if fails = 0 then WriteLn('autofit_test: all passed') else begin WriteLn('autofit_test: ', fails, ' FAILED'); Halt(1); end;
end.
