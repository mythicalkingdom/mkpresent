program mediatime_test;
{$mode objfpc}{$H+}
{ the start and end times of a video: parsing, editing with undo, ODP and PPTX round trips }
uses SysUtils, Classes, uRich, uSlide, uSlideEdit, uMedia, uOdp, uPptxOut, uPptxIn;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

procedure T(const S: string; Want: Integer; Ok: Boolean);
var
  ms: Integer;
begin
  Check(ParseMediaTime(S, ms) = Ok, 'parse ok "' + S + '"');
  if Ok then Check(ms = Want, 'parse "' + S + '" = ' + IntToStr(ms));
end;

function FindMedia(D: TDeck): TSlideObject;
var
  i: Integer;
begin
  Result := nil;
  for i := 0 to D.Slides[0].Objects.Count - 1 do
    if TSlideObject(D.Slides[0].Objects[i]).Kind = okMedia then Result := TSlideObject(D.Slides[0].Objects[i]);
end;

procedure Same(D: TDeck; const What: string);
var
  o: TSlideObject;
begin
  o := FindMedia(D);
  Check(o <> nil, What + ': media found');
  if o <> nil then Check((o.MediaStart = 1500) and (o.MediaEnd = 92000), What + ': times ' + IntToStr(o.MediaStart) + '..' + IntToStr(o.MediaEnd));
end;

var
  d, d2: TDeck;
  s: TSlide;
  o: TSlideObject;
  ed: TDeckEditor;
  w: TStringList;
begin
  T('', 0, True); T('90', 90000, True); T('1:30', 90000, True); T('1:30.5', 90500, True); T('0.25', 250, True);
  T('abc', 0, False); T('1:75', 0, False); T('-3', 0, False); T('1:2:3', 0, False);
  Check(FormatMediaTime(0) = '', 'format 0');
  Check(FormatMediaTime(90000) = '1:30', 'format 90s: ' + FormatMediaTime(90000));
  Check(FormatMediaTime(1500) = '0:01.5', 'format 1.5s: ' + FormatMediaTime(1500));
  ForceDirectories('build/test');
  d := TDeck.Create;
  w := TStringList.Create;
  try
    s := d.AddSlide('Default', 'Title and Body');
    o := d.AddMedia(s, 'FAKEMP4DATA', 'video/mp4', 'v.mp4', Rect100(3000, 4000, 12000, 7000));
    ed := TDeckEditor.Create(d);
    try
      ed.SlideIndex := 0;
      ed.Selected := s.Objects.IndexOf(o);
      Check(ed.SelectedMedia = o, 'media selected');
      ed.SetMediaTimes(1500, 92000);
      Check((o.MediaStart = 1500) and (o.MediaEnd = 92000), 'set');
      ed.SetMediaTimes(5000, 3000);
      Check((o.MediaStart = 5000) and (o.MediaEnd = 0), 'an end before the start means to the end');
      ed.Undo;
      o := FindMedia(d);
      Check((o <> nil) and (o.MediaStart = 1500) and (o.MediaEnd = 92000), 'undo');
    finally
      ed.Free;
    end;
    SaveOdp(d, 'build/test/mtime.odp');
    d2 := TDeck.Create;
    try
      LoadOdp(d2, 'build/test/mtime.odp', w);
      Same(d2, 'odp');
    finally
      d2.Free;
    end;
    SavePptx(d, 'build/test/mtime.pptx', w);
    d2 := TDeck.Create;
    try
      LoadPptx(d2, 'build/test/mtime.pptx', w);
      Same(d2, 'pptx');
    finally
      d2.Free;
    end;
  finally
    w.Free;
    d.Free;
  end;
  if fails = 0 then WriteLn('mediatime_test: all passed') else begin WriteLn('mediatime_test: ', fails, ' FAILED'); Halt(1); end;
end.
