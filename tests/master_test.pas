program master_test;
{$mode objfpc}{$H+}
{ Editing a master through a scratch deck: layouts as slides of frames, the decor as slide 0, and the way back. }
uses SysUtils, Classes, uRich, uSlide, uSlideEdit, uMasterEdit, uOdp;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin WriteLn('FAIL: ', msg); Inc(fails); end;
end;

var
  d, d2: TDeck;
  ms: TMasterSession;
  ed: TDeckEditor;
  m: TMaster;
  o: TSlideObject;
  li, n, k: Integer;
  s: TSlide;
  fn: string;
  w: TStringList;
  e2: TDeckEditor;
begin
  d := TDeck.Create;
  try
    s := d.AddSlide('Default', 'Title and Body');
    d.AddSlide('Default', 'Scripture');
    d.AddSlide('Default', 'Lyrics');
    n := Length(d.Masters[0].Layouts);
    ms := TMasterSession.Create(d, 0);
    try
      Check(ms.LayoutCount = n, 'a slide for each layout');
      Check(ms.Scratch.SlideCount = n + 1, 'and slide 0 for the master itself');
      Check(ms.LayoutName(1) = 'Title and Body', 'in the order of the master');
      o := ms.Scratch.Slides[ms.SlideOfLayout(2)].FindPlaceholder('title', 0);
      Check(o = nil, 'the Scripture slide has no title');
      o := ms.Scratch.Slides[ms.SlideOfLayout(1)].FindPlaceholder('body', 0);
      Check((o <> nil) and o.HasGeom and (o.Geom.W > 0), 'placeholders are frames with a place');

      { move the body of "Title and Body" and make the title taller; change the style and the anchor }
      ed := TDeckEditor.Create(ms.Scratch);
      try
        ed.SlideIndex := ms.SlideOfLayout(1);
        ed.Selected := ed.CurrentSlide.Objects.IndexOf(o);
        ed.Nudge(1000, 0);
        o.Anchor := vaMiddle;
        o.Text.SetParaStyle(0, o.Text.ParaCount - 1, 'Body 2');
        { a decor shape on slide 0 }
        ed.SlideIndex := 0;
        ed.AddShape(okRect, Rect100(0, 14750, 28000, 1000));
      finally
        ed.Free;
      end;
      ms.SyncDecor;
      ms.SetBackground($F0F0E0, -1);
      Check(ms.Scratch.FindMaster(WorkMasterName).Decor.Count = 1, 'the decor reaches the master the layouts are drawn with');

      { new layouts }
      li := ms.AddLayout('Two Things', -1);
      Check((ms.LayoutCount = n + 1) and (ms.Scratch.Slides[ms.SlideOfLayout(li)].FindPlaceholder('title', 0) <> nil), 'a new layout starts with a title');
      ms.AddPlaceholder(li, 'body');
      o := ms.AddPlaceholder(li, 'body');
      Check(o.PhIndex = 1, 'a second body is body 1');
      k := ms.AddLayout('Two Things', li);
      Check(ms.LayoutName(k) = 'Two Things 2', 'names stay unique');
      ms.RenameLayout(k, 'Copy');
      Check(ms.Scratch.Slides[ms.SlideOfLayout(k)].FindPlaceholder('body', 1) <> nil, 'a copy has the placeholders of its original');
      ms.DeleteLayout(k);
      Check(ms.LayoutCount = n + 1, 'delete a layout');
      ms.RenameLayout(2, 'Verse');                          { Scripture -> Verse }
      ms.DeleteLayout(3);                                   { Lyrics }
      ms.Commit;
    finally
      ms.Free;
    end;

    m := d.Masters[0];
    Check(m.Background = $F0F0E0, 'background written back');
    Check(m.Decor.Count = 1, 'decor written back');
    Check(m.FindLayout('Verse', k) and not m.FindLayout('Scripture', k) and not m.FindLayout('Lyrics', k), 'renamed and deleted layouts');
    Check(m.FindLayout('Two Things', li), 'new layout');
    Check(Length(m.Layouts[li].Places) = 3, 'with its three placeholders');
    m.FindLayout('Title and Body', li);
    Check((Length(m.Layouts[li].Places) = 2) and (m.Layouts[li].Places[1].Kind = 'body') and (m.Layouts[li].Places[1].Style = 'Body 2')
      and (m.Layouts[li].Places[1].Anchor = vaMiddle), 'the body: style and anchor');
    Check(m.Layouts[li].Places[1].Geom.L = 500 + Round(1000 * FracOne / d.Width), 'its place moved by the nudge');
    Check(d.Slides[1].Layout = 'Verse', 'a slide of a renamed layout follows it');
    Check(d.Slides[2].Layout = d.Masters[0].Layouts[0].Name, 'a slide of a deleted layout takes the first one');
    { the slide whose body had no place of its own now has the new one }
    Check(d.RectOf(d.Slides[0], d.Slides[0].FindPlaceholder('body', 0)).X > Round(500 * d.Width / FracOne), 'slides follow the new place');

    { undo of a master change, with the slides, through the editor's snapshots }
    e2 := TDeckEditor.Create(d);
    try
      e2.Push;
      d.Masters[0].Background := $000000;
      d.Masters[0].Layouts[0].Name := 'Changed';
      e2.Undo;
      Check((d.Masters[0].Background = $F0F0E0) and (d.Masters[0].Layouts[0].Name <> 'Changed'), 'undo brings the master back');
      Check(d.FindMaster('Default') <> nil, 'masters keep their names');
    finally
      e2.Free;
    end;

    { saved and read again }
    fn := GetCurrentDir + '/build/test/master.odp';
    ForceDirectories(ExtractFilePath(fn));
    SaveOdp(d, fn);
    d2 := TDeck.Create;
    w := TStringList.Create;
    try
      LoadOdp(d2, fn, w);
      Check(d2.Masters[0].FindLayout('Two Things', li) and (Length(d2.Masters[0].Layouts[li].Places) = 3), 'the layouts survive the file');
    finally
      w.Free;
      d2.Free;
    end;
  finally
    d.Free;
  end;
  if fails = 0 then WriteLn('master_test: all passed') else begin WriteLn('master_test: ', fails, ' FAILED'); Halt(1); end;
end.
