program rotate_text_test;
{$mode objfpc}{$H+}
{ a turned text box: only text boxes (not placeholders) turn; ODP and PPTX round trips; PDF }
uses SysUtils, Classes, uRich, uSlide, uRotate, uOdp, uPptxOut, uPptxIn, uSlidePdf;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

function Box(D: TDeck): TSlideObject;
var
  i: Integer;
  o: TSlideObject;
begin
  Result := nil;
  for i := 0 to D.Slides[0].Objects.Count - 1 do
  begin
    o := TSlideObject(D.Slides[0].Objects[i]);
    if (o.Kind = okText) and (o.Placeholder = '') then Result := o;
  end;
end;

procedure Same(D: TDeck; const What: string);
var
  o: TSlideObject;
  i: Integer;
begin
  o := Box(D);
  Check(o <> nil, What + ': text box found');
  if o <> nil then Check(o.Rotation = 20, What + ': turned ' + IntToStr(o.Rotation));
  for i := 0 to D.Slides[0].Objects.Count - 1 do
    with TSlideObject(D.Slides[0].Objects[i]) do
      if Placeholder <> '' then Check(Rotation = 0, What + ': placeholder not turned');
end;

var
  d, d2: TDeck;
  s: TSlide;
  o: TSlideObject;
  w: TStringList;
begin
  ForceDirectories('build/test');
  d := TDeck.Create;
  w := TStringList.Create;
  try
    s := d.AddSlide('Default', 'Title and Body');
    d.SetText(s.FindPlaceholder('title', 0), 'Title', 'Title');
    o := d.AddText(s, Rect100(4000, 6000, 12000, 3000), 'Turned words');
    o.Text.SetPlainText('Turned words');
    o.HasFill := True; o.FillColor := $FFE08A; o.FillSlot := -1;
    o.Rotation := 20;
    Check(Rotatable(o), 'a text box can be turned');
    Check(not Rotatable(s.FindPlaceholder('title', 0)), 'a placeholder cannot');
    SaveOdp(d, 'build/test/rottext.odp');
    d2 := TDeck.Create;
    try
      LoadOdp(d2, 'build/test/rottext.odp', w);
      Same(d2, 'odp');
    finally
      d2.Free;
    end;
    SavePptx(d, 'build/test/rottext.pptx', w);
    d2 := TDeck.Create;
    try
      LoadPptx(d2, 'build/test/rottext.pptx', w);
      Same(d2, 'pptx');
    finally
      d2.Free;
    end;
    ExportDeckPdf(d, 'build/test/rottext.pdf');
    Check(FileExists('build/test/rottext.pdf'), 'pdf');
  finally
    w.Free;
    d.Free;
  end;
  if fails = 0 then WriteLn('rotate_text_test: all passed') else begin WriteLn('rotate_text_test: ', fails, ' FAILED'); Halt(1); end;
end.
