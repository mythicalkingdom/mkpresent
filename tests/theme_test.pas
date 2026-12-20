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
  o, own: TSlideObject;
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
    own.HasLine := True;
    own.LineColor := d.Theme.Colors[0];                                 { the text colour }
    s.HasBg := True;
    s.Bg := d.Theme.Colors[1];
    d.Masters[0].Decor.Add(d.CloneObject(o));

    t := d.Theme;
    t.Colors[2] := $0050A0;
    t.Colors[0] := $101040;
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
      Check(s.Bg = d.Theme.Colors[1], 'the background colour did not change');
      Check(d.Styles.DefaultAttrs.Color = $101040, 'default text colour');
      Check(d.Styles.DefaultAttrs.FontName = 'DejaVu Sans', 'default (body) font');
      st := StyleNamed(d, 'Title');
      Check((cfName in st.Char.Has) and (st.Char.FontName = 'DejaVu Serif'), 'titles take the heading font');
      st := StyleNamed(d, 'Subtitle');
      Check(st.Char.FontName = 'DejaVu Serif', 'subtitles too');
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
    { after undo the objects are other copies: look again }
    o := TSlideObject(d.Slides[0].Objects[2]);
    Check(o.FillColor = DefaultTheme.Colors[2], 'the colour of the restored shape');

    ApplyTheme(d, t);
    fn := GetCurrentDir + '/build/test/theme.odp';
    ForceDirectories(ExtractFilePath(fn));
    SaveOdp(d, fn);
    d2 := TDeck.Create;
    w := TStringList.Create;
    try
      LoadOdp(d2, fn, w);
      Check(ThemeEqual(d2.Theme, t), 'the theme survives the file');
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
