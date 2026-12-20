unit uDeckTheme;
{$mode objfpc}{$H+}
{ Changing the theme of a deck: whatever had an old theme colour or font gets the new one. }

interface

uses SysUtils, uRich, uSlide;

function ThemeEqual(const A, B: TDeckTheme): Boolean;
function ThemeToStr(const T: TDeckTheme): string;                   { for the file: RRGGBB,...|head font|body font }
function ThemeFromStr(const S: string; out T: TDeckTheme): Boolean;
{ the deck gets NewTheme: styles, default text, shapes, backgrounds and decor that used a colour of the old theme take
  the new one, and the fonts likewise (titles and subtitles follow the heading font) }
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

procedure MapObject(const M: TColorMap; O: TSlideObject);
begin
  if O.HasFill then O.FillColor := Mapped(M, O.FillColor);
  if O.HasLine then O.LineColor := Mapped(M, O.LineColor);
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
    if (cfColor in sheet[i].Char.Has) then sheet[i].Char.Color := Mapped(m, sheet[i].Char.Color);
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
    ms.Background := Mapped(m, ms.Background);
    for j := 0 to ms.Decor.Count - 1 do MapObject(m, TSlideObject(ms.Decor[j]));
  end;
  for k := 0 to Deck.SlideCount - 1 do
  begin
    sl := Deck.Slides[k];
    if sl.HasBg then sl.Bg := Mapped(m, sl.Bg);
    for j := 0 to sl.Objects.Count - 1 do MapObject(m, TSlideObject(sl.Objects[j]));
  end;
  Deck.Theme := NewTheme;
  Deck.SyncStyles;
end;

end.
