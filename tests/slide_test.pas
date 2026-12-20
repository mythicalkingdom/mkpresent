program slide_test;
{$mode objfpc}{$H+}
{ The deck model: layouts and placeholders, size changes (16:9, 4:3, portrait), styles reaching every frame. }
uses SysUtils, Classes, uRich, uSlide;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin WriteLn('FAIL: ', msg); Inc(fails); end;
end;

var
  d: TDeck;
  s, s2: TSlide;
  o, o2: TSlideObject;
  r, r2: TRect100;
  sd: TStyleDef;
  k: Integer;
begin
  d := TDeck.Create;
  try
    Check((d.Width = 28000) and (d.Height = 15750), '16:9 by default');
    Check(d.MasterCount = 1, 'one master');
    Check(d.FindMaster('Default') <> nil, 'master Default');

    s := d.AddSlide('Default', 'Title and Body');
    Check(d.SlideCount = 1, 'a slide');
    Check(s.Objects.Count = 2, 'title and body placeholders');
    o := s.FindPlaceholder('title', 0);
    Check(o <> nil, 'title placeholder found');
    o2 := s.FindPlaceholder('body', 0);
    Check(o2 <> nil, 'body placeholder found');
    Check(o.Text.ParaStyleName(0) = 'Title', 'title frame is in style Title');
    Check(o2.Text.ParaStyleName(0) = 'Body 1', 'body frame is in style Body 1');

    d.SetText(o2, 'one'#10'two'#10'three', 'Body 1');
    Check(o2.Text.ParaCount = 3, 'three paragraphs');
    Check(o2.Text.ParaStyle(0).ListKind = lkBullet, 'Body 1 is a bulleted list item');

    { placeholder follows the layout and the size }
    r := d.RectOf(s, o2);
    Check((r.X > 0) and (r.W > 0) and (r.X + r.W <= d.Width), 'body inside the slide');
    d.SetSize(Slide4x3W, Slide4x3H, False);
    r2 := d.RectOf(s, o2);
    Check(r2.W = r.W, '4:3: same width (same slide width)');
    Check(r2.H > r.H, '4:3: placeholder follows the taller slide (' + IntToStr(r.H) + ' -> ' + IntToStr(r2.H) + ')');
    d.SetSize(21000, 29700, False);       { A4 portrait }
    r2 := d.RectOf(s, o2);
    Check((r2.X + r2.W <= 21000) and (r2.Y + r2.H <= 29700), 'portrait: body still inside the slide');
    d.SetSize(Slide16x9W, Slide16x9H, False);
    Check(d.RectOf(s, o2).W = r.W, 'back to 16:9');

    { an object with a place of its own is kept, or stretched on request }
    o := d.AddText(s, Rect100(1000, 1000, 5000, 2000), 'Normal');
    d.SetSize(14000, 15750, True);
    Check((o.Geom.X = 500) and (o.Geom.W = 2500), 'ScaleContent stretches objects with their own place');
    d.SetSize(Slide16x9W, Slide16x9H, False);

    { overriding the place of a placeholder, then it no longer follows }
    o2.HasGeom := True;
    o2.Geom := Rect100(100, 100, 3000, 3000);
    d.SetSize(Slide4x3W, Slide4x3H, False);
    Check(d.RectOf(s, o2).W = 3000, 'an overridden placeholder keeps its place');
    o2.HasGeom := False;
    d.SetSize(Slide16x9W, Slide16x9H, False);

    { the style sheet reaches every frame }
    s2 := d.AddSlide('Default', 'Lyrics');
    Check(d.Styles.FindStyle('Lyric', k), 'style Lyric exists');
    sd := d.Styles.StyleAt(k);
    sd.Char.SizeHalfPt := 100;
    d.Styles.DefineStyle(sd);
    d.SyncStyles;
    Check(s2.FindPlaceholder('body', 0).Text.ResolveFormat(0, EmptyFormat).SizeHalfPt <> 0, 'frame resolves');
    Check(s2.FindPlaceholder('body', 0).Text.ResolveRun(0, 0).SizeHalfPt = 100, 'a changed style shows in the frame (50 pt)');
    Check(s.FindPlaceholder('body', 0).Text.ParaStyle(0).ListKind = lkBullet, 'text survives the style sync');

    { frame text width follows the object and its inset }
    Check(d.FrameTextWidthTw(s, s.FindPlaceholder('body', 0)) > 0, 'text width');

    { Scripture style has its Reference part; the sample styles of mkwrite are there for helpers }
    Check(Length(d.Styles.StyleParts('Scripture')) = 1, 'Scripture has a Reference part');
    Check(d.Styles.FindStyle('Bible Quote', k), 'Bible Quote is there for the helpers');

    d.MoveSlide(0, 1);
    Check(d.Slides[1] = s, 'slide moved');
    d.DeleteSlide(0);
    Check(d.SlideCount = 1, 'slide deleted');
  finally
    d.Free;
  end;
  if fails = 0 then WriteLn('slide_test: all passed') else begin WriteLn('slide_test: ', fails, ' FAILED'); Halt(1); end;
end.
