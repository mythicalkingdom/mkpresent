program edit_test;
{$mode objfpc}{$H+}
{ The editing operations without a GUI: hit tests, move and resize with snapping, order of objects, slide operations, undo. }
uses SysUtils, Classes, uRich, uSlide, uSlideEdit;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin WriteLn('FAIL: ', msg); Inc(fails); end;
end;

function U(const s: UnicodeString): string;
begin
  Result := UTF8Encode(s);
end;

var
  d: TDeck;
  e: TDeckEditor;
  s: TSlide;
  o, o2: TSlideObject;
  r, r0: TRect100;
  i: Integer;
  sheet: TStyleDefArray;
  rn: TStyleRenames;
begin
  d := TDeck.Create;
  e := TDeckEditor.Create(d);
  try
    e.AddSlide('Title and Body');
    Check(d.SlideCount = 1, 'a slide');
    d.SetText(e.CurrentSlide.FindPlaceholder('title', 0), 'Hello', 'Title');
    d.SetText(e.CurrentSlide.FindPlaceholder('body', 0), 'one'#10'two', 'Body 1');
    e.ClearUndo;

    { hit testing }
    r := d.RectOf(e.CurrentSlide, e.CurrentSlide.FindPlaceholder('body', 0));
    i := e.ObjectAt(r.X + 100, r.Y + 100);
    Check((i >= 0) and (TSlideObject(e.CurrentSlide.Objects[i]).Placeholder = 'body'), 'click in the body hits the body');
    Check(e.ObjectAt(5, 5) = -1, 'click on the empty slide hits nothing');
    e.Selected := i;
    Check(e.SelectedObject <> nil, 'selected');
    Check(e.HandleAt(r.X, r.Y, 100) = hdNW, 'top left corner');
    Check(e.HandleAt(r.X + r.W, r.Y + r.H, 100) = hdSE, 'bottom right corner');
    Check(e.HandleAt(r.X + r.W div 2, r.Y, 100) = hdN, 'top middle');
    Check(e.HandleAt(r.X + r.W, r.Y + r.H div 2, 100) = hdE, 'right middle');
    Check(e.HandleAt(r.X + r.W div 2, r.Y + r.H div 2, 100) = hdBody, 'inside is the body');
    Check(e.HandleAt(r.X - 5000, r.Y - 5000, 100) = hdNone, 'far outside is nothing');

    { move without snapping }
    r0 := r;
    r := e.MoveResize(r0, hdBody, 1234, 567, False);
    Check((r.X = r0.X + 1234) and (r.Y = r0.Y + 567) and (r.W = r0.W) and (r.H = r0.H), 'move');
    Check(Length(e.Guides) = 0, 'no guides without snapping');
    { resize from the south east, and a minimum size }
    r := e.MoveResize(r0, hdSE, 1000, 500, False);
    Check((r.X = r0.X) and (r.W = r0.W + 1000) and (r.H = r0.H + 500), 'resize SE');
    r := e.MoveResize(r0, hdNW, r0.W + 5000, 0, False);
    Check(r.W = e.MinSize, 'never smaller than MinSize');
    Check(r.X + r.W = r0.X + r0.W, 'the right edge stays when the left one is dragged too far');

    { snapping: the left edge near the slide edge, and the middle near the slide middle }
    r := e.MoveResize(Rect100(1000, 2000, 4000, 3000), hdBody, -950, 0, True);
    Check(r.X = 0, 'snaps to the left edge of the slide, x=' + IntToStr(r.X));
    Check((Length(e.Guides) >= 1) and e.Guides[0].Vertical and (e.Guides[0].Pos = 0), 'reports the guide');
    r := e.MoveResize(Rect100(1000, 2000, 4000, 3000), hdBody, d.Width div 2 - 3000 - 100, 0, True);
    Check(r.X + r.W div 2 = d.Width div 2, 'the middle snaps to the middle of the slide');
    r := e.MoveResize(Rect100(3000, 9000, 4000, 1500), hdBody, 0, 0, True);
    Check(Length(e.Guides) = 0, 'far from any line: no snap');

    { setting a place overrides the layout; reset goes back }
    o := e.SelectedObject;
    Check(not o.HasGeom, 'a placeholder follows its layout at first');
    e.Push;
    e.SetRect(o, Rect100(500, 500, 6000, 4000));
    Check(o.HasGeom and (e.RectOfSelected.W = 6000), 'now it has a place of its own');
    e.ResetToLayout;
    Check(not e.SelectedObject.HasGeom, 'reset to layout');

    { objects and order }
    e.AddShape(okRect, Rect100(100, 100, 2000, 1000));
    Check(e.CurrentSlide.Objects.Count = 3, 'a shape added');
    Check(e.Selected = 2, 'the new object is selected');
    e.SendToBack;
    Check((e.Selected = 0) and (TSlideObject(e.CurrentSlide.Objects[0]).Kind = okRect), 'send to back');
    e.Forward;
    Check(e.Selected = 1, 'forward');
    e.BringToFront;
    Check(e.Selected = 2, 'to front');
    e.Backward;
    Check(e.Selected = 1, 'backward');
    e.DeleteSelected;
    Check((e.CurrentSlide.Objects.Count = 2) and (e.Selected = -1), 'deleted');
    e.Nudge(10, 20);
    Check(e.SelectedObject = nil, 'nudge with nothing selected does nothing');

    { undo and redo of the above }
    Check(e.CanUndo, 'can undo');
    e.Undo;
    Check(e.CurrentSlide.Objects.Count = 3, 'undo brings the shape back');
    e.Redo;
    Check(e.CurrentSlide.Objects.Count = 2, 'redo deletes it again');
    while e.CanUndo do e.Undo;
    Check(e.CurrentSlide.Objects.Count = 2, 'undone to the start: title and body');
    Check(U(e.CurrentSlide.FindPlaceholder('title', 0).Text.PlainText) = 'Hello', 'the text came back with it');
    Check(U(e.CurrentSlide.FindPlaceholder('body', 0).Text.PlainText) = 'one'#10'two', 'and the body text, style ' + e.CurrentSlide.FindPlaceholder('body', 0).Text.ParaStyleName(0));

    { a new style sheet: renamed styles are followed by the text of the frames, and undo brings all of it back }
    e.ClearUndo;
    sheet := d.Styles.StyleSheet;
    SetLength(rn, 1);
    rn[0].OldName := 'Title';
    rn[0].NewName := 'Heading';
    for i := 0 to High(sheet) do
      if sheet[i].Name = 'Title' then begin sheet[i].Name := 'Heading'; sheet[i].Para.V.Align := pgLeft; end;
    e.Push;
    d.ApplyStyleSheet(sheet, rn);
    Check(e.CurrentSlide.FindPlaceholder('title', 0).Text.ParaStyleName(0) = 'Heading', 'the frame follows the renamed style');
    Check(d.Styles.StyleSheet[0].Name <> '', 'the deck has the sheet');
    e.Undo;
    Check(e.CurrentSlide.FindPlaceholder('title', 0).Text.ParaStyleName(0) = 'Title', 'undo: the old style name is back');
    Check(d.Styles.FindStyle('Title', i), 'undo: the old sheet is back');
    Check(not d.Styles.FindStyle('Heading', i), 'undo: the new style is gone');
    e.ClearUndo;

    { slides }
    e.DuplicateSlide;
    Check((d.SlideCount = 2) and (e.SlideIndex = 1), 'duplicate: the copy is the current slide');
    Check(U(d.Slides[1].FindPlaceholder('title', 0).Text.PlainText) = 'Hello', 'the copy has the text');
    d.SetText(d.Slides[1].FindPlaceholder('title', 0), 'Copy', 'Title');
    Check(U(d.Slides[0].FindPlaceholder('title', 0).Text.PlainText) = 'Hello', 'the copy is independent');
    e.AddSlide('Lyrics');
    Check((d.SlideCount = 3) and (e.SlideIndex = 2) and (d.Slides[2].Layout = 'Lyrics'), 'a slide added after the current one');
    e.MoveSlideTo(0);
    Check((e.SlideIndex = 0) and (d.Slides[0].Layout = 'Lyrics'), 'move to the front');
    e.ToggleHidden;
    Check(d.Slides[0].Hidden, 'hidden');
    e.ChangeLayout('Title and Body');
    Check(d.Slides[0].Layout = 'Title and Body', 'layout changed');
    Check(d.SlideCount = 3, 'still three slides');
    e.SlideIndex := 1;
    e.ChangeLayout('Title Slide');
    Check(d.Slides[1].Layout = 'Title Slide', 'layout changed to Title Slide');
    Check(U(d.Slides[1].FindPlaceholder('title', 0).Text.PlainText) = 'Hello', 'the title text kept by a layout change');
    e.DeleteSlide;
    Check(d.SlideCount = 2, 'deleted');
    e.Undo;
    Check(d.SlideCount = 3, 'undo restores the deleted slide');
    while e.CanUndo do e.Undo;
    Check(d.SlideCount = 1, 'all the way back: one slide');
  finally
    e.Free;
    d.Free;
  end;
  if fails = 0 then WriteLn('edit_test: all passed') else begin WriteLn('edit_test: ', fails, ' FAILED'); Halt(1); end;
end.
