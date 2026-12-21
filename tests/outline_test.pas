program outline_test;
{$mode objfpc}{$H+}
{ Markdown outline import and export: every construct, slide splitting, the round trip (export, then import again), and
  the imported deck through ODP and PDF. }
uses SysUtils, Classes, Math, uRich, uSlide, uSlideMd, uOdp, uSlidePdf;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin WriteLn('FAIL: ', msg); Inc(fails); end;
end;

const
  Sample =
    '# Sunday Worship'#10 +
    'Welcome to church'#10 +
    #10 +
    '## Announcements'#10 +
    '- Potluck after the service'#10 +
    '  - bring a **dish**'#10 +
    '- Choir practice *Thursday*'#10 +
    'Notes: Thank the cooks.'#10 +
    'Mention the new nursery.'#10 +
    #10 +
    '## Matthew 6'#10 +
    '> But seek ye first the kingdom of God,'#10 +
    '> and his righteousness.'#10 +
    '> Matthew 6:33 KJV'#10 +
    #10 +
    '> For where your treasure is, there will your heart be also.'#10 +
    '> '#$E2#$80#$94' Matthew 6:21'#10 +
    #10 +
    '---'#10 +
    'Amazing grace how sweet the sound'#10 +
    'That saved a wretch like me'#10 +
    #10 +
    '---'#10 +
    '<!-- hidden -->'#10 +
    'Verse two line one'#10 +
    'Verse two line two'#10 +
    #10 +
    '## Long list'#10 +
    '- one'#10 + '- two'#10 + '- three'#10 + '- four'#10 + '- five'#10;

function Body(S: TSlide): TRichDoc;
begin
  Result := S.FindPlaceholder('body', 0).Text;
end;

function U(const s: UnicodeString): string;
begin
  Result := UTF8Encode(s);
end;

function LastRunStyle(D: TRichDoc; P: Integer): string;
begin
  Result := D.Run(P, D.RunCount(P) - 1).Fmt.Style;
end;

function LastRunText(D: TRichDoc; P: Integer): string;
begin
  Result := U(D.Run(P, D.RunCount(P) - 1).Text);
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

var
  d, d2, dd: TDeck;
  tt: TSlideObject;
  ds: TSlide;
  w: TStringList;
  opt: TOutlineOptions;
  s: TSlide;
  md, md2: string;
  i: Integer;
  b: TRichDoc;
