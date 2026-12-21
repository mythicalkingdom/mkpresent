program group_nest_test;
{$mode objfpc}{$H+}
{ a group in a group, and groups that turn: selecting, grouping, ungrouping one level, turning together, paste, round trips }
uses SysUtils, Classes, Math, uSlide, uSlideEdit, uRotate, uOdp, uPptxOut, uPptxIn, uSlidePdf;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

function Chains(S: TSlide): string;
var
  i: Integer;
  o: TSlideObject;
begin
  Result := '';
  for i := 0 to S.Objects.Count - 1 do
  begin
    o := TSlideObject(S.Objects[i]);
    if o.Placeholder <> '' then Continue;
    Result := Result + IntToStr(o.Group) + '/' + o.GroupUp + ' ';
  end;
end;

{ the shape of a pattern: the objects with the same top group get the same letter }
function Shape_(S: TSlide): string;
var
  i: Integer;
  o: TSlideObject;
begin
  Result := '';
  for i := 0 to S.Objects.Count - 1 do
  begin
    o := TSlideObject(S.Objects[i]);
    if o.Placeholder <> '' then Continue;
    if o.Group = 0 then Result := Result + '-'
    else if TopGroup(o) = o.Group then Result := Result + 'O'
    else Result := Result + 'N';
  end;
end;

var
  d, d2: TDeck;
  s: TSlide;
  ed: TDeckEditor;
  w: TStringList;
  i, f: Integer;
  o: TSlideObject;
  r0: TRect100;
  pat: string;
