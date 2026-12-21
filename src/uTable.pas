unit uTable;
{$mode objfpc}{$H+}
{ Tables on slides: a table object (okTable) holds a grid of cells; every cell is a text frame of its own. LayoutTable sets the
  place of each cell from the column widths and from how tall the text of each row is, and the height of the table.
  Editing: AddTable, InsertRow, DeleteRow, InsertColumn, DeleteColumn, CellIndexAt. }

interface

uses SysUtils, Classes, Math, uRich, uLayout, uSlide;

function AddTable(Deck: TDeck; S: TSlide; ARows, ACols: Integer; const R: TRect100): TSlideObject;
procedure LayoutTable(Deck: TDeck; T: TSlideObject);
procedure LayoutTables(Deck: TDeck; S: TSlide);
procedure LayoutAllTables(Deck: TDeck);
procedure InsertRow(Deck: TDeck; S: TSlide; T: TSlideObject; At: Integer);
procedure DeleteRow(T: TSlideObject; At: Integer);
procedure InsertColumn(Deck: TDeck; S: TSlide; T: TSlideObject; At: Integer);
procedure DeleteColumn(T: TSlideObject; At: Integer);
{ the cell (index into Cells) under a point of the slide, or -1 }
function CellIndexAt(T: TSlideObject; X, Y: Integer): Integer;
{ merge the cells of a block of the grid into the one at its top left (the others lie under it); Unmerge undoes it for the cell
  at (R, C), whichever cell of a merged block that is }
procedure MergeCells(Deck: TDeck; T: TSlideObject; R1, C1, R2, C2: Integer);
procedure UnmergeCell(Deck: TDeck; T: TSlideObject; R, C: Integer);
function IsMerged(T: TSlideObject; R, C: Integer): Boolean;
{ the top-left cell that shows the cell at (R, C), as its row and column }
procedure OwnerOf(T: TSlideObject; R, C: Integer; out OR_, OC: Integer);
{ a new empty table of ARows x ACols that is not on a slide yet (the readers use it); cells are filled in by the caller }
function NewTableShell(ARows, ACols: Integer; const R: TRect100): TSlideObject;
function NewCell(Deck: TDeck; M: TMaster; T: TSlideObject): TSlideObject;

implementation

uses uFontMeasure;

const
  MinRowH = 900;

var
  Fonts: TPdfFonts = nil;
  Meas: TPdfMeasurer = nil;

function TableMeasurer: TPdfMeasurer;
begin
  if Meas = nil then
  begin
    Fonts := TPdfFonts.Create;
    Meas := TPdfMeasurer.Create(Fonts);
  end;
  Result := Meas;
end;

function NewCell(Deck: TDeck; M: TMaster; T: TSlideObject): TSlideObject;
begin
  Result := TSlideObject.Create(okText);
  Result.Owner := T;
  Result.HasGeom := True;
  Result.Inset := 150;
  Result.Anchor := vaMiddle;
  Result.HasLine := True;
  Result.LineColor := Deck.Theme.Colors[0];
  Result.LineSlot := 0;
  Result.LineWidth := 25;
  Deck.PrepareFrame(Result, M);
  Result.Text.SetParaStyle(0, 0, 'Normal');
  Result.Text.ClearUndo;
end;

function NewTableShell(ARows, ACols: Integer; const R: TRect100): TSlideObject;
var
  i: Integer;
begin
  Result := TSlideObject.Create(okTable);
  Result.HasGeom := True;
  Result.Geom := R;
  Result.Rows := ARows;
  Result.Cols := ACols;
  SetLength(Result.ColW, ACols);
  for i := 0 to ACols - 1 do Result.ColW[i] := R.W div Max(1, ACols);
  SetLength(Result.RowMin, ARows);
  for i := 0 to ARows - 1 do Result.RowMin[i] := Max(MinRowH, R.H div Max(1, ARows));
end;

function AddTable(Deck: TDeck; S: TSlide; ARows, ACols: Integer; const R: TRect100): TSlideObject;
var
  r0, c0: Integer;
  m: TMaster;
  cell: TSlideObject;