begin
  ForceDirectories('build/test');
  w := TStringList.Create;
  d := TDeck.Create;
  try
    opt := DefaultOutlineOptions;
    ImportOutline(d, Sample, opt, w);
    Check(w.Count = 0, 'no warnings: ' + w.Text);
    Check(d.SlideCount = 6, 'six slides, got ' + IntToStr(d.SlideCount));
    Check(d.Title = 'Sunday Worship', 'deck title from the first heading');

    s := d.Slides[0];
    Check(s.Layout = 'Title Slide', 'title slide layout');
    Check(U(s.FindPlaceholder('title', 0).Text.PlainText) = 'Sunday Worship', 'title text');
    Check(U(s.FindPlaceholder('subtitle', 0).Text.PlainText) = 'Welcome to church', 'subtitle text');

    s := d.Slides[1];
    b := Body(s);
    Check(s.Layout = 'Title and Body', 'announcements layout');
    Check(U(s.FindPlaceholder('title', 0).Text.PlainText) = 'Announcements', 'announcements title');
    Check(b.ParaCount = 3, 'three body paragraphs, got ' + IntToStr(b.ParaCount));
    Check((b.ParaStyleName(0) = 'Body 1') and (b.ParaStyleName(1) = 'Body 2') and (b.ParaStyleName(2) = 'Body 1'), 'nesting gives Body 1, 2, 1');
    Check(b.Run(1, 1).Fmt.Style = 'Strong', 'bold is the Strong style');
    Check(U(b.Run(1, 1).Text) = 'dish', 'bold text');
    Check(b.Run(2, 1).Fmt.Style = 'Emphasis', 'italic is the Emphasis style');
    Check(s.Notes.ParaCount = 2, 'two lines of notes');
    Check(U(s.Notes.ParaText(0)) = 'Thank the cooks.', 'notes first line');

    s := d.Slides[2];
    b := Body(s);
    Check(b.ParaCount = 2, 'two quotations, got ' + IntToStr(b.ParaCount));
    Check(b.ParaStyleName(0) = 'Scripture', 'Scripture style');
    Check(U(b.ParaText(0)) = 'But seek ye first the kingdom of God, and his righteousness. Matthew 6:33 KJV', 'quotation lines joined, reference at the end: ' + U(b.ParaText(0)));
    Check((LastRunStyle(b, 0) = 'Bible Reference') and (LastRunText(b, 0) = 'Matthew 6:33 KJV'), 'reference is a Reference part');
    Check((LastRunStyle(b, 1) = 'Bible Reference') and (LastRunText(b, 1) = 'Matthew 6:21'), 'a reference after a dash');

    s := d.Slides[3];
    Check(s.Layout = 'Lyrics', 'plain lines after --- make a Lyrics slide');
    Check(s.FindPlaceholder('title', 0) = nil, 'no empty title placeholder is left');
    Check(Body(s).ParaCount = 2, 'two lyric lines');
    Check(Body(s).ParaStyleName(0) = 'Lyric', 'Lyric style');
    Check(not s.Hidden, 'not hidden');
    Check(d.Slides[4].Hidden, 'the slide after <!-- hidden --> is hidden');
    Check(Body(d.Slides[4]).ParaCount = 2, 'hidden slide text');
    Check(d.Slides[5].Layout = 'Title and Body', 'long list slide');
    Check(not d.Slides[5].Hidden, 'hiding is for one slide only');

    { the text of the outline again, after the round trip }
    md := ExportOutline(d);
    Check(Pos('# Sunday Worship', md) > 0, 'export: title');
    Check(Pos('## Announcements', md) > 0, 'export: heading');
    Check(Pos('  - bring a **dish**', md) > 0, 'export: nested bullet with bold');
    Check(Pos('- Choir practice *Thursday*', md) > 0, 'export: italic');
    Check(Pos('> Matthew 6:33 KJV', md) > 0, 'export: reference line');
    Check(Pos('<!-- hidden -->', md) > 0, 'export: hidden marker');
    Check(Pos('Notes: Thank the cooks.', md) > 0, 'export: notes');
    d2 := TDeck.Create;
    try
      w.Clear;
      ImportOutline(d2, md, opt, w);
      Check(d2.SlideCount = d.SlideCount, 'round trip: slide count ' + IntToStr(d2.SlideCount));
      for i := 0 to Min(d.SlideCount, d2.SlideCount) - 1 do
      begin
        Check(d.Slides[i].Layout = d2.Slides[i].Layout, 'round trip: layout of slide ' + IntToStr(i));
        Check(d.Slides[i].Hidden = d2.Slides[i].Hidden, 'round trip: hidden of slide ' + IntToStr(i));
        Check(d.Slides[i].Notes.PlainText = d2.Slides[i].Notes.PlainText, 'round trip: notes of slide ' + IntToStr(i));
        Check(d.Slides[i].Objects.Count = d2.Slides[i].Objects.Count, 'round trip: objects of slide ' + IntToStr(i));
      end;
      md2 := ExportOutline(d2);
      Check(md = md2, 'round trip: the second export is the same text as the first');
    finally
      d2.Free;
    end;

    { the deck is a real deck: ODP and PDF }
    SaveOdp(d, 'build/test/outline.odp', w);
    d2 := TDeck.Create;
    try
      LoadOdp(d2, 'build/test/outline.odp', w);
      Check(d2.SlideCount = d.SlideCount, 'ODP: slide count');
      Check(ExportOutline(d2) = md, 'ODP: the outline of the loaded deck is the same');
    finally
      d2.Free;
    end;
    ExportDeckPdf(d, 'build/test/outline.pdf');
    if ExecuteProcess('/bin/sh', ['-c', 'command -v pdftotext >/dev/null']) = 0 then
    begin
      Check(Pos('Amazing grace', Sh('pdftotext build/test/outline.pdf -')) > 0, 'PDF has the lyrics');
      Check(Pos('Verse two', Sh('pdftotext build/test/outline.pdf -')) = 0, 'PDF leaves out the hidden slide');
    end;
  finally
    d.Free;
  end;

  { long bodies are split }
  d := TDeck.Create;
  try
    opt := DefaultOutlineOptions;
    opt.MaxBodyLines := 3;
    ImportOutline(d, '## Long list'#10'- one'#10'- two'#10'- three'#10'- four'#10'- five'#10, opt, w);
    Check(d.SlideCount = 2, 'split into two slides, got ' + IntToStr(d.SlideCount));
    if d.SlideCount = 2 then
    begin
      Check(Body(d.Slides[0]).ParaCount = 3, 'first part has 3');
      Check(Body(d.Slides[1]).ParaCount = 2, 'second part has 2');
      Check(U(d.Slides[1].FindPlaceholder('title', 0).Text.PlainText) = 'Long list (cont.)', 'continuation title');
    end;
  finally
    d.Free;
  end;

  { SlideLevel 3: ### starts a slide too; deeper headings are bold lines }
  d := TDeck.Create;
  try
    opt := DefaultOutlineOptions;
    opt.SlideLevel := 3;
    ImportOutline(d, '## A'#10'### B'#10'- x'#10'#### small'#10, opt, w);
    Check(d.SlideCount = 2, 'SlideLevel 3: two slides, got ' + IntToStr(d.SlideCount));
    if d.SlideCount = 2 then Check(Pos('small', U(Body(d.Slides[1]).PlainText)) > 0, 'a deeper heading is text on the slide');
  finally
    d.Free;
  end;
  w.Free;
  { fields: the number is left out of an outline, the date is written as today's }
  dd := TDeck.Create;
  try
    ds := dd.AddSlide('Default', 'Title and Body');
    dd.SetText(ds.FindPlaceholder('title', 0), 'Fields', 'Title');
    dd.SetText(ds.FindPlaceholder('body', 0), 'Today is ', 'Body 1');
    ds.FindPlaceholder('body', 0).Text.InsertField(DocPos(0, 9), fkDate, EmptyFormat);
    ds.FindPlaceholder('body', 0).Text.InsertField(DocPos(0, 10), fkPage, EmptyFormat);
    md := ExportOutline(dd);
    Check(Pos(FormatDateTime('d mmmm yyyy', Date), md) > 0, 'the date in the outline: ' + md);
    Check(Pos('#', Copy(md, 3, MaxInt)) = 0, 'no placeholder character of a field in the outline: ' + md);
  finally
    dd.Free;
  end;
  { tables: a slide of its own with the heading as title; export writes them again }
  d := TDeck.Create;
  w := TStringList.Create;
  try
    ImportOutline(d, '## Prices'#10'| Item | Cost |'#10'|---|:--:|'#10'| Bread | 2 |'#10'| a\|b | **3** |'#10#10'- after'#10, DefaultOutlineOptions, w);
    Check(d.SlideCount = 2, 'table: two slides, got ' + IntToStr(d.SlideCount));
    tt := nil;
    if d.SlideCount > 0 then
      for i := 0 to d.Slides[0].Objects.Count - 1 do
        if TSlideObject(d.Slides[0].Objects[i]).Kind = okTable then tt := TSlideObject(d.Slides[0].Objects[i]);
    Check(tt <> nil, 'table object made');
    if tt <> nil then
    begin
      Check((tt.Rows = 3) and (tt.Cols = 2), 'table size ' + IntToStr(tt.Rows) + 'x' + IntToStr(tt.Cols));
      Check(U(tt.CellAt(2, 0).Text.PlainText) = 'a|b', 'escaped bar: ' + U(tt.CellAt(2, 0).Text.PlainText));
      Check(U(tt.CellAt(2, 1).Text.PlainText) = '3', 'inline marks dropped: ' + U(tt.CellAt(2, 1).Text.PlainText));
      Check(U(tt.CellAt(0, 1).Text.PlainText) = 'Cost', 'header text');
    end;
    md := ExportOutline(d);
    Check(Pos('| Item | Cost |'#10'|---|---|', StringReplace(md, #13#10, #10, [rfReplaceAll])) > 0, 'exported table: ' + md);
    Check(Pos('a\|b', md) > 0, 'bar escaped on export: ' + md);
    d2 := TDeck.Create;
    try
      ImportOutline(d2, md, DefaultOutlineOptions, w);
      Check(d2.SlideCount = d.SlideCount, 'round trip slide count ' + IntToStr(d2.SlideCount));
    finally
      d2.Free;
    end;
    SaveOdp(d, 'build/test/mdtable.odp');
  finally
    w.Free;
    d.Free;
  end;
  if fails = 0 then WriteLn('outline_test: all passed') else begin WriteLn('outline_test: ', fails, ' FAILED'); Halt(1); end;
end.
