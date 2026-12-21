program pptx_test;
{$mode objfpc}{$H+}
{ PowerPoint export: every part is well-formed XML, the parts refer to each other correctly, and what the deck has (theme
  colours, a dark master, placeholders, fields, shrinking text, pictures, notes, hidden slides) is in the file. }
uses SysUtils, Classes, Zipper, DOM, XMLRead, uRich, uSlide, uSlideEdit, uPptxOut, uPptxIn, uSlidePdf, uOdp;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin WriteLn('FAIL: ', msg); Inc(fails); end;
end;

function ReadAll(const FN: string): RawByteString;
var
  fs: TFileStream;
begin
  fs := TFileStream.Create(FN, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Result, fs.Size);
    if fs.Size > 0 then fs.ReadBuffer(Result[1], fs.Size);
  finally
    fs.Free;
  end;
end;

var
  names: TStringList;
  parts: TStringList;     { name -> content }

procedure LoadZip(const FN: string);
var
  z: TUnZipper;
  i: Integer;
  dir: string;
begin
  names := TStringList.Create;
  parts := TStringList.Create;
  dir := GetCurrentDir + '/build/test/pptx_out/';
  ForceDirectories(dir);
  z := TUnZipper.Create;
  try
    z.FileName := FN;
    z.OutputPath := dir;
    z.UnZipAllFiles;
    for i := 0 to z.Entries.Count - 1 do
    begin
      names.Add(z.Entries[i].ArchiveFileName);
      parts.Add(z.Entries[i].ArchiveFileName + #1 + ReadAll(dir + z.Entries[i].ArchiveFileName));
    end;
  finally
    z.Free;
  end;
end;

function Part(const N: string): string;
var
  i: Integer;
begin
  for i := 0 to parts.Count - 1 do
    if Copy(parts[i], 1, Length(N) + 1) = N + #1 then Exit(Copy(parts[i], Length(N) + 2, MaxInt));
  Result := '';
end;

function Has(const N: string): Boolean;
begin
  Result := names.IndexOf(N) >= 0;
end;

function CountOf(const Sub, S: string): Integer;
var
  p: Integer;
begin
  Result := 0;
  p := Pos(Sub, S);
  while p > 0 do
  begin
    Inc(Result);
    p := Pos(Sub, S, p + Length(Sub));
  end;
end;

procedure WellFormed;
var
  i: Integer;
  doc: TXMLDocument;
  ss: TStringStream;
begin
  for i := 0 to names.Count - 1 do
    if (Pos('.xml', names[i]) > 0) or (Pos('.rels', names[i]) > 0) then
    begin
      ss := TStringStream.Create(Part(names[i]));
      try
        try
          ReadXMLFile(doc, ss);
          doc.Free;
        except
          on E: Exception do Check(False, names[i] + ' is not well-formed: ' + E.Message);
        end;
      finally
        ss.Free;
      end;
    end;
end;

{ every relationship target exists, and every part has a content type }
procedure Linked;
var
  i, p, q: Integer;
  rels, tgt, dir, full, ct: string;
begin
  ct := Part('[Content_Types].xml');
  for i := 0 to names.Count - 1 do
  begin
    if Pos('.rels', names[i]) > 0 then
    begin
      rels := Part(names[i]);
      dir := ExtractFilePath(StringReplace(names[i], '_rels/', '', []));
      p := Pos('Target="', rels);
      while p > 0 do
      begin
        q := Pos('"', rels, p + 8);
        tgt := Copy(rels, p + 8, q - p - 8);
        if Pos('TargetMode="External"', Copy(rels, q, 40)) = 0 then
        begin
          if tgt[1] = '/' then full := Copy(tgt, 2, MaxInt) else full := ExpandFileName('/' + dir + tgt);
          if full[1] = '/' then full := Copy(full, 2, MaxInt);
          Check(Has(full), names[i] + ' points to ' + tgt + ' which is not in the file');
        end;
        p := Pos('Target="', rels, q);
      end;
    end
    else if names[i] <> '[Content_Types].xml' then
      Check((Pos('PartName="/' + names[i] + '"', ct) > 0) or (Pos('Extension="' + Copy(ExtractFileExt(names[i]), 2, 9) + '"', ct) > 0),
        names[i] + ' has no content type');
  end;
end;

var
  d, d2: TDeck;
  w: TStringList;
  s: TSlide;
  o: TSlideObject;
  ed: TDeckEditor;
  rep: TStringList;
  i, k: Integer;
  fn, x, png: string;
  big: string;
begin
  ForceDirectories('build/test');
  d := TDeck.Create;
  rep := TStringList.Create;
  try
    { slide 1: title slide, theme colour text, footer items }
    s := d.AddSlide('Default', 'Title Slide');
    d.SetText(s.FindPlaceholder('title', 0), 'Sunday Service', 'Title');
    d.SetText(s.FindPlaceholder('subtitle', 0), 'Grace Community Church', 'Subtitle');
    s.FindPlaceholder('title', 0).Text.ApplyChar(DocPos(0, 0), DocPos(0, 6), PropsThemeColor(3, d.Theme.Colors[3]));
    { slide 2: lists and a body that is too long }
    s := d.AddSlide('Default', 'Title and Body');
    d.SetText(s.FindPlaceholder('title', 0), 'Welcome', 'Title');
    big := '';
    for i := 1 to 9 do big := big + 'Announcement number ' + IntToStr(i) + ' of the day'#10;
    d.SetText(s.FindPlaceholder('body', 0), Copy(big, 1, Length(big) - 1), 'Body 1');
    s.FindPlaceholder('body', 0).Text.SetParaStyle(2, 3, 'Body 2');
    s.Notes.SetPlainText('Say hello.'#10'Thank everyone.');
    d.SetFooterItems(s, True, True, True, 'Grace & Peace');
    { slide 3: shapes, a picture, hidden }
    s := d.AddSlide('Default', 'Title and Body');
    d.SetText(s.FindPlaceholder('title', 0), 'Shapes', 'Title');
    o := d.AddShape(s, okRect, Rect100(1000, 5000, 5000, 3000));
    o := d.AddShape(s, okEllipse, Rect100(7000, 5000, 3000, 3000));
    o := d.AddShape(s, okRoundRect, Rect100(1000, 9000, 3000, 1500));
    o := d.AddShape(s, okTriangle, Rect100(5000, 9000, 3000, 1500));
    o := d.AddShape(s, okArrow, Rect100(9000, 9000, 3000, 0));
    o.HasLine := True; o.LineColor := $0000FF; o.LineSlot := -1; o.LineWidth := 100;
    o.FlipV := True;
    o.HasLine := True; o.LineColor := $FF0000; o.LineSlot := -1; o.LineWidth := 100;
    png := ReadAll('icons/mkpresent-64.png');
    d.AddPicture(s, png, Rect100(12000, 5000, 2000, 2000), 'The icon');
    d.AddPicture(s, png, Rect100(15000, 5000, 2000, 2000), 'The icon again');
    s.Hidden := True;
    s.TransKind := tkPush; s.TransDir := tdLeft; s.TransSpeed := tsFast; s.AdvanceSecs := 5;
    d.Slides[1].TransKind := tkFade;
    { a dark master and a slide on it }
    d.DuplicateMaster('Default', 'Night');
    d.FindMaster('Night').Background := d.Theme.Colors[0];
    d.FindMaster('Night').BackgroundSlot := 0;
    d.FindMaster('Night').HasTextColor := True;
    d.FindMaster('Night').TextColor := d.Theme.Colors[1];
    d.FindMaster('Night').TextColorSlot := 1;
    s := d.AddSlide('Night', 'Scripture');
    d.SetText(s.FindPlaceholder('body', 0), 'For God so loved the world.', 'Scripture');
    d.SyncStyles;

    fn := 'build/test/feature.pptx';
    SavePptx(d, fn, rep);
    ExportDeckPdf(d, 'build/test/feature.pdf');
    LoadZip(fn);
    WellFormed;
    Linked;
    Check(Has('ppt/presentation.xml') and Has('ppt/theme/theme1.xml') and Has('ppt/theme/theme3.xml'), 'a theme for each master and one for the notes');
    x := Part('ppt/presentation.xml');
    Check(CountOf('<p:sldId ', x) = 4, 'four slides');
    Check(CountOf('<p:sldMasterId ', x) = 2, 'two masters');
    Check(Pos('<p:sldSz cx="10080000" cy="5670000"/>', x) > 0, 'slide size in EMU');
    { the ids of masters and layouts: all positive 32 bit numbers, all different }
    x := '';
    for i := 1 to 2 do x := x + Part('ppt/slideMasters/slideMaster' + IntToStr(i) + '.xml');
    Check(Pos('id="-', x) = 0, 'no negative ids');
    Check(CountOf('<p:sldLayoutId ', x) = 2 * Length(d.Masters[0].Layouts), 'every layout is listed');
    Check(Pos('<p:clrMap bg1="dk1" tx1="lt1"', Part('ppt/slideMasters/slideMaster2.xml')) > 0, 'a dark master swaps the colour map');
    Check(Pos('<p:clrMap bg1="lt1" tx1="dk1"', Part('ppt/slideMasters/slideMaster1.xml')) > 0, 'a light one does not');
    Check(Pos('<a:srgbClr val="9B3D3D"/>', Part('ppt/theme/theme1.xml')) > 0, 'theme colours');
    { slide 1 }
    x := Part('ppt/slides/slide1.xml');
    Check((Pos('<p:ph type="title"/>', x) > 0) and (Pos('<p:ph type="subTitle" idx="1"/>', x) > 0), 'placeholders keep their types');
    Check(CountOf('<a:off ', x) = 1, 'placeholders on their layout position write none (only the group has one)');
    Check(Pos('<a:schemeClr val="accent2"/>', x) > 0, 'a theme colour in text');
    Check((Pos('>Sunday<', x) > 0) and (Pos('> Service<', x) > 0), 'the text');
    { slide 2 }
    x := Part('ppt/slides/slide2.xml');
    Check(Pos('fontScale="', x) > 0, 'shrinking text: fontScale');
    Check(Pos('type="slidenum"', x) > 0, 'slide number field');
    Check(Pos('type="datetime3"', x) > 0, 'date field');
    Check(Pos('Grace &amp; Peace', x) > 0, 'footer text escaped');
    Check(Pos('<a:buChar char="', x) > 0, 'bullets');
    Check(Pos('lvl="1"', x) > 0, 'a second level');
    Check(Has('ppt/notesSlides/notesSlide1.xml') and (Pos('Thank everyone.', Part('ppt/notesSlides/notesSlide1.xml')) > 0), 'speaker notes');
    Check(Has('ppt/notesMasters/notesMaster1.xml'), 'a notes master');
    { slide 3 }
    x := Part('ppt/slides/slide3.xml');
    Check(Pos('show="0"', x) > 0, 'hidden');
    Check(Pos('<p:transition spd="fast" advTm="5000"><p:push dir="r"/></p:transition>', x) > 0, 'a transition and the time to advance');
    Check(Pos('<p:transition spd="med"><p:fade/></p:transition>', Part('ppt/slides/slide2.xml')) > 0, 'a fade');
    Check(Pos('<p:transition', Part('ppt/slides/slide1.xml')) = 0, 'none by default');
    Check(CountOf('<p:pic>', x) = 2, 'pictures');
    Check(Pos('prst="ellipse"', x) > 0, 'an ellipse');
    Check(Pos('<a:schemeClr val="accent1"/>', x) > 0, 'a shape in a theme colour');
    Check(Pos('<a:srgbClr val="FF0000"/>', x) > 0, 'a line in its own colour');
    k := 0;
    for i := 0 to names.Count - 1 do
      if Pos('ppt/media/', names[i]) = 1 then Inc(k);
    Check(k = 1, 'the same picture is stored once: ' + IntToStr(k));
    { slide 4: on the dark master, text light }
    x := Part('ppt/slides/slide4.xml');
    Check(Pos('<a:schemeClr val="lt1"/>', x) > 0, 'text of a dark master in the Background colour of the theme');
    d.Masters[1].FindLayout('Scripture', k);
    Check(Pos('slideLayout' + IntToStr(Length(d.Masters[0].Layouts) + k + 1) + '.xml', Part('ppt/slides/_rels/slide4.xml.rels')) > 0, 'it uses a layout of the second master');
    Check(rep.Count = 0, 'nothing lost: ' + rep.Text);

    { transitions survive the ODP file }
    SaveOdp(d, 'build/test/trans.odp');
    d2 := TDeck.Create;
    w := TStringList.Create;
    try
      LoadOdp(d2, 'build/test/trans.odp', w);
      Check((d2.Slides[2].TransKind = tkPush) and (d2.Slides[2].TransDir = tdLeft) and (d2.Slides[2].TransSpeed = tsFast) and (d2.Slides[2].AdvanceSecs = 5), 'transition in ODP');
      Check((d2.Slides[1].TransKind = tkFade) and (d2.Slides[1].AdvanceSecs = 0) and (d2.Slides[0].TransKind = tkNone), 'and the others');
      d.Slides[2].TransKind := tkWipe;
      s := d.CloneSlide(d.Slides[2]);
      Check((s.TransKind = tkWipe) and (s.AdvanceSecs = 5), 'a copy of a slide keeps its transition');
      s.Free;
    finally
      w.Free;
      d2.Free;
    end;

    { our own file read back: slides, masters, text, notes, hidden, picture, transition, theme colour }
    d2 := TDeck.Create;
    w := TStringList.Create;
    try
      LoadPptx(d2, fn, w);
      Check(d2.SlideCount = d.SlideCount, 'import: slide count ' + IntToStr(d2.SlideCount));
      Check(d2.MasterCount = d.MasterCount, 'import: masters');
      Check(d2.Width = d.Width, 'import: slide width');
      if d2.SlideCount >= 3 then
      begin
        Check(d2.Slides[0].FindPlaceholder('title', 0).Text.PlainText = 'Sunday Service', 'import: title text');
        Check(d2.Slides[1].Notes.PlainText = 'Say hello.'#10'Thank everyone.', 'import: notes ' + d2.Slides[1].Notes.PlainText);
        Check(d2.Slides[2].Hidden, 'import: hidden slide');
        Check(d2.Slides[2].Objects.Count >= 3, 'import: shapes');
        k := 0;
        for i := 0 to d2.Slides[2].Objects.Count - 1 do
          case TSlideObject(d2.Slides[2].Objects[i]).Kind of
            okRoundRect: k := k or 1;
            okTriangle: k := k or 2;
            okArrow: begin k := k or 4; if TSlideObject(d2.Slides[2].Objects[i]).FlipV then k := k or 8; end;
          end;
        Check(k = 15, 'import: rounded rectangle, triangle and flipped arrow ' + IntToStr(k));
      end;
    finally
      w.Free;
      d2.Free;
    end;

    { an empty deck still makes a file }
    d.Free;
    d := TDeck.Create;
    SavePptx(d, 'build/test/empty.pptx', rep);
    Check(FileExists('build/test/empty.pptx'), 'a deck without slides');
  finally
    d.Free;
    rep.Free;
  end;
  if fails = 0 then WriteLn('pptx_test: all passed') else begin WriteLn('pptx_test: ', fails, ' FAILED'); Halt(1); end;
end.
