program slidepdf_test;
{$mode objfpc}{$H+}
{ Exports decks to PDF and reads them back with poppler (pdfinfo, pdftotext) when it is installed: page count, the
  page size of 16:9, 4:3 and portrait decks, and the text of each slide. }
uses SysUtils, Classes, uRich, uSlide, uSlidePdf;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin WriteLn('FAIL: ', msg); Inc(fails); end;
end;

function Sh(const cmd: string): string;
var
  sl: TStringList;
begin
  Result := '';
  if ExecuteProcess('/bin/sh', ['-c', cmd + ' > build/test/sh.out 2>&1']) <> 0 then Exit;
  sl := TStringList.Create;
  try
    sl.LoadFromFile('build/test/sh.out');
    Result := sl.Text;
  finally
    sl.Free;
  end;
end;

{ the Nth word after Key on its line of pdfinfo's output, as a number }
function Field(const Info, Key: string; N: Integer): Double;
var
  sl: TStringList;
  i, k: Integer;
  w: TStringList;
begin
  Result := -1;
  sl := TStringList.Create;
  w := TStringList.Create;
  try
    sl.Text := Info;
    for i := 0 to sl.Count - 1 do
      if Pos(Key, sl[i]) = 1 then
      begin
        w.Delimiter := ' ';
        w.StrictDelimiter := True;
        w.DelimitedText := Trim(Copy(sl[i], Length(Key) + 1, MaxInt));
        for k := w.Count - 1 downto 0 do if w[k] = '' then w.Delete(k);
        if N - 1 < w.Count then Result := StrToFloatDef(w[N - 1], -1, DefaultFormatSettings);
        Exit;
      end;
  finally
    w.Free;
    sl.Free;
  end;
end;

function Deck3(W, H: Integer): TDeck;
var
  s: TSlide;
  o: TSlideObject;
begin
  Result := TDeck.Create;
  Result.Title := 'Test deck';
  Result.SetSize(W, H, False);
  s := Result.AddSlide('Default', 'Title Slide');
  Result.SetText(s.FindPlaceholder('title', 0), 'Welcome to church', 'Title');
  Result.SetText(s.FindPlaceholder('subtitle', 0), 'Sunday morning', 'Subtitle');
  s := Result.AddSlide('Default', 'Title and Body');
  Result.SetText(s.FindPlaceholder('title', 0), 'Announcements', 'Title');
  Result.SetText(s.FindPlaceholder('body', 0), 'Potluck after the service'#10'Choir practice Thursday', 'Body 1');
  o := Result.AddShape(s, okRect, Rect100(1000, 13500, 4000, 1000));
  o.FillColor := $3D5A8A;
  s := Result.AddSlide('Default', 'Scripture');
  Result.SetText(s.FindPlaceholder('body', 0), 'But seek ye first the kingdom of God, and his righteousness.', 'Scripture');
  Result.SetText(s.FindPlaceholder('footer', 0), 'Matthew 6:33', 'Caption');
  s := Result.AddSlide('Default', 'Lyrics');
  s.Hidden := True;
  Result.SetText(s.FindPlaceholder('body', 0), 'Hidden slide text', 'Lyric');
end;

procedure Run(const Tag: string; W, H: Integer);
var
  d: TDeck;
  fn, info, txt: string;
begin
  d := Deck3(W, H);
  try
    fn := 'build/test/slides_' + Tag + '.pdf';
    ExportDeckPdf(d, fn);
    Check(FileExists(fn), Tag + ': file written');
    if ExecuteProcess('/bin/sh', ['-c', 'command -v pdfinfo >/dev/null']) <> 0 then Exit;
    info := Sh('pdfinfo ' + fn);
    Check(Field(info, 'Pages:', 1) = 3, Tag + ': three pages (the hidden slide is left out)');
    Check(Abs(Field(info, 'Page size:', 1) - W * 72 / 2540) < 1.01, Tag + ': page width follows the deck');
    Check(Abs(Field(info, 'Page size:', 3) - H * 72 / 2540) < 1.01, Tag + ': page height follows the deck');
    txt := Sh('pdftotext -layout ' + fn + ' -');
    Check(Pos('Welcome to church', txt) > 0, Tag + ': title text');
    Check(Pos('Potluck after the service', txt) > 0, Tag + ': body text');
    Check(Pos('Matthew 6:33', txt) > 0, Tag + ': reference text');
    Check(Pos('Hidden slide text', txt) = 0, Tag + ': hidden slide not exported');
  finally
    d.Free;
  end;
end;

begin
  ForceDirectories('build/test');
  Run('16x9', Slide16x9W, Slide16x9H);
  Run('4x3', Slide4x3W, Slide4x3H);
  Run('portrait', 21000, 29700);
  if fails = 0 then WriteLn('slidepdf_test: all passed') else begin WriteLn('slidepdf_test: ', fails, ' FAILED'); Halt(1); end;
end.
