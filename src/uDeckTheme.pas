unit uDeckTheme;
{$mode objfpc}{$H+}
{ Changing the theme of a deck: whatever had an old theme colour or font gets the new one. }

interface

uses SysUtils, uRich, uSlide, uGradient;

function ThemeEqual(const A, B: TDeckTheme): Boolean;
function ThemeToStr(const T: TDeckTheme): string;                   { for the file: RRGGBB,...|head font|body font }
function ThemeFromStr(const S: string; out T: TDeckTheme): Boolean;
{ the deck gets NewTheme: shapes, backgrounds and decor that are set to a colour of the theme (their slot) take its new
  colour; text, in styles and in frames, that is set to a colour of the theme (TCharProps.ColorSlot) follows it too; the
  default text colour and the fonts of the old theme are carried over by value; titles and subtitles follow the heading font }
procedure ApplyTheme(Deck: TDeck; const NewTheme: TDeckTheme);

implementation

function ThemeEqual(const A, B: TDeckTheme): Boolean;
var
  i: Integer;
begin
  Result := (A.HeadFont = B.HeadFont) and (A.BodyFont = B.BodyFont);
  for i := 0 to 7 do
    if A.Colors[i] <> B.Colors[i] then Result := False;
end;

function ThemeToStr(const T: TDeckTheme): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to 7 do
  begin
    if i > 0 then Result := Result + ',';
    Result := Result + IntToHex(T.Colors[i], 6);
  end;
  Result := Result + '|' + T.HeadFont + '|' + T.BodyFont;
end;

function ThemeFromStr(const S: string; out T: TDeckTheme): Boolean;
var
  a, b, i, k: Integer;
  cols: string;
  v: Int64;
begin
  T := DefaultTheme;
  Result := False;
  a := Pos('|', S);
  if a = 0 then Exit;
  b := Pos('|', Copy(S, a + 1, MaxInt));
  if b = 0 then Exit;
  b := b + a;
  cols := Copy(S, 1, a - 1);
  for i := 0 to 7 do
  begin
    k := Pos(',', cols);
    if k = 0 then k := Length(cols) + 1;
    if not TryStrToInt64('$' + Copy(cols, 1, k - 1), v) then Exit;
    T.Colors[i] := v and $FFFFFF;
    Delete(cols, 1, k);
  end;
  if Copy(S, a + 1, b - a - 1) <> '' then T.HeadFont := Copy(S, a + 1, b - a - 1);
  if Copy(S, b + 1, MaxInt) <> '' then T.BodyFont := Copy(S, b + 1, MaxInt);
  Result := True;
end;

type
  TColorMap = record
    Old, New: array[0..7] of Cardinal;
    N: Integer;
  end;

function Mapped(const M: TColorMap; C: Cardinal): Cardinal;
var
  i: Integer;
begin
  for i := 0 to M.N - 1 do
    if M.Old[i] = C then Exit(M.New[i]);
  Result := C;
end;

{ an object, a background: what refers to the theme gets the colour of its slot }
procedure Resolve(const T: TDeckTheme; O: TSlideObject);
var
  i: Integer;
begin
  if (O.FillSlot >= 0) and (O.FillSlot <= 7) then O.FillColor := T.Colors[O.FillSlot];
  if (O.LineSlot >= 0) and (O.LineSlot <= 7) then O.LineColor := T.Colors[O.LineSlot];
  if O.Grad.Active then GradientApplyTheme(O.Grad, T.Colors);
  if O.Cells <> nil then
    for i := 0 to O.Cells.Count - 1 do Resolve(T, TSlideObject(O.Cells[i]));
end;

procedure ApplyTheme(Deck: TDeck; const NewTheme: TDeckTheme);
var
  old: TDeckTheme;
  m: TColorMap;
  i, j, k: Integer;
  sheet: TStyleDefArray;
  a: TCharAttrs;
  ms: TMaster;
  sl: TSlide;
  cols: array[0..7] of Cardinal;
begin
  old := Deck.Theme;
  m.N := 0;
  for i := 0 to 7 do
    if old.Colors[i] <> NewTheme.Colors[i] then
    begin
      m.Old[m.N] := old.Colors[i];
      m.New[m.N] := NewTheme.Colors[i];
      Inc(m.N);
    end;

  { styles }
  sheet := Deck.Styles.StyleSheet;
  for i := 0 to High(sheet) do
  begin
    if (cfName in sheet[i].Char.Has) then
    begin
      if sheet[i].Char.FontName = old.HeadFont then sheet[i].Char.FontName := NewTheme.HeadFont
      else if sheet[i].Char.FontName = old.BodyFont then sheet[i].Char.FontName := NewTheme.BodyFont;
    end;
    if (old.HeadFont <> NewTheme.HeadFont) and ((sheet[i].Role = 'title') or (sheet[i].Role = 'subtitle')) then
    begin
      sheet[i].Char.Has := sheet[i].Char.Has + [cfName];
      sheet[i].Char.FontName := NewTheme.HeadFont;
    end;
  end;
  Deck.ApplyStyleSheet(sheet, nil);
  a := Deck.Styles.DefaultAttrs;
  a.Color := Mapped(m, a.Color);
  if a.FontName = old.BodyFont then a.FontName := NewTheme.BodyFont;
  Deck.Styles.DefaultAttrs := a;

  { shapes, backgrounds, decor }
  for k := 0 to Deck.MasterCount - 1 do
  begin
    ms := Deck.Masters[k];
    if (ms.BackgroundSlot >= 0) and (ms.BackgroundSlot <= 7) then ms.Background := NewTheme.Colors[ms.BackgroundSlot];
    if ms.BgGrad.Active then GradientApplyTheme(ms.BgGrad, NewTheme.Colors);
    if (ms.TextColorSlot >= 0) and (ms.TextColorSlot <= 7) then ms.TextColor := NewTheme.Colors[ms.TextColorSlot];
    for j := 0 to ms.Decor.Count - 1 do Resolve(NewTheme, TSlideObject(ms.Decor[j]));
  end;
  for k := 0 to Deck.SlideCount - 1 do
  begin
    sl := Deck.Slides[k];
    if sl.HasBg and (sl.BgSlot >= 0) and (sl.BgSlot <= 7) then sl.Bg := NewTheme.Colors[sl.BgSlot];
    if sl.BgGrad.Active then GradientApplyTheme(sl.BgGrad, NewTheme.Colors);
    for j := 0 to sl.Objects.Count - 1 do Resolve(NewTheme, TSlideObject(sl.Objects[j]));
  end;
  Deck.Theme := NewTheme;
  Deck.SyncStyles;
  { text set to a colour of the theme: in the styles, the frames, the notes }
  for i := 0 to 7 do cols[i] := NewTheme.Colors[i];
  Deck.Styles.ApplyThemeColors(cols);
  for k := 0 to Deck.MasterCount - 1 do
    for j := 0 to Deck.Masters[k].Decor.Count - 1 do
      if TSlideObject(Deck.Masters[k].Decor[j]).Text <> nil then TSlideObject(Deck.Masters[k].Decor[j]).Text.ApplyThemeColors(cols);
  for k := 0 to Deck.SlideCount - 1 do
  begin
    Deck.Slides[k].Notes.ApplyThemeColors(cols);
    for j := 0 to Deck.Slides[k].Objects.Count - 1 do
      for i := 0 to TSlideObject(Deck.Slides[k].Objects[j]).FrameCount - 1 do
        TSlideObject(Deck.Slides[k].Objects[j]).FrameText(i).ApplyThemeColors(cols);
  end;
end;

end.
