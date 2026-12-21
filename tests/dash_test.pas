program dash_test;
{$mode objfpc}{$H+}
{ dashed outlines: ODP and PPTX round trips, PDF }
uses SysUtils, Classes, uRich, uSlide, uOdp, uPptxOut, uPptxIn, uSlidePdf;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

procedure Same(D: TDeck; const What: string);
var
  s: TSlide;
  i, n: Integer;
  o: TSlideObject;
  seen: array[TLineDash] of Boolean;
  dd: TLineDash;
begin
  s := D.Slides[0];
  for dd := Low(TLineDash) to High(TLineDash) do seen[dd] := False;
  n := 0;
  for i := 0 to s.Objects.Count - 1 do
  begin
    o := TSlideObject(s.Objects[i]);
    if o.Kind in [okRect, okEllipse, okLine, okTriangle] then
    begin
      Inc(n);
      seen[o.LineDash] := True;
      if o.LineDash <> ldSolid then Check(o.LineWidth = 76, What + ': width kept for a dashed outline, ' + IntToStr(o.LineWidth));
    end;
  end;
  Check(n = 5, What + ': five shapes, ' + IntToStr(n));
  for dd := Low(TLineDash) to High(TLineDash) do Check(seen[dd], What + ': dash ' + IntToStr(Ord(dd)) + ' found');
end;

procedure Add(D: TDeck; S: TSlide; K: TObjKind; X: Integer; Dash: TLineDash);
var
  o: TSlideObject;
begin
  o := D.AddShape(S, K, Rect100(X, 2000, 2500, 2000));
  o.HasLine := True; o.LineColor := $203060; o.LineSlot := -1; o.LineWidth := 76; o.LineDash := Dash;
  if K in [okRect, okEllipse] then begin o.HasFill := True; o.FillColor := $FFE0C0; o.FillSlot := -1; end;
end;

var
  d, d2: TDeck;
  s: TSlide;
  w: TStringList;
begin
  ForceDirectories('build/test');
  d := TDeck.Create;
  w := TStringList.Create;
  try
    s := d.AddSlide('Default', 'Title and Body');
    Add(d, s, okRect, 1000, ldDash);
    Add(d, s, okEllipse, 4000, ldDot);
    Add(d, s, okRect, 7000, ldDashDot);
    Add(d, s, okTriangle, 10000, ldLongDash);
    Add(d, s, okLine, 13000, ldSolid);
    SaveOdp(d, 'build/test/dash.odp');
    d2 := TDeck.Create;
    try
      LoadOdp(d2, 'build/test/dash.odp', w);
      Same(d2, 'odp');
    finally
      d2.Free;
    end;
    SavePptx(d, 'build/test/dash.pptx', w);
    d2 := TDeck.Create;
    try
      w.Clear;
      LoadPptx(d2, 'build/test/dash.pptx', w);
      Same(d2, 'pptx');
    finally
      d2.Free;
    end;
    ExportDeckPdf(d, 'build/test/dash.pdf');
    Check(FileExists('build/test/dash.pdf'), 'the PDF is written');
  finally
    w.Free;
    d.Free;
  end;
  if fails = 0 then WriteLn('dash_test: all passed') else begin WriteLn('dash_test: ', fails, ' FAILED'); Halt(1); end;
end.
