unit uShapeDlg;
{$mode objfpc}{$H+}
{ Insert > More Shapes: a grid of the shapes, a click picks one. }

interface

uses
  Classes, SysUtils, Math, Types, Graphics, Forms, Controls, StdCtrls, BGRABitmap, BGRABitmapTypes, BGRAVirtualScreen, uTheme, uFlat, uSlide, uShapes;

function ShapeChoiceDialog(Owner: TComponent; out Kind: TObjKind): Boolean;

implementation

const
  Choices: array[0..22] of TObjKind = (okTriangle, okRightTriangle, okDiamond, okParallelogram, okTrapezoid, okPentagon, okHexagon, okOctagon,
    okRightArrow, okLeftArrow, okUpArrow, okDownArrow, okLeftRightArrow, okChevron, okHomePlate, okStar, okStar4, okStar6, okCross, okCallout,
    okRoundRect, okEllipse, okRect);
  Cols = 6;

type
  TPicker = class
    VS: TBGRAVirtualScreen;
    F: TForm;
    Hot: Integer;
    Cell: Integer;
    Picked: Integer;
    Lbl: TLabel;
    procedure Draw(Sender: TObject; B: TBGRABitmap);
    procedure Move(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure Down(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    function At(X, Y: Integer): Integer;
  end;

function TPicker.At(X, Y: Integer): Integer;
begin
  Result := (Y div Cell) * Cols + (X div Cell);
  if (X < 0) or (Y < 0) or (X div Cell >= Cols) or (Result > High(Choices)) then Result := -1;
end;

procedure TPicker.Draw(Sender: TObject; B: TBGRABitmap);
var
  i, k, m: Integer;
  poly: TPoly;
  pts: array of TPointF;
  x0, y0, w, h: Double;
  ln, fl: TBGRAPixel;
begin
  B.Fill(BGRA(255, 255, 255));
  m := Cell div 6;
  for i := 0 to High(Choices) do
  begin
    x0 := (i mod Cols) * Cell;
    y0 := (i div Cols) * Cell;
    if i = Hot then B.FillRectAntialias(x0 + 2, y0 + 2, x0 + Cell - 2, y0 + Cell - 2, BGRA($E1, $E7, $FB));
    w := Cell - 2 * m;
    h := w * 0.75;
    if Choices[i] in [okLeftRightArrow, okChevron, okHomePlate, okRightArrow, okLeftArrow, okParallelogram, okTrapezoid, okRect, okRoundRect, okCallout] then h := w * 0.6;
    if Choices[i] = okCallout then h := w * 0.5;
    fl := BGRA($FF, $E0, $C0);
    ln := BGRA($20, $30, $60);
    if Choices[i] = okEllipse then
    begin
      B.FillEllipseAntialias(x0 + Cell / 2, y0 + Cell / 2, w / 2, h / 2, fl);
      B.EllipseAntialias(x0 + Cell / 2, y0 + Cell / 2, w / 2, h / 2, ln, 1.5);
      Continue;
    end;
    poly := ShapeOutline(Choices[i], w, h);
    SetLength(pts, Length(poly));
    for k := 0 to High(poly) do pts[k] := PointF(x0 + m + poly[k].X, y0 + (Cell - h) / 2 + poly[k].Y - IfThen(Choices[i] = okCallout, h * 0.06, 0));
    B.FillPolyAntialias(pts, fl);
    B.DrawPolygonAntialias(pts, ln, 1.5);
  end;
end;

procedure TPicker.Move(Sender: TObject; Shift: TShiftState; X, Y: Integer);
var
  k: Integer;
begin
  k := At(X, Y);
  if k <> Hot then
  begin
    Hot := k;
    if k >= 0 then Lbl.Caption := ShapeLabel(Choices[k]) else Lbl.Caption := '';
    VS.DiscardBitmap;
  end;
end;

procedure TPicker.Down(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  Picked := At(X, Y);
  if Picked >= 0 then F.ModalResult := mrOk;
end;

function ShapeChoiceDialog(Owner: TComponent; out Kind: TObjKind): Boolean;
var
  p: TPicker;
begin
  Result := False;
  Kind := okRect;
  p := TPicker.Create;
  p.F := TForm.CreateNew(Owner);
  try
    p.Cell := S_(64);
    p.Hot := -1;
    p.Picked := -1;
    p.F.Scaled := False;
    p.F.Caption := 'More Shapes';
    p.F.BorderStyle := bsDialog;
    p.F.Position := poOwnerFormCenter;
    p.F.ClientWidth := Cols * p.Cell + S_(40);
    p.F.ClientHeight := ((High(Choices) div Cols) + 1) * p.Cell + S_(120);
    ThemeDialog(p.F);
    p.VS := TBGRAVirtualScreen.Create(p.F);
    p.VS.Parent := p.F;
    p.VS.SetBounds(S_(20), S_(20), Cols * p.Cell, ((High(Choices) div Cols) + 1) * p.Cell);
    p.VS.OnRedraw := @p.Draw;
    p.VS.OnMouseMove := @p.Move;
    p.VS.OnMouseDown := @p.Down;
    p.Lbl := FlatLabel(p.F, '', S_(20), p.F.ClientHeight - S_(86));
    FlatButton(p.F, 'Cancel', p.F.ClientWidth - S_(106), p.F.ClientHeight - S_(52), S_(86), False, mrCancel);
    if p.F.ShowModal = mrOk then
    begin
      Kind := Choices[p.Picked];
      Result := True;
    end;
    CloseFlatPopups;
  finally
    p.F.Free;
    p.Free;
  end;
end;

end.
