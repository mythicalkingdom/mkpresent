program link_test;
{$mode objfpc}{$H+}
{ hyperlinks in slide text: ODP and PPTX round trips }
uses SysUtils, Classes, uRich, uSlide, uOdp, uPptxOut, uPptxIn, uSlidePdf;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

function FindLink(D: TDeck): string;
var
  s, i, p, r: Integer;
  o: TSlideObject;
begin
  Result := '';
  for s := 0 to D.SlideCount - 1 do
    for i := 0 to D.Slides[s].Objects.Count - 1 do
    begin
      o := TSlideObject(D.Slides[s].Objects[i]);
      if (o.Kind <> okText) or (o.Text = nil) then Continue;
      for p := 0 to o.Text.ParaCount - 1 do
        for r := 0 to o.Text.RunCount(p) - 1 do
          if o.Text.Run(p, r).Fmt.Link <> '' then Exit(o.Text.Run(p, r).Fmt.Link + '|' + UTF8Encode(o.Text.Run(p, r).Text));
    end;
end;

var
  d, d2: TDeck;
  sl: TSlide;
  o: TSlideObject;
  w: TStringList;
begin
  ForceDirectories('build/test');
  d := TDeck.Create;
  w := TStringList.Create;
  try
    sl := d.AddSlide('Default', 'Title and Body');
    o := d.AddText(sl, Rect100(2000, 5000, 20000, 3000), 'Body');
    o.Text.SetPlainText('Read the verse at our site');
    o.Text.SetLink(DocPos(0, 18), DocPos(0, 26), 'https://example.org/a?x=1&y=2');
    Check(FindLink(d) = 'https://example.org/a?x=1&y=2|our site', 'link made: ' + FindLink(d));
    SaveOdp(d, 'build/test/link.odp');
    d2 := TDeck.Create;
    try
      LoadOdp(d2, 'build/test/link.odp', w);
      Check(FindLink(d2) = FindLink(d), 'odp: ' + FindLink(d2));
    finally
      d2.Free;
    end;
    w.Clear;
    SavePptx(d, 'build/test/link.pptx', w);
    Check(Pos('not exported', w.Text) = 0, 'pptx export report: ' + w.Text);
    d2 := TDeck.Create;
    try
      LoadPptx(d2, 'build/test/link.pptx', w);
      Check(FindLink(d2) = FindLink(d), 'pptx: ' + FindLink(d2));
    finally
      d2.Free;
    end;
    { a link to a slide: #2 }
    d.AddSlide('Default', 'Title and Body');
    o.Text.SetLink(DocPos(0, 18), DocPos(0, 26), '#2');
    Check(FindLink(d) = '#2|our site', 'slide link made: ' + FindLink(d));
    ExportDeckPdf(d, 'build/test/link2.pdf');
    Check(FileExists('build/test/link2.pdf'), 'pdf written');
    with TStringList.Create do
    try
      LoadFromFile('build/test/link2.pdf');
      Check(Pos('/S /GoTo', Text) > 0, 'pdf: a jump to the other page');
      Check(Pos('mkwrite-goto', Text) = 0, 'pdf: no placeholder left');
    finally
      Free;
    end;
    SaveOdp(d, 'build/test/link2.odp');
    d2 := TDeck.Create;
    try
      LoadOdp(d2, 'build/test/link2.odp', w);
      Check(FindLink(d2) = '#2|our site', 'slide link odp: ' + FindLink(d2));
    finally
      d2.Free;
    end;
    w.Clear;
    SavePptx(d, 'build/test/link2.pptx', w);
    d2 := TDeck.Create;
    try
      LoadPptx(d2, 'build/test/link2.pptx', w);
      Check(FindLink(d2) = '#2|our site', 'slide link pptx: ' + FindLink(d2));
    finally
      d2.Free;
    end;
  finally
    w.Free;
    d.Free;
  end;
  if fails = 0 then WriteLn('link_test: all passed') else begin WriteLn('link_test: ', fails, ' FAILED'); Halt(1); end;
end.
