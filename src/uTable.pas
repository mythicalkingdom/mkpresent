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

procedure LayoutTable(Deck: TDeck; T: TSlideObject);
var
  r, c, i, w, h, y, x, totalW, sumW: Integer;
  rowH: array of Integer;
  cell: TSlideObject;
  ps: TPageSetup;
  lay: TLayout;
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
  for r := 0 to T.Rows - 1 do
  begin
    h := T.RowMin[r];
    for c := 0 to T.Cols - 1 do
    begin
      cell := T.CellAt(r, c);
      ps := cell.Text.PageSetup;
      ps.Width := Mm100ToTwips(Max(T.ColW[c] - 2 * cell.Inset, 100));
      cell.Text.SetPageQuiet(ps);
      lay := TLayout.Create(cell.Text, TableMeasurer);
      try
        lay.Flat := True;
        lay.Run;
        i := Round(lay.PageH * 2540 / 96) + 2 * cell.Inset;
      finally
        lay.Free;
      end;
      if i > h then h := i;
    end;
    rowH[r] := h;
  end;
  y := T.Geom.Y;
  for r := 0 to T.Rows - 1 do
  begin
    x := T.Geom.X;
    for c := 0 to T.Cols - 1 do
    begin
      cell := T.CellAt(r, c);
      cell.Geom := Rect100(x, y, T.ColW[c], rowH[r]);
      x := x + T.ColW[c];
    end;
    y := y + rowH[r];
  end;
  w := T.Geom.W;
  T.Geom := Rect100(T.Geom.X, T.Geom.Y, w, y - T.Geom.Y);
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

procedure InsertRow(Deck: TDeck; S: TSlide; T: TSlideObject; At: Integer);
var
  c, i: Integer;
  m: TMaster;
  src, cell: TSlideObject;
begin
  At := Max(0, Min(T.Rows, At));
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
    g := TSlideObject(T.Cells[i]).Geom;
    if (X >= g.X) and (X < g.X + g.W) and (Y >= g.Y) and (Y < g.Y + g.H) then Exit(i);
  end;
  Result := -1;
end;

finalization
  Meas.Free;
  Fonts.Free;
end.
