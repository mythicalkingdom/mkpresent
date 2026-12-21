program table_test;
{$mode objfpc}{$H+}
{ tables: building, editing (rows and columns), layout, undo snapshots, ODP and PPTX round trips, PDF }
uses SysUtils, Classes, uRich, uSlide, uSlideEdit, uTable, uOdp, uPptxOut, uPptxIn, uSlidePdf;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

procedure SetCell(T: TSlideObject; R, C: Integer; const S: string);
begin
  T.CellAt(R, C).Text.SetPlainText(UnicodeString(S));
end;

function Find(S: TSlide): TSlideObject;
var
  i: Integer;
begin
  Result := nil;
  for i := 0 to S.Objects.Count - 1 do
    if TSlideObject(S.Objects[i]).Kind = okTable then Exit(TSlideObject(S.Objects[i]));
end;

var
  d, d2, d3: TDeck;
  s: TSlide;
  t, t2: TSlideObject;
  ed: TDeckEditor;
  h0, i, k: Integer;
  w: TStringList;
begin
  ForceDirectories('build/test');
  d := TDeck.Create;
  w := TStringList.Create;
  try
    s := d.AddSlide('Default', 'Title and Body');
    t := AddTable(d, s, 3, 2, Rect100(2000, 4000, 20000, 3000));
    Check((t.Rows = 3) and (t.Cols = 2) and (t.Cells.Count = 6), 'a table of 3 x 2');
    Check(t.CellAt(0, 0).HasFill and (t.CellAt(1, 0).Geom.W > 0), 'header cells are filled');
    Check(t.CellAt(1, 1).Geom.X = 2000 + t.ColW[0], 'cell places follow the columns');
    Check(t.CellAt(2, 0).Geom.Y > t.CellAt(1, 0).Geom.Y, 'rows follow each other');
    h0 := t.Geom.H;
    SetCell(t, 1, 0, 'a long long long long long long long long long long long long long long long long long long long long text');
    LayoutTable(d, t);
    Check(t.Geom.H > h0, 'a row grows with its text');
    SetCell(t, 0, 0, 'Name');
    SetCell(t, 0, 1, 'Role');
    SetCell(t, 2, 1, 'Teacher');

    ed := TDeckEditor.Create(d);
    try
      ed.SlideIndex := 0;
      ed.Selected := s.Objects.IndexOf(t);
      ed.TableOp(toRowBelow, 1, 0);
      Check(t.Rows = 4, 'row added');
      Check(t.CellAt(2, 0).Text.IsEmpty, 'the new row is empty');
      Check(t.CellAt(3, 1).Text.PlainText = 'Teacher', 'the rows below moved down');
      ed.TableOp(toColRight, 0, 0);
      Check((t.Cols = 3) and (t.Cells.Count = 12), 'column added');
      Check(t.CellAt(0, 0).Text.PlainText = 'Name', 'the first column stayed');
      Check(t.CellAt(0, 2).Text.PlainText = 'Role', 'the next column moved right');
      ed.TableOp(toDelCol, 0, 1);
      Check(t.Cols = 2, 'column deleted');
      ed.TableOp(toDelRow, 2, 0);
      Check(t.Rows = 3, 'row deleted');
      ed.Undo;
      Check(Find(d.Slides[0]).Rows = 4, 'undo restores the row ' + IntToStr(Find(d.Slides[0]).Rows));
      ed.Undo;
      ed.Undo;
      ed.Undo;
      Check((Find(d.Slides[0]).Rows = 3) and (Find(d.Slides[0]).Cols = 2), 'undo back to the start');
      Check(Find(d.Slides[0]).CellAt(0, 0).Text.PlainText = 'Name', 'text survives undo');
    finally
      ed.Free;
    end;
    t := Find(d.Slides[0]);

    { ODP }
    SaveOdp(d, 'build/test/table.odp');
    d2 := TDeck.Create;
    try
      LoadOdp(d2, 'build/test/table.odp', w);
      t2 := Find(d2.Slides[0]);
      Check(t2 <> nil, 'odp: the table is back');
      if t2 <> nil then
      begin
        Check((t2.Rows = 3) and (t2.Cols = 2), 'odp: size');
        Check(t2.CellAt(0, 1).Text.PlainText = 'Role', 'odp: text');
        Check(t2.CellAt(0, 0).HasFill and (t2.CellAt(0, 0).FillSlot = 2), 'odp: header fill and its theme slot');
        Check(t2.CellAt(1, 0).HasLine, 'odp: borders');
        Check(Abs(t2.Geom.H - t.Geom.H) < 100, 'odp: height ' + IntToStr(t2.Geom.H) + ' / ' + IntToStr(t.Geom.H));
      end;
    finally
      d2.Free;
    end;

    { PPTX out and in }
    w.Clear;
    SavePptx(d, 'build/test/table.pptx', w);
    d3 := TDeck.Create;
    try
      w.Clear;
      LoadPptx(d3, 'build/test/table.pptx', w);
      t2 := Find(d3.Slides[0]);
      Check(t2 <> nil, 'pptx: the table is back');
      if t2 <> nil then
      begin
        Check((t2.Rows = 3) and (t2.Cols = 2), 'pptx: size');
        Check(t2.CellAt(2, 1).Text.PlainText = 'Teacher', 'pptx: text');
        Check(t2.CellAt(0, 0).HasFill, 'pptx: header fill');
        Check(Abs(t2.ColW[0] - t.ColW[0]) < 50, 'pptx: column widths');
      end;
    finally
      d3.Free;
    end;

    { video and sound }
    d.AddMedia(d.Slides[0], 'FAKEMP4' + StringOfChar('x', 5000), 'video/mp4', 'clip.mp4', Rect100(1000, 1000, 6000, 3375));
    d.AddMedia(d.Slides[0], 'FAKEMP3' + StringOfChar('y', 3000), 'audio/mpeg', 'song.mp3', Rect100(8000, 1000, 4000, 1000));
    SaveOdp(d, 'build/test/media.odp');
    d2 := TDeck.Create;
    try
      w.Clear;
      LoadOdp(d2, 'build/test/media.odp', w);
      k := 0;
      for i := 0 to d2.Slides[0].Objects.Count - 1 do
        with TSlideObject(d2.Slides[0].Objects[i]) do
          if (Kind = okMedia) and (Length(ImageData) > 3000) and (Alt <> '') then Inc(k);
      Check(k = 2, 'odp: video and sound come back ' + IntToStr(k));
    finally
      d2.Free;
    end;
    SavePptx(d, 'build/test/media.pptx', w);
    d3 := TDeck.Create;
    try
      w.Clear;
      LoadPptx(d3, 'build/test/media.pptx', w);
      k := 0;
      for i := 0 to d3.Slides[0].Objects.Count - 1 do
        with TSlideObject(d3.Slides[0].Objects[i]) do
          if (Kind = okMedia) and (Length(ImageData) > 3000) then
          begin
            Inc(k);
            if Alt = '' then Dec(k);
          end;
      Check(k = 2, 'pptx: video and sound come back ' + IntToStr(k));
    finally
      d3.Free;
    end;

    { merged cells }
    d2 := TDeck.Create;
    d3 := nil;
    try
      s := d2.AddSlide('Default', 'Title and Body');
      t := AddTable(d2, s, 3, 3, Rect100(2000, 4000, 24000, 3000));
      SetCell(t, 0, 0, 'Title across');
      MergeCells(d2, t, 0, 0, 0, 2);
      Check((t.CellAt(0, 0).ColSpan = 3) and t.CellAt(0, 1).Covered and t.CellAt(0, 2).Covered, 'merged across');
      Check(t.CellAt(0, 0).Geom.W = t.ColW[0] + t.ColW[1] + t.ColW[2], 'the merged cell is as wide as the columns it covers');
      Check(CellIndexAt(t, t.CellAt(0, 0).Geom.X + t.ColW[0] + 50, t.CellAt(0, 0).Geom.Y + 50) = 0, 'a click on the covered place finds the merged cell');
      MergeCells(d2, t, 1, 0, 2, 0);
      Check((t.CellAt(1, 0).RowSpan = 2) and t.CellAt(2, 0).Covered, 'merged down');
      Check(t.CellAt(1, 0).Geom.H = t.CellAt(1, 1).Geom.H + t.CellAt(2, 1).Geom.H, 'the merged cell is as tall as its rows');
      OwnerOf(t, 2, 0, i, k);
      Check((i = 1) and (k = 0), 'owner of a covered cell');
      { a block that cuts a merged cell takes it whole }
      MergeCells(d2, t, 0, 2, 1, 2);
      Check((t.CellAt(0, 0).ColSpan = 3) and (t.CellAt(0, 0).RowSpan = 3), 'the block grew over the merged cell: ' + IntToStr(t.CellAt(0, 0).ColSpan) + 'x' + IntToStr(t.CellAt(0, 0).RowSpan));
      UnmergeCell(d2, t, 1, 2);
      Check((t.CellAt(0, 0).ColSpan = 1) and not t.CellAt(0, 1).Covered and not t.CellAt(1, 0).Covered and not t.CellAt(2, 2).Covered, 'split');
      MergeCells(d2, t, 0, 0, 0, 1);
      MergeCells(d2, t, 2, 1, 2, 2);
      InsertColumn(d2, s, t, 1);
      Check(t.Cols = 4, 'column added');
      Check((t.CellAt(0, 0).ColSpan = 1) and not t.CellAt(0, 1).Covered, 'a merged cell the new column cuts through is split');
      ed := TDeckEditor.Create(d2);
      try
        ed.SlideIndex := 0;
        ed.Selected := s.Objects.IndexOf(t);
        ed.TableOp(toMergeRight, 1, 1);
        Check(t.CellAt(1, 1).ColSpan = 2, 'merge right from the editor');
        ed.Undo;
        Check(Find(d2.Slides[0]).CellAt(1, 1).ColSpan = 1, 'undo of a merge');
      finally
        ed.Free;
      end;
      s := d2.Slides[0];
      t := Find(s);
      MergeCells(d2, t, 0, 0, 0, 3);
      SetCell(t, 0, 0, 'Merged & kept');
      SaveOdp(d2, 'build/test/merge.odp');
      d3 := TDeck.Create;
      w.Clear;
      LoadOdp(d3, 'build/test/merge.odp', w);
      t2 := Find(d3.Slides[0]);
      Check((t2 <> nil) and (t2.CellAt(0, 0).ColSpan = 4) and t2.CellAt(0, 3).Covered, 'odp: merged cell comes back');
      FreeAndNil(d3);
      SavePptx(d2, 'build/test/merge.pptx', w);
      d3 := TDeck.Create;
      LoadPptx(d3, 'build/test/merge.pptx', w);
      t2 := Find(d3.Slides[0]);
      Check((t2 <> nil) and (t2.CellAt(0, 0).ColSpan = 4) and t2.CellAt(0, 2).Covered, 'pptx: merged cell comes back');
      ExportDeckPdf(d2, 'build/test/merge.pdf');
    finally
      d3.Free;
      d2.Free;
    end;

    { PDF }
    ExportDeckPdf(d, 'build/test/table.pdf');
    Check(FileExists('build/test/table.pdf'), 'pdf written');
  finally
    w.Free;
    d.Free;
  end;
  if fails = 0 then WriteLn('table_test: all passed') else begin WriteLn('table_test: ', fails, ' FAILED'); Halt(1); end;
end.
