unit uSlideCanvas;
{$mode objfpc}{$H+}
{ The big view of the current slide: select, move and resize objects (snapping to the slide and to the other objects, Alt
  turns that off), nudge with the arrow keys, and edit the text of a frame (double click or Enter on a selected frame).
  All changes go through TDeckEditor (uSlideEdit), so they can be undone. }

interface

uses
  Classes, SysUtils, Graphics, Controls, Forms, ExtCtrls, Math, Types, LCLType, LCLIntf, Clipbrd,
  BGRABitmap, BGRABitmapTypes, BGRAVirtualScreen, uTheme, uRich, uLayout, uSlide, uSlideEdit, uSlideDraw, uTable, uImage, uRotate, uAnim, StrUtils;

type
  TObjArray = array of TSlideObject;

  TSlideCanvas = class(TBGRAVirtualScreen)
  private
    FEd: TDeckEditor;
    FOX, FOY: Integer;
    FScale: Double;
    FOnChanged, FOnSelection, FOnFormat: TNotifyEvent;
    { dragging an object }
    FDragH: THandle;
    FAdjDrag: Integer;          { the adjust handle that is dragged, -1 = none }
    FDragStart: TRect100;
    FDragX, FDragY: Integer;
    FDragPushed: Boolean;
    FSnap: Boolean;
    FMarq: Boolean;                       { a rubber band is being drawn }
    FMarqX, FMarqY, FMarqX2, FMarqY2: Integer;
    { editing the text of a frame }
    FEditObj: TSlideObject;
    FEditRot: Integer;               { the rotation of the text box being edited, put back at the end }
    FClickX, FClickY: Integer;          { where the mouse last went down, on the slide: picks the cell of a table }
    FCaret, FAnchor: TDocPos;
    FGoalX: Integer;
    FFl: TFrameLayout;
    FFlValid: Boolean;
    FBlinkOn: Boolean;
    FTimer: TTimer;
    FSelDrag: Boolean;
    procedure DoRedraw(Sender: TObject; B: TBGRABitmap);
    procedure DoDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure DoMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure DoUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure DoDbl(Sender: TObject);
    procedure Blink(Sender: TObject);
    procedure Geometry;
    function ToSlideX(X: Integer): Integer;
    function ToSlideY(Y: Integer): Integer;
    function ScreenRect(const R: TRect100): TRect;
    procedure EnsureFl;
    procedure DocChanged(Sender: TObject);
    function PosAtPoint(X, Y: Integer): TDocPos;
    procedure CaretXY(out X, Y, H: Integer);
    function HasSel: Boolean;
    procedure OrderedSel(out A, B: TDocPos);
    procedure DeleteSel;
    procedure InsertStr(const S: UnicodeString);
    function StepLeft(P: TDocPos): TDocPos;
    function StepRight(P: TDocPos): TDocPos;
    procedure MoveCaret(P: TDocPos; Extend, KeepGoal: Boolean);
    procedure Notify;
    procedure SelChanged;
    function DrawHandles(B: TBGRABitmap; const R: TRect; Rot: Integer; ShowRot: Boolean): Boolean;
  protected
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure UTF8KeyPress(var UTF8Key: TUTF8Char); override;
    procedure DoEnter; override;
    procedure DoExit; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure SetEditor(AEd: TDeckEditor);
    procedure Refresh;                       { the deck changed: draw again, and leave text editing if its frame is gone }
    procedure BeginEdit(Select: Boolean);
    function EditObjAlive: Boolean;
    { the cell of the table that is being edited (or the first one when only the table is selected) }
    function CellRC(out Row, Col: Integer): Boolean;
    procedure MoveCell(Step: Integer);
    procedure GoCell(T: TSlideObject; Idx: Integer);
    procedure EndEdit;
    function Editing: Boolean;
    property Editor: TDeckEditor read FEd;
    property OnChanged: TNotifyEvent read FOnChanged write FOnChanged;         { the deck was changed (it needs saving) }
    property OnSelection: TNotifyEvent read FOnSelection write FOnSelection;   { the selected object or slide changed }
    { formatting: what is selected in the frame, or all of the text when a frame is selected but not being edited }
    function TextTarget: TSlideObject;
    function Targets: TObjArray;
    function ToggleFlag(F: TFontFlag): Boolean;
    function ApplyChar(const P: TCharProps; Drop: TCharFields = []): Boolean;
    function ApplyParaStyle(const StyleName: string): Boolean;
    function ApplyAlign(A: TParaAlign): Boolean;
    function AttrsAtCaret(out A: TCharAttrs): Boolean;
    function ParaStyleAtCaret: string;
    function CharStyleAtCaret: string;
    function ApplyCharStyle(const StyleName: string): Boolean;       { '' = no character style }
    { helpers: the text frame being edited, where the caret is, and putting a helper's paragraphs in it }
    { hyperlinks: the address of the link at the caret (or at the start of the selection), and making the selection a link }
    function LinkAtSelection: string;
    function HasSelection: Boolean;
    function SetLinkTarget(const URL, LinkText: string): Boolean;
    function InsertField(Kind: TFieldKind): Boolean;     { a field (slide number, date) at the caret of the frame being edited }
    function EditDoc: TRichDoc;
    function CaretPara: Integer;
    function SelectionText: string;
    function InsertHelperParas(const Paras: TParaArray; EditFirst, EditCount: Integer): Boolean;
    function PastePicture: Boolean;
    procedure Clip(Op: Char);                 { 'c' copy, 'x' cut, 'v' paste: text while editing, else objects }
    property OnFormatState: TNotifyEvent read FOnFormat write FOnFormat;
  end;

implementation

const
  HandleSz = 5;
  RotHandleDist = 24;          { the rotation handle is this far (px) above the box }

constructor TSlideCanvas.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  OnRedraw := @DoRedraw;
  OnMouseDown := @DoDown;
  OnMouseMove := @DoMove;
  OnMouseUp := @DoUp;
  OnDblClick := @DoDbl;
  TabStop := True;
  Cursor := crDefault;
  FDragH := hdNone;
  FAdjDrag := -1;
  FTimer := TTimer.Create(Self);
  FTimer.Interval := 530;
  FTimer.OnTimer := @Blink;
  FTimer.Enabled := False;
  FBlinkOn := True;
  FGoalX := -1;
  FScale := 0.01;
end;

destructor TSlideCanvas.Destroy;
begin
  FreeFrameLayout(FFl);
  inherited Destroy;
end;

procedure TSlideCanvas.SetEditor(AEd: TDeckEditor);
begin
  EndEdit;
  FEd := AEd;
  DiscardBitmap;
end;

procedure TSlideCanvas.Notify;
begin
  if Assigned(FOnChanged) then FOnChanged(Self);
end;

procedure TSlideCanvas.SelChanged;
begin
  if Assigned(FOnSelection) then FOnSelection(Self);
  if Assigned(FOnFormat) then FOnFormat(Self);
end;

function TSlideCanvas.Editing: Boolean;
begin
  Result := FEditObj <> nil;
end;

function TSlideCanvas.EditObjAlive: Boolean;
var
  i: Integer;
begin
  Result := False;
  if (FEditObj = nil) or (FEd.CurrentSlide = nil) then Exit;
  if FEditObj.Owner = nil then Exit(FEd.CurrentSlide.Objects.IndexOf(FEditObj) >= 0);
  for i := 0 to FEd.CurrentSlide.Objects.Count - 1 do
    if (TSlideObject(FEd.CurrentSlide.Objects[i]).Cells <> nil) and (TSlideObject(FEd.CurrentSlide.Objects[i]).Cells.IndexOf(FEditObj) >= 0) then Exit(True);
end;

{ in a table: the cell Step cells on (Tab = 1, Shift+Tab = -1); Tab in the last cell adds a row }
function TSlideCanvas.CellRC(out Row, Col: Integer): Boolean;
var
  t: TSlideObject;
  k: Integer;
begin
  Result := False;
  Row := 0; Col := 0;
  if (FEditObj <> nil) and (FEditObj.Owner <> nil) then t := FEditObj.Owner
  else t := FEd.SelectedObject;
  if (t = nil) or (t.Kind <> okTable) then Exit;
  k := 0;
  if FEditObj <> nil then k := Max(0, t.Cells.IndexOf(FEditObj));
  Row := k div t.Cols;
  Col := k mod t.Cols;
  Result := True;
end;

procedure TSlideCanvas.MoveCell(Step: Integer);
var
  t: TSlideObject;
  k: Integer;
begin
  if (FEditObj = nil) or (FEditObj.Owner = nil) then Exit;
  t := FEditObj.Owner;
  k := t.Cells.IndexOf(FEditObj) + Step;
  { the cells under a merged one are passed over }
  while (k >= 0) and (k < t.Cells.Count) and TSlideObject(t.Cells[k]).Covered do Inc(k, Step);
  if k < 0 then k := t.Cells.Count - 1;
  if k >= t.Cells.Count then
  begin
    EndEdit;
    FEd.TableOp(toRowBelow, t.Rows - 1, 0);
    k := t.Cells.Count - t.Cols;
  end;
  GoCell(t, k);
end;

procedure TSlideCanvas.GoCell(T: TSlideObject; Idx: Integer);
var
  g: TRect100;
begin
  EndEdit;
  g := TSlideObject(T.Cells[Idx]).Geom;
  FClickX := g.X + 1;
  FClickY := g.Y + 1;
  BeginEdit(False);
end;

procedure TSlideCanvas.Refresh;
begin
  if (FEditObj <> nil) and not EditObjAlive then EndEdit;
  FFlValid := False;
  DiscardBitmap;
end;

procedure TSlideCanvas.Blink(Sender: TObject);
begin
  FBlinkOn := not FBlinkOn;
  if FEditObj <> nil then DiscardBitmap;
end;

procedure TSlideCanvas.DoEnter;
begin
  inherited DoEnter;
  DiscardBitmap;
end;

procedure TSlideCanvas.DoExit;
begin
  inherited DoExit;
  DiscardBitmap;
end;

{ ===================================================================== geometry }

procedure TSlideCanvas.Geometry;
var
  m: Integer;
  sw, sh: Double;
begin
  m := S_(28);
  if FEd = nil then Exit;
  sw := (Width - 2 * m) / FEd.Deck.Width;
  sh := (Height - 2 * m) / FEd.Deck.Height;
  FScale := Max(0.0005, Min(sw, sh));
  FOX := (Width - Round(FEd.Deck.Width * FScale)) div 2;
  FOY := (Height - Round(FEd.Deck.Height * FScale)) div 2;
end;

function TSlideCanvas.ToSlideX(X: Integer): Integer;
begin
  Result := Round((X - FOX) / FScale);
end;

function TSlideCanvas.ToSlideY(Y: Integer): Integer;
begin
  Result := Round((Y - FOY) / FScale);
end;

function TSlideCanvas.ScreenRect(const R: TRect100): TRect;
begin
  Result := Rect(FOX + Round(R.X * FScale), FOY + Round(R.Y * FScale),
    FOX + Round((R.X + R.W) * FScale), FOY + Round((R.Y + R.H) * FScale));
end;

{ ===================================================================== drawing }

function TSlideCanvas.DrawHandles(B: TBGRABitmap; const R: TRect; Rot: Integer; ShowRot: Boolean): Boolean;
var
  xs, ys: array[0..2] of Integer;
  i, j, h: Integer;
  cx, cy, px, py, qx, qy: Double;
  c: array[0..3] of TPointF;

  procedure Turn(X, Y: Double; out RX, RY: Double);
  begin
    RotatePoint(cx, cy, Rot, X, Y, RX, RY);
  end;

begin
  Result := True;
  h := S_(HandleSz);
  cx := (R.Left + R.Right) / 2;
  cy := (R.Top + R.Bottom) / 2;
  { the outline, turned with the object }
  Turn(R.Left, R.Top, px, py); c[0] := PointF(px, py);
  Turn(R.Right, R.Top, px, py); c[1] := PointF(px, py);
  Turn(R.Right, R.Bottom, px, py); c[2] := PointF(px, py);
  Turn(R.Left, R.Bottom, px, py); c[3] := PointF(px, py);
  if Rot = 0 then B.RectangleAntialias(R.Left, R.Top, R.Right, R.Bottom, Pix(Theme.Accent), 1.5)
  else B.DrawPolygonAntialias(c, Pix(Theme.Accent), 1.5);
  xs[0] := R.Left; xs[1] := (R.Left + R.Right) div 2; xs[2] := R.Right;
  ys[0] := R.Top; ys[1] := (R.Top + R.Bottom) div 2; ys[2] := R.Bottom;
  if ShowRot then
  begin
    Turn(cx, R.Top, px, py);
    Turn(cx, R.Top - S_(RotHandleDist), qx, qy);
    B.DrawLineAntialias(px, py, qx, qy, Pix(Theme.Accent), 1);
    B.FillEllipseAntialias(qx, qy, h, h, BGRA(255, 255, 255));
    B.EllipseAntialias(qx, qy, h, h, Pix(Theme.Accent), 1.5);
  end;
  for i := 0 to 2 do
    for j := 0 to 2 do
      if not ((i = 1) and (j = 1)) then
      begin
        Turn(xs[i], ys[j], px, py);
        B.FillRect(Round(px) - h, Round(py) - h, Round(px) + h + 1, Round(py) + h + 1, BGRA(255, 255, 255), dmSet);
        B.Rectangle(Round(px) - h, Round(py) - h, Round(px) + h + 1, Round(py) + h + 1, Pix(Theme.Accent), dmSet);
      end;
end;

procedure TSlideCanvas.EnsureFl;
begin
  if FFlValid or (FEditObj = nil) then Exit;
  FreeFrameLayout(FFl);
  FFl := LayoutFrame(FEd.Deck, FEd.CurrentSlide, FEditObj);
  FFlValid := True;
end;

procedure TSlideCanvas.CaretXY(out X, Y, H: Integer);
var
  li: Integer;
  L: TLine;
  f96: Double;
begin
  X := 0; Y := 0; H := 10;
  EnsureFl;
  if (FFl.Lay = nil) or (Length(FFl.Lay.Lines) = 0) then Exit;
  li := FFl.Lay.LineIndexOf(FCaret);
  if li < 0 then li := 0;
  L := FFl.Lay.Lines[li];
  f96 := FScale * 2540 / 96;
  X := FOX + Round((FFl.OriginX + L.X0 + FFl.Lay.XOfPos(L, FCaret.Offset)) * f96);
  Y := FOY + Round((FFl.OriginY + L.Y) * f96);
  H := Max(4, Round(L.H * f96));
end;

procedure TSlideCanvas.DoRedraw(Sender: TObject; B: TBGRABitmap);
var
  s: TSlide;
  i, x, y, h: Integer;
  ai: Integer;
  hx, hy, ax, ay: Double;
  r: TRect;
  o: TSlideObject;
  g: TGuide;
  a, b2: TDocPos;
  L: TLine;
  lo, hi, x1, x2: Integer;
  f96: Double;
  badge: string;
  ac: TAnimClass;
begin
  B.Fill(Pix(Theme.Desk));
  if FEd = nil then Exit;
  s := FEd.CurrentSlide;
  if s = nil then Exit;
  Geometry;
  { a soft shadow and the slide }
  B.FillRect(FOX + S_(3), FOY + S_(4), FOX + Round(FEd.Deck.Width * FScale) + S_(3), FOY + Round(FEd.Deck.Height * FScale) + S_(4),
    PixA(Theme.Shadow, 90), dmDrawWithTransparency);
  DrawSlide(B, FEd.Deck, s, FOX, FOY, FScale);
  { empty placeholders show what they are for }
  for i := 0 to s.Objects.Count - 1 do
  begin
    o := TSlideObject(s.Objects[i]);
    if (o.Kind = okText) and (o.Text <> nil) and o.Text.IsEmpty and (o <> FEditObj) then
    begin
      r := ScreenRect(FEd.Deck.RectOf(s, o));
      B.RectangleAntialias(r.Left + 0.5, r.Top + 0.5, r.Right - 0.5, r.Bottom - 0.5, PixA(Theme.Muted, 140), 1, BGRAPixelTransparent);
      B.FontName := Theme.SansName;
      B.FontHeight := S_(15);
      B.FontStyle := [];
      B.TextOut((r.Left + r.Right) div 2 - B.TextSize('Click to add text').cx div 2, (r.Top + r.Bottom) div 2 - S_(8), 'Click to add text', PixA(Theme.Muted, 200));
    end;
  end;
  { a small number on each animated object: its place in the animation of the slide }
  for i := 0 to s.Objects.Count - 1 do
  begin
    o := TSlideObject(s.Objects[i]);
    if not ObjectHasAnim(o) then Continue;
    badge := '';
    for ac := Low(TAnimClass) to High(TAnimClass) do
      if o.Anims[ac].Effect <> aeNone then badge := badge + IfThen(badge <> '', ' ', '') + IfThen(o.Anims[ac].Trigger <> 0, 'T', IntToStr(o.Anims[ac].Order));
    r := ScreenRect(FEd.Deck.RectOf(s, o));
    B.FontName := Theme.SansName;
    B.FontHeight := S_(12);
    B.FontStyle := [];
    B.FillRect(r.Left - S_(2), r.Top - S_(2), r.Left + B.TextSize(badge).cx + S_(8), r.Top + S_(16), PixA(Theme.Accent, 230), dmDrawWithTransparency);
    B.FontName := Theme.SansName;
    B.FontHeight := S_(12);
    B.FontStyle := [];
    B.TextOut(r.Left + S_(2), r.Top - S_(2), badge, BGRAWhite);
  end;
  { text editing: selection, caret }
  if FEditObj <> nil then
  begin
    EnsureFl;
    r := ScreenRect(FEd.Deck.RectOf(s, FEditObj));
    B.RectangleAntialias(r.Left + 0.5, r.Top + 0.5, r.Right - 0.5, r.Bottom - 0.5, Pix(Theme.Accent), 1, BGRAPixelTransparent);
    if HasSel and (FFl.Lay <> nil) then
    begin
      OrderedSel(a, b2);
      f96 := FScale * 2540 / 96;
      for i := 0 to High(FFl.Lay.Lines) do
      begin
        L := FFl.Lay.Lines[i];
        if (L.Para < a.Para) or (L.Para > b2.Para) then Continue;
        lo := L.StartOff; hi := L.EndOff;
        if L.Para = a.Para then lo := Max(lo, a.Offset);
        if L.Para = b2.Para then hi := Min(hi, b2.Offset);
        if hi < lo then Continue;
        if (hi = lo) and not ((L.Para < b2.Para) and L.Last) then Continue;
        x1 := FOX + Round((FFl.OriginX + L.X0 + FFl.Lay.XOfPos(L, lo)) * f96);
        x2 := FOX + Round((FFl.OriginX + L.X0 + FFl.Lay.XOfPos(L, hi)) * f96);
        if L.Last and (L.Para < b2.Para) then Inc(x2, S_(6));
        B.FillRect(x1, FOY + Round((FFl.OriginY + L.Y) * f96), x2, FOY + Round((FFl.OriginY + L.Y + L.H) * f96),
          PixA(Theme.Accent, 80), dmDrawWithTransparency);
      end;
    end;
    if FBlinkOn and Focused then
    begin
      CaretXY(x, y, h);
      B.FillRect(x, y, x + Max(1, S_(1)) + 1, y + h, Pix(Theme.Text), dmSet);
    end;
  end
  else
  begin
    if FEd.SelCount > 1 then
      for i := 0 to s.Objects.Count - 1 do
        if FEd.IsSel(i) then
        begin
          if (TSlideObject(s.Objects[i]).Rotation <> 0) and Rotatable(TSlideObject(s.Objects[i])) then
            r := ScreenRect(RotatedBounds(FEd.Deck.RectOf(s, TSlideObject(s.Objects[i])), TSlideObject(s.Objects[i]).Rotation))
          else r := ScreenRect(FEd.Deck.RectOf(s, TSlideObject(s.Objects[i])));
          B.RectangleAntialias(r.Left + 0.5, r.Top + 0.5, r.Right - 0.5, r.Bottom - 0.5, PixA(Theme.Accent, 160), 1, BGRAPixelTransparent);
        end;
    if FEd.SelCount > 0 then
    begin
      if FEd.RotatableSelected <> nil then
        DrawHandles(B, ScreenRect(FEd.RectOfSelected), FEd.RotatableSelected.Rotation, True)
      else DrawHandles(B, ScreenRect(FEd.RectOfSelected), 0, FEd.GroupRotatable);
      for ai := 0 to 1 do
        if FEd.AdjHandlePos(ai, hx, hy) then
        begin
          ax := FOX + hx * FScale;
          ay := FOY + hy * FScale;
          B.FillPolyAntialias([PointF(ax, ay - S_(6)), PointF(ax + S_(6), ay), PointF(ax, ay + S_(6)), PointF(ax - S_(6), ay)], BGRA(255, 204, 0));
          B.DrawPolygonAntialias([PointF(ax, ay - S_(6)), PointF(ax + S_(6), ay), PointF(ax, ay + S_(6)), PointF(ax - S_(6), ay)], BGRA(120, 90, 0), 1);
        end;
    end;
  end;
  if FMarq then
  begin
    r := Rect(FOX + Round(Min(FMarqX, FMarqX2) * FScale), FOY + Round(Min(FMarqY, FMarqY2) * FScale),
      FOX + Round(Max(FMarqX, FMarqX2) * FScale), FOY + Round(Max(FMarqY, FMarqY2) * FScale));
    B.FillRect(r.Left, r.Top, r.Right, r.Bottom, PixA(Theme.Accent, 40), dmDrawWithTransparency);
    B.RectangleAntialias(r.Left + 0.5, r.Top + 0.5, r.Right - 0.5, r.Bottom - 0.5, Pix(Theme.Accent), 1, BGRAPixelTransparent);
  end;
  { guides while dragging }
  if FDragH <> hdNone then
    for i := 0 to High(FEd.Guides) do
    begin
      g := FEd.Guides[i];
      if g.Vertical then
      begin
        x := FOX + Round(g.Pos * FScale);
        B.DrawLineAntialias(x, FOY - S_(10), x, FOY + Round(FEd.Deck.Height * FScale) + S_(10), BGRA(230, 60, 130), 1);
      end
      else
      begin
        y := FOY + Round(g.Pos * FScale);
        B.DrawLineAntialias(FOX - S_(10), y, FOX + Round(FEd.Deck.Width * FScale) + S_(10), y, BGRA(230, 60, 130), 1);
      end;
    end;
end;

{ ===================================================================== text positions }

function TSlideCanvas.HasSel: Boolean;
begin
  Result := (FEditObj <> nil) and ((FCaret.Para <> FAnchor.Para) or (FCaret.Offset <> FAnchor.Offset));
end;

procedure TSlideCanvas.OrderedSel(out A, B: TDocPos);
begin
  if FEditObj.Text.Compare(FAnchor, FCaret) <= 0 then begin A := FAnchor; B := FCaret; end
  else begin A := FCaret; B := FAnchor; end;
end;

function TSlideCanvas.PosAtPoint(X, Y: Integer): TDocPos;
var
  li: Integer;
  f96: Double;
  lx, ly: Integer;
  L: TLine;
begin
  EnsureFl;
  Result := FEditObj.Text.Clamp(DocPos(0, 0));
  if (FFl.Lay = nil) or (Length(FFl.Lay.Lines) = 0) then Exit;
  f96 := FScale * 2540 / 96;
  lx := Round((X - FOX) / f96) - FFl.OriginX;
  ly := Round((Y - FOY) / f96) - FFl.OriginY;
  li := FFl.Lay.LineAtY(0, ly);
  if li < 0 then li := 0;
  L := FFl.Lay.Lines[li];
  Result := DocPos(L.Para, FFl.Lay.OffsetAtX(L, lx - L.X0));
end;

function TSlideCanvas.StepLeft(P: TDocPos): TDocPos;
begin
  Result := P;
  if P.Offset > 0 then Result.Offset := P.Offset - 1
  else if P.Para > 0 then Result := DocPos(P.Para - 1, FEditObj.Text.ParaLength(P.Para - 1));
end;

function TSlideCanvas.StepRight(P: TDocPos): TDocPos;
begin
  Result := P;
  if P.Offset < FEditObj.Text.ParaLength(P.Para) then Result.Offset := P.Offset + 1
  else if P.Para < FEditObj.Text.ParaCount - 1 then Result := DocPos(P.Para + 1, 0);
end;

procedure TSlideCanvas.MoveCaret(P: TDocPos; Extend, KeepGoal: Boolean);
begin
  FCaret := FEditObj.Text.Clamp(P);
  if not Extend then FAnchor := FCaret;
  if not KeepGoal then FGoalX := -1;
  FBlinkOn := True;
  DiscardBitmap;
  if Assigned(FOnFormat) then FOnFormat(Self);
end;

procedure TSlideCanvas.DocChanged(Sender: TObject);
begin
  FFlValid := False;
  if FEditObj <> nil then
  begin
    FCaret := FEditObj.Text.Clamp(FCaret);
    FAnchor := FEditObj.Text.Clamp(FAnchor);
    if FEditObj.Owner <> nil then LayoutTable(FEd.Deck, FEditObj.Owner);
  end;
  DiscardBitmap;
end;

procedure TSlideCanvas.DeleteSel;
var
  a, b: TDocPos;
begin
  if not HasSel then Exit;
  OrderedSel(a, b);
  FEditObj.Text.DeleteRange(a, b);
  FCaret := a;
  FAnchor := a;
end;

procedure TSlideCanvas.InsertStr(const S: UnicodeString);
begin
  if HasSel then DeleteSel;
  FCaret := FEditObj.Text.InsertText(FCaret, S, FEditObj.Text.FormatAt(FCaret));
  FAnchor := FCaret;
  FGoalX := -1;
  Notify;
end;

function TSlideCanvas.TextTarget: TSlideObject;
var
  k: Integer;
begin
  Result := FEditObj;
  if (Result = nil) and (FEd <> nil) then
  begin
    Result := FEd.SelectedObject;
    if (Result <> nil) and (Result.Kind <> okText) then Result := nil;
    { several selected: the first text frame stands for the others when the state is shown }
    if (Result = nil) and (FEd.SelCount > 1) then
      for k := 0 to FEd.SelCount - 1 do
        if (FEd.SelObject(k) <> nil) and (FEd.SelObject(k).Kind = okText) and (FEd.SelObject(k).Owner = nil) then
        begin
          Result := FEd.SelObject(k);
          Break;
        end;
  end;
end;

{ the frames a format goes to: the one being edited, else every selected text frame }
function TSlideCanvas.Targets: TObjArray;
var
  k: Integer;
begin
  SetLength(Result, 0);
  if FEditObj <> nil then
  begin
    SetLength(Result, 1);
    Result[0] := FEditObj;
    Exit;
  end;
  if FEd = nil then Exit;
  for k := 0 to FEd.SelCount - 1 do
    if (FEd.SelObject(k) <> nil) and (FEd.SelObject(k).Kind = okText) then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := FEd.SelObject(k);
    end;
end;

{ the range to format: the selection, or all the text when the frame is only selected; False when there is none }
function RangeOf(Self_: TSlideCanvas; O: TSlideObject; Editing, Sel: Boolean; A0, B0: TDocPos; out A, B: TDocPos): Boolean;
begin
  if Editing then
  begin
    A := A0; B := B0;
    Result := Sel;
  end
  else
  begin
    A := DocPos(0, 0);
    B := O.Text.DocEnd;
    Result := True;
  end;
end;

function TSlideCanvas.ApplyChar(const P: TCharProps; Drop: TCharFields): Boolean;
var
  k: Integer;
  o: TSlideObject;
  a, b: TDocPos;
begin
  Result := False;
  o := TextTarget;
  if o = nil then Exit;
  if FEditObj <> nil then
  begin
    OrderedSel(a, b);
    if not RangeOf(Self, o, True, HasSel, a, b, a, b) then Exit;
    o.Text.ApplyChar(a, b, P, Drop);
  end
  else
  begin
    FEd.Push;
    for k := 0 to High(Targets) do Targets[k].Text.ApplyChar(DocPos(0, 0), Targets[k].Text.DocEnd, P, Drop);
  end;
  FFlValid := False;
  Notify;
  DiscardBitmap;
  Result := True;
end;

function TSlideCanvas.ToggleFlag(F: TFontFlag): Boolean;
var
  o: TSlideObject;
  at: TCharAttrs;
  a, b: TDocPos;
begin
  Result := False;
  o := TextTarget;
  if o = nil then Exit;
  if FEditObj <> nil then OrderedSel(a, b) else a := DocPos(0, 0);
  if not RangeOf(Self, o, FEditObj <> nil, HasSel, a, b, a, b) then Exit;
  { on when the first character has it off, as in MKWrite }
  at := o.Text.EffectiveAt(DocPos(a.Para, Min(a.Offset + 1, o.Text.ParaLength(a.Para))));
  Result := ApplyChar(PropsFlag(F, not (F in at.Flags)));
end;

function TSlideCanvas.ApplyParaStyle(const StyleName: string): Boolean;
var
  k: Integer;
  o: TSlideObject;
  a, b: TDocPos;
begin
  Result := False;
  o := TextTarget;
  if o = nil then Exit;
  if FEditObj <> nil then
  begin
    OrderedSel(a, b);
  end
  else
  begin
    FEd.Push;
    for k := 0 to High(Targets) do Targets[k].Text.SetParaStyle(0, Targets[k].Text.ParaCount - 1, StyleName);
    a := DocPos(0, 0);
    b := a;
  end;
  if FEditObj <> nil then o.Text.SetParaStyle(a.Para, b.Para, StyleName);
  FFlValid := False;
  Notify;
  DiscardBitmap;
  Result := True;
end;

function TSlideCanvas.ApplyAlign(A: TParaAlign): Boolean;
var
  k: Integer;
  o: TSlideObject;
  p1, p2: TDocPos;
begin
  Result := False;
  o := TextTarget;
  if o = nil then Exit;
  if FEditObj <> nil then
  begin
    OrderedSel(p1, p2);
    o.Text.ApplyPara(p1.Para, p2.Para, ParaAlign(A));
  end
  else
  begin
    FEd.Push;
    for k := 0 to High(Targets) do Targets[k].Text.ApplyPara(0, Targets[k].Text.ParaCount - 1, ParaAlign(A));
  end;
  FFlValid := False;
  Notify;
  DiscardBitmap;
  Result := True;
end;

function TSlideCanvas.AttrsAtCaret(out A: TCharAttrs): Boolean;
var
  o: TSlideObject;
  p: TDocPos;
begin
  Result := False;
  o := TextTarget;
  if o = nil then Exit;
  if FEditObj <> nil then
  begin
    p := FCaret;
    if p.Offset < o.Text.ParaLength(p.Para) then Inc(p.Offset);
  end
  else p := DocPos(0, Min(1, o.Text.ParaLength(0)));
  A := o.Text.EffectiveAt(p);
  Result := True;
end;

function TSlideCanvas.CharStyleAtCaret: string;
var
  o: TSlideObject;
  p: TDocPos;
begin
  Result := '';
  o := TextTarget;
  if o = nil then Exit;
  if FEditObj <> nil then
  begin
    p := FCaret;
    if p.Offset < o.Text.ParaLength(p.Para) then Inc(p.Offset);
  end
  else p := DocPos(0, Min(1, o.Text.ParaLength(0)));
  Result := o.Text.FormatAt(p).Style;
end;

{ the selected words get the character style; a caret alone changes nothing; with no text being edited the whole text of the
  selected frames gets it }
function TSlideCanvas.ApplyCharStyle(const StyleName: string): Boolean;
var
  k: Integer;
  o: TSlideObject;
  a, b: TDocPos;
begin
  Result := False;
  o := TextTarget;
  if o = nil then Exit;
  if FEditObj <> nil then
  begin
    if not HasSel then Exit;
    OrderedSel(a, b);
    o.Text.SetCharStyle(a, b, StyleName);
  end
  else
  begin
    FEd.Push;
    for k := 0 to High(Targets) do Targets[k].Text.SetCharStyle(DocPos(0, 0), Targets[k].Text.DocEnd, StyleName);
  end;
  FFlValid := False;
  Notify;
  DiscardBitmap;
  Result := True;
end;

function TSlideCanvas.ParaStyleAtCaret: string;
var
  o: TSlideObject;
begin
  Result := '';
  o := TextTarget;
  if o = nil then Exit;
  if FEditObj <> nil then Result := o.Text.ParaStyleName(FCaret.Para) else Result := o.Text.ParaStyleName(0);
end;

function TSlideCanvas.HasSelection: Boolean;
begin
  Result := HasSel;
end;

function TSlideCanvas.LinkAtSelection: string;
var
  a, b: TDocPos;
begin
  Result := '';
  if FEditObj = nil then Exit;
  OrderedSel(a, b);
  if HasSel then Result := FEditObj.Text.LinkAt(DocPos(a.Para, Min(a.Offset + 1, FEditObj.Text.ParaLength(a.Para))))
  else Result := FEditObj.Text.LinkAt(FCaret);
end;

function TSlideCanvas.SetLinkTarget(const URL, LinkText: string): Boolean;
var
  o: TSlideObject;
  a, b: TDocPos;
  f: TRunFormat;
begin
  Result := False;
  o := TextTarget;
  if o = nil then Exit;
  if FEditObj <> nil then
  begin
    OrderedSel(a, b);
    if HasSel then o.Text.SetLink(a, b, URL)
    else if o.Text.LinkRange(FCaret, a, b) then o.Text.SetLink(a, b, URL)
    else if (URL <> '') and (LinkText <> '') then
    begin
      f := o.Text.FormatAt(FCaret);
      f.Link := URL;
      f.Style := 'Hyperlink';
      FCaret := o.Text.InsertText(FCaret, UTF8Decode(LinkText), f);
      FAnchor := FCaret;
    end
    else Exit;
  end
  else
  begin
    { a selected frame, not being edited: all its text }
    FEd.Push;
    o.Text.SetLink(DocPos(0, 0), o.Text.DocEnd, URL);
  end;
  FFlValid := False;
  Notify;
  DiscardBitmap;
  Result := True;
end;

function TSlideCanvas.InsertField(Kind: TFieldKind): Boolean;
begin
  Result := False;
  if FEditObj = nil then Exit;
  FEditObj.Text.BeginGroup;
  try
    if HasSel then DeleteSel;
    FCaret := FEditObj.Text.InsertField(FCaret, Kind, EmptyFormat);
  finally
    FEditObj.Text.EndGroup;
  end;
  FAnchor := FCaret;
  FFlValid := False;
  Notify;
  DiscardBitmap;
  Result := True;
end;

function TSlideCanvas.EditDoc: TRichDoc;
begin
  if FEditObj <> nil then Result := FEditObj.Text else Result := nil;
end;

function TSlideCanvas.CaretPara: Integer;
begin
  if FEditObj <> nil then Result := FCaret.Para else Result := -1;
end;

function TSlideCanvas.SelectionText: string;
var
  a, b: TDocPos;
begin
  Result := '';
  if HasSel then
  begin
    OrderedSel(a, b);
    Result := UTF8Encode(FEditObj.Text.GetText(a, b));
  end;
end;

function TSlideCanvas.InsertHelperParas(const Paras: TParaArray; EditFirst, EditCount: Integer): Boolean;
var
  doc: TRichDoc;
  first: Integer;
begin
  Result := False;
  if (FEditObj = nil) or (Length(Paras) = 0) then Exit;
  doc := FEditObj.Text;
  doc.BeginGroup;
  try
    if EditCount > 0 then
    begin
      first := EditFirst;
      doc.ReplaceBlock(first, EditCount, Paras);
    end
    else
    begin
      if HasSel then DeleteSel;
      first := FCaret.Para;
      if doc.ParaLength(first) = 0 then doc.ReplaceBlock(first, 1, Paras)
      else
      begin
        first := first + 1;
        doc.ReplaceBlock(first, 0, Paras);
      end;
    end;
  finally
    doc.EndGroup;
  end;
  FCaret := doc.Clamp(DocPos(first + Length(Paras) - 1, MaxInt));
  FAnchor := FCaret;
  FFlValid := False;
  Notify;
  DiscardBitmap;
  Result := True;
end;

{ a picture on the system clipboard (a screenshot, a copied image) becomes a picture object }
function TSlideCanvas.PastePicture: Boolean;
var
  pic: TPicture;
  png: TPortableNetworkGraphic;
  ms: TMemoryStream;
  data, mime, fmtName: string;
  w, h, k: Integer;
  fmt: TClipboardFormat;
  got: Boolean;
begin
  Result := False;
  ms := TMemoryStream.Create;
  try
    got := False;
    { a PNG or JPEG as it is: nothing is re-encoded }
    for k := 0 to 1 do
    begin
      if k = 0 then fmtName := 'image/png' else fmtName := 'image/jpeg';
      fmt := RegisterClipboardFormat(fmtName);
      if Clipboard.HasFormat(fmt) then
      begin
        ms.Clear;
        got := Clipboard.GetFormat(fmt, ms) and (ms.Size > 0);
        if got then Break;
      end;
    end;
    if not got then
    begin
      if not Clipboard.HasPictureFormat then Exit;
      pic := TPicture.Create;
      png := TPortableNetworkGraphic.Create;
      try
        try
          pic.LoadFromClipboardFormat(PredefinedClipboardFormat(pcfBitmap));
        except
          Exit;
        end;
        if (pic.Graphic = nil) or pic.Graphic.Empty then Exit;
        png.Assign(pic.Graphic);
        ms.Clear;
        png.SaveToStream(ms);
      finally
        png.Free;
        pic.Free;
      end;
    end;
    SetLength(data, ms.Size);
    if ms.Size > 0 then Move(ms.Memory^, data[1], ms.Size);
    if not ImageInfo(data, mime, w, h) then Exit;
    FEd.AddPicture(data, w, h, 'Pasted picture');
    Result := True;
  finally
    ms.Free;
  end;
end;

procedure TSlideCanvas.Clip(Op: Char);
var
  a, b: TDocPos;
  txt: string;
  o: TSlideObject;
begin
  if FEd = nil then Exit;
  if FEditObj <> nil then
  begin
    case Op of
      'c', 'x':
        if HasSel then
        begin
          OrderedSel(a, b);
          Clipboard.AsText := UTF8Encode(FEditObj.Text.GetText(a, b));
          if Op = 'x' then begin DeleteSel; Notify; end;
        end;
      'v':
        begin
          txt := Clipboard.AsText;
          if txt <> '' then
            InsertStr(UTF8Decode(StringReplace(StringReplace(txt, #13#10, #10, [rfReplaceAll]), #13, #10, [rfReplaceAll])));
        end;
    end;
    Exit;
  end;
  case Op of
    'c': FEd.CopySelected;
    'x': begin FEd.CutSelected; Notify; end;
    'v':
      begin
        if FEd.HasObjectClip then FEd.PasteObject
        else if PastePicture then
        begin
        end
        else
        begin
          { text from outside becomes a text box }
          txt := Clipboard.AsText;
          if txt = '' then Exit;
          o := FEd.AddTextBox(Rect100(FEd.Deck.Width div 4, FEd.Deck.Height div 3, FEd.Deck.Width div 2, 2200));
          FEd.Deck.SetText(o, txt, 'Normal');
        end;
        Notify;
      end;
  end;
  FFlValid := False;
  DiscardBitmap;
  SelChanged;
end;

{ ===================================================================== editing }

procedure TSlideCanvas.BeginEdit(Select: Boolean);
var
  o: TSlideObject;
  k: Integer;
begin
  o := FEd.SelectedObject;
  if (o <> nil) and (o.Kind = okTable) then
  begin
    k := CellIndexAt(o, FClickX, FClickY);
    if k < 0 then k := 0;
    o := TSlideObject(o.Cells[k]);
  end;
  if (o = nil) or (o.Kind <> okText) then Exit;
  if FEditObj = o then Exit;
  EndEdit;
  FEd.Push;                       { the whole editing of a frame can be undone as one step }
  FEditObj := o;
  { a turned text box is shown upright while its text is edited, and turned again when the editing ends }
  FEditRot := o.Rotation;
  o.Rotation := 0;
  o.Text.OnChange := @DocChanged;
  FFlValid := False;
  FCaret := o.Text.DocEnd;
  FAnchor := FCaret;
  if Select then FAnchor := DocPos(0, 0);
  FTimer.Enabled := True;
  FBlinkOn := True;
  DiscardBitmap;
  SelChanged;
end;

procedure TSlideCanvas.EndEdit;
begin
  if FEditObj = nil then Exit;
  FEditObj.Text.OnChange := nil;
  FEditObj.Rotation := FEditRot;
  FEditObj := nil;
  FTimer.Enabled := False;
  FFlValid := False;
  DiscardBitmap;
  SelChanged;
end;

procedure TSlideCanvas.KeyDown(var Key: Word; Shift: TShiftState);
var
  ext, ctrl: Boolean;
  p, q: TDocPos;
  li: Integer;
  L: TLine;
  step: Integer;
  txt, nm: string;
begin
  inherited KeyDown(Key, Shift);
  if FEd = nil then Exit;
  ext := ssShift in Shift;
  ctrl := ssCtrl in Shift;
  if FEditObj = nil then
  begin
    step := 100;
    if ssShift in Shift then step := 1000;
    case Key of
      VK_LEFT: begin FEd.Nudge(-step, 0); Key := 0; end;
      VK_RIGHT: begin FEd.Nudge(step, 0); Key := 0; end;
      VK_UP: begin FEd.Nudge(0, -step); Key := 0; end;
      VK_DOWN: begin FEd.Nudge(0, step); Key := 0; end;
      VK_DELETE, VK_BACK: begin FEd.DeleteSelected; Key := 0; end;
      VK_RETURN, VK_F2: begin BeginEdit(False); Key := 0; end;
      VK_TAB:
        begin
          if FEd.CurrentSlide <> nil then
            if ext then FEd.Selected := (FEd.Selected - 1 + FEd.CurrentSlide.Objects.Count) mod Max(1, FEd.CurrentSlide.Objects.Count)
            else FEd.Selected := (FEd.Selected + 1) mod Max(1, FEd.CurrentSlide.Objects.Count);
          Key := 0;
        end;
      VK_ESCAPE: begin FEd.Selected := -1; Key := 0; end;
      VK_A: if ctrl then begin FEd.SelectAll; Key := 0; end else Exit;
    else
      Exit;
    end;
    if Key = 0 then begin Notify; SelChanged; DiscardBitmap; end;
    Exit;
  end;
  { editing the text }
  if (FEditObj.Owner <> nil) and (Key = VK_TAB) then
  begin
    if ext then MoveCell(-1) else MoveCell(1);
    Key := 0;
    Exit;
  end;
  case Key of
    VK_ESCAPE: begin EndEdit; Key := 0; Exit; end;
    VK_LEFT: begin MoveCaret(StepLeft(FCaret), ext, False); Key := 0; end;
    VK_RIGHT: begin MoveCaret(StepRight(FCaret), ext, False); Key := 0; end;
    VK_HOME, VK_END:
      begin
        EnsureFl;
        li := FFl.Lay.LineIndexOf(FCaret);
        if li >= 0 then
        begin
          L := FFl.Lay.Lines[li];
          if ctrl then
            if Key = VK_HOME then p := DocPos(0, 0) else p := FEditObj.Text.DocEnd
          else if Key = VK_HOME then p := DocPos(L.Para, L.StartOff)
          else p := DocPos(L.Para, FFl.Lay.LineEndCaret(L));
          MoveCaret(p, ext, False);
        end;
        Key := 0;
      end;
    VK_UP, VK_DOWN:
      begin
        EnsureFl;
        li := FFl.Lay.LineIndexOf(FCaret);
        if li >= 0 then
        begin
          L := FFl.Lay.Lines[li];
          if FGoalX < 0 then FGoalX := FFl.Lay.XOfPos(L, FCaret.Offset);
          if Key = VK_UP then Dec(li) else Inc(li);
          if li < 0 then MoveCaret(DocPos(0, 0), ext, False)
          else if li > High(FFl.Lay.Lines) then MoveCaret(FEditObj.Text.DocEnd, ext, False)
          else
          begin
            L := FFl.Lay.Lines[li];
            MoveCaret(DocPos(L.Para, FFl.Lay.OffsetAtX(L, FGoalX)), ext, True);
          end;
        end;
        Key := 0;
      end;
    VK_BACK:
      begin
        if HasSel then DeleteSel
        else if (FCaret.Para > 0) or (FCaret.Offset > 0) then
        begin
          p := StepLeft(FCaret);
          FEditObj.Text.DeleteRange(p, FCaret);
          FCaret := p; FAnchor := p;
        end;
        FGoalX := -1;
        Notify;
        Key := 0;
      end;
    VK_DELETE:
      begin
        if HasSel then DeleteSel
        else FEditObj.Text.DeleteRange(FCaret, StepRight(FCaret));
        FGoalX := -1;
        Notify;
        Key := 0;
      end;
    VK_RETURN: begin InsertStr(#10); Key := 0; end;
    VK_TAB:
      begin
        { in the body a tab makes the point a sub-point (Body 2 ...), shift+tab brings it back }
        nm := FEditObj.Text.ParaStyleName(FCaret.Para);
        if (Copy(nm, 1, 5) = 'Body ') and (Length(nm) = 6) and (nm[6] in ['1'..'5']) then
        begin
          step := StrToInt(nm[6]);
          if ext then Dec(step) else Inc(step);
          if (step >= 1) and (step <= 5) then
          begin
            FEditObj.Text.SetParaStyle(FCaret.Para, FCaret.Para, 'Body ' + IntToStr(step), False);
            Notify;
          end;
        end;
        Key := 0;
      end;
    VK_A: if ctrl then begin FAnchor := DocPos(0, 0); MoveCaret(FEditObj.Text.DocEnd, True, False); FAnchor := DocPos(0, 0); Key := 0; end;
    VK_B: if ctrl then begin ToggleFlag(ffBold); Key := 0; end;
    VK_I: if ctrl then begin ToggleFlag(ffItalic); Key := 0; end;
    VK_U: if ctrl then begin ToggleFlag(ffUnderline); Key := 0; end;
    VK_Z:
      if ctrl then
      begin
        if ext then FEditObj.Text.Redo else FEditObj.Text.Undo;
        Notify;
        Key := 0;
      end;
    VK_Y: if ctrl then begin FEditObj.Text.Redo; Notify; Key := 0; end;
    VK_C: if ctrl then begin Clip('c'); Key := 0; end;
    VK_X: if ctrl then begin Clip('x'); Key := 0; end;
    VK_V: if ctrl then begin Clip('v'); Key := 0; end;
  end;
end;

procedure TSlideCanvas.UTF8KeyPress(var UTF8Key: TUTF8Char);
begin
  inherited UTF8KeyPress(UTF8Key);
  if (FEditObj = nil) or (Length(UTF8Key) = 0) or (UTF8Key[1] < ' ') or (UTF8Key[1] = #127) then Exit;
  InsertStr(UTF8Decode(UTF8Key));
  UTF8Key := '';
end;

{ ===================================================================== mouse }

procedure TSlideCanvas.DoDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  sx, sy, i, tol: Integer;
  h: THandle;
  rr: TRect100;
begin
  if (FEd = nil) or (FEd.CurrentSlide = nil) then Exit;
  SetFocus;
  Geometry;
  sx := ToSlideX(X);
  sy := ToSlideY(Y);
  if Button <> mbLeft then Exit;
  FClickX := sx;
  FClickY := sy;
  if FEditObj <> nil then
  begin
    { a click inside the frame places the caret; outside it ends the editing and goes on as a click on the slide }
    rr := FEd.Deck.RectOf(FEd.CurrentSlide, FEditObj);
    if (sx >= rr.X) and (sx <= rr.X + rr.W) and (sy >= rr.Y) and (sy <= rr.Y + rr.H) then
    begin
      MoveCaret(PosAtPoint(X, Y), ssShift in Shift, False);
      FSelDrag := True;
      Exit;
    end;
    if FEditObj.Owner <> nil then
    begin
      { another cell of the same table }
      rr := FEditObj.Owner.Geom;
      if (sx >= rr.X) and (sx <= rr.X + rr.W) and (sy >= rr.Y) and (sy <= rr.Y + rr.H) then
      begin
        i := CellIndexAt(FEditObj.Owner, sx, sy);
        if i >= 0 then
        begin
          GoCell(FEditObj.Owner, i);
          MoveCaret(PosAtPoint(X, Y), False, False);
          FSelDrag := True;
          Exit;
        end;
      end;
    end;
    EndEdit;
  end;
  tol := Round(S_(HandleSz + 2) / FScale);
  i := FEd.AdjHandleAt(sx, sy, tol);
  if i >= 0 then
  begin
    FAdjDrag := i;
    FDragPushed := False;
    FDragX := sx;
    FDragY := sy;
    Exit;
  end;
  h := FEd.HandleAt(sx, sy, tol, Round(S_(RotHandleDist) / FScale));
  if h = hdBody then h := hdNone;                 { inside the selection: what is there decides }
  if h = hdNone then
  begin
    i := FEd.ObjectAt(sx, sy);
    if i < 0 then
    begin
      { empty space: a rubber band selects what it touches }
      if not (ssShift in Shift) then FEd.Selected := -1;
      FMarq := True;
      FMarqX := sx; FMarqY := sy; FMarqX2 := sx; FMarqY2 := sy;
      SelChanged;
      DiscardBitmap;
      Exit;
    end;
    if ssShift in Shift then
    begin
      FEd.ToggleSel(i);
      SelChanged;
      DiscardBitmap;
      Exit;
    end;
    if not FEd.IsSel(i) then FEd.Selected := i;
    SelChanged;
    h := hdBody;
  end;
  FDragH := h;
  FEd.BeginDrag;
  FDragStart := FEd.UnionStart;
  FDragX := sx;
  FDragY := sy;
  FDragPushed := False;
  FSnap := not (ssAlt in Shift);
  DiscardBitmap;
end;

procedure TSlideCanvas.DoMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
var
  sx, sy, tol: Integer;
  r: TRect100;
  h: THandle;
  ang: Double;
  ro: TSlideObject;
begin
  if FEd = nil then Exit;
  Geometry;
  sx := ToSlideX(X);
  sy := ToSlideY(Y);
  if FSelDrag and (FEditObj <> nil) then
  begin
    MoveCaret(PosAtPoint(X, Y), True, False);
    Exit;
  end;
  if FMarq then
  begin
    FMarqX2 := sx; FMarqY2 := sy;
    DiscardBitmap;
    Exit;
  end;
  if FAdjDrag >= 0 then
  begin
    if not FDragPushed then
    begin
      if (Abs(sx - FDragX) < 20) and (Abs(sy - FDragY) < 20) then Exit;
      FEd.Push;
      FDragPushed := True;
    end;
    FEd.SetAdjAt(FAdjDrag, sx, sy);
    FFlValid := False;
    DiscardBitmap;
    Notify;
    Exit;
  end;
  if FDragH <> hdNone then
  begin
    if not FDragPushed then
    begin
      if (Abs(sx - FDragX) < 40) and (Abs(sy - FDragY) < 40) then Exit;     { not a drag yet }
      FEd.Push;
      FDragPushed := True;
      if (FDragH = hdRotate) and FEd.GroupRotatable then FEd.BeginTurn;
    end;
    if FDragH = hdRotate then
    begin
      { the angle of the line from the middle of the box to the pointer, 0 = straight up }
      ang := RadToDeg(ArcTan2(sx - (FDragStart.X + FDragStart.W / 2), -(sy - (FDragStart.Y + FDragStart.H / 2))));
      if ssShift in Shift then ang := Round(ang / 15) * 15;
      if FEd.GroupRotatable then FEd.TurnBy(Round(ang)) else FEd.SetRotation(Round(ang));
      FFlValid := False;
      DiscardBitmap;
      Notify;
      Exit;
    end;
    ro := FEd.RotatableSelected;
    if (ro <> nil) and (ro.Rotation <> 0) and (FDragH <> hdBody) then
      r := FEd.ResizeTurned(FDragStart, FDragH, sx - FDragX, sy - FDragY, ro.Rotation)
    else
      r := FEd.MoveResize(FDragStart, FDragH, sx - FDragX, sy - FDragY, FSnap and not (ssAlt in Shift));
    FEd.DragTo(r);
    FFlValid := False;
    DiscardBitmap;
    Notify;
    Exit;
  end;
  { the cursor shows what a click would do }
  if FEditObj <> nil then begin Cursor := crIBeam; Exit; end;
  tol := Round(S_(HandleSz + 2) / FScale);
  if FEd.AdjHandleAt(sx, sy, tol) >= 0 then begin Cursor := crHandPoint; Exit; end;
  h := FEd.HandleAt(sx, sy, tol, Round(S_(RotHandleDist) / FScale));
  case h of
    hdRotate: Cursor := crHandPoint;
    hdNW, hdSE: Cursor := crSizeNWSE;
    hdNE, hdSW: Cursor := crSizeNESW;
    hdN, hdS: Cursor := crSizeNS;
    hdE, hdW: Cursor := crSizeWE;
  else
    if FEd.ObjectAt(sx, sy) >= 0 then Cursor := crSizeAll else Cursor := crDefault;
  end;
end;

procedure TSlideCanvas.DoUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  r: TRect100;
begin
  FSelDrag := False;
  if FAdjDrag >= 0 then
  begin
    FAdjDrag := -1;
    DiscardBitmap;
    Exit;
  end;
  if FMarq then
  begin
    FMarq := False;
    r := Rect100(Min(FMarqX, FMarqX2), Min(FMarqY, FMarqY2), Abs(FMarqX2 - FMarqX), Abs(FMarqY2 - FMarqY));
    if (r.W > 20) or (r.H > 20) then FEd.SelectIn(r, True);
    SelChanged;
    DiscardBitmap;
  end;
  if FDragH <> hdNone then
  begin
    FDragH := hdNone;
    FEd.Guides := nil;
    DiscardBitmap;
  end;
end;

procedure TSlideCanvas.DoDbl(Sender: TObject);
var
  p: TPoint;
begin
  if FEd = nil then Exit;
  p := ScreenToClient(Mouse.CursorPos);
  if FEditObj = nil then
  begin
    BeginEdit(False);
    if FEditObj <> nil then MoveCaret(PosAtPoint(p.X, p.Y), False, False);
  end
  else
  begin
    { a double click in text selects the word }
    MoveCaret(PosAtPoint(p.X, p.Y), False, False);
  end;
end;

end.
