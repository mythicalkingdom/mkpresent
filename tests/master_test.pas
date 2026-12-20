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

function HasField(O: TSlideObject; K: TFieldKind): Boolean;
var
  p: TPara;
  j: Integer;
begin
  Result := False;
  if (O = nil) or (O.Text = nil) then Exit;
  p := O.Text.ParaAt(0);
  for j := 0 to High(p.Runs) do
    if p.Runs[j].Fmt.Field = K then Result := True;
end;

var
  d, d2: TDeck;
  ms: TMasterSession;
  ed: TDeckEditor;
  m: TMaster;
  o: TSlideObject;
  li, n, k, k1i: Integer;
  k1, k2, k3: Boolean;
  nm: string;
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
    Check((Length(m.Layouts[li].Places) = 5) and (m.Layouts[li].Places[1].Kind = 'body') and (m.Layouts[li].Places[1].Style = 'Body 2')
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

    { text on the master: a caption on every slide }
    o := TSlideObject.Create(okText);
    o.HasGeom := True;
    o.Geom := Rect100(1000, 14000, 10000, 1200);
    o.Placeholder := '';
    d.PrepareFrame(o);
    d.SetText(o, 'Grace Community Church', 'Caption');
    o.Text.ApplyChar(DocPos(0, 0), DocPos(0, 5), PropsFlag(ffBold, True));
    o.Text.ApplyChar(DocPos(0, 6), DocPos(0, 15), PropsThemeColor(3, d.Theme.Colors[3]));
    d.Masters[0].Decor.Add(o);
    d.Slides[0].Layout := 'Two Things';

    { the number and the date of a slide are fields of the placeholders }
    li := d.Masters[0].AddLayout('Numbered');
    d.Masters[0].AddPlace(li, 'body', 0, 500, 700, 9000, 7000, 'Body 1', vaTop);
    d.Masters[0].AddPlace(li, 'number', 0, 8000, 9200, 1500, 600, 'Footer', vaMiddle);
    d.Masters[0].AddPlace(li, 'date', 0, 500, 9200, 3000, 600, 'Footer', vaMiddle);
    d.AddSlide('Default', 'Numbered', -1);
    Check((d.Slides[d.SlideCount - 1].FindPlaceholder('number', 0) = nil) and (d.Slides[d.SlideCount - 1].FindPlaceholder('date', 0) = nil), 'a new slide has no number and no date');
    d.SetFooterItems(d.Slides[d.SlideCount - 1], True, True, False, '');
    Check(HasField(d.Slides[d.SlideCount - 1].FindPlaceholder('number', 0), fkPage), 'a slide number placeholder holds the page field');
    Check(HasField(d.Slides[d.SlideCount - 1].FindPlaceholder('date', 0), fkDate), 'a date placeholder holds the date field');

    { saved and read again }
    fn := GetCurrentDir + '/build/test/master.odp';
    ForceDirectories(ExtractFilePath(fn));
    SaveOdp(d, fn);
    d2 := TDeck.Create;
    w := TStringList.Create;
    try
      LoadOdp(d2, fn, w);
      Check(d2.Masters[0].FindLayout('Two Things', li) and (Length(d2.Masters[0].Layouts[li].Places) = 3), 'the layouts survive the file');
      Check(w.Count = 0, 'no warnings: ' + w.Text);
      Check(HasField(d2.Slides[d2.SlideCount - 1].FindPlaceholder('number', 0), fkPage) and HasField(d2.Slides[d2.SlideCount - 1].FindPlaceholder('date', 0), fkDate), 'the fields survive the file');
      k := d2.Masters[0].Decor.Count;
      Check(k = 2, 'the decor has its shape and its caption: ' + IntToStr(k));
      if k = 2 then
      begin
        o := TSlideObject(d2.Masters[0].Decor[1]);
        Check((o.Kind = okText) and (o.Text <> nil) and (UTF8Encode(o.Text.ParaText(0)) = 'Grace Community Church'), 'the text of the caption');
        Check(ffBold in o.Text.EffectiveAt(DocPos(0, 2)).Flags, 'its bold');
        Check(not (ffBold in o.Text.EffectiveAt(DocPos(0, 10)).Flags), 'and no bold elsewhere');
        Check(o.Text.ParaStyleName(0) = 'Caption', 'its style');
        Check(o.Geom.Y = 14000, 'its place');
      end;
    finally
      w.Free;
      d2.Free;
    end;
  finally
    d.Free;
  end;
  { header and footer: the number, the date and the footer text of a slide }
  d := TDeck.Create;
  try
    d.AddSlide('Default', 'Title and Body', -1);
    d.AddSlide('Default', 'Title and Body', -1);
    d.AddSlide('Default', 'Title Slide', -1);
    Check(d.Slides[0].FindPlaceholder('footer', 0) = nil, 'the footer of a layout is not on a new slide');
    ed := TDeckEditor.Create(d);
    try
      ed.SlideIndex := 0;
      ed.HeaderFooter(True, True, True, 'Grace Community', False);
      Check(HasField(d.Slides[0].FindPlaceholder('number', 0), fkPage) and HasField(d.Slides[0].FindPlaceholder('date', 0), fkDate), 'number and date');
      Check(UTF8Encode(d.Slides[0].FindPlaceholder('footer', 0).Text.ParaText(0)) = 'Grace Community', 'the footer text');
      Check(d.Slides[1].FindPlaceholder('number', 0) = nil, 'not on the other slides');
      d.FooterItems(d.Slides[0], k1, k2, k3, nm);
      Check(k1 and k2 and k3 and (nm = 'Grace Community'), 'the state is read back');
      ed.HeaderFooter(True, False, True, '', True);
      Check((d.Slides[1].FindPlaceholder('number', 0) <> nil) and (d.Slides[1].FindPlaceholder('date', 0) = nil) and (d.Slides[0].FindPlaceholder('date', 0) = nil), 'all slides');
      Check(d.Slides[2].FindPlaceholder('number', 0) = nil, 'a layout without a place for it: nothing');
      Check(UTF8Encode(d.Slides[0].FindPlaceholder('footer', 0).Text.ParaText(0)) = 'Grace Community', 'an empty text leaves the footer as it was');
      ed.SlideIndex := 0;
      ed.ChangeLayout('Lyrics');
      Check(d.Slides[0].FindPlaceholder('number', 0) <> nil, 'the number stays when the layout changes');
      ed.Undo;
      Check(d.Slides[0].Layout = 'Title and Body', 'undo of the layout change');
      ed.HeaderFooter(False, False, False, '', True);
      Check((d.Slides[0].FindPlaceholder('number', 0) = nil) and (d.Slides[1].FindPlaceholder('footer', 0) = nil), 'hide them');
      ed.Undo;
      Check(d.Slides[1].FindPlaceholder('number', 0) <> nil, 'undo');
    finally
      ed.Free;
    end;
    fn := GetCurrentDir + '/build/test/footer.odp';
    SaveOdp(d, fn);
    d2 := TDeck.Create;
    w := TStringList.Create;
    try
      LoadOdp(d2, fn, w);
      d2.Masters[0].FindLayout('Title and Body', li);
      k := 0;
      for k1i := 0 to High(d2.Masters[0].Layouts[li].Places) do
        if d2.Masters[0].Layouts[li].Places[k1i].Optional then Inc(k);
      Check(k = 3, 'the optional places survive the file: ' + IntToStr(k));
    finally
      w.Free;
      d2.Free;
    end;
  finally
    d.Free;
  end;

  { several masters }
  d := TDeck.Create;
  try
    d.AddSlide('Default', 'Title and Body', -1);
    d.AddSlide('Default', 'Scripture', -1);
    d.SetText(d.Slides[0].FindPlaceholder('title', 0), 'Kept title', 'Title');
    ed := TDeckEditor.Create(d);
    try
      ed.NewMaster('Default', 'Dark');
      Check(d.MasterCount = 2, 'a copy of a master');
      ed.NewMaster('Default', 'dark');
      Check(d.MasterCount = 2, 'a name that is taken is refused');
      d.FindMaster('Dark').Background := $101010;
      d.FindMaster('Dark').BackgroundSlot := -1;
      d.FindMaster('Dark').HasTextColor := True;
      d.FindMaster('Dark').TextColor := $F0F0F0;
      d.FindMaster('Dark').TextColorSlot := -1;
      Check(d.Slides[0].FindPlaceholder('title', 0).Text.EffectiveAt(DocPos(0, 2)).Color = $202020, 'before: dark text on the first master');
      ed.SlideIndex := 0;
      ed.ChangeMaster('Dark', False);
      Check(d.Slides[0].FindPlaceholder('title', 0).Text.EffectiveAt(DocPos(0, 2)).Color = $F0F0F0, 'a master with a text colour: its slides have it');
      Check(d.Slides[1].FindPlaceholder('body', 0).Text.EffectiveAt(DocPos(0, 0)).Color = $202020, 'the slides of the other master do not');
      Check((d.Slides[0].Master = 'Dark') and (d.Slides[0].Layout = 'Title and Body') and (d.Slides[1].Master = 'Default'), 'one slide changes master, same layout');
      Check(UTF8Encode(d.Slides[0].FindPlaceholder('title', 0).Text.ParaText(0)) = 'Kept title', 'and keeps its text');
      ed.ChangeMaster('Dark', True);
      Check((d.Slides[1].Master = 'Dark') and (d.Slides[1].Layout = 'Scripture'), 'all slides');
      Check(d.Slides[1].FindPlaceholder('body', 0).Text.EffectiveAt(DocPos(0, 0)).Color = $F0F0F0, 'the text colour with them');
      ed.RenameMaster('Dark', 'Night');
      d.FindMaster('Night').TextColorSlot := 1;                  { the theme's Background colour }
      d.FindMaster('Night').TextColor := d.Theme.Colors[1];
      Check((d.Slides[0].Master = 'Night') and (d.FindMaster('Night') <> nil) and (d.FindMaster('Dark') = nil), 'rename: the slides follow');
      fn := GetCurrentDir + '/build/test/masters2.odp';
      SaveOdp(d, fn);
      d2 := TDeck.Create;
      w := TStringList.Create;
      try
        LoadOdp(d2, fn, w);
        Check((d2.MasterCount = 2) and (d2.FindMaster('Night') <> nil) and (d2.Slides[1].Master = 'Night') and (d2.FindMaster('Night').Background = $101010),
          'two masters survive the file');
        Check(d2.FindMaster('Night').HasTextColor and (d2.FindMaster('Night').TextColorSlot = 1) and (d2.FindMaster('Night').TextColor = d.Theme.Colors[1]), 'the text colour of a master survives the file');
        Check(d2.Slides[0].FindPlaceholder('title', 0).Text.EffectiveAt(DocPos(0, 2)).Color = d.Theme.Colors[1], 'and reaches the text of its slides');
      finally
        w.Free;
        d2.Free;
      end;
      ed.DeleteMaster('Night');
      Check((d.MasterCount = 1) and (d.Slides[0].Master = 'Default') and (d.Slides[1].Master = 'Default'), 'delete: its slides move to the other master');
      ed.DeleteMaster('Default');
      Check(d.MasterCount = 1, 'the last master stays');
      ed.Undo;
      Check((d.MasterCount = 2) and (d.Slides[0].Master = 'Night'), 'undo of the delete');
    finally
      ed.Free;
    end;
  finally
    d.Free;
  end;
  if fails = 0 then WriteLn('master_test: all passed') else begin WriteLn('master_test: ', fails, ' FAILED'); Halt(1); end;
end.