begin
  ARows := Max(1, ARows);
  ACols := Max(1, ACols);
  m := Deck.FindMaster(S.Master);
  Result := NewTableShell(ARows, ACols, R);
  for r0 := 0 to ARows - 1 do
    for c0 := 0 to ACols - 1 do
    begin
      cell := NewCell(Deck, m, Result);
      cell.Text.ApplyChar(DocPos(0, 0), DocPos(0, 0), PropsSize(40), []);
      Result.Cells.Add(cell);
      if r0 > 0 then
      begin
        cell.HasFill := True;
        cell.FillColor := Deck.Theme.Colors[1];
        cell.FillSlot := 1;
      end;
      if r0 = 0 then
      begin
        cell.Text.ApplyChar(DocPos(0, 0), DocPos(0, 0), PropsThemeColor(1, Deck.Theme.Colors[1]), []);
        cell.Text.ApplyChar(DocPos(0, 0), DocPos(0, 0), PropsFlag(ffBold, True), []);
        cell.HasFill := True;
        cell.FillColor := Deck.Theme.Colors[2];
        cell.FillSlot := 2;
      end;
    end;
  S.Objects.Add(Result);
  LayoutTable(Deck, Result);
end;

function SpanW(T: TSlideObject; C, N: Integer): Integer;
var
  k: Integer;
begin
  Result := 0;
  for k := C to Min(T.Cols - 1, C + N - 1) do Result := Result + T.ColW[k];
end;

{ the height the text of a cell asks for in a width, with the room around it }
function NeedH(Cell: TSlideObject; W: Integer): Integer;
var
  ps: TPageSetup;
  lay: TLayout;
begin
  ps := Cell.Text.PageSetup;
  ps.Width := Mm100ToTwips(Max(W - 2 * Cell.Inset, 100));
  Cell.Text.SetPageQuiet(ps);
  lay := TLayout.Create(Cell.Text, TableMeasurer);
  try
    lay.Flat := True;
    lay.Run;
    Result := Round(lay.PageH * 2540 / 96) + 2 * Cell.Inset;
  finally
    lay.Free;
  end;
end;

procedure LayoutTable(Deck: TDeck; T: TSlideObject);
var
  r, c, i, y, x, totalW, sumW, rs, cs, tot, need: Integer;
  rowH: array of Integer;
  cell: TSlideObject;
begin
  if (T.Kind <> okTable) or (T.Rows = 0) or (T.Cols = 0) then Exit;
  { the columns keep their proportions, together as wide as the table }
  totalW := Max(T.Geom.W, 100 * T.Cols);
  sumW := 0;
  for c := 0 to T.Cols - 1 do sumW := sumW + T.ColW[c];
  if sumW <= 0 then sumW := 1;
  if sumW <> totalW then
  begin
    for c := 0 to T.Cols - 1 do T.ColW[c] := Max(100, Round(T.ColW[c] * totalW / sumW));
    sumW := 0;
    for c := 0 to T.Cols - 1 do sumW := sumW + T.ColW[c];
    T.ColW[T.Cols - 1] := Max(100, T.ColW[T.Cols - 1] + totalW - sumW);
  end;
  SetLength(rowH, T.Rows);
  for r := 0 to T.Rows - 1 do rowH[r] := T.RowMin[r];
  { cells of one row first, then those that run over several rows (the last row they cover takes up what is missing) }
  for r := 0 to T.Rows - 1 do
    for c := 0 to T.Cols - 1 do
    begin
      cell := T.CellAt(r, c);
      if cell.Covered or (cell.RowSpan > 1) then Continue;
      i := NeedH(cell, SpanW(T, c, cell.ColSpan));
      if i > rowH[r] then rowH[r] := i;
    end;
  for r := 0 to T.Rows - 1 do
    for c := 0 to T.Cols - 1 do
    begin
      cell := T.CellAt(r, c);
      if cell.Covered or (cell.RowSpan <= 1) then Continue;
      rs := Min(cell.RowSpan, T.Rows - r);
      need := NeedH(cell, SpanW(T, c, cell.ColSpan));
      tot := 0;
      for i := r to r + rs - 1 do tot := tot + rowH[i];
      if need > tot then rowH[r + rs - 1] := rowH[r + rs - 1] + need - tot;
    end;
  y := T.Geom.Y;
  for r := 0 to T.Rows - 1 do
  begin
    x := T.Geom.X;
    for c := 0 to T.Cols - 1 do
    begin
      cell := T.CellAt(r, c);
      cs := 1;
      rs := 1;
      if not cell.Covered then
      begin
        cs := Max(1, cell.ColSpan);
        rs := Max(1, cell.RowSpan);
      end;
      tot := 0;
      for i := r to Min(T.Rows - 1, r + rs - 1) do tot := tot + rowH[i];
      cell.Geom := Rect100(x, y, SpanW(T, c, cs), tot);
      x := x + T.ColW[c];
    end;
    y := y + rowH[r];
  end;
  T.Geom := Rect100(T.Geom.X, T.Geom.Y, T.Geom.W, y - T.Geom.Y);
end;

