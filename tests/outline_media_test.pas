program outline_media_test;
{$mode objfpc}{$H+}
{ Links and pictures in a Markdown outline: import, export, and the round trip. }
uses SysUtils, Classes, uRich, uSlide, uSlideMd;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin WriteLn('FAIL: ', msg); Inc(fails); end;
end;

const
  { the signature, an IHDR chunk of 2 x 1 pixels }
  Png: array[0..32] of Byte = ($89,$50,$4E,$47,$0D,$0A,$1A,$0A, 0,0,0,$0D,$49,$48,$44,$52, 0,0,0,2, 0,0,0,1, 8,2,0,0,0, 0,0,0,0);

procedure WriteFile(const Fn: string; const P; N: Integer);
var
  fs: TFileStream;
begin
  fs := TFileStream.Create(Fn, fmCreate);
  try fs.WriteBuffer(P, N); finally fs.Free; end;
end;

function FindRun(Doc: TRichDoc; out Url: string): string;
var
  i, j: Integer;
begin
  Result := ''; Url := '';
  for i := 0 to Doc.ParaCount - 1 do
    for j := 0 to Doc.RunCount(i) - 1 do
      if Doc.Run(i, j).Fmt.Link <> '' then
      begin
        Url := Doc.Run(i, j).Fmt.Link;
        Exit(UTF8Encode(Doc.Run(i, j).Text));
      end;
end;

function PicCount(S: TSlide): Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to S.Objects.Count - 1 do
    if TSlideObject(S.Objects[i]).Kind = okPicture then Inc(Result);
end;

var
  d, d2: TDeck;
  w: TStringList;
  dir, md, txt, url: string;
  o: TSlideObject;
  s: TSlide;
begin
  dir := 'build/test/outmedia/';
  ForceDirectories(dir);
  WriteFile(dir + 'a.png', Png, SizeOf(Png));
  md := '## Links'#10'- Visit [our site](https://example.org/x) today'#10'- Slide [five](#5) and \[not a link\]'#10#10 +
        '## Picture'#10'![Map](a.png)'#10#10 + '## Both'#10'- Text on the left'#10'![Map two](a.png)'#10#10 +
        '## Missing'#10'![nothing](nope.png)'#10;
  w := TStringList.Create;
  { through a file, so that the pictures are found next to it }
  w.Clear;
  with TStringList.Create do
  try Text := md; SaveToFile(dir + 'x.md'); finally Free; end;
  d := TDeck.Create;
  ImportOutlineFile(d, dir + 'x.md', DefaultOutlineOptions, w);
  Check(w.Count = 1, 'one warning (the missing picture): ' + w.Text);
  Check(d.SlideCount = 4, 'four slides, not ' + IntToStr(d.SlideCount));
  s := d.Slides[0];
  txt := FindRun(s.FindPlaceholder('body', 0).Text, url);
  Check((txt = 'our site') and (url = 'https://example.org/x'), 'link text and address: ' + txt + ' ' + url);
  Check(Pos('[not a link]', UTF8Encode(s.FindPlaceholder('body', 0).Text.PlainText)) > 0, 'escaped brackets stay text');
  Check(PicCount(d.Slides[1]) = 1, 'a picture slide has the picture');
  Check(d.Slides[1].FindPlaceholder('body', 0) = nil, 'the empty body is gone from a picture slide');
  Check(PicCount(d.Slides[2]) = 1, 'the slide with text has a picture');
  o := d.Slides[2].FindPlaceholder('body', 0);
  Check((o <> nil) and (d.RectOf(d.Slides[2], o).W < d.Width * 6 div 10), 'the text is narrowed to make room');
  Check(PicCount(d.Slides[3]) = 0, 'a missing picture adds nothing');
  { export, and read again }
  ExportOutlineFile(d, dir + 'y.md');
  with TStringList.Create do
  try
    LoadFromFile(dir + 'y.md');
    Check(Pos('[our site](https://example.org/x)', Text) > 0, 'the link is written: ' + Text);
    Check(Pos('![Map](y_files/image1.png)', Text) > 0, 'the picture is written: ' + Text);
  finally Free; end;
  Check(FileExists(dir + 'y_files/image1.png'), 'the picture file is saved');
  d2 := TDeck.Create;
  w.Clear;
  ImportOutlineFile(d2, dir + 'y.md', DefaultOutlineOptions, w);
  Check(PicCount(d2.Slides[1]) = 1, 'the picture comes back');
  Check(FindRun(d2.Slides[0].FindPlaceholder('body', 0).Text, url) = 'our site', 'the link comes back');
  d2.Free;
  d.Free;
  w.Free;
  if fails = 0 then WriteLn('outline_media_test: all passed') else begin WriteLn(fails, ' failed'); Halt(1); end;
end.
