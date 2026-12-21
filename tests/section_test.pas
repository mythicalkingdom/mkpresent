program section_test;
{$mode objfpc}{$H+}
{ sections of a deck: editing rules, ODP and PPTX round trips }
uses SysUtils, Classes, uSlide, uSlideEdit, uOdp, uPptxOut, uPptxIn;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

function Names(D: TDeck): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to D.SlideCount - 1 do Result := Result + '[' + D.Slides[i].Section + ']';
end;

var
  d, d2: TDeck;
  ed: TDeckEditor;
  w: TStringList;
  i: Integer;
begin
  ForceDirectories('build/test');
  d := TDeck.Create;
  w := TStringList.Create;
  try
    for i := 1 to 6 do d.AddSlide('Default', 'Title and Body');
    ed := TDeckEditor.Create(d);
    try
      ed.SetSection(0, 'Welcome');
      ed.SetSection(3, 'Message');
      Check(Names(d) = '[Welcome][][][Message][][]', 'sections set: ' + Names(d));
      { a slide moves between sections, the headers stay where they are }
      ed.SlideIndex := 2;
      ed.MoveSlideTo(4);
      Check(Names(d) = '[Welcome][][][Message][][]', 'a move keeps the sections in their places: ' + Names(d));
      { deleting the first slide of a section hands the name on }
      ed.SlideIndex := 3;
      ed.DeleteSlide;
      Check(Names(d) = '[Welcome][][][Message][]', 'delete hands the name on: ' + Names(d));
      { a copy does not start a section }
      ed.SlideIndex := 2;
      ed.DuplicateSlide;
      Check(Names(d) = '[Welcome][][][][Message][]', 'duplicate: ' + Names(d));
      ed.Undo;
      Check(Names(d) = '[Welcome][][][Message][]', 'undo: ' + Names(d));
      ed.SetSection(3, '');
      Check(Names(d) = '[Welcome][][][][]', 'removed: ' + Names(d));
      ed.SetSection(3, 'Message & Prayer');
    finally
      ed.Free;
    end;
    SaveOdp(d, 'build/test/sections.odp');
    d2 := TDeck.Create;
    try
      LoadOdp(d2, 'build/test/sections.odp', w);
      Check(Names(d2) = Names(d), 'odp: ' + Names(d2));
    finally
      d2.Free;
    end;
    SavePptx(d, 'build/test/sections.pptx', w);
    d2 := TDeck.Create;
    try
      LoadPptx(d2, 'build/test/sections.pptx', w);
      Check(Names(d2) = Names(d), 'pptx: ' + Names(d2));
    finally
      d2.Free;
    end;
  finally
    w.Free;
    d.Free;
  end;
  if fails = 0 then WriteLn('section_test: all passed') else begin WriteLn('section_test: ', fails, ' FAILED'); Halt(1); end;
end.