procedure LayoutTables(Deck: TDeck; S: TSlide);
var
  i: Integer;
begin
  for i := 0 to S.Objects.Count - 1 do
    if TSlideObject(S.Objects[i]).Kind = okTable then LayoutTable(Deck, TSlideObject(S.Objects[i]));
end;

procedure LayoutAllTables(Deck: TDeck);
var
  i: Integer;
begin
  for i := 0 to Deck.SlideCount - 1 do LayoutTables(Deck, Deck.Slides[i]);
end;

procedure OwnerOf(T: TSlideObject; R, C: Integer; out OR_, OC: Integer);
var
  rr, cc: Integer;
  k: TSlideObject;
begin
  OR_ := R;
  OC := C;
  if not T.CellAt(R, C).Covered then Exit;
  for rr := R downto 0 do
    for cc := C downto 0 do
    begin
      k := T.CellAt(rr, cc);
      if not k.Covered and (rr + k.RowSpan > R) and (cc + k.ColSpan > C) then begin OR_ := rr; OC := cc; Exit; end;
    end;
end;

function IsMerged(T: TSlideObject; R, C: Integer): Boolean;
var
  k: TSlideObject;
begin
  k := T.CellAt(R, C);
  Result := k.Covered or (k.ColSpan > 1) or (k.RowSpan > 1);
end;

procedure UnmergeCell(Deck: TDeck; T: TSlideObject; R, C: Integer);
var
  rr, cc, r0, c0: Integer;
  k: TSlideObject;
begin
  OwnerOf(T, R, C, r0, c0);
  k := T.CellAt(r0, c0);
  for rr := r0 to Min(T.Rows - 1, r0 + k.RowSpan - 1) do
    for cc := c0 to Min(T.Cols - 1, c0 + k.ColSpan - 1) do T.CellAt(rr, cc).Covered := False;
  k.ColSpan := 1;
  k.RowSpan := 1;
  LayoutTable(Deck, T);
end;

procedure MergeCells(Deck: TDeck; T: TSlideObject; R1, C1, R2, C2: Integer);
var
  r, c, t_, orr, occ: Integer;
  k: TSlideObject;
begin
  if R1 > R2 then begin t_ := R1; R1 := R2; R2 := t_; end;
  if C1 > C2 then begin t_ := C1; C1 := C2; C2 := t_; end;
  R1 := Max(0, R1); C1 := Max(0, C1); R2 := Min(T.Rows - 1, R2); C2 := Min(T.Cols - 1, C2);
  { a block that cuts through merged cells grows until it holds them whole }
  repeat
    t_ := 0;
    for r := R1 to R2 do
      for c := C1 to C2 do
      begin
        OwnerOf(T, r, c, orr, occ);
        k := T.CellAt(orr, occ);
        if orr < R1 then begin R1 := orr; t_ := 1; end;
        if occ < C1 then begin C1 := occ; t_ := 1; end;
        if orr + k.RowSpan - 1 > R2 then begin R2 := Min(T.Rows - 1, orr + k.RowSpan - 1); t_ := 1; end;
        if occ + k.ColSpan - 1 > C2 then begin C2 := Min(T.Cols - 1, occ + k.ColSpan - 1); t_ := 1; end;
      end;
  until t_ = 0;
  if (R1 = R2) and (C1 = C2) then Exit;
  for r := R1 to R2 do
    for c := C1 to C2 do
    begin
      k := T.CellAt(r, c);
      k.ColSpan := 1;
      k.RowSpan := 1;
      k.Covered := (r <> R1) or (c <> C1);
    end;
  T.CellAt(R1, C1).ColSpan := C2 - C1 + 1;
  T.CellAt(R1, C1).RowSpan := R2 - R1 + 1;
  LayoutTable(Deck, T);
end;

{ before a row or column is put in or taken out the merged cells it crosses are split up }
procedure UnmergeCrossing(Deck: TDeck; T: TSlideObject; IsRow: Boolean; At, Count: Integer);
var
  r, c: Integer;
  k: TSlideObject;
begin
  for r := 0 to T.Rows - 1 do
    for c := 0 to T.Cols - 1 do
    begin
      k := T.CellAt(r, c);
      if k.Covered or ((k.RowSpan <= 1) and (k.ColSpan <= 1)) then Continue;
      if IsRow then
      begin
        if (r < At + Count) and (r + k.RowSpan > At) then UnmergeCell(Deck, T, r, c);
      end
      else if (c < At + Count) and (c + k.ColSpan > At) then UnmergeCell(Deck, T, r, c);
    end;
end;

