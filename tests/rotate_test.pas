program rotate_test;
{$mode objfpc}{$H+}
{ turned shapes and pictures: editing, hit test, ODP / PPTX round trips, PDF }
uses SysUtils, Classes, Math, uSlide, uSlideEdit, uRotate, uOdp, uPptxOut, uPptxIn, uSlidePdf;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

function ReadAll(const F: string): RawByteString;
var
  fs: TFileStream;
begin
  fs := TFileStream.Create(F, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Result, fs.Size);
    if fs.Size > 0 then fs.ReadBuffer(Result[1], fs.Size);
  finally
    fs.Free;
  end;
end;

function Turned(D: TDeck; Kind: TObjKind): TSlideObject;
var
  i: Integer;
begin
  for i := 0 to D.Slides[0].Objects.Count - 1 do
  begin
    Result := TSlideObject(D.Slides[0].Objects[i]);
    if Result.Kind = Kind then Exit;
  end;
  Result := nil;
end;

procedure Same(D: TDeck; const What: string);
var
  o: TSlideObject;
begin
  o := Turned(D, okTriangle);
  Check((o <> nil) and (o.Rotation = 30), What + ': shape turned ' + IntToStr(IfThen(o <> nil, o.Rotation, -1)));
  if o <> nil then Check((Abs(o.Geom.X - 5000) <= 3) and (Abs(o.Geom.Y - 6000) <= 3) and (Abs(o.Geom.W - 6000) <= 3) and (Abs(o.Geom.H - 3000) <= 3),
    What + ': box ' + IntToStr(o.Geom.X) + ',' + IntToStr(o.Geom.Y) + ',' + IntToStr(o.Geom.W) + ',' + IntToStr(o.Geom.H));
  o := Turned(D, okPicture);
  Check((o <> nil) and (o.Rotation = 300), What + ': picture turned');
  o := Turned(D, okRect);
  Check((o <> nil) and (o.Rotation = 0), What + ': a shape that is not turned');
end;

var
  d, d2: TDeck;
  s: TSlide;
  o: TSlideObject;
  ed: TDeckEditor;
  w: TStringList;
  r: TRect100;
  i: Integer;
begin
  ForceDirectories('build/test');
  d := TDeck.Create;
  w := TStringList.Create;
  try
    s := d.AddSlide('Default', 'Title and Body');
    o := d.AddShape(s, okRect, Rect100(1000, 1000, 2000, 1000));
    o := d.AddShape(s, okTriangle, Rect100(5000, 6000, 6000, 3000));
    o.HasFill := True; o.FillColor := $3D5A8A; o.FillSlot := -1; o.Rotation := 30;
    o := d.AddPicture(s, ReadAll('icons/mkpresent-64.png'), Rect100(14000, 5000, 4000, 2000), 'icon');
    o.Rotation := 300;
    Same(d, 'model');
    SaveOdp(d, 'build/test/rot.odp');
    d2 := TDeck.Create;
    try
      LoadOdp(d2, 'build/test/rot.odp', w);
      Same(d2, 'odp');
    finally
      d2.Free;
    end;
    SavePptx(d, 'build/test/rot.pptx', w);
    d2 := TDeck.Create;
    try
      LoadPptx(d2, 'build/test/rot.pptx', w);
      Same(d2, 'pptx');
    finally
      d2.Free;
    end;
    ExportDeckPdf(d, 'build/test/rot.pdf');
    Check(FileExists('build/test/rot.pdf'), 'pdf');

    { editing }
    ed := TDeckEditor.Create(d);
    try
      ed.SlideIndex := 0;
      { a point inside the box but outside the turned shape, and one inside the turned one }
      o := Turned(d, okTriangle);
      i := ed.ObjectAt(5000 + 100, 6000 + 100);
      Check(i >= 0, 'object at (box corner) ' + IntToStr(i));
      o.Rotation := 90;
      Check(ed.ObjectAt(5000 + 100, 6000 + 100) <> s.Objects.IndexOf(o), 'the corner of the box is no longer on the object when it is turned 90');
      Check(ed.ObjectAt(8000, 7500) = s.Objects.IndexOf(o), 'the middle is');
      o.Rotation := 30;
      ed.Selected := s.Objects.IndexOf(o);
      ed.RotateSelected(90, True);
      Check(Turned(d, okTriangle).Rotation = 120, 'rotate by 90 more');
      ed.RotateSelected(-130, True);
      Check(Turned(d, okTriangle).Rotation = 350, 'rotate back past 0: ' + IntToStr(Turned(d, okTriangle).Rotation));
      ed.Undo;
      Check(Turned(d, okTriangle).Rotation = 120, 'undo of a rotation');
      ed.RotateSelected(0, False);
      Check(Turned(d, okTriangle).Rotation = 0, 'reset');
      o := Turned(d, okTriangle);
      o.Rotation := 90;
      { dragging the east handle 1000 to the east in the turned axes moves the middle half of it, down the slide }
      r := ed.ResizeTurned(o.Geom, hdE, 0, 1000, 90);
      Check((r.W = o.Geom.W + 1000) and (r.H = o.Geom.H), 'resize turned 90: size ' + IntToStr(r.W) + 'x' + IntToStr(r.H));
      Check((Abs((r.X + r.W / 2) - (o.Geom.X + o.Geom.W / 2)) <= 2) and (Abs((r.Y + r.H / 2) - (o.Geom.Y + o.Geom.H / 2 + 500)) <= 2),
        'resize turned 90: middle moved ' + IntToStr(Round(r.X + r.W / 2 - (o.Geom.X + o.Geom.W / 2))) + ',' + IntToStr(Round(r.Y + r.H / 2 - (o.Geom.Y + o.Geom.H / 2))));
    finally
      ed.Free;
    end;
  finally
    w.Free;
    d.Free;
  end;
  if fails = 0 then WriteLn('rotate_test: all passed') else begin WriteLn('rotate_test: ', fails, ' FAILED'); Halt(1); end;
end.
