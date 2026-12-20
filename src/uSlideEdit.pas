unit uSlideEdit;
{$mode objfpc}{$H+}
{ The editing operations of a deck, without any GUI: which slide and object are selected, where a point hits, moving and
  resizing with snapping to the slide and to other objects, the order of objects, slide operations, and undo and redo of
  all that. The window only turns mouse and keys into calls of these (and so these can be tested with plain fpc).

  All positions are 1/100 mm of the slide, as in uSlide.

  Undo works on whole slide lists: Push before a change keeps a copy of the slides, Undo puts it back. (The text inside a
  frame has the undo of its own TRichDoc while it is being edited.) }

interface

uses Classes, SysUtils, Contnrs, uSlide;

type
  THandle = (hdNone, hdBody, hdNW, hdN, hdNE, hdE, hdSE, hdS, hdSW, hdW);

  TGuide = record
    Vertical: Boolean;         { a vertical line at X = Pos, else a horizontal line at Y = Pos }
    Pos: Integer;
  end;
  TGuideArray = array of TGuide;

  TDeckEditor = class
  private
    FDeck: TDeck;
    FSlide, FSel: Integer;
    FUndo, FRedo: TObjectList;     { of TObjectList: the slides before / after }
    FOnChange: TNotifyEvent;
    procedure SetSlide(v: Integer);
    procedure SetSel(v: Integer);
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
    function SelectedObject: TSlideObject;
    function RectOfSelected: TRect100;

    { undo }
    procedure Push;
    function CanUndo: Boolean;
    function CanRedo: Boolean;
    procedure Undo;
    procedure Redo;
    procedure ClearUndo;

    { points }
    function ObjectAt(X, Y: Integer): Integer;
    function HandleAt(X, Y, Tol: Integer): THandle;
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
    procedure BringToFront;
    procedure SendToBack;
    procedure Forward;
    procedure Backward;
    function AddTextBox(const R: TRect100): TSlideObject;
    function AddShape(Kind: TObjKind; const R: TRect100): TSlideObject;
    function AddPicture(const Data: RawByteString; PxW, PxH: Integer; const Alt: string): TSlideObject;

    { slides }
    function AddSlide(const LayoutName: string): TSlide;       { after the current one }
    procedure DuplicateSlide;
    procedure DeleteSlide;
    procedure MoveSlideTo(NewIndex: Integer);
    procedure ToggleHidden;
    procedure ChangeLayout(const LayoutName: string);          { keeps the text of placeholders that the new layout also has }
  end;

implementation

uses Math, uRich;

var
  ObjClip: TSlideObject = nil;      { the copied object, owned here }
  ClipDeckW, ClipDeckH: Integer;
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
  if Assigned(FOnChange) then FOnChange(Self);
end;

procedure TDeckEditor.SetSlide(v: Integer);
begin
  if v >= FDeck.SlideCount then v := FDeck.SlideCount - 1;
  if v < 0 then v := 0;
  if v <> FSlide then FSel := -1;
  FSlide := v;
end;

procedure TDeckEditor.SetSel(v: Integer);
begin
  if (CurrentSlide = nil) or (v < 0) or (v >= CurrentSlide.Objects.Count) then v := -1;
  FSel := v;
end;

function TDeckEditor.CurrentSlide: TSlide;
begin
  if (FSlide >= 0) and (FSlide < FDeck.SlideCount) then Result := FDeck.Slides[FSlide] else Result := nil;
end;

function TDeckEditor.SelectedObject: TSlideObject;
begin
  Result := nil;
  if (CurrentSlide <> nil) and (FSel >= 0) and (FSel < CurrentSlide.Objects.Count) then
    Result := TSlideObject(CurrentSlide.Objects[FSel]);
end;

function TDeckEditor.RectOfSelected: TRect100;
begin
  if SelectedObject = nil then Exit(Rect100(0, 0, 0, 0));
  Result := FDeck.RectOf(CurrentSlide, SelectedObject);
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
  SetSel(FSel);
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
  SetSel(FSel);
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

function TDeckEditor.ObjectAt(X, Y: Integer): Integer;
var
  i: Integer;
  s: TSlide;
begin
  s := CurrentSlide;
  Result := -1;
  if s = nil then Exit;
  for i := s.Objects.Count - 1 downto 0 do
    if InRect(FDeck.RectOf(s, TSlideObject(s.Objects[i])), X, Y) then Exit(i);
end;

function TDeckEditor.HandleAt(X, Y, Tol: Integer): THandle;
var
  r: TRect100;
  l, c, rt, t, m, b: Boolean;

  function Near(a, b: Integer): Boolean;
  begin
    Result := Abs(a - b) <= Tol;
  end;

begin
  Result := hdNone;
  if SelectedObject = nil then Exit;
  r := RectOfSelected;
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
    if i = Skip then Continue;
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
  r: TRect100;
begin
  if SelectedObject = nil then Exit;
  Push;
  r := RectOfSelected;
  r.X := r.X + DX;
  r.Y := r.Y + DY;
  SetRect(SelectedObject, r);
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
begin
  if SelectedObject = nil then Exit;
  Push;
  CurrentSlide.Objects.Delete(FSel);
  FSel := -1;
  Changed;
