program group_test;
{$mode objfpc}{$H+}
{ groups of objects: selecting, grouping, pasting, ODP and PPTX round trips }
uses SysUtils, Classes, uSlide, uSlideEdit, uOdp, uPptxOut, uPptxIn, uSlidePdf;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

function Groups(S: TSlide): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to S.Objects.Count - 1 do Result := Result + IntToStr(TSlideObject(S.Objects[i]).Group) + ',';
end;

function Shapes(S: TSlide): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to S.Objects.Count - 1 do Result := Result + IntToStr(Ord(TSlideObject(S.Objects[i]).Kind)) + ',';
end;

var
  d, d2: TDeck;
  s: TSlide;
  ed: TDeckEditor;
  w: TStringList;
  i: Integer;
  before: string;
begin
  ForceDirectories('build/test');
  d := TDeck.Create;
  w := TStringList.Create;
  try
    s := d.AddSlide('Default', 'Title and Body');
    d.AddShape(s, okRect, Rect100(1000, 6000, 3000, 2000));       { 0 + placeholders... }
    d.AddShape(s, okEllipse, Rect100(5000, 6000, 3000, 2000));
    d.AddShape(s, okTriangle, Rect100(9000, 6000, 3000, 2000));
    d.AddShape(s, okDiamond, Rect100(13000, 6000, 3000, 2000));
    i := s.Objects.Count - 4;                                     { the first shape }
    ed := TDeckEditor.Create(d);
    try
      ed.SlideIndex := 0;
      ed.Selected := i;
      ed.ToggleSel(i + 2);
      Check(ed.SelCount = 2, 'two selected');
      Check(ed.CanGroup and not ed.CanUngroup, 'can group');
      ed.GroupSelected;
      Check(TSlideObject(s.Objects[i]).Kind = okEllipse, 'the ellipse stays below');
      Check((TSlideObject(s.Objects[i + 1]).Group <> 0) and (TSlideObject(s.Objects[i + 1]).Group = TSlideObject(s.Objects[i + 2]).Group),
        'members next to each other: ' + Groups(s));
      Check((TSlideObject(s.Objects[i + 1]).Kind = okRect) and (TSlideObject(s.Objects[i + 2]).Kind = okTriangle), 'order of the members kept');
      { a click on one selects both }
      ed.Selected := -1;
      ed.Selected := i + 1;
      Check(ed.SelCount = 2, 'selecting one selects the group');
      ed.Selected := i;
      Check(ed.SelCount = 1, 'a shape outside is alone');
      ed.ToggleSel(i + 1);
      Check(ed.SelCount = 3, 'shift adds the whole group');
      ed.ToggleSel(i + 2);
      Check(ed.SelCount = 1, 'shift again takes the whole group away');
      { copy and paste: a group of its own }
      ed.Selected := i + 1;
      ed.CopySelected;
      ed.PasteObject;
      Check(ed.SelCount = 2, 'pasted both');
      Check(TSlideObject(s.Objects[s.Objects.Count - 1]).Group <> TSlideObject(s.Objects[i + 1]).Group, 'a pasted group has its own number: ' + Groups(s));
      Check(TSlideObject(s.Objects[s.Objects.Count - 1]).Group <> 0, 'and it is a group');
      ed.Undo;
      s := d.Slides[0];
      Check(s.Objects.Count = i + 4, 'undo of the paste');
      ed.Selected := i + 1;
      Check(ed.CanUngroup, 'can ungroup');
      ed.UngroupSelected;
      Check(Groups(s) = StringReplace(Groups(s), '1', '0', [rfReplaceAll]), 'ungrouped: ' + Groups(s));
      ed.Selected := i + 1;
      Check(ed.SelCount = 1, 'one alone after ungroup');
      ed.Selected := i + 1;
      ed.ToggleSel(i + 3);
      ed.GroupSelected;
    finally
      ed.Free;
    end;
    s := d.Slides[0];
    before := Groups(s);
    SaveOdp(d, 'build/test/group.odp');
    d2 := TDeck.Create;
    try
      LoadOdp(d2, 'build/test/group.odp', w);
      Check(Groups(d2.Slides[0]) = before, 'odp: ' + Groups(d2.Slides[0]) + ' vs ' + before);
    finally
      d2.Free;
    end;
    SavePptx(d, 'build/test/group.pptx', w);
    d2 := TDeck.Create;
    try
      LoadPptx(d2, 'build/test/group.pptx', w);
      Check(Shapes(d2.Slides[0]) = Shapes(s), 'pptx: same objects ' + Shapes(d2.Slides[0]) + ' vs ' + Shapes(s));
      i := 0;
      Check(Pos('1', StringReplace(Groups(d2.Slides[0]), '0', '', [rfReplaceAll])) >= 0, 'pptx groups');
      Check((Length(StringReplace(Groups(d2.Slides[0]), '0,', '', [rfReplaceAll])) > 0), 'pptx: members are grouped: ' + Groups(d2.Slides[0]));
    finally
      d2.Free;
    end;
    ExportDeckPdf(d, 'build/test/group.pdf');
  finally
    w.Free;
    d.Free;
  end;
  if fails = 0 then WriteLn('group_test: all passed') else begin WriteLn('group_test: ', fails, ' FAILED'); Halt(1); end;
end.
