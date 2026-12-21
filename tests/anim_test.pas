program anim_test;
{$mode objfpc}{$H+}
{ animations: the timeline, ODP and PPTX round trips }
uses SysUtils, Classes, uRich, uSlide, uAnim, uOdp, uPptxOut, uPptxIn;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

function Find(S: TSlide; const N: string): TSlideObject;
var
  i: Integer;
begin
  Result := nil;
  for i := 0 to S.Objects.Count - 1 do
    if TSlideObject(S.Objects[i]).Anim.Order = Pos(N, 'ABCE') then Result := TSlideObject(S.Objects[i]);
end;

procedure Same(D: TDeck; const What: string);
var
  s: TSlide;
  a, b, c, e: TSlideObject;
begin
  s := D.Slides[0];
  a := Find(s, 'A'); b := Find(s, 'B'); c := Find(s, 'C'); e := Find(s, 'E');
  Check((a <> nil) and (b <> nil) and (c <> nil) and (e <> nil), What + ': objects found (names kept)');
  if (a = nil) or (b = nil) or (c = nil) or (e = nil) then Exit;
  Check((a.Anim.Effect = aeFade) and (a.Anim.Start = asClick) and (a.Anim.DurMs = 700), What + ': A fade on click 0.7 s');
  Check((b.Anim.Effect = aeFly) and (b.Anim.Dir = 0) and (b.Anim.Start = asWith), What + ': B fly in from the left, with previous');
  Check((c.Anim.Effect = aeWipe) and (c.Anim.Dir = 3) and c.Anim.ByPara, What + ': C wipe from the bottom by paragraph');
  Check((e.Anim.Effect = aeZoom) and (e.Anim.Start = asAfter) and (e.Anim.DelayMs = 250), What + ': E zoom after previous, delay');
  Check((a.Anim.Order < b.Anim.Order) and (b.Anim.Order < c.Anim.Order) and (c.Anim.Order < e.Anim.Order), What + ': order');
end;

var
  d, d2: TDeck;
  s: TSlide;
  o: TSlideObject;
  w: TStringList;
  items: TAnimItems;
  gc: Integer;
begin
  ForceDirectories('build/test');
  d := TDeck.Create;
  w := TStringList.Create;
  try
    s := d.AddSlide('Default', 'Title and Body');
    o := d.AddShape(s, okRect, Rect100(1000, 1000, 4000, 3000)); o.Name := 'A';
    o.HasFill := True; o.FillColor := $3060C0; o.FillSlot := -1;
    o.Anim.Effect := aeFade; o.Anim.Start := asClick; o.Anim.DurMs := 700; o.Anim.Order := 1;
    o := d.AddShape(s, okEllipse, Rect100(6000, 1000, 4000, 3000)); o.Name := 'B';
    o.HasFill := True; o.FillColor := $C06030; o.FillSlot := -1;
    o.Anim.Effect := aeFly; o.Anim.Dir := 0; o.Anim.Start := asWith; o.Anim.DurMs := 500; o.Anim.Order := 2;
    o := d.AddText(s, Rect100(1000, 5000, 9000, 4000)); o.Name := 'C';
    o.Text.SetPlainText('one'#10'two'#10'three');
    o.Anim.Effect := aeWipe; o.Anim.Dir := 3; o.Anim.Start := asClick; o.Anim.DurMs := 500; o.Anim.Order := 3; o.Anim.ByPara := True;
    o := d.AddShape(s, okRect, Rect100(11000, 5000, 3000, 3000)); o.Name := 'E';
    o.HasFill := True; o.FillColor := $40A040; o.FillSlot := -1;
    o.Anim.Effect := aeZoom; o.Anim.Start := asAfter; o.Anim.DelayMs := 250; o.Anim.DurMs := 500; o.Anim.Order := 4;
    Check(o.Anim.Order = 4, 'order set');
    Check(Find(s, 'C').Text.ParaCount = 3, 'C has 3 paragraphs: ' + IntToStr(Find(s, 'C').Text.ParaCount));
    items := BuildTimeline(s, gc);
    { A, B (click 1); C para 0 (click 2), C para 1 (click 3), C para 2 (click 4); E after (click 4) }
    Check(Length(items) = 6, 'six effects, got ' + IntToStr(Length(items)));
    Check(gc = 5, 'five groups, got ' + IntToStr(gc));
    if Length(items) = 6 then
    begin
      Check((items[0].Group = 1) and (items[1].Group = 1) and (items[1].StartMs = 0), 'B starts with A');
      Check((items[2].Group = 2) and (items[2].Para = 0) and (items[3].Group = 3) and (items[4].Group = 4), 'one click for each paragraph');
      Check((items[5].Group = 4) and (items[5].StartMs = 500 + 250), 'E after the paragraph, 250 ms later: ' + IntToStr(items[5].StartMs));
    end;
    SaveOdp(d, 'build/test/anim.odp');
    d2 := TDeck.Create;
    try
      LoadOdp(d2, 'build/test/anim.odp', w);
      Same(d2, 'odp');
    finally
      d2.Free;
    end;
    SavePptx(d, 'build/test/anim.pptx', w);
    d2 := TDeck.Create;
    try
      w.Clear;
      LoadPptx(d2, 'build/test/anim.pptx', w);
      Same(d2, 'pptx');
    finally
      d2.Free;
    end;
  finally
    w.Free;
    d.Free;
  end;
  if fails = 0 then WriteLn('anim_test: all passed') else begin WriteLn('anim_test: ', fails, ' FAILED'); Halt(1); end;
end.
