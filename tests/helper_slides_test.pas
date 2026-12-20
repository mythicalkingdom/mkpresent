program helper_slides_test;
{$mode objfpc}{$H+}
{ A helper's answer becomes slides: split as chosen, or as the helper decided; the source is kept so the passage can be found. }
uses SysUtils, Classes, uRich, uSlide, uHelper, uSlideHelper, uOdp;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin WriteLn('FAIL: ', msg); Inc(fails); end;
end;

function U(const s: UnicodeString): string;
begin
  Result := UTF8Encode(s);
end;

var
  d, d2: TDeck;
  info: THelperInfo;
  res: THelperResult;
  err, cmd, src, fn: string;
  opt: TSplitOptions;
  n, f, l, i: Integer;
  w: TStringList;
begin
  { the stand-in helper of mkdoc: where mkdoc is (make passes MKDOC) }
  cmd := GetEnvironmentVariable('MKDOC');
  if cmd = '' then cmd := 'mkdoc';
  cmd := ExpandFileName(cmd + '/tests/data/fakehelper.sh');
  d := TDeck.Create;
  try
    Check(DescribeHelper(cmd, info, err), 'describe: ' + err);
    d.AddSlide('Default', 'Title Slide');
    d.AddSlide('Default', 'Blank');
    HelperProgram := 'mkpresent';

    { paragraphs: one slide for each }
    Check(RunHelper(d.Styles, info, 'insert-verse', 'new', '', '', nil, res), 'run: ' + res.Error);
    opt := DefaultSplitOptions;
    Check(InsertHelperSlides(d, 1, res, opt, n) and (n = 2), 'two paragraphs make two slides');
    Check((d.SlideCount = 4) and (d.Slides[1].Layout = 'Scripture') and (d.Slides[2].Layout = 'Scripture') and (d.Slides[3].Layout = 'Blank'), 'they sit where they were asked, after the first slide');
    Check(U(d.Slides[1].FindPlaceholder('body', 0).Text.PlainText) = 'But seek ye first the kingdom of God. Matthew 6:33 KJV', 'text of the first: ' + U(d.Slides[1].FindPlaceholder('body', 0).Text.PlainText));
    Check(d.Slides[1].FindPlaceholder('body', 0).Text.ParaStyleName(0) = 'Bible Quote', 'its style');
    Check(U(d.Slides[2].FindPlaceholder('body', 0).Text.PlainText) = 'second ä', 'and the second');

    Check(SourceSlideRange(d, 2, f, l, src) and (f = 1) and (l = 2) and (src <> ''), 'the passage is found from any of its slides');
    Check(not SourceSlideRange(d, 0, f, l, src), 'a slide without helper text has no passage');

    { one slide for all, and a number of paragraphs on a slide }
    opt.Mode := smOneSlide;
    Check(InsertHelperSlides(d, 99, res, opt, n) and (n = 1) and (d.SlideCount = 5), 'one slide for all, at the end');
    Check(d.Slides[4].FindPlaceholder('body', 0).Text.ParaCount = 2, 'with both paragraphs');
    opt.Mode := smPerCount;
    opt.Count := 1;
    opt.Layout := 'No such layout';
    Check(InsertHelperSlides(d, 0, res, opt, n) and (n = 2) and (d.Slides[0].Layout = 'Title and Body'), 'an unknown layout falls back to Title and Body');

    { the helper decides: slides }
    Check(RunHelper(d.Styles, info, 'slides', 'new', '', '', nil, res), 'slides: ' + res.Error);
    Check(res.Notice = 'asked by mkpresent', 'the helper was told who asks');
    i := d.SlideCount;
    Check(InsertHelperSlides(d, i, res, opt, n) and (n = 2), 'two slides from the helper');
    Check((d.Slides[i].Layout = 'Scripture') and (d.Slides[i + 1].Layout = 'Lyrics'), 'with the layouts it chose');
    Check(U(d.Slides[i].FindPlaceholder('footer', 0).Text.PlainText) = 'John 3:16', 'footer text');
    Check(U(d.Slides[i].Notes.PlainText) = 'note', 'notes');

    { saved and read again, the passage is still one passage }
    fn := GetCurrentDir + '/build/test/helper_slides.odp';
    ForceDirectories(ExtractFilePath(fn));
    SaveOdp(d, fn);
    d2 := TDeck.Create;
    w := TStringList.Create;
    try
      LoadOdp(d2, fn, w);
      Check(SourceSlideRange(d2, i + 1, f, l, src) and (f = i) and (l = i + 1), 'the source survives the file');
    finally
      w.Free;
      d2.Free;
    end;
  finally
    HelperProgram := '';
    d.Free;
  end;
  if fails = 0 then WriteLn('helper_slides_test: all passed') else begin WriteLn('helper_slides_test: ', fails, ' FAILED'); Halt(1); end;
end.