begin
  ForceDirectories('build/test');
  d := TDeck.Create;
  w := TStringList.Create;
  try
    s := d.AddSlide('Default', 'Title and Body');
    d.AddShape(s, okRect, Rect100(1000, 6000, 3000, 2000));
    d.AddShape(s, okEllipse, Rect100(5000, 6000, 3000, 2000));
    d.AddShape(s, okTriangle, Rect100(9000, 6000, 3000, 2000));
    d.AddShape(s, okDiamond, Rect100(13000, 6000, 3000, 2000));
    f := s.Objects.Count - 4;
    ed := TDeckEditor.Create(d);
    try
      ed.SlideIndex := 0;
      { group 1: rect + ellipse; then the group and the triangle go into a group of groups }
      ed.Selected := f; ed.ToggleSel(f + 1); ed.GroupSelected;
      Check(Shape_(s) = 'OO--', 'first group: ' + Shape_(s) + ' ' + Chains(s));
      ed.Selected := f;
      Check(ed.SelCount = 2, 'a click on a member selects the group');
      ed.ToggleSel(f + 2);
      Check(ed.SelCount = 3, 'the triangle too');
      Check(ed.CanGroup, 'a group and a shape can be grouped');
      ed.GroupSelected;
      o := TSlideObject(s.Objects[f]);
      Check((o.Group <> 0) and (o.GroupUp <> ''), 'the first members are in two groups: ' + Chains(s));
      Check((TSlideObject(s.Objects[f + 2]).Group <> 0) and (TSlideObject(s.Objects[f + 2]).GroupUp = ''), 'the triangle is in the outer group only: ' + Chains(s));
      Check(TopGroup(TSlideObject(s.Objects[f + 2])) = TopGroup(o), 'same outer group');
      ed.Selected := -1;
      ed.Selected := f + 1;
      Check(ed.SelCount = 3, 'a click selects the whole outer group');
      { turning the whole selection together: 90 degrees about the middle }
      r0 := ed.RectOfSelected;
      Check(ed.GroupRotatable, 'a group of shapes can turn');
      ed.RotateSelected(90, True);
      Check(TSlideObject(s.Objects[f]).Rotation = 90, 'members turned 90');
      Check((Abs((ed.RectOfSelected.X + ed.RectOfSelected.W / 2) - (r0.X + r0.W / 2)) <= 3) and (Abs((ed.RectOfSelected.Y + ed.RectOfSelected.H / 2) - (r0.Y + r0.H / 2)) <= 3),
        'the middle of the group stays');
      Check(ed.RectOfSelected.W < ed.RectOfSelected.H, 'the group is now taller than wide: ' + IntToStr(ed.RectOfSelected.W) + 'x' + IntToStr(ed.RectOfSelected.H));
      ed.RotateSelected(-90, True);
      Check((TSlideObject(s.Objects[f]).Rotation = 0) and (Abs(ed.RectOfSelected.W - r0.W) <= 4) and (Abs(ed.RectOfSelected.H - r0.H) <= 4),
        'turned back: ' + IntToStr(ed.RectOfSelected.W) + 'x' + IntToStr(ed.RectOfSelected.H));
      { a drag: BeginTurn / TurnBy from the start each time }
      ed.BeginTurn;
      ed.TurnBy(30);
      ed.TurnBy(45);
      Check(TSlideObject(s.Objects[f]).Rotation = 45, 'turn from the start, not on top of the last');
      ed.TurnBy(0);
      Check((TSlideObject(s.Objects[f]).Rotation = 0) and (TSlideObject(s.Objects[f]).Geom.X = 1000), 'and back to the start exactly');
      ed.RotateSelected(90, True);
      ed.Undo;
      s := d.Slides[0];
      Check(TSlideObject(s.Objects[f]).Rotation = 0, 'undo of the turn');
      { copy and paste keeps the nesting, with numbers of its own }
      ed.Selected := f;
      ed.CopySelected;
      ed.PasteObject;
      Check(s.Objects.Count = f + 7, 'pasted three');
      o := TSlideObject(s.Objects[s.Objects.Count - 3]);
      Check((o.Group <> 0) and (o.GroupUp <> '') and (o.Group <> TSlideObject(s.Objects[f]).Group) and (TopGroup(o) <> TopGroup(TSlideObject(s.Objects[f]))),
        'pasted nesting has new numbers: ' + Chains(s));
      ed.Undo;
      s := d.Slides[0];
      { ungroup: only the outer level goes }
      ed.Selected := f;
      ed.UngroupSelected;
      Check((TSlideObject(s.Objects[f]).Group <> 0) and (TSlideObject(s.Objects[f]).GroupUp = '') and (TSlideObject(s.Objects[f + 2]).Group = 0),
        'ungroup takes the outer group: ' + Chains(s));
      ed.Selected := -1;
      ed.Selected := f;
      Check(ed.SelCount = 2, 'the inner group is a group again');
      ed.Undo;
      s := d.Slides[0];
      Check(TSlideObject(s.Objects[f]).GroupUp <> '', 'undo of the ungroup: ' + Chains(s));
    finally
      ed.Free;
    end;
    s := d.Slides[0];
    pat := Chains(s);
    SaveOdp(d, 'build/test/gnest.odp');
    d2 := TDeck.Create;
    try
      LoadOdp(d2, 'build/test/gnest.odp', w);
      Check(Chains(d2.Slides[0]) = pat, 'odp: ' + Chains(d2.Slides[0]) + ' vs ' + pat);
    finally
      d2.Free;
    end;
    SavePptx(d, 'build/test/gnest.pptx', w);
    d2 := TDeck.Create;
    try
      LoadPptx(d2, 'build/test/gnest.pptx', w);
      Check(Shape_(d2.Slides[0]) = Shape_(s), 'pptx nesting: ' + Shape_(d2.Slides[0]) + ' vs ' + Shape_(s) + ' / ' + Chains(d2.Slides[0]));
    finally
      d2.Free;
    end;
    ExportDeckPdf(d, 'build/test/gnest.pdf');
  finally
    w.Free;
    d.Free;
  end;
  if fails = 0 then WriteLn('group_nest_test: all passed') else begin WriteLn('group_nest_test: ', fails, ' FAILED'); Halt(1); end;
end.
