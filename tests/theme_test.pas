program theme_test;
{$mode objfpc}{$H+}
{ The theme: what had a theme colour or font takes the new one; undo; the file. }
uses SysUtils, Classes, uRich, uSlide, uSlideEdit, uDeckTheme, uOdp;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin WriteLn('FAIL: ', msg); Inc(fails); end;
end;

function StyleNamed(D: TDeck; const N: string): TStyleDef;
var
  a: TStyleDefArray;
  i: Integer;
begin
  a := D.Styles.StyleSheet;
  for i := 0 to High(a) do
    if a[i].Name = N then Exit(a[i]);
  Result := Default(TStyleDef);
end;

var
  d, d2: TDeck;
  t, t2: TDeckTheme;
  s: TSlide;
  o, own, same: TSlideObject;
  ed: TDeckEditor;
  w: TStringList;
  fn: string;
  st: TStyleDef;
begin
  d := TDeck.Create;
  try
    s := d.AddSlide('Default', 'Title and Body');
    o := d.AddShape(s, okRect, Rect100(1000, 1000, 5000, 3000));       { accent 1 by default }
    Check(o.FillColor = d.Theme.Colors[2], 'a new shape takes accent 1');
    own := d.AddShape(s, okEllipse, Rect100(1000, 5000, 3000, 3000));
    own.FillColor := $123456;                                          { a colour of its own }
    own.FillSlot := -1;
    own.HasLine := True;
    own.LineSlot := 0;                                                  { the text colour of the theme }
    own.LineColor := d.Theme.Colors[0];
    same := d.AddShape(s, okRect, Rect100(5000, 5000, 1000, 1000));    { the same value as accent 1, but picked by hand }
    same.FillSlot := -1;
    s.HasBg := True;
    s.Bg := d.Theme.Colors[1];
    s.BgSlot := 1;
    d.Masters[0].Decor.Add(d.CloneObject(o));

    { text: a run in a theme colour, one with the same value of its own }
    d.SetText(TSlideObject(s.Objects[0]), 'Heading words here', 'Title');
    TSlideObject(s.Objects[0]).Text.ApplyChar(DocPos(0, 0), DocPos(0, 7), PropsThemeColor(3, d.Theme.Colors[3]));
    TSlideObject(s.Objects[0]).Text.ApplyChar(DocPos(0, 8), DocPos(0, 13), PropsColor(d.Theme.Colors[3]));
    s.Notes.SetPlainText('note text');
    s.Notes.ApplyChar(DocPos(0, 0), DocPos(0, 4), PropsThemeColor(3, d.Theme.Colors[3]));

    d.Masters[0].HasTextColor := True;                                 { a master whose text is the theme's Background colour }
    d.Masters[0].TextColorSlot := 1;
    d.Masters[0].TextColor := d.Theme.Colors[1];
    d.SyncStyles;
    Check(TSlideObject(s.Objects[0]).Text.EffectiveAt(DocPos(0, 15)).Color = d.Theme.Colors[1], 'text takes the colour of its master');

    t := d.Theme;
    t.Colors[3] := $00A0A0;
    t.Colors[2] := $0050A0;
    t.Colors[0] := $101040;
    t.Colors[1] := $FAF5E6;
    t.HeadFont := 'DejaVu Serif';
    t.BodyFont := 'DejaVu Sans';
    ed := TDeckEditor.Create(d);
    try
      ed.Push;
      ApplyTheme(d, t);
      Check(o.FillColor = $0050A0, 'a shape in accent 1 follows it');
      Check(own.FillColor = $123456, 'a colour of its own stays');
      Check(own.LineColor = $101040, 'a line in the text colour follows it');
      Check(TSlideObject(d.Masters[0].Decor[0]).FillColor = $0050A0, 'decor follows too');
      Check(same.FillColor = DefaultTheme.Colors[2], 'a colour picked by hand stays, though it equals the theme colour');
      Check(TSlideObject(s.Objects[0]).Text.EffectiveAt(DocPos(0, 15)).Color = $FAF5E6, 'the text colour of a master follows the theme');
      Check(s.Bg = $FAF5E6, 'a background set to the theme background follows it');
      Check(d.Masters[0].Background = $FAF5E6, 'so does the background of the master');
      Check(d.Styles.DefaultAttrs.Color = $101040, 'default text colour');
      Check(d.Styles.DefaultAttrs.FontName = 'DejaVu Sans', 'default (body) font');
      st := StyleNamed(d, 'Title');
      Check((cfName in st.Char.Has) and (st.Char.FontName = 'DejaVu Serif'), 'titles take the heading font');
      st := StyleNamed(d, 'Subtitle');
      Check(st.Char.FontName = 'DejaVu Serif', 'subtitles too');
      Check(TSlideObject(s.Objects[0]).Text.EffectiveAt(DocPos(0, 3)).Color = $00A0A0, 'text in a theme colour follows it');
      Check(TSlideObject(s.Objects[0]).Text.EffectiveAt(DocPos(0, 10)).Color = DefaultTheme.Colors[3], 'text of the same value but its own does not');
      Check(s.Notes.EffectiveAt(DocPos(0, 1)).Color = $00A0A0, 'nor do notes');
      Check(ThemeEqual(d.Theme, t), 'the deck has the new theme');
      { a second change maps from the first }
      t2 := t;
      t2.Colors[2] := $00AA00;
      ApplyTheme(d, t2);
      Check(o.FillColor = $00AA00, 'and again');
      ed.Undo;
      Check(ThemeEqual(d.Theme, DefaultTheme), 'undo brings the theme back (' + ThemeToStr(d.Theme) + ')');
    finally
      ed.Free;
    end;
    { the command: a theme colour, one's own, none }
    ed := TDeckEditor.Create(d);
    try
      ed.SlideIndex := 0;
      ed.Selected := 4;                                                { the shape picked by hand }
      ed.SetShapeColor(True, 4, 0, False);
      with TSlideObject(d.Slides[0].Objects[4]) do
        Check((FillSlot = 4) and (FillColor = d.Theme.Colors[4]) and HasFill, 'fill: a theme colour');
      ed.SetShapeColor(True, -1, $445566, False);
      with TSlideObject(d.Slides[0].Objects[4]) do
        Check((FillSlot = -1) and (FillColor = $445566), 'fill: a colour of its own');
      ed.SetShapeColor(False, 0, 0, True);
      with TSlideObject(d.Slides[0].Objects[4]) do
        Check(not HasLine, 'outline: none');
    finally
      ed.Free;
    end;
    { after undo the objects are other copies: look again }
    o := TSlideObject(d.Slides[0].Objects[2]);
    Check((o.FillColor = DefaultTheme.Colors[2]) and (o.FillSlot = 2), 'the colour and the slot of the restored shape');

    ApplyTheme(d, t);
    fn := GetCurrentDir + '/build/test/theme.odp';
    ForceDirectories(ExtractFilePath(fn));
    SaveOdp(d, fn);
    d2 := TDeck.Create;
    w := TStringList.Create;
    try
      LoadOdp(d2, fn, w);
      Check(ThemeEqual(d2.Theme, t), 'the theme survives the file');
      Check((TSlideObject(d2.Slides[0].Objects[2]).FillSlot = 2) and (TSlideObject(d2.Slides[0].Objects[3]).FillSlot = -1) and
        (TSlideObject(d2.Slides[0].Objects[3]).LineSlot = 0), 'and so do the slots of the shapes');
      Check(TSlideObject(d2.Slides[0].Objects[0]).Text.EffectiveAt(DocPos(0, 3)).Color = $00A0A0, 'a text colour of the theme survives the file');
      d2.Theme := DefaultTheme;
      ApplyTheme(d2, DefaultTheme);
      Check(TSlideObject(d2.Slides[0].Objects[0]).Text.EffectiveAt(DocPos(0, 3)).Color = DefaultTheme.Colors[3], 'and still follows the theme after it');
      Check((d2.Slides[0].BgSlot = 1) and (d2.Masters[0].BackgroundSlot = 1), 'and of the backgrounds');
    finally
      w.Free;
      d2.Free;
    end;
    Check(not ThemeFromStr('nonsense', t2), 'a wrong theme text is refused');
    Check(not ThemeFromStr('1,2|a|b', t2), 'and one with too few colours');
  finally
    d.Free;
  end;
  if fails = 0 then WriteLn('theme_test: all passed') else begin WriteLn('theme_test: ', fails, ' FAILED'); Halt(1); end;
end.