end;

procedure TDeckEditor.CopySelected;
begin
  if SelectedObject = nil then Exit;
  FreeAndNil(ObjClip);
  ObjClip := FDeck.CloneObject(SelectedObject);
  { a placeholder copied keeps the place it has on its slide, and is a plain object when pasted }
  ObjClip.Geom := RectOfSelected;
  ObjClip.HasGeom := True;
  PasteCount := 0;
end;

procedure TDeckEditor.CutSelected;
begin
  CopySelected;
  DeleteSelected;
end;

function TDeckEditor.HasObjectClip: Boolean;
begin
  Result := ObjClip <> nil;
end;

function TDeckEditor.PasteObject: TSlideObject;
var
  o: TSlideObject;
  off: Integer;
begin
  Result := nil;
  if (ObjClip = nil) or (CurrentSlide = nil) then Exit;
  Push;
  o := FDeck.CloneObject(ObjClip);
  o.Placeholder := '';
  o.PhIndex := 0;
  o.HasGeom := True;
  Inc(PasteCount);
  off := 400 * PasteCount;
  o.Geom := ObjClip.Geom;
  o.Geom.X := Min(o.Geom.X + off, Max(0, FDeck.Width - o.Geom.W));
  o.Geom.Y := Min(o.Geom.Y + off, Max(0, FDeck.Height - o.Geom.H));
  CurrentSlide.Objects.Add(o);
  FSel := CurrentSlide.Objects.Count - 1;
  FDeck.SyncStyles;
  Changed;
  Result := o;
end;

procedure TDeckEditor.BringToFront;
begin
  if SelectedObject = nil then Exit;
  Push;
  CurrentSlide.Objects.Move(FSel, CurrentSlide.Objects.Count - 1);
  FSel := CurrentSlide.Objects.Count - 1;
  Changed;
end;

procedure TDeckEditor.SendToBack;
begin
  if SelectedObject = nil then Exit;
  Push;
  CurrentSlide.Objects.Move(FSel, 0);
  FSel := 0;
  Changed;
end;

procedure TDeckEditor.Forward;
begin
  if (SelectedObject = nil) or (FSel >= CurrentSlide.Objects.Count - 1) then Exit;
  Push;
  CurrentSlide.Objects.Exchange(FSel, FSel + 1);
  Inc(FSel);
  Changed;
end;

procedure TDeckEditor.Backward;
begin
  if (SelectedObject = nil) or (FSel <= 0) then Exit;
  Push;
  CurrentSlide.Objects.Exchange(FSel, FSel - 1);
  Dec(FSel);
  Changed;
end;

function TDeckEditor.AddTextBox(const R: TRect100): TSlideObject;
begin
  Push;
  Result := FDeck.AddText(CurrentSlide, R, 'Normal');
  FSel := CurrentSlide.Objects.Count - 1;
  Changed;
end;

function TDeckEditor.AddShape(Kind: TObjKind; const R: TRect100): TSlideObject;
begin
  Push;
  Result := FDeck.AddShape(CurrentSlide, Kind, R);
  FSel := CurrentSlide.Objects.Count - 1;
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
  FSel := CurrentSlide.Objects.Count - 1;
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
  FSel := -1;
  Changed;
end;

procedure TDeckEditor.DuplicateSlide;
begin
  if CurrentSlide = nil then Exit;
  Push;
  FDeck.InsertSlideAt(FSlide + 1, FDeck.CloneSlide(CurrentSlide));
  Inc(FSlide);
  FSel := -1;
  Changed;
end;

procedure TDeckEditor.DeleteSlide;
begin
  if CurrentSlide = nil then Exit;
  Push;
  FDeck.DeleteSlide(FSlide);
  if FSlide >= FDeck.SlideCount then FSlide := FDeck.SlideCount - 1;
  if FSlide < 0 then FSlide := 0;
  FSel := -1;
  Changed;
end;

procedure TDeckEditor.MoveSlideTo(NewIndex: Integer);
begin
  if (CurrentSlide = nil) or (NewIndex < 0) or (NewIndex >= FDeck.SlideCount) or (NewIndex = FSlide) then Exit;
  Push;
  FDeck.MoveSlide(FSlide, NewIndex);
  FSlide := NewIndex;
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
  old, nw: TSlide;
  m: TMaster;
  i: Integer;
  o, p, co: TSlideObject;
  cs: TSlide;
  idx: Integer;
begin
  old := CurrentSlide;
  if old = nil then Exit;
  m := FDeck.FindMaster(old.Master);
  if (m = nil) or not m.FindLayout(LayoutName, idx) then Exit;
  Push;
  nw := FDeck.AddSlide(m.Name, m.Layouts[idx].Name, FSlide + 1);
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
  cs := FDeck.CloneSlide(old);
  nw.Notes.Free;
  nw.Notes := cs.Notes;
  cs.Notes := nil;
  cs.Free;
  nw.Hidden := old.Hidden;
  nw.HasBg := old.HasBg;
  nw.Bg := old.Bg;
  FDeck.DeleteSlide(FSlide);
  FSel := -1;
  Changed;
end;

finalization
  ObjClip.Free;

end.
