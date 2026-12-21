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
    if N = 'H' then begin if TSlideObject(S.Objects[i]).Anims[acEntrance].Grp <> 0 then Result := TSlideObject(S.Objects[i]); end
    else if N = 'G' then begin if TSlideObject(S.Objects[i]).Anims[acEntrance].Trigger <> 0 then Result := TSlideObject(S.Objects[i]); end
    else if N = 'D' then begin if TSlideObject(S.Objects[i]).Anims[acEntrance].Split = 1 then Result := TSlideObject(S.Objects[i]); end
    else if N = 'F' then begin if TSlideObject(S.Objects[i]).Anims[acPath].Effect <> aeNone then Result := TSlideObject(S.Objects[i]); end
    else if TSlideObject(S.Objects[i]).Anims[acEntrance].Order = Pos(N, 'ABCE') then Result := TSlideObject(S.Objects[i]);
end;

procedure Same(D: TDeck; const What: string);
var
  s: TSlide;
  a, b, c, e, dd, f, g, h: TSlideObject;
begin
  s := D.Slides[0];
  a := Find(s, 'A'); b := Find(s, 'B'); c := Find(s, 'C'); e := Find(s, 'E');
  Check((a <> nil) and (b <> nil) and (c <> nil) and (e <> nil), What + ': objects found (names kept)');
  if (a = nil) or (b = nil) or (c = nil) or (e = nil) then Exit;
  Check((a.Anims[acEntrance].Effect = aeFade) and (a.Anims[acEntrance].Start = asClick) and (a.Anims[acEntrance].DurMs = 700), What + ': A fade on click 0.7 s');
  Check((b.Anims[acEntrance].Effect = aeFly) and (b.Anims[acEntrance].Dir = 0) and (b.Anims[acEntrance].Start = asWith), What + ': B fly in from the left, with previous');
  Check((c.Anims[acEntrance].Effect = aeWipe) and (c.Anims[acEntrance].Dir = 3) and c.Anims[acEntrance].ByPara, What + ': C wipe from the bottom by paragraph');
  Check((e.Anims[acEntrance].Effect = aeZoom) and (e.Anims[acEntrance].Start = asAfter) and (e.Anims[acEntrance].DelayMs = 250), What + ': E zoom after previous, delay');
  Check((a.Anims[acExit].Effect = aeFly) and (a.Anims[acExit].Dir = 2) and (a.Anims[acExit].Start = asClick), What + ': A flies out to the right on a click');
  Check((b.Anims[acEmphasis].Effect = aeSpin) and (b.Anims[acEmphasis].DurMs = 1000) and (b.Anims[acEmphasis].Start = asWith), What + ': B spins with previous');
  Check((e.Anims[acEmphasis].Effect = aeGrow) and (e.Anims[acExit].Effect = aeZoom), What + ': E grows, then zooms out');
  dd := Find(s, 'D'); f := Find(s, 'F'); g := Find(s, 'G');
  Check((dd <> nil) and (f <> nil) and (g <> nil), What + ': D, F and G found ' + BoolToStr(dd <> nil) + BoolToStr(f <> nil) + BoolToStr(g <> nil));
  if (dd <> nil) and (f <> nil) and (g <> nil) then
  begin
    Check((dd.Anims[acEntrance].Split = 1) and (dd.Anims[acEntrance].SplitPct = 20) and (dd.Anims[acExit].Split = 2), What + ': D by word 20 %, exits by letter');
    Check((f.Anims[acPath].Effect = aeLine) and (f.Anims[acPath].Dir = 2) and (f.Anims[acPath].Dist = 30), What + ': F line to the right, 30 %');
    Check((f.Anims[acEmphasis].Effect = aeNone) and (g.Anims[acEntrance].Effect = aeFade), What + ': G fades');
    Check((g.Anims[acEntrance].Trigger <> 0) and (g.Anims[acEntrance].Trigger = find(s, 'B').Uid), What + ': G starts when B is clicked');
  end;
  h := Find(s, 'H');
  Check(h <> nil, What + ': the animation of a group is kept');
  if h <> nil then
  begin
    Check(Length(GroupMemberIdx(s, h.Anims[acEntrance].Grp)) = 2, What + ': the group has its two objects');
    Check((h.Anims[acEntrance].Effect = aeWipe) and (h.Anims[acEntrance].Dir = 1), What + ': the group wipes in from the top');
  end;
  Check((a.Anims[acEntrance].Order < b.Anims[acEntrance].Order) and (b.Anims[acEntrance].Order < c.Anims[acEntrance].Order) and (c.Anims[acEntrance].Order < e.Anims[acEntrance].Order), What + ': order');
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
    o.Anims[acEntrance].Effect := aeFade; o.Anims[acEntrance].Start := asClick; o.Anims[acEntrance].DurMs := 700; o.Anims[acEntrance].Order := 1;
    o := d.AddShape(s, okEllipse, Rect100(6000, 1000, 4000, 3000)); o.Name := 'B';
    o.HasFill := True; o.FillColor := $C06030; o.FillSlot := -1;
    o.Anims[acEntrance].Effect := aeFly; o.Anims[acEntrance].Dir := 0; o.Anims[acEntrance].Start := asWith; o.Anims[acEntrance].DurMs := 500; o.Anims[acEntrance].Order := 2;
    o := d.AddText(s, Rect100(1000, 5000, 9000, 4000)); o.Name := 'C';
    o.Text.SetPlainText('one'#10'two'#10'three');
    o.Anims[acEntrance].Effect := aeWipe; o.Anims[acEntrance].Dir := 3; o.Anims[acEntrance].Start := asClick; o.Anims[acEntrance].DurMs := 500; o.Anims[acEntrance].Order := 3; o.Anims[acEntrance].ByPara := True;
    o := d.AddShape(s, okRect, Rect100(11000, 5000, 3000, 3000)); o.Name := 'E';
    o.HasFill := True; o.FillColor := $40A040; o.FillSlot := -1;
    o.Anims[acEntrance].Effect := aeZoom; o.Anims[acEntrance].Start := asAfter; o.Anims[acEntrance].DelayMs := 250; o.Anims[acEntrance].DurMs := 500; o.Anims[acEntrance].Order := 4;
    Check(o.Anims[acEntrance].Order = 4, 'order set');
    o.Anims[acEmphasis].Effect := aeGrow; o.Anims[acEmphasis].Start := asClick; o.Anims[acEmphasis].DurMs := 600; o.Anims[acEmphasis].Order := 8;
    o.Anims[acExit].Effect := aeZoom; o.Anims[acExit].Start := asAfter; o.Anims[acExit].DurMs := 400; o.Anims[acExit].Order := 9;
    Find(s, 'A').Anims[acExit].Effect := aeFly; Find(s, 'A').Anims[acExit].Dir := 2; Find(s, 'A').Anims[acExit].DurMs := 500; Find(s, 'A').Anims[acExit].Order := 6;
    Find(s, 'B').Anims[acEmphasis].Effect := aeSpin; Find(s, 'B').Anims[acEmphasis].DurMs := 1000; Find(s, 'B').Anims[acEmphasis].Start := asWith;
    Find(s, 'B').Anims[acEmphasis].Order := 7;
    o := d.AddText(s, Rect100(1000, 9000, 9000, 1000)); o.Name := 'D';
    o.Text.SetPlainText('alpha beta gamma');
    o.Anims[acEntrance].Effect := aeFade; o.Anims[acEntrance].Split := 1; o.Anims[acEntrance].SplitPct := 20; o.Anims[acEntrance].DurMs := 400; o.Anims[acEntrance].Order := 10;
    o.Anims[acExit].Effect := aeWipe; o.Anims[acExit].Split := 2; o.Anims[acExit].SplitPct := 10; o.Anims[acExit].DurMs := 300; o.Anims[acExit].Order := 13;
    o := d.AddShape(s, okRect, Rect100(8000, 9000, 1500, 1500)); o.Name := 'F';
    o.HasFill := True; o.FillColor := $808080; o.FillSlot := -1;
    o.Anims[acEntrance].Effect := aeAppear; o.Anims[acEntrance].Order := 11;
    o.Anims[acPath].Effect := aeLine; o.Anims[acPath].Dir := 2; o.Anims[acPath].Dist := 30; o.Anims[acPath].DurMs := 1000; o.Anims[acPath].Order := 12;
    Check(Abs(Length(MotionPathText(o.Anims[acPath])) - 20) < 8, 'the path text: ' + MotionPathText(o.Anims[acPath]));
    o := d.AddShape(s, okRect, Rect100(12000, 9000, 1500, 1500)); o.Name := 'G';
    o.HasFill := True; o.FillColor := $A0A0FF; o.FillSlot := -1;
    o.Anims[acEntrance].Effect := aeFade; o.Anims[acEntrance].DurMs := 500; o.Anims[acEntrance].Trigger := 1;
    o := d.AddShape(s, okRect, Rect100(16000, 9000, 1200, 1200)); o.Name := 'H1';
    o.HasFill := True; o.FillColor := $FF8080; o.FillSlot := -1;
    o.Group := 1;
    o.Anims[acEntrance].Effect := aeWipe; o.Anims[acEntrance].Dir := 1; o.Anims[acEntrance].DurMs := 500; o.Anims[acEntrance].Order := 14; o.Anims[acEntrance].Grp := 1;
    o := d.AddShape(s, okEllipse, Rect100(17500, 9000, 1200, 1200)); o.Name := 'H2';
    o.HasFill := True; o.FillColor := $80FF80; o.FillSlot := -1;
    o.Group := 1;
    Find(s, 'B').Uid := 1;
    Check(Find(s, 'C').Text.ParaCount = 3, 'C has 3 paragraphs: ' + IntToStr(Find(s, 'C').Text.ParaCount));
    items := BuildTimeline(s, gc);
    { A, B (click 1); C para 0 (click 2), C para 1 (click 3), C para 2 (click 4); E after (click 4);
      then A out (click 5) with B spinning (with it), E grows (click 6) and zooms out after it }
    Check(Length(items) = 16, 'sixteen effects, got ' + IntToStr(Length(items)));
    Check(gc = 12, 'twelve groups, got ' + IntToStr(gc));
    if Length(items) = 16 then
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