procedure InsertRow(Deck: TDeck; S: TSlide; T: TSlideObject; At: Integer);
var
  c, i: Integer;
  m: TMaster;
  src, cell: TSlideObject;
begin
  At := Max(0, Min(T.Rows, At));
  UnmergeCrossing(Deck, T, True, At, 1);
  m := Deck.FindMaster(S.Master);
  { the new row looks like the row it is made from (the one above, or the first) }
  for c := 0 to T.Cols - 1 do
  begin
    src := T.CellAt(Max(0, Min(T.Rows - 1, IfThen(At > 0, At - 1, 0))), c);
    cell := NewCell(Deck, m, T);
    cell.HasLine := src.HasLine; cell.LineColor := src.LineColor; cell.LineSlot := src.LineSlot; cell.LineWidth := src.LineWidth;
    cell.Anchor := src.Anchor;
    cell.Text.ApplyChar(DocPos(0, 0), DocPos(0, 0), PropsSize(40), []);
    if (At > 0) and (T.Rows > 1) and T.CellAt(1, c).HasFill then
    begin
      cell.HasFill := True;
      cell.FillColor := T.CellAt(1, c).FillColor;
      cell.FillSlot := T.CellAt(1, c).FillSlot;
    end;
    T.Cells.Insert(At * T.Cols + c, cell);
  end;
  SetLength(T.RowMin, T.Rows + 1);
  for i := T.Rows downto At + 1 do T.RowMin[i] := T.RowMin[i - 1];
  T.RowMin[At] := MinRowH;
  Inc(T.Rows);
  LayoutTable(Deck, T);
end;

procedure DeleteRow(T: TSlideObject; At: Integer);
var
  c, i: Integer;
begin
  if (T.Rows <= 1) or (At < 0) or (At >= T.Rows) then Exit;
  UnmergeCrossing(nil, T, True, At, 1);
  for c := T.Cols - 1 downto 0 do T.Cells.Delete(At * T.Cols + c);
  for i := At to T.Rows - 2 do T.RowMin[i] := T.RowMin[i + 1];
  Dec(T.Rows);
  SetLength(T.RowMin, T.Rows);
end;

procedure InsertColumn(Deck: TDeck; S: TSlide; T: TSlideObject; At: Integer);
var
  r, i: Integer;
  m: TMaster;
  src, cell: TSlideObject;
begin
  At := Max(0, Min(T.Cols, At));
  UnmergeCrossing(Deck, T, False, At, 1);
  m := Deck.FindMaster(S.Master);
  for r := T.Rows - 1 downto 0 do
  begin
    src := T.CellAt(r, Max(0, Min(T.Cols - 1, IfThen(At > 0, At - 1, 0))));
    cell := NewCell(Deck, m, T);
    cell.HasLine := src.HasLine; cell.LineColor := src.LineColor; cell.LineSlot := src.LineSlot; cell.LineWidth := src.LineWidth;
    cell.HasFill := src.HasFill; cell.FillColor := src.FillColor; cell.FillSlot := src.FillSlot;
    cell.Anchor := src.Anchor;
    cell.Text.ApplyChar(DocPos(0, 0), DocPos(0, 0), PropsSize(40), []);
    T.Cells.Insert(r * T.Cols + At, cell);
  end;
  { the new column takes an even share }
  SetLength(T.ColW, T.Cols + 1);
  for i := T.Cols downto At + 1 do T.ColW[i] := T.ColW[i - 1];
  T.ColW[At] := T.Geom.W div (T.Cols + 1);
  Inc(T.Cols);
  LayoutTable(Deck, T);
end;

procedure DeleteColumn(T: TSlideObject; At: Integer);
var
  r, i: Integer;
begin
  if (T.Cols <= 1) or (At < 0) or (At >= T.Cols) then Exit;
  UnmergeCrossing(nil, T, False, At, 1);
  for r := T.Rows - 1 downto 0 do T.Cells.Delete(r * T.Cols + At);
  for i := At to T.Cols - 2 do T.ColW[i] := T.ColW[i + 1];
  Dec(T.Cols);
  SetLength(T.ColW, T.Cols);
end;

function CellIndexAt(T: TSlideObject; X, Y: Integer): Integer;
var
  i: Integer;
  g: TRect100;
begin
  for i := 0 to T.Cells.Count - 1 do
  begin
    if TSlideObject(T.Cells[i]).Covered then Continue;
    g := TSlideObject(T.Cells[i]).Geom;
    if (X >= g.X) and (X < g.X + g.W) and (Y >= g.Y) and (Y < g.Y + g.H) then Exit(i);
  end;
  Result := -1;
end;

finalization
  Meas.Free;
  Fonts.Free;
end.
