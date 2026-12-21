unit uSlideEdit;
{$mode objfpc}{$H+}
{ The editing operations of a deck, without any GUI: which slide and object are selected, where a point hits, moving and
  resizing with snapping to the slide and to other objects, the order of objects, slide operations, and undo and redo of
  all that. The window only turns mouse and keys into calls of these (and so these can be tested with plain fpc).

  All positions are 1/100 mm of the slide, as in uSlide.

  Undo works on whole slide lists: Push before a change keeps a copy of the slides, Undo puts it back. (The text inside a
  frame has the undo of its own TRichDoc while it is being edited.) }

interface

uses Classes, SysUtils, Contnrs, uSlide, uRotate;

type
  TAlignMode = (amLeft, amCenter, amRight, amTop, amMiddle, amBottom);
  TTableOp = (toRowAbove, toRowBelow, toColLeft, toColRight, toDelRow, toDelCol, toMergeRight, toMergeDown, toSplit);

  THandle = (hdNone, hdBody, hdNW, hdN, hdNE, hdE, hdSE, hdS, hdSW, hdW, hdRotate);

  TGuide = record
    Vertical: Boolean;         { a vertical line at X = Pos, else a horizontal line at Y = Pos }
    Pos: Integer;
  end;
  TGuideArray = array of TGuide;

  TDeckEditor = class
  private
    FDeck: TDeck;
    FSlide, FSel: Integer;          { FSel: the main selected object; FMulti: all selected ones (sorted), empty when none }
    FMulti: array of Integer;
    FDragStarts: array of TRect100;
    FDragUnion: TRect100;
    FUndo, FRedo: TObjectList;     { of TObjectList: the slides before / after }
    FOnChange: TNotifyEvent;
    FTurnGeom: array of TRect100;     { the selected objects as they were when turning began }
    FTurnRot: array of Integer;
    FTurnCx, FTurnCy: Double;
    function NewGroupId: Integer;
    procedure AddGroupMates(I: Integer);
    procedure RemoveFromSel(I: Integer);
    procedure ReplaceLayout(M: TMaster; Idx: Integer);
    function SelRect(O: TSlideObject): TRect100;
    procedure SetSlide(v: Integer);
    procedure SetSel(v: Integer);
    procedure Revalidate;
    procedure Changed;
    procedure ClearList(L: TObjectList);
  public
    MinSize: Integer;              { smallest width or height of an object, 1/100 mm }
    SnapDist: Integer;             { how near an edge must be to snap, 1/100 mm }
    Guides: TGuideArray;           { the lines the last MoveResize snapped to }
    constructor Create(ADeck: TDeck);
    destructor Destroy; override;
    property Deck: TDeck read FDeck;
    property SlideIndex: Integer read FSlide write SetSlide;
    property Selected: Integer read FSel write SetSel;
    property OnChange: TNotifyEvent read FOnChange write FOnChange;
    function CurrentSlide: TSlide;
    function SelectedObject: TSlideObject;           { the selected object when exactly one is selected }
    function SelCount: Integer;
    function SelObject(K: Integer): TSlideObject;     { the K-th selected object (0 .. SelCount - 1) }
    function IsSel(i: Integer): Boolean;
    procedure ToggleSel(i: Integer);                 { shift+click }
    procedure SelectAll;
    procedure SelectIn(const R: TRect100; Add: Boolean);   { a rubber band: the objects it touches }
    { dragging the selection: the objects keep their places relative to the whole, which is moved or resized }
    procedure BeginDrag;
    procedure DragTo(const NewUnion: TRect100);
    function UnionStart: TRect100;
    { aligning: with several objects to their common edges, with one to the slide }
    procedure AlignSelected(Mode: TAlignMode);
    { lines and arrows: start at the other side }
    procedure FlipSelected(Horizontal: Boolean);
    procedure DistributeSelected(Horizontal: Boolean);
    function RectOfSelected: TRect100;
    { groups: the selected objects become one (they are brought next to each other), or are separated again }
    procedure GroupSelected;
    procedure UngroupSelected;
    function CanGroup: Boolean;
    function CanUngroup: Boolean;

    { undo }
    procedure Push;
    function CanUndo: Boolean;
    function CanRedo: Boolean;
    procedure Undo;
    procedure Redo;
    procedure ClearUndo;

    { points }
    function ObjectAt(X, Y: Integer): Integer;
    { RotDist: how far above the box the rotation handle of a single shape or picture is (0: no handle) }
    function HandleAt(X, Y, Tol: Integer; RotDist: Integer = 0): THandle;
    { the single selected object when it can be rotated }
    function RotatableSelected: TSlideObject;
    { the yellow handles of a shape with adjust values (one object selected) }
    function AdjObject: TSlideObject;
    function AdjHandlePos(I: Integer; out X, Y: Double): Boolean;      { in the slide, turned with the shape }
    function AdjHandleAt(X, Y, Tol: Integer): Integer;                 { the number of the handle at the point, -1 = none }
    procedure SetAdjAt(I, X, Y: Integer);                              { moves handle I to the point }
    function GroupRotatable: Boolean;               { several objects are selected and every one can turn: they turn together }
    procedure BeginTurn;                            { the start of turning the selected objects together (a drag) }
    procedure TurnBy(Deg: Integer);                 { from the start: the selection turned by Deg about its middle }
    { a resize of a turned object: the handle's move is taken in the object's own axes and the opposite side stays where it is }
    function ResizeTurned(const Start: TRect100; H: THandle; DX, DY, Rot: Integer): TRect100;
    { turn the selected shapes and pictures: by Deg more, or to Deg; the angle of a drag is set without an undo step of its own }
    procedure RotateSelected(Deg: Integer; Relative: Boolean);
    procedure SetRotation(Deg: Integer);
    function SelectedMedia: TSlideObject;                   { the selected object when it is a video or sound }
    procedure SetMediaTimes(StartMs, EndMs: Integer);
    function SelectedPicture: TSlideObject;                 { the selected object when it is a picture }
    procedure SetCrop(L, T, R, B: Integer);
    { animation of the selected objects: the first one's settings (Effect aeNone: none), and how many steps the slide has }
    { the other objects of the slide that can be clicked to start an animation: their names, and the objects }
    procedure TriggerCandidates(Names: TStrings; Objs: TList);
    function EnsureUid(O: TSlideObject): Integer;
    function SelectedGroup: Integer;
    function SelectionIsGroup: Boolean;
    function SelectedAnims: TAnimSet;
    function AnimCount: Integer;
    function SelectionAnimatable: Boolean;                  { false: a placeholder-less selection is fine; objects of a group cannot be animated }
    procedure SetAnims(const A: TAnimSet; const Position: array of Integer);   { Position[class] 1..n: the place in the order (0: leave it; a new effect goes last) }
    { the rectangle a drag gives: Start moved or resized by (DX, DY); Snap uses the slide and the other objects }
    function MoveResize(const Start: TRect100; H: THandle; DX, DY: Integer; Snap: Boolean): TRect100;
    procedure SetRect(O: TSlideObject; const R: TRect100);
    procedure Nudge(DX, DY: Integer);
    procedure ResetToLayout;           { a placeholder goes back to the place its layout gives }

    { objects }
    procedure DeleteSelected;
    { objects as the clipboard of the program: kept as a copy, so it can go to another slide or another deck }
    procedure CopySelected;
    procedure CutSelected;
    function PasteObject: TSlideObject;            { nil when there is nothing to paste }
    function HasObjectClip: Boolean;
    function AutofitOn: Boolean;                   { the selected text frames shrink their text (all of them do) }
    procedure SetAutofit(V: Boolean);
    procedure BringToFront;
    procedure SendToBack;
    procedure Forward;
    procedure Backward;
    function AddTextBox(const R: TRect100): TSlideObject;
    function AddTable(ARows, ACols: Integer): TSlideObject;
    function AddMedia(const Data: RawByteString; const Mime, AName: string): TSlideObject;
    { Row and Col: the cell the command is about }
    procedure TableOp(Op: TTableOp; Row, Col: Integer);
    function AddShape(Kind: TObjKind; const R: TRect100): TSlideObject;
    { fill or outline of the selected shapes: a colour of the theme (Slot 0..7), or its own (Slot -1, Color), or none }
    procedure SetLineStyle(Width: Integer; Dash: TLineDash);
    procedure SetShapeColor(Fill: Boolean; Slot: Integer; Color: Cardinal; None: Boolean);
    function AddPicture(const Data: RawByteString; PxW, PxH: Integer; const Alt: string): TSlideObject;

    { slides }
    function AddSlide(const LayoutName: string): TSlide;       { after the current one }
    procedure DuplicateSlide;
    procedure CopySlide;
    procedure CutSlide;                                        { the last slide of a deck is only copied }
    procedure PasteSlide;                                      { after the current one; also from another deck }
    function HasSlideClip: Boolean;
    { the section that starts at slide Index (empty name: no section starts there) }
    procedure SetSection(Index: Integer; const AName: string);
    procedure DeleteSlide;
    procedure MoveSlideTo(NewIndex: Integer);
    procedure ToggleHidden;
    procedure ChangeLayout(const LayoutName: string);          { keeps the text of placeholders that the new layout also has }
    { the slide (or all slides) get another master, with the layout of the same name or else its first; text is kept as
      in ChangeLayout }
    procedure ChangeMaster(const MasterName: string; AllSlides: Boolean);
    { the slide (or all) shows the number, the date and the footer text as asked (Insert > Header and Footer) }
    { how the slide (or every slide) arrives in the slide show, and whether the show goes on by itself after AdvanceSecs }
    procedure SetTransition(Kind: TTransKind; Dir: TTransDir; Speed: TTransSpeed; AdvanceSecs: Integer; AllSlides: Boolean);
    procedure HeaderFooter(Number, Date, Footer: Boolean; const FooterText: string; AllSlides: Boolean);
    procedure NewMaster(const Src, NewName: string);           { a copy of master Src }
    procedure RenameMaster(const OldName, NewName: string);
    procedure DeleteMaster(const Name: string);                { its slides move to the first other master }
  end;

implementation

uses Math, uRich, uTable, uAnim, uShapes;

var
  ObjClip: TObjectList = nil;       { the copied objects, owned here }
  ClipDeckW, ClipDeckH: Integer;
  SlideClip: TSlide = nil;          { the copied slide, owned here; it keeps the names of its master and layout }
  PasteCount: Integer = 0;

constructor TDeckEditor.Create(ADeck: TDeck);
begin
  inherited Create;
  FDeck := ADeck;
  FSlide := 0;
  FSel := -1;
  FUndo := TObjectList.Create(True);
  FRedo := TObjectList.Create(True);
  MinSize := 300;
  SnapDist := 150;
end;

destructor TDeckEditor.Destroy;
begin
  FUndo.Free;
  FRedo.Free;
  inherited Destroy;
end;

procedure TDeckEditor.Changed;
begin
  if CurrentSlide <> nil then LayoutTables(FDeck, CurrentSlide);
  if Assigned(FOnChange) then FOnChange(Self);
end;

procedure TDeckEditor.SetSlide(v: Integer);
begin
  if v >= FDeck.SlideCount then v := FDeck.SlideCount - 1;
  if v < 0 then v := 0;
  if v <> FSlide then SetSel(-1);
  FSlide := v;
end;

procedure TDeckEditor.SetSel(v: Integer);
begin
  SetLength(FMulti, 0);
  if (CurrentSlide = nil) or (v < 0) or (v >= CurrentSlide.Objects.Count) then v := -1;
  FSel := v;
  if v >= 0 then
  begin
    SetLength(FMulti, 1);
    FMulti[0] := v;
    AddGroupMates(v);
  end;
end;

{ the other objects of the group of object i are selected with it }
procedure TDeckEditor.AddGroupMates(i: Integer);
var
  g, k, j, n: Integer;
begin
  g := TopGroup(TSlideObject(CurrentSlide.Objects[i]));
  if g = 0 then Exit;
  n := 0;
  for k := 0 to CurrentSlide.Objects.Count - 1 do
    if (TopGroup(TSlideObject(CurrentSlide.Objects[k])) = g) and not IsSel(k) then
    begin
      SetLength(FMulti, Length(FMulti) + 1);
      j := High(FMulti);
      while (j > 0) and (FMulti[j - 1] > k) do begin FMulti[j] := FMulti[j - 1]; Dec(j); end;
      FMulti[j] := k;
      Inc(n);
    end;
end;

procedure TDeckEditor.RemoveFromSel(i: Integer);
var
  k, j: Integer;
begin
  for k := 0 to High(FMulti) do
    if FMulti[k] = i then
    begin
      for j := k to High(FMulti) - 1 do FMulti[j] := FMulti[j + 1];
      SetLength(FMulti, Length(FMulti) - 1);
      Break;
    end;
end;

function TDeckEditor.SelObject(K: Integer): TSlideObject;
begin
  Result := nil;
  if (CurrentSlide <> nil) and (K >= 0) and (K < Length(FMulti)) and (FMulti[K] < CurrentSlide.Objects.Count) then
    Result := TSlideObject(CurrentSlide.Objects[FMulti[K]]);
end;

function TDeckEditor.SelCount: Integer;
begin
  Result := Length(FMulti);
end;

function TDeckEditor.IsSel(i: Integer): Boolean;
var
  k: Integer;
begin
  Result := False;
  for k := 0 to High(FMulti) do if FMulti[k] = i then Exit(True);
end;

procedure TDeckEditor.ToggleSel(i: Integer);
var
  k, g: Integer;
begin
  if (CurrentSlide = nil) or (i < 0) or (i >= CurrentSlide.Objects.Count) then Exit;
  if IsSel(i) then
  begin
    g := TopGroup(TSlideObject(CurrentSlide.Objects[i]));
    if g = 0 then RemoveFromSel(i)
    else
      for k := CurrentSlide.Objects.Count - 1 downto 0 do
        if TopGroup(TSlideObject(CurrentSlide.Objects[k])) = g then RemoveFromSel(k);
    if not IsSel(FSel) then
      if Length(FMulti) > 0 then FSel := FMulti[High(FMulti)] else FSel := -1;
  end
  else
  begin
    SetLength(FMulti, Length(FMulti) + 1);
    k := High(FMulti);
    while (k > 0) and (FMulti[k - 1] > i) do begin FMulti[k] := FMulti[k - 1]; Dec(k); end;
    FMulti[k] := i;
    FSel := i;
    AddGroupMates(i);
  end;
end;

procedure TDeckEditor.SelectAll;
var
  i: Integer;
begin
  SetSel(-1);
  if CurrentSlide = nil then Exit;
  SetLength(FMulti, CurrentSlide.Objects.Count);
  for i := 0 to High(FMulti) do FMulti[i] := i;
  if Length(FMulti) > 0 then FSel := High(FMulti);
end;

procedure TDeckEditor.SelectIn(const R: TRect100; Add: Boolean);
var
  i: Integer;
  q: TRect100;
begin
  if CurrentSlide = nil then Exit;
  if not Add then SetSel(-1);
  for i := 0 to CurrentSlide.Objects.Count - 1 do
  begin
    q := FDeck.RectOf(CurrentSlide, TSlideObject(CurrentSlide.Objects[i]));
    if (q.X < R.X + R.W) and (q.X + q.W > R.X) and (q.Y < R.Y + R.H) and (q.Y + q.H > R.Y) and not IsSel(i) then ToggleSel(i);
  end;
end;

procedure TDeckEditor.Revalidate;
var
  k, n: Integer;
begin
  n := 0;
  for k := 0 to High(FMulti) do
    if (CurrentSlide <> nil) and (FMulti[k] < CurrentSlide.Objects.Count) then begin FMulti[n] := FMulti[k]; Inc(n); end;
  SetLength(FMulti, n);
  if n = 0 then FSel := -1
  else if not IsSel(FSel) then FSel := FMulti[n - 1];
end;

function TDeckEditor.CurrentSlide: TSlide;
begin
  if (FSlide >= 0) and (FSlide < FDeck.SlideCount) then Result := FDeck.Slides[FSlide] else Result := nil;
end;

function TDeckEditor.SelectedObject: TSlideObject;
begin
  Result := nil;
  if (CurrentSlide <> nil) and (Length(FMulti) = 1) and (FMulti[0] < CurrentSlide.Objects.Count) then
    Result := TSlideObject(CurrentSlide.Objects[FMulti[0]]);
end;

{ the box of an object in a selection of several: a turned one counts as the box that holds it }
function TDeckEditor.SelRect(O: TSlideObject): TRect100;
begin
  Result := FDeck.RectOf(CurrentSlide, O);
  if (Length(FMulti) > 1) and (O.Rotation <> 0) and Rotatable(O) then Result := RotatedBounds(Result, O.Rotation);
end;

function TDeckEditor.RectOfSelected: TRect100;
var
  k: Integer;
  q: TRect100;
  x2, y2: Integer;
begin
  if Length(FMulti) = 0 then Exit(Rect100(0, 0, 0, 0));
  Result := SelRect(TSlideObject(CurrentSlide.Objects[FMulti[0]]));
  for k := 1 to High(FMulti) do
  begin
    q := SelRect(TSlideObject(CurrentSlide.Objects[FMulti[k]]));
    x2 := Max(Result.X + Result.W, q.X + q.W);
    y2 := Max(Result.Y + Result.H, q.Y + q.H);
    Result.X := Min(Result.X, q.X);
    Result.Y := Min(Result.Y, q.Y);
    Result.W := x2 - Result.X;
    Result.H := y2 - Result.Y;
  end;
end;

{ ===================================================================== undo }

procedure TDeckEditor.ClearList(L: TObjectList);
begin
  L.Clear;
end;

procedure TDeckEditor.Push;
begin
  FUndo.Add(FDeck.SnapshotSlides);
  while FUndo.Count > 100 do FUndo.Delete(0);
  ClearList(FRedo);
end;

function TDeckEditor.CanUndo: Boolean;
begin
  Result := FUndo.Count > 0;
end;

function TDeckEditor.CanRedo: Boolean;
begin
  Result := FRedo.Count > 0;
end;

procedure TDeckEditor.Undo;
var
  L: TObjectList;
begin
  if FUndo.Count = 0 then Exit;
  FRedo.Add(FDeck.SnapshotSlides);
  L := TObjectList(FUndo.Extract(FUndo[FUndo.Count - 1]));
  try
    FDeck.RestoreSlides(L);
  finally
    L.Free;
  end;
  SetSlide(FSlide);
  Revalidate;
  Changed;
end;

procedure TDeckEditor.Redo;
var
  L: TObjectList;
begin
  if FRedo.Count = 0 then Exit;
  FUndo.Add(FDeck.SnapshotSlides);
  L := TObjectList(FRedo.Extract(FRedo[FRedo.Count - 1]));
  try
    FDeck.RestoreSlides(L);
  finally
    L.Free;
  end;
  SetSlide(FSlide);
  Revalidate;
  Changed;
end;

procedure TDeckEditor.ClearUndo;
begin
  ClearList(FUndo);
  ClearList(FRedo);
end;

{ ===================================================================== points }

function InRect(const R: TRect100; X, Y: Integer): Boolean;
begin
  Result := (X >= R.X) and (X <= R.X + R.W) and (Y >= R.Y) and (Y <= R.Y + R.H);
end;

{ a point is on a line when it is within 2.5 mm of it }
function NearLine(const R: TRect100; X, Y: Integer): Boolean;
var
  dx, dy, t, d2, px, py: Double;
begin
  dx := R.W;
  dy := R.H;
  d2 := dx * dx + dy * dy;
  if d2 = 0 then t := 0 else t := ((X - R.X) * dx + (Y - R.Y) * dy) / d2;
  t := Max(0, Min(1, t));
  px := R.X + t * dx - X;
  py := R.Y + t * dy - Y;
  Result := px * px + py * py <= 250.0 * 250.0;
end;

function TDeckEditor.ObjectAt(X, Y: Integer): Integer;
var
  px, py: Double;
  rr: TRect100;
  i: Integer;
  s: TSlide;
  o: TSlideObject;
begin
  s := CurrentSlide;
  Result := -1;
  if s = nil then Exit;
  for i := s.Objects.Count - 1 downto 0 do
  begin
    o := TSlideObject(s.Objects[i]);
    if o.Kind in [okLine, okArrow] then
    begin
      if NearLine(FDeck.RectOf(s, o), X, Y) then Exit(i);
    end
    else if (o.Rotation <> 0) and Rotatable(o) then
    begin
      rr := FDeck.RectOf(s, o);
      RotatePoint(rr.X + rr.W / 2, rr.Y + rr.H / 2, -o.Rotation, X, Y, px, py);
      if InRect(rr, Round(px), Round(py)) then Exit(i);
    end
    else if InRect(FDeck.RectOf(s, o), X, Y) then Exit(i);
  end;
end;

function TDeckEditor.GroupRotatable: Boolean;
var
  k: Integer;
begin
  Result := Length(FMulti) > 1;
  if not Result then Exit;
  for k := 0 to High(FMulti) do
    if not Rotatable(TSlideObject(CurrentSlide.Objects[FMulti[k]])) then Exit(False);
end;

procedure TDeckEditor.BeginTurn;
var
  k: Integer;
  r, u: TRect100;
begin
  SetLength(FTurnGeom, Length(FMulti));
  SetLength(FTurnRot, Length(FMulti));
  u := Rect100(0, 0, 0, 0);
  for k := 0 to High(FMulti) do
  begin
    FTurnGeom[k] := FDeck.RectOf(CurrentSlide, TSlideObject(CurrentSlide.Objects[FMulti[k]]));
    FTurnRot[k] := TSlideObject(CurrentSlide.Objects[FMulti[k]]).Rotation;
    r := RotatedBounds(FTurnGeom[k], FTurnRot[k]);
    if k = 0 then u := r
    else
    begin
      u.W := Max(u.X + u.W, r.X + r.W);
      u.H := Max(u.Y + u.H, r.Y + r.H);
      u.X := Min(u.X, r.X);
      u.Y := Min(u.Y, r.Y);
      u.W := u.W - u.X;
      u.H := u.H - u.Y;
    end;
  end;
  FTurnCx := u.X + u.W / 2;
  FTurnCy := u.Y + u.H / 2;
end;

procedure TDeckEditor.TurnBy(Deg: Integer);
var
  k: Integer;
  o: TSlideObject;
  nx, ny: Double;
begin
  for k := 0 to Min(High(FMulti), High(FTurnGeom)) do
  begin
    o := TSlideObject(CurrentSlide.Objects[FMulti[k]]);
    RotatePoint(FTurnCx, FTurnCy, Deg, FTurnGeom[k].X + FTurnGeom[k].W / 2, FTurnGeom[k].Y + FTurnGeom[k].H / 2, nx, ny);
    o.HasGeom := True;
    o.Geom := Rect100(Round(nx - FTurnGeom[k].W / 2), Round(ny - FTurnGeom[k].H / 2), FTurnGeom[k].W, FTurnGeom[k].H);
    o.Rotation := NormAngle(FTurnRot[k] + Deg);
  end;
  Changed;
end;

function TDeckEditor.RotatableSelected: TSlideObject;
begin
  Result := SelectedObject;
  if (Result <> nil) and not Rotatable(Result) then Result := nil;
end;

function TDeckEditor.AdjObject: TSlideObject;
begin
  Result := SelectedObject;
  if (Result <> nil) and ((Result.Kind in [okLine, okArrow]) or (ShapeAdjCount(Result.Kind) = 0)) then Result := nil;
end;

function TDeckEditor.AdjHandlePos(I: Integer; out X, Y: Double): Boolean;
var
  o: TSlideObject;
  r: TRect100;
  hx, hy: Double;
begin
  X := 0; Y := 0;
  o := AdjObject;
  Result := False;
  if (o = nil) or ((o.Kind = okCallout) and (I = 1)) then Exit;       { the pointer has one handle for both values }
  r := FDeck.RectOf(CurrentSlide, o);
  if not ShapeAdjHandle(o.Kind, r.W, r.H, AdjOf(o, 0), AdjOf(o, 1), I, hx, hy) then Exit;
  RotatePoint(r.X + r.W / 2, r.Y + r.H / 2, o.Rotation, r.X + hx, r.Y + hy, X, Y);
  Result := True;
end;

function TDeckEditor.AdjHandleAt(X, Y, Tol: Integer): Integer;
var
  i: Integer;
  hx, hy: Double;
begin
  Result := -1;
  for i := 0 to 1 do
    if AdjHandlePos(i, hx, hy) and (Abs(X - hx) <= Tol) and (Abs(Y - hy) <= Tol) then Exit(i);
end;

procedure TDeckEditor.SetAdjAt(I, X, Y: Integer);
var
  o: TSlideObject;
  r: TRect100;
  px, py: Double;
begin
  o := AdjObject;
  if o = nil then Exit;
  r := FDeck.RectOf(CurrentSlide, o);
  RotatePoint(r.X + r.W / 2, r.Y + r.H / 2, -o.Rotation, X, Y, px, py);
  if not o.HasAdj then
  begin
    o.HasAdj := True;
    o.Adj[0] := ShapeAdjDefault(o.Kind, 0);
    o.Adj[1] := ShapeAdjDefault(o.Kind, 1);
  end;
  if o.Kind = okCallout then
    o.Adj[1] := ShapeAdjFromPoint(o.Kind, r.W, r.H, o.Adj[0], o.Adj[1], 1, px - r.X, py - r.Y);
  o.Adj[I] := ShapeAdjFromPoint(o.Kind, r.W, r.H, o.Adj[0], o.Adj[1], I, px - r.X, py - r.Y);
  Changed;
end;

function TDeckEditor.HandleAt(X, Y, Tol: Integer; RotDist: Integer): THandle;
var
  r: TRect100;
  l, c, rt, t, m, b: Boolean;
  ro: TSlideObject;
  px, py: Double;

  function AnyTurned: Boolean;
  var
    q: Integer;
  begin
    Result := False;
    for q := 0 to High(FMulti) do
      if TSlideObject(CurrentSlide.Objects[FMulti[q]]).Rotation <> 0 then Exit(True);
  end;

  function Near(a, b: Integer): Boolean;
  begin
    Result := Abs(a - b) <= Tol;
  end;

begin
  Result := hdNone;
  if SelCount = 0 then Exit;
  r := RectOfSelected;
  ro := RotatableSelected;
  if GroupRotatable then
  begin
    if (RotDist > 0) and Near(X, r.X + r.W div 2) and Near(Y, r.Y - RotDist) then Exit(hdRotate);
    if AnyTurned then
    begin
      { a turned object cannot be resized with the others: only move }
      if InRect(r, X, Y) then Exit(hdBody);
      Exit;
    end;
  end;
  if ro <> nil then
  begin
    { the handles lie on the turned box: the point is taken back into the box's own axes }
    RotatePoint(r.X + r.W / 2, r.Y + r.H / 2, -ro.Rotation, X, Y, px, py);
    X := Round(px);
    Y := Round(py);
    if (RotDist > 0) and Near(X, r.X + r.W div 2) and Near(Y, r.Y - RotDist) then Exit(hdRotate);
  end;
  l := Near(X, r.X);
  rt := Near(X, r.X + r.W);
  c := Near(X, r.X + r.W div 2);
  t := Near(Y, r.Y);
  b := Near(Y, r.Y + r.H);
  m := Near(Y, r.Y + r.H div 2);
  if l and t then Exit(hdNW);
  if rt and t then Exit(hdNE);
  if l and b then Exit(hdSW);
  if rt and b then Exit(hdSE);
  if c and t then Exit(hdN);
  if c and b then Exit(hdS);
  if l and m then Exit(hdW);
  if rt and m then Exit(hdE);
  if InRect(r, X, Y) then Exit(hdBody);
end;

{ the lines the moving edges may snap to: the slide's edges and middle, and the edges and middle of the other objects }
procedure CollectLines(Ed: TDeckEditor; Skip: Integer; var VX, HY: array of Integer; out NV, NH: Integer);
var
  i, n: Integer;
  s: TSlide;
  r: TRect100;
begin
  s := Ed.CurrentSlide;
  NV := 0; NH := 0;
  VX[NV] := 0; Inc(NV);
  VX[NV] := Ed.Deck.Width div 2; Inc(NV);
  VX[NV] := Ed.Deck.Width; Inc(NV);
  HY[NH] := 0; Inc(NH);
  HY[NH] := Ed.Deck.Height div 2; Inc(NH);
  HY[NH] := Ed.Deck.Height; Inc(NH);
  if s = nil then Exit;
  for i := 0 to s.Objects.Count - 1 do
  begin
    if Ed.IsSel(i) then Continue;
    n := High(VX) - 3;
    if (NV > n) or (NH > High(HY) - 3) then Break;
    r := Ed.Deck.RectOf(s, TSlideObject(s.Objects[i]));
    VX[NV] := r.X; Inc(NV);
    VX[NV] := r.X + r.W div 2; Inc(NV);
    VX[NV] := r.X + r.W; Inc(NV);
    HY[NH] := r.Y; Inc(NH);
    HY[NH] := r.Y + r.H div 2; Inc(NH);
    HY[NH] := r.Y + r.H; Inc(NH);
  end;
end;

function TDeckEditor.MoveResize(const Start: TRect100; H: THandle; DX, DY: Integer; Snap: Boolean): TRect100;
var
  x1, y1, x2, y2: Integer;      { the edges; the ones the handle moves change }
  mvL, mvR, mvT, mvB: Boolean;
  VX, HY: array[0..255] of Integer;
  NV, NH: Integer;
  best: Integer;
  g: TGuide;

  { how far to shift a value to land on the nearest line, 0 when none is near }
  function Pull(Val: Integer; const L: array of Integer; N: Integer; out Line: Integer): Integer;
  var
    j, dd: Integer;
  begin
    Result := 0;
    Line := -1;
    best := SnapDist + 1;
    for j := 0 to N - 1 do
    begin
      dd := L[j] - Val;
      if Abs(dd) < best then begin best := Abs(dd); Result := dd; Line := L[j]; end;
    end;
    if best > SnapDist then begin Result := 0; Line := -1; end;
  end;

  procedure AddGuide(Vert: Boolean; P: Integer);
  begin
    SetLength(Guides, Length(Guides) + 1);
    g.Vertical := Vert;
    g.Pos := P;
    Guides[High(Guides)] := g;
  end;

var
  cand: array[0..2] of Integer;
  bestShift, shift, ln, bl, ci: Integer;
begin
  Guides := nil;
  x1 := Start.X; y1 := Start.Y; x2 := Start.X + Start.W; y2 := Start.Y + Start.H;
  mvL := H in [hdBody, hdNW, hdW, hdSW];
  mvR := H in [hdBody, hdNE, hdE, hdSE];
  mvT := H in [hdBody, hdNW, hdN, hdNE];
  mvB := H in [hdBody, hdSW, hdS, hdSE];
  if mvL then Inc(x1, DX);
  if mvR then Inc(x2, DX);
  if mvT then Inc(y1, DY);
  if mvB then Inc(y2, DY);
  if Snap then
  begin
    CollectLines(Self, FSel, VX, HY, NV, NH);
    { horizontal position: for a move, the left edge, middle and right edge may each snap; the best one wins }
    bestShift := 0; bl := -1;
    cand[0] := x1; cand[1] := (x1 + x2) div 2; cand[2] := x2;
    if H = hdBody then
    begin
      for ci := 0 to 2 do
      begin
        shift := Pull(cand[ci], VX, NV, ln);
        if (ln >= 0) and ((bl < 0) or (Abs(shift) < Abs(bestShift))) then begin bestShift := shift; bl := ln; end;
      end;
      if bl >= 0 then begin Inc(x1, bestShift); Inc(x2, bestShift); AddGuide(True, bl); end;
    end
    else
    begin
      if mvL then begin shift := Pull(x1, VX, NV, ln); if ln >= 0 then begin Inc(x1, shift); AddGuide(True, ln); end; end;
      if mvR then begin shift := Pull(x2, VX, NV, ln); if ln >= 0 then begin Inc(x2, shift); AddGuide(True, ln); end; end;
    end;
    bestShift := 0; bl := -1;
    cand[0] := y1; cand[1] := (y1 + y2) div 2; cand[2] := y2;
    if H = hdBody then
    begin
      for ci := 0 to 2 do
      begin
        shift := Pull(cand[ci], HY, NH, ln);
        if (ln >= 0) and ((bl < 0) or (Abs(shift) < Abs(bestShift))) then begin bestShift := shift; bl := ln; end;
      end;
      if bl >= 0 then begin Inc(y1, bestShift); Inc(y2, bestShift); AddGuide(False, bl); end;
    end
    else
    begin
      if mvT then begin shift := Pull(y1, HY, NH, ln); if ln >= 0 then begin Inc(y1, shift); AddGuide(False, ln); end; end;
      if mvB then begin shift := Pull(y2, HY, NH, ln); if ln >= 0 then begin Inc(y2, shift); AddGuide(False, ln); end; end;
    end;
  end;
  { never smaller than MinSize: the edge that moved stops }
  if x2 - x1 < MinSize then
    if mvL and not mvR then x1 := x2 - MinSize else x2 := x1 + MinSize;
  if y2 - y1 < MinSize then
    if mvT and not mvB then y1 := y2 - MinSize else y2 := y1 + MinSize;
  Result := Rect100(x1, y1, x2 - x1, y2 - y1);
end;

procedure TDeckEditor.SetRect(O: TSlideObject; const R: TRect100);
begin
  O.HasGeom := True;
  O.Geom := R;
  Changed;
end;

procedure TDeckEditor.Nudge(DX, DY: Integer);
var
  k: Integer;
  o: TSlideObject;
  r: TRect100;
begin
  if SelCount = 0 then Exit;
  Push;
  for k := 0 to High(FMulti) do
  begin
    o := TSlideObject(CurrentSlide.Objects[FMulti[k]]);
    r := FDeck.RectOf(CurrentSlide, o);
    r.X := r.X + DX;
    r.Y := r.Y + DY;
    o.HasGeom := True;
    o.Geom := r;
  end;
  Changed;
end;

procedure TDeckEditor.ResetToLayout;
var
  o: TSlideObject;
begin
  o := SelectedObject;
  if (o = nil) or (o.Placeholder = '') or not o.HasGeom then Exit;
  Push;
  o.HasGeom := False;
  Changed;
end;

{ ===================================================================== objects }

procedure TDeckEditor.DeleteSelected;
var
  k: Integer;
begin
  if SelCount = 0 then Exit;
  Push;
  for k := High(FMulti) downto 0 do CurrentSlide.Objects.Delete(FMulti[k]);
  SetSel(-1);
  Changed;
end;

function TDeckEditor.UnionStart: TRect100;
begin
  Result := FDragUnion;
end;

procedure TDeckEditor.BeginDrag;
var
  k: Integer;
begin
  SetLength(FDragStarts, Length(FMulti));
  for k := 0 to High(FMulti) do
    FDragStarts[k] := FDeck.RectOf(CurrentSlide, TSlideObject(CurrentSlide.Objects[FMulti[k]]));
  FDragUnion := RectOfSelected;
end;

procedure TDeckEditor.DragTo(const NewUnion: TRect100);
var
  k, j: Integer;
  o: TSlideObject;
  r: TRect100;
  u: TRect100;
begin
  u := FDragUnion;
  for k := 0 to High(FMulti) do
  begin
    o := TSlideObject(CurrentSlide.Objects[FMulti[k]]);
    r := FDragStarts[k];
    if (u.W > 0) and (u.H > 0) then
    begin
      r.X := NewUnion.X + Round((FDragStarts[k].X - u.X) * NewUnion.W / u.W);
      r.Y := NewUnion.Y + Round((FDragStarts[k].Y - u.Y) * NewUnion.H / u.H);
      r.W := Max(1, Round(FDragStarts[k].W * NewUnion.W / u.W));
      r.H := Max(1, Round(FDragStarts[k].H * NewUnion.H / u.H));
    end;
    if (o.Kind = okTable) and (o.Geom.H > 0) and (r.H <> o.Geom.H) then
      for j := 0 to High(o.RowMin) do o.RowMin[j] := Max(500, Round(o.RowMin[j] * r.H / o.Geom.H));
    o.HasGeom := True;
    o.Geom := r;
  end;
  Changed;
end;

function TDeckEditor.ResizeTurned(const Start: TRect100; H: THandle; DX, DY, Rot: Integer): TRect100;
var
  ldx, ldy, cx, cy, ncx, ncy, wx, wy: Double;
  r: TRect100;
begin
  RotatePoint(0, 0, -Rot, DX, DY, ldx, ldy);
  r := MoveResize(Start, H, Round(ldx), Round(ldy), False);
  cx := Start.X + Start.W / 2;
  cy := Start.Y + Start.H / 2;
  ncx := r.X + r.W / 2;
  ncy := r.Y + r.H / 2;
  { the new middle, in the slide: the shift of the middle in the box's axes, turned }
  RotatePoint(0, 0, Rot, ncx - cx, ncy - cy, wx, wy);
  r.X := Round(cx + wx - r.W / 2);
  r.Y := Round(cy + wy - r.H / 2);
  Result := r;
end;

procedure TDeckEditor.RotateSelected(Deg: Integer; Relative: Boolean);
var
  k: Integer;
  o: TSlideObject;
begin
  Push;
  if Relative and GroupRotatable then
  begin
    { a group (or several objects) turns as one }
    BeginTurn;
    TurnBy(NormAngle(Deg));
    Exit;
  end;
  for k := 0 to High(FMulti) do
  begin
    o := TSlideObject(CurrentSlide.Objects[FMulti[k]]);
    if not Rotatable(o) then Continue;
    if Relative then o.Rotation := NormAngle(o.Rotation + Deg) else o.Rotation := NormAngle(Deg);
  end;
  Changed;
end;

procedure TDeckEditor.SetRotation(Deg: Integer);
var
  o: TSlideObject;
begin
  o := RotatableSelected;
  if o = nil then Exit;
  o.Rotation := NormAngle(Deg);
  Changed;
end;

function TDeckEditor.SelectedMedia: TSlideObject;
begin
  Result := SelectedObject;
  if (Result <> nil) and (Result.Kind <> okMedia) then Result := nil;
end;

procedure TDeckEditor.SetMediaTimes(StartMs, EndMs: Integer);
var
  o: TSlideObject;
begin
  o := SelectedMedia;
  if o = nil then Exit;
  Push;
  o.MediaStart := Max(0, StartMs);
  if (EndMs > 0) and (EndMs > o.MediaStart) then o.MediaEnd := EndMs else o.MediaEnd := 0;
  Changed;
end;

function TDeckEditor.SelectedPicture: TSlideObject;
begin
  Result := nil;
  if (Length(FMulti) = 1) and (TSlideObject(CurrentSlide.Objects[FMulti[0]]).Kind = okPicture) then
    Result := TSlideObject(CurrentSlide.Objects[FMulti[0]]);
end;

procedure TDeckEditor.SetCrop(L, T, R, B: Integer);
var
  o: TSlideObject;
begin
  o := SelectedPicture;
  if o = nil then Exit;
  L := Max(0, Min(95000, L)); T := Max(0, Min(95000, T));
  R := Max(0, Min(95000, R)); B := Max(0, Min(95000, B));
  if (L + R > 95000) or (T + B > 95000) then Exit;
  Push;
  o.CropL := L; o.CropT := T; o.CropR := R; o.CropB := B;
  Changed;
end;

function TDeckEditor.SelectedAnims: TAnimSet;
var
  c: TAnimClass;
  g, k: Integer;
  mem: TIntArray;
  o: TSlideObject;
begin
  Result := Default(TAnimSet);
  g := SelectedGroup;
  if g > 0 then
  begin
    { the effects of a group are kept on one of its objects }
    mem := GroupMemberIdx(CurrentSlide, g);
    for k := 0 to High(mem) do
    begin
      o := TSlideObject(CurrentSlide.Objects[mem[k]]);
      for c := Low(TAnimClass) to High(TAnimClass) do
        if (o.Anims[c].Effect <> aeNone) and (o.Anims[c].Grp = g) then Result[c] := o.Anims[c];
    end;
  end
  else if SelectedObject <> nil then Result := SelectedObject.Anims;
  for c := Low(TAnimClass) to High(TAnimClass) do
    if Result[c].DurMs <= 0 then Result[c].DurMs := 500;
end;

procedure TDeckEditor.TriggerCandidates(Names: TStrings; Objs: TList);
var
  i, k: Integer;
  sel: Boolean;
  o: TSlideObject;
  t: string;
begin
  Names.Clear;
  Objs.Clear;
  for i := 0 to CurrentSlide.Objects.Count - 1 do
  begin
    o := TSlideObject(CurrentSlide.Objects[i]);
    sel := False;
    for k := 0 to High(FMulti) do if FMulti[k] = i then sel := True;
    if sel then Continue;
    t := '';
    if (o.Text <> nil) and (o.Text.ParaCount > 0) then t := UTF8Encode(Copy(o.Text.ParaText(0), 1, 24));
    if t = '' then
      case o.Kind of
        okPicture: t := 'picture';
        okTable: t := 'table';
        okMedia: t := 'video or sound';
        okLine, okArrow: t := 'line';
      else t := 'shape';
      end;
    Names.Add(IntToStr(i + 1) + ': ' + t);
    Objs.Add(o);
  end;
end;

function TDeckEditor.EnsureUid(O: TSlideObject): Integer;
var
  i, mx: Integer;
begin
  if O.Uid = 0 then
  begin
    mx := 0;
    for i := 0 to CurrentSlide.Objects.Count - 1 do mx := Max(mx, TSlideObject(CurrentSlide.Objects[i]).Uid);
    O.Uid := mx + 1;
  end;
  Result := O.Uid;
end;

function TDeckEditor.AnimCount: Integer;
begin
  Result := Length(AnimEntries(CurrentSlide));
end;

{ the number of the group that the selection is exactly (all of its objects, nothing else); 0 when no object of the selection is grouped,
  -1 when some are grouped but the selection is not one whole group }
function TDeckEditor.SelectedGroup: Integer;
var
  k, m, a: Integer;
  ch: TGroupChain;
  mem: TIntArray;
  all, inSel: Boolean;
begin
  Result := 0;
  a := 0;
  for k := 0 to High(FMulti) do
    if TSlideObject(CurrentSlide.Objects[FMulti[k]]).Group <> 0 then Inc(a);
  if a = 0 then Exit;
  Result := -1;
  if SelCount < 2 then Exit;
  ch := GroupChain(TSlideObject(CurrentSlide.Objects[FMulti[0]]));
  for k := High(ch) downto 0 do
  begin
    mem := GroupMemberIdx(CurrentSlide, ch[k]);
    if Length(mem) <> SelCount then Continue;
    all := True;
    for m := 0 to High(mem) do
    begin
      inSel := False;
      for a := 0 to High(FMulti) do if FMulti[a] = mem[m] then inSel := True;
      if not inSel then all := False;
    end;
    if all then Exit(ch[k]);
  end;
end;

function TDeckEditor.SelectionAnimatable: Boolean;
begin
  Result := (SelCount > 0) and (SelectedGroup >= 0);
end;

function TDeckEditor.SelectionIsGroup: Boolean;
begin
  Result := SelectedGroup > 0;
end;

procedure TDeckEditor.SetAnims(const A: TAnimSet; const Position: array of Integer);
var
  k, i, j: Integer;
  c: TAnimClass;
  o: TSlideObject;
  e: TAnimRefs;
  r: TAnimRef;
  g: Integer;
  mem: TIntArray;
  targets: array of Integer;
  hold: TSlideObject;
begin
  if not SelectionAnimatable then Exit;
  Push;
  g := SelectedGroup;
  if g > 0 then
  begin
    { a group: its effects are kept on its first object; the ones kept on the others move there }
    mem := GroupMemberIdx(CurrentSlide, g);
    hold := TSlideObject(CurrentSlide.Objects[mem[0]]);
    for k := 1 to High(mem) do
      for c := Low(TAnimClass) to High(TAnimClass) do
        with TSlideObject(CurrentSlide.Objects[mem[k]]) do
          if (Anims[c].Effect <> aeNone) and (Anims[c].Grp = g) then
          begin
            if hold.Anims[c].Effect = aeNone then hold.Anims[c] := Anims[c];
            Anims[c] := Default(TAnim);
          end;
    SetLength(targets, 1);
    targets[0] := mem[0];
  end
  else
  begin
    SetLength(targets, Length(FMulti));
    for k := 0 to High(FMulti) do targets[k] := FMulti[k];
  end;
  RenumberAnim(CurrentSlide);
  for k := 0 to High(targets) do
  begin
    o := TSlideObject(CurrentSlide.Objects[targets[k]]);
    for c := Low(TAnimClass) to High(TAnimClass) do
    begin
      if (A[c].Effect = aeNone) or not EffectFits(c, A[c].Effect) then begin o.Anims[c] := Default(TAnim); Continue; end;
      i := o.Anims[c].Order;
      o.Anims[c] := A[c];
      if (c <> acEntrance) or (o.Kind <> okText) or (o.Text = nil) or (o.Text.ParaCount < 2) or (A[c].Trigger <> 0) then o.Anims[c].ByPara := False;
      if (o.Text = nil) or (o.Kind = okTable) or not (c in [acEntrance, acExit]) then o.Anims[c].Split := 0;
      o.Anims[c].Grp := Max(0, g);
      if g > 0 then begin o.Anims[c].ByPara := False; o.Anims[c].Split := 0; end;
      if A[c].Trigger <> 0 then begin o.Anims[c].Order := 0; Continue; end;
      if i = 0 then o.Anims[c].Order := 1000000 + k * 3 + Ord(c) else o.Anims[c].Order := i;
    end;
  end;
  RenumberAnim(CurrentSlide);
  if (SelCount = 1) or (g > 0) then
  begin
    o := TSlideObject(CurrentSlide.Objects[targets[0]]);
    for c := Low(TAnimClass) to High(TAnimClass) do
    begin
      if (Ord(c) > High(Position)) or (Position[Ord(c)] <= 0) or (o.Anims[c].Effect = aeNone) or (o.Anims[c].Trigger <> 0) then Continue;
      e := AnimEntries(CurrentSlide);
      r.Obj := o;
      r.Cls := c;
      { take the entry out, put it in at its new place }
      j := -1;
      for i := 0 to High(e) do if (e[i].Obj = o) and (e[i].Cls = c) then j := i;
      if j < 0 then Continue;
      for i := j to High(e) - 1 do e[i] := e[i + 1];
      SetLength(e, Length(e) - 1);
      j := Max(0, Min(Position[Ord(c)] - 1, Length(e)));
      SetLength(e, Length(e) + 1);
      for i := High(e) downto j + 1 do e[i] := e[i - 1];
      e[j] := r;
      for i := 0 to High(e) do e[i].Obj.Anims[e[i].Cls].Order := i + 1;
    end;
  end;
  RenumberAnim(CurrentSlide);
  Changed;
end;

procedure TDeckEditor.FlipSelected(Horizontal: Boolean);
var
  k: Integer;
  o: TSlideObject;
begin
  Push;
  for k := 0 to High(FMulti) do
  begin
    o := TSlideObject(CurrentSlide.Objects[FMulti[k]]);
    if o.Kind in [okLine, okArrow] then
      if Horizontal then o.FlipH := not o.FlipH else o.FlipV := not o.FlipV;
  end;
  Changed;
end;

procedure TDeckEditor.AlignSelected(Mode: TAlignMode);
var
  k: Integer;
  o: TSlideObject;
  r, box: TRect100;
begin
  if SelCount = 0 then Exit;
  Push;
  if SelCount = 1 then box := Rect100(0, 0, FDeck.Width, FDeck.Height) else box := RectOfSelected;
  for k := 0 to High(FMulti) do
  begin
    o := TSlideObject(CurrentSlide.Objects[FMulti[k]]);
    r := FDeck.RectOf(CurrentSlide, o);
    case Mode of
      amLeft: r.X := box.X;
      amCenter: r.X := box.X + (box.W - r.W) div 2;
      amRight: r.X := box.X + box.W - r.W;
      amTop: r.Y := box.Y;
      amMiddle: r.Y := box.Y + (box.H - r.H) div 2;
      amBottom: r.Y := box.Y + box.H - r.H;
    end;
    o.HasGeom := True;
    o.Geom := r;
  end;
  Changed;
end;

procedure TDeckEditor.DistributeSelected(Horizontal: Boolean);
var
  n, i, j, k: Integer;
  idx: array of Integer;
  rc: array of TRect100;
  t: Integer;
  r: TRect100;
  total, gap, pos: Integer;
  first, last: TRect100;
  o: TSlideObject;
begin
  n := SelCount;
  if n < 3 then Exit;
  Push;
  SetLength(idx, n);
  SetLength(rc, n);
  for k := 0 to n - 1 do
  begin
    idx[k] := k;
    rc[k] := FDeck.RectOf(CurrentSlide, TSlideObject(CurrentSlide.Objects[FMulti[k]]));
  end;
  { sort by position }
  for i := 0 to n - 2 do
    for j := i + 1 to n - 1 do
      if (Horizontal and (rc[idx[j]].X < rc[idx[i]].X)) or (not Horizontal and (rc[idx[j]].Y < rc[idx[i]].Y)) then
      begin
        t := idx[i]; idx[i] := idx[j]; idx[j] := t;
      end;
  first := rc[idx[0]];
  last := rc[idx[n - 1]];
  total := 0;
  for k := 0 to n - 1 do if Horizontal then Inc(total, rc[k].W) else Inc(total, rc[k].H);
  if Horizontal then gap := (last.X + last.W - first.X - total) div (n - 1)
  else gap := (last.Y + last.H - first.Y - total) div (n - 1);
  if Horizontal then pos := first.X else pos := first.Y;
  for k := 0 to n - 1 do
  begin
    r := rc[idx[k]];
    if Horizontal then begin r.X := pos; Inc(pos, r.W + gap); end
    else begin r.Y := pos; Inc(pos, r.H + gap); end;
    o := TSlideObject(CurrentSlide.Objects[FMulti[idx[k]]]);
    o.HasGeom := True;
    o.Geom := r;
  end;
  Changed;
end;

procedure TDeckEditor.CopySelected;
var
  k: Integer;
  o: TSlideObject;
begin
  if SelCount = 0 then Exit;
  ObjClip.Clear;
  for k := 0 to High(FMulti) do
  begin
    o := FDeck.CloneObject(TSlideObject(CurrentSlide.Objects[FMulti[k]]));
    o.Uid := 0;
    { a placeholder copied keeps the place it has on its slide, and is a plain object when pasted }
    o.Geom := FDeck.RectOf(CurrentSlide, TSlideObject(CurrentSlide.Objects[FMulti[k]]));
    o.HasGeom := True;
    ObjClip.Add(o);
  end;
  PasteCount := 0;
end;

procedure TDeckEditor.CutSelected;
begin
  CopySelected;
  DeleteSelected;
end;

function TDeckEditor.HasObjectClip: Boolean;
begin
  Result := ObjClip.Count > 0;
end;

function TDeckEditor.NewGroupId: Integer;
var
  k, g: Integer;
begin
  Result := 0;
  for k := 0 to CurrentSlide.Objects.Count - 1 do
    for g := 0 to High(GroupChain(TSlideObject(CurrentSlide.Objects[k]))) do
      Result := Max(Result, GroupChain(TSlideObject(CurrentSlide.Objects[k]))[g]);
  Result := Result + 1;
end;

{ placeholders are not grouped (PowerPoint does not allow it) }
function TDeckEditor.CanGroup: Boolean;
var
  k, n, last, t: Integer;
  o: TSlideObject;
begin
  { two or more things that are not placeholders: single objects or whole groups (a group can go into a group) }
  n := 0;
  last := -1;
  for k := 0 to High(FMulti) do
  begin
    o := TSlideObject(CurrentSlide.Objects[FMulti[k]]);
    if o.Placeholder <> '' then Continue;
    t := TopGroup(o);
    if t = 0 then Inc(n)
    else if t <> last then begin Inc(n); last := t; end;
  end;
  Result := n > 1;
end;

function TDeckEditor.CanUngroup: Boolean;
var
  k: Integer;
begin
  Result := False;
  for k := 0 to High(FMulti) do
    if TSlideObject(CurrentSlide.Objects[FMulti[k]]).Group <> 0 then Exit(True);
end;

procedure TDeckEditor.GroupSelected;
var
  k, at: Integer;
  o: TSlideObject;
  mem: TList;
  g, top: Integer;
begin
  if not CanGroup then Exit;
  Push;
  g := NewGroupId;
  mem := TList.Create;
  try
    top := 0;
    for k := 0 to High(FMulti) do
      if TSlideObject(CurrentSlide.Objects[FMulti[k]]).Placeholder = '' then
      begin
        mem.Add(CurrentSlide.Objects[FMulti[k]]);
        top := FMulti[k];
      end;
    { they move together to the place of the topmost of them }
    at := top - (mem.Count - 1);
    for k := 0 to mem.Count - 1 do CurrentSlide.Objects.Extract(TObject(mem[k]));
    for k := 0 to mem.Count - 1 do
    begin
      o := TSlideObject(mem[k]);
      GroupAppend(o, g);
      CurrentSlide.Objects.Insert(at + k, o);
    end;
    SetLength(FMulti, mem.Count);
    for k := 0 to mem.Count - 1 do FMulti[k] := at + k;
    FSel := FMulti[High(FMulti)];
  finally
    mem.Free;
  end;
  Changed;
end;

procedure TDeckEditor.UngroupSelected;
var
  k: Integer;
begin
  if not CanUngroup then Exit;
  Push;
  { the outermost group of what is selected goes; a group inside it stays a group }
  for k := 0 to High(FMulti) do GroupDropOuter(TSlideObject(CurrentSlide.Objects[FMulti[k]]));
  Changed;
end;

function TDeckEditor.PasteObject: TSlideObject;
var
  k, off, j: Integer;
  oldG, newG: array of Integer;
  ch: TGroupChain;
  c: Integer;
  o: TSlideObject;
  src: TSlideObject;
begin
  Result := nil;
  if (ObjClip.Count = 0) or (CurrentSlide = nil) then Exit;
  Push;
  Inc(PasteCount);
  off := 400 * PasteCount;
  SetSel(-1);
  SetLength(oldG, 0);
  SetLength(newG, 0);
  for k := 0 to ObjClip.Count - 1 do
  begin
    src := TSlideObject(ObjClip[k]);
    o := FDeck.CloneObject(src);
    o.Uid := 0;
    o.Placeholder := '';
    o.PhIndex := 0;
    o.HasGeom := True;
    o.Geom := src.Geom;
    { a pasted group is a group of its own (every group it is in, and the ones it holds) }
    ch := GroupChain(src);
    for c := 0 to High(ch) do
    begin
      j := 0;
      while (j < Length(oldG)) and (oldG[j] <> ch[c]) do Inc(j);
      if j = Length(oldG) then
      begin
        SetLength(oldG, j + 1);
        SetLength(newG, j + 1);
        oldG[j] := ch[c];
        newG[j] := NewGroupId + j;
      end;
      ch[c] := newG[j];
    end;
    SetGroupChain(o, ch);
    o.Geom.X := Min(o.Geom.X + off, Max(0, FDeck.Width - o.Geom.W));
    o.Geom.Y := Min(o.Geom.Y + off, Max(0, FDeck.Height - o.Geom.H));
    CurrentSlide.Objects.Add(o);
    ToggleSel(CurrentSlide.Objects.Count - 1);
    Result := o;
  end;
  FDeck.SyncStyles;
  Changed;
end;

function TDeckEditor.AutofitOn: Boolean;
var
  k: Integer;
  n: Integer;
begin
  n := 0;
  Result := True;
  for k := 0 to High(FMulti) do
    with TSlideObject(CurrentSlide.Objects[FMulti[k]]) do
      if Kind = okText then begin Inc(n); if not Autofit then Result := False; end;
  if n = 0 then Result := False;
end;

procedure TDeckEditor.SetAutofit(V: Boolean);
var
  k: Integer;
begin
  Push;
  for k := 0 to High(FMulti) do
    with TSlideObject(CurrentSlide.Objects[FMulti[k]]) do
      if Kind = okText then Autofit := V;
  Changed;
end;

procedure TDeckEditor.SetShapeColor(Fill: Boolean; Slot: Integer; Color: Cardinal; None: Boolean);
var
  k: Integer;
begin
  Push;
  for k := 0 to High(FMulti) do
    with TSlideObject(CurrentSlide.Objects[FMulti[k]]) do
      if Kind in ShapeKinds then
      begin
        if Slot >= 0 then Color := FDeck.Theme.Colors[Slot];
        if Fill then
        begin
          HasFill := not None;
          if not None then begin FillColor := Color; FillSlot := Slot; Grad.Active := False; end;
        end
        else
        begin
          HasLine := not None;
          if not None then begin LineColor := Color; LineSlot := Slot; end;
        end;
      end;
  Changed;
end;

procedure TDeckEditor.SetLineStyle(Width: Integer; Dash: TLineDash);
var
  k: Integer;
begin
  Push;
  for k := 0 to High(FMulti) do
    with TSlideObject(CurrentSlide.Objects[FMulti[k]]) do
      if Kind in ShapeKinds then
      begin
        LineWidth := Max(10, Width);
        LineDash := Dash;
        if not HasLine then begin HasLine := True; if LineColor = 0 then LineColor := $000000; end;
      end;
  Changed;
end;

procedure TDeckEditor.BringToFront;
var
  k, n: Integer;
  keep: array of TSlideObject;
begin
  if SelCount = 0 then Exit;
  Push;
  n := Length(FMulti);
  SetLength(keep, n);
  for k := 0 to n - 1 do keep[k] := TSlideObject(CurrentSlide.Objects[FMulti[k]]);
  { the selected ones go to the end, in the order they had }
  for k := n - 1 downto 0 do CurrentSlide.Objects.Move(FMulti[k], CurrentSlide.Objects.Count - 1);
  { they were taken from the end downwards, so they are now in reverse order: put them right }
  for k := 0 to n - 1 do CurrentSlide.Objects.Move(CurrentSlide.Objects.IndexOf(keep[k]), CurrentSlide.Objects.Count - n + k);
  SetSel(-1);
  for k := 0 to n - 1 do ToggleSel(CurrentSlide.Objects.IndexOf(keep[k]));
  Changed;
end;

procedure TDeckEditor.SendToBack;
var
  k, n: Integer;
  keep: array of TSlideObject;
begin
  if SelCount = 0 then Exit;
  Push;
  n := Length(FMulti);
  SetLength(keep, n);
  for k := 0 to n - 1 do keep[k] := TSlideObject(CurrentSlide.Objects[FMulti[k]]);
  for k := 0 to n - 1 do CurrentSlide.Objects.Move(CurrentSlide.Objects.IndexOf(keep[k]), k);
  SetSel(-1);
  for k := 0 to n - 1 do ToggleSel(CurrentSlide.Objects.IndexOf(keep[k]));
  Changed;
end;

procedure TDeckEditor.Forward;
begin
  if (SelectedObject = nil) or (FSel >= CurrentSlide.Objects.Count - 1) then Exit;
  Push;
  CurrentSlide.Objects.Exchange(FSel, FSel + 1);
  SetSel(FSel + 1);
  Changed;
end;

procedure TDeckEditor.Backward;
begin
  if (SelectedObject = nil) or (FSel <= 0) then Exit;
  Push;
  CurrentSlide.Objects.Exchange(FSel, FSel - 1);
  SetSel(FSel - 1);
  Changed;
end;

function TDeckEditor.AddTextBox(const R: TRect100): TSlideObject;
begin
  Push;
  Result := FDeck.AddText(CurrentSlide, R, 'Normal');
  SetSel(CurrentSlide.Objects.Count - 1);
  Changed;
end;

function TDeckEditor.AddMedia(const Data: RawByteString; const Mime, AName: string): TSlideObject;
var
  w, h: Integer;
begin
  Push;
  w := FDeck.Width * 2 div 5;
  h := w * 9 div 16;
  if Copy(Mime, 1, 6) = 'audio/' then h := w div 4;
  Result := FDeck.AddMedia(CurrentSlide, Data, Mime, AName, Rect100((FDeck.Width - w) div 2, (FDeck.Height - h) div 2, w, h));
  SetSel(CurrentSlide.Objects.Count - 1);
  Changed;
end;

function TDeckEditor.AddTable(ARows, ACols: Integer): TSlideObject;
var
  w: Integer;
begin
  Push;
  w := FDeck.Width * 3 div 4;
  Result := uTable.AddTable(FDeck, CurrentSlide, ARows, ACols, Rect100((FDeck.Width - w) div 2, FDeck.Height div 4, w, 800 * ARows));
  SetSel(CurrentSlide.Objects.Count - 1);
  Changed;
end;

procedure TDeckEditor.TableOp(Op: TTableOp; Row, Col: Integer);
var
  t, cl: TSlideObject;
  r0, c0: Integer;
begin
  t := SelectedObject;
  if (t = nil) or (t.Kind <> okTable) then Exit;
  Push;
  case Op of
    toRowAbove: InsertRow(FDeck, CurrentSlide, t, Row);
    toRowBelow: InsertRow(FDeck, CurrentSlide, t, Row + 1);
    toColLeft: InsertColumn(FDeck, CurrentSlide, t, Col);
    toColRight: InsertColumn(FDeck, CurrentSlide, t, Col + 1);
    toDelRow: DeleteRow(t, Row);
    toDelCol: DeleteColumn(t, Col);
    toMergeRight, toMergeDown:
      begin
        OwnerOf(t, Row, Col, r0, c0);
        cl := t.CellAt(r0, c0);
        if Op = toMergeRight then MergeCells(FDeck, t, r0, c0, r0 + cl.RowSpan - 1, c0 + cl.ColSpan)
        else MergeCells(FDeck, t, r0, c0, r0 + cl.RowSpan, c0 + cl.ColSpan - 1);
      end;
    toSplit: UnmergeCell(FDeck, t, Row, Col);
  end;
  Changed;
end;

function TDeckEditor.AddShape(Kind: TObjKind; const R: TRect100): TSlideObject;
begin
  Push;
  Result := FDeck.AddShape(CurrentSlide, Kind, R);
  SetSel(CurrentSlide.Objects.Count - 1);
  Changed;
end;

function TDeckEditor.AddPicture(const Data: RawByteString; PxW, PxH: Integer; const Alt: string): TSlideObject;
var
  w, h: Integer;
  r: TRect100;
begin
  Push;
  { as big as fits in 60% of the slide, in the proportion of the picture, in the middle }
  if (PxW <= 0) or (PxH <= 0) then begin PxW := 4; PxH := 3; end;
  w := FDeck.Width * 6 div 10;
  h := w * PxH div PxW;
  if h > FDeck.Height * 6 div 10 then
  begin
    h := FDeck.Height * 6 div 10;
    w := h * PxW div PxH;
  end;
  r := Rect100((FDeck.Width - w) div 2, (FDeck.Height - h) div 2, w, h);
  Result := FDeck.AddPicture(CurrentSlide, Data, r, Alt);
  Result.ImagePxW := PxW;
  Result.ImagePxH := PxH;
  SetSel(CurrentSlide.Objects.Count - 1);
  Changed;
end;

{ ===================================================================== slides }

function TDeckEditor.AddSlide(const LayoutName: string): TSlide;
var
  m: TMaster;
  mn: string;
begin
  Push;
  if CurrentSlide <> nil then mn := CurrentSlide.Master else mn := FDeck.Masters[0].Name;
  m := FDeck.FindMaster(mn);
  if m = nil then m := FDeck.Masters[0];
  Result := FDeck.AddSlide(m.Name, LayoutName, FSlide + 1);
  FSlide := FSlide + 1;
  if FDeck.SlideCount = 1 then FSlide := 0;
  SetSel(-1);
  Changed;
end;

procedure TDeckEditor.DuplicateSlide;
begin
  if CurrentSlide = nil then Exit;
  Push;
  FDeck.InsertSlideAt(FSlide + 1, FDeck.CloneSlide(CurrentSlide));
  FDeck.Slides[FSlide + 1].Section := '';
  Inc(FSlide);
  SetSel(-1);
  Changed;
end;

procedure TDeckEditor.CopySlide;
begin
  if CurrentSlide = nil then Exit;
  FreeAndNil(SlideClip);
  SlideClip := FDeck.CloneSlide(CurrentSlide);
end;

procedure TDeckEditor.CutSlide;
begin
  CopySlide;
  if FDeck.SlideCount > 1 then DeleteSlide;
end;

function TDeckEditor.HasSlideClip: Boolean;
begin
  Result := SlideClip <> nil;
end;

procedure TDeckEditor.PasteSlide;
var
  s: TSlide;
  m: TMaster;
  li: Integer;
begin
  if SlideClip = nil then Exit;
  Push;
  s := FDeck.CloneSlide(SlideClip);
  s.Section := '';
  { another deck may not have the master or the layout: the first one it has }
  m := FDeck.FindMaster(s.Master);
  if m = nil then
  begin
    m := FDeck.Masters[0];
    s.Master := m.Name;
  end;
  if not m.FindLayout(s.Layout, li) and (Length(m.Layouts) > 0) then s.Layout := m.Layouts[0].Name;
  FDeck.InsertSlideAt(FSlide + 1, s);
  if FDeck.SlideCount = 1 then FSlide := 0 else Inc(FSlide);
  SetSel(-1);
  Changed;
end;

procedure TDeckEditor.DeleteSlide;
begin
  if CurrentSlide = nil then Exit;
  Push;
  { a section that began at this slide begins at the next one }
  if (CurrentSlide.Section <> '') and (FSlide + 1 < FDeck.SlideCount) and (FDeck.Slides[FSlide + 1].Section = '') then
    FDeck.Slides[FSlide + 1].Section := CurrentSlide.Section;
  FDeck.DeleteSlide(FSlide);
  if FSlide >= FDeck.SlideCount then FSlide := FDeck.SlideCount - 1;
  if FSlide < 0 then FSlide := 0;
  SetSel(-1);
  Changed;
end;

procedure TDeckEditor.MoveSlideTo(NewIndex: Integer);
var
  names: array of string;
  i: Integer;
begin
  if (CurrentSlide = nil) or (NewIndex < 0) or (NewIndex >= FDeck.SlideCount) or (NewIndex = FSlide) then Exit;
  Push;
  { the sections keep their places in the row: the slide moves between them }
  SetLength(names, FDeck.SlideCount);
  for i := 0 to High(names) do names[i] := FDeck.Slides[i].Section;
  FDeck.MoveSlide(FSlide, NewIndex);
  for i := 0 to High(names) do FDeck.Slides[i].Section := names[i];
  FSlide := NewIndex;
  Changed;
end;

procedure TDeckEditor.SetSection(Index: Integer; const AName: string);
begin
  if (Index < 0) or (Index >= FDeck.SlideCount) then Exit;
  Push;
  FDeck.Slides[Index].Section := Trim(AName);
  Changed;
end;

procedure TDeckEditor.ToggleHidden;
begin
  if CurrentSlide = nil then Exit;
  Push;
  CurrentSlide.Hidden := not CurrentSlide.Hidden;
  Changed;
end;

procedure TDeckEditor.ChangeLayout(const LayoutName: string);
var
  m: TMaster;
  idx: Integer;
begin
  if CurrentSlide = nil then Exit;
  m := FDeck.FindMaster(CurrentSlide.Master);
  if (m = nil) or not m.FindLayout(LayoutName, idx) then Exit;
  Push;
  ReplaceLayout(m, idx);
  SetSel(-1);
  Changed;
end;

{ the current slide is made again from layout Idx of master M, keeping what can be kept (no undo step, no notification) }
procedure TDeckEditor.ReplaceLayout(M: TMaster; Idx: Integer);
var
  old, nw: TSlide;
  i: Integer;
  o, p, co: TSlideObject;
  cs: TSlide;
begin
  old := CurrentSlide;
  nw := FDeck.AddSlide(M.Name, M.Layouts[Idx].Name, FSlide + 1);
  { text goes to the placeholder of the same kind; the other objects (those that are not placeholders) stay }
  for i := 0 to old.Objects.Count - 1 do
  begin
    o := TSlideObject(old.Objects[i]);
    if o.Placeholder <> '' then
    begin
      p := nw.FindPlaceholder(o.Placeholder, o.PhIndex);
      if (p <> nil) and (o.Text <> nil) and not o.Text.IsEmpty then
      begin
        co := FDeck.CloneObject(o);
        p.Text.Free;
        p.Text := co.Text;
        co.Text := nil;
        co.Free;
        p.HasGeom := False;
      end;
    end
    else nw.Objects.Add(FDeck.CloneObject(o));
  end;
  { the number and the date stay if the new layout has them too }
  if old.FindPlaceholder('number', 0) <> nil then FDeck.SetFooterItems(nw, True, nw.FindPlaceholder('date', 0) <> nil, nw.FindPlaceholder('footer', 0) <> nil, '');
  if old.FindPlaceholder('date', 0) <> nil then FDeck.SetFooterItems(nw, nw.FindPlaceholder('number', 0) <> nil, True, nw.FindPlaceholder('footer', 0) <> nil, '');
  FDeck.SyncSlide(nw);
  cs := FDeck.CloneSlide(old);
  nw.Notes.Free;
  nw.Notes := cs.Notes;
  cs.Notes := nil;
  cs.Free;
  nw.Hidden := old.Hidden;
  nw.HasBg := old.HasBg;
  nw.Bg := old.Bg;
  nw.BgSlot := old.BgSlot;
  FDeck.DeleteSlide(FSlide);
end;

procedure TDeckEditor.ChangeMaster(const MasterName: string; AllSlides: Boolean);
var
  m: TMaster;
  i, li, first, last, save: Integer;
  s: TSlide;
begin
  m := FDeck.FindMaster(MasterName);
  if (m = nil) or (Length(m.Layouts) = 0) or (CurrentSlide = nil) then Exit;
  Push;
  save := FSlide;
  if AllSlides then begin first := 0; last := FDeck.SlideCount - 1; end else begin first := FSlide; last := FSlide; end;
  for i := first to last do
  begin
    s := FDeck.Slides[i];
    if SameText(s.Master, m.Name) then Continue;
    if not m.FindLayout(s.Layout, li) then li := 0;
    FSlide := i;
    ReplaceLayout(m, li);
  end;
  FSlide := save;
  SetSel(-1);
  Changed;
end;

procedure TDeckEditor.SetTransition(Kind: TTransKind; Dir: TTransDir; Speed: TTransSpeed; AdvanceSecs: Integer; AllSlides: Boolean);
var
  i: Integer;
  procedure One(S: TSlide);
  begin
    S.TransKind := Kind;
    S.TransDir := Dir;
    S.TransSpeed := Speed;
    S.AdvanceSecs := Max(0, AdvanceSecs);
  end;
begin
  if CurrentSlide = nil then Exit;
  Push;
  if AllSlides then
    for i := 0 to FDeck.SlideCount - 1 do One(FDeck.Slides[i])
  else One(CurrentSlide);
  Changed;
end;

procedure TDeckEditor.HeaderFooter(Number, Date, Footer: Boolean; const FooterText: string; AllSlides: Boolean);
var
  i: Integer;
begin
  if CurrentSlide = nil then Exit;
  Push;
  if AllSlides then
    for i := 0 to FDeck.SlideCount - 1 do FDeck.SetFooterItems(FDeck.Slides[i], Number, Date, Footer, FooterText)
  else FDeck.SetFooterItems(CurrentSlide, Number, Date, Footer, FooterText);
  SetSel(-1);
  Changed;
end;

procedure TDeckEditor.NewMaster(const Src, NewName: string);
begin
  Push;
  if FDeck.DuplicateMaster(Src, NewName) = nil then Exit;
  Changed;
end;

procedure TDeckEditor.RenameMaster(const OldName, NewName: string);
begin
  Push;
  if FDeck.RenameMaster(OldName, NewName) then Changed;
end;

procedure TDeckEditor.DeleteMaster(const Name: string);
var
  target: string;
  i, li, save: Integer;
  m: TMaster;
begin
  if FDeck.MasterCount < 2 then Exit;
  target := '';
  for i := 0 to FDeck.MasterCount - 1 do
    if not SameText(FDeck.Masters[i].Name, Name) then begin target := FDeck.Masters[i].Name; Break; end;
  m := FDeck.FindMaster(target);
  if (m = nil) or (Length(m.Layouts) = 0) then Exit;
  Push;
  save := FSlide;
  for i := 0 to FDeck.SlideCount - 1 do
    if SameText(FDeck.Slides[i].Master, Name) then
    begin
      if not m.FindLayout(FDeck.Slides[i].Layout, li) then li := 0;
      FSlide := i;
      ReplaceLayout(m, li);
    end;
  FSlide := save;
  FDeck.RemoveMaster(Name);
  SetSel(-1);
  Changed;
end;

initialization
  ObjClip := TObjectList.Create(True);

finalization
  ObjClip.Free;
  SlideClip.Free;

end.
