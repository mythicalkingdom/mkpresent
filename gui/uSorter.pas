unit uSorter;
{$mode objfpc}{$H+}
{ The strip of slide thumbnails at the left of the window: click to go to a slide, drag to put it somewhere else, the
  thumbnails are drawn by the same routine as the canvas. A hidden slide is dimmed. }

interface

uses
  Classes, SysUtils, Graphics, Controls, Forms, ExtCtrls, Math, Types, LCLType,
  BGRABitmap, BGRABitmapTypes, BGRAVirtualScreen, uTheme, uSlide, uSlideEdit, uSlideDraw;

type
  TSlideSorter = class(TBGRAVirtualScreen)
  private
    FEd: TDeckEditor;
    FTop: Integer;                  { scroll offset in pixels }
    FDownIdx, FDropIdx: Integer;    { the slide that is dragged; the gap it would go into (0 .. count), -1 = none }
    FMouseY: Integer;
    FScrollTimer: TTimer;
    FDownY: Integer;
    FDragging: Boolean;
    FOnSelect: TNotifyEvent;
    FOnMoved: TNotifyEvent;
    FOnSection: TNotifyEvent;       { a double click on the name of a section }
    FOnContext: TNotifyEvent;       { a right click on a slide: it is the current one by then }
    FCache: TList;                  { TBGRABitmap per slide, nil = redraw }
    procedure DoRedraw(Sender: TObject; B: TBGRABitmap);
    procedure DoDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure DoMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure DoUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure DoWheel(Sender: TObject; Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
    function ThumbW: Integer;
    function ThumbH: Integer;
    function CellH: Integer;
    function IndexAt(Y: Integer): Integer;
    function SecH: Integer;
    function SlideY(I: Integer): Integer;        { top of the thumbnail of slide I, in the scrolled view }
    function TotalH: Integer;
    procedure DoDbl(Sender: TObject);
    procedure DoKey(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure DragTick(Sender: TObject);
    function GapAt(Y: Integer): Integer;
    procedure EndDrag;
    procedure ClampTop;
    procedure ClearCache;
  protected
    procedure Resize; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure SetEditor(AEd: TDeckEditor);
    procedure Refresh;                         { the slides changed: thumbnails are drawn again }
    procedure RefreshOne(Index: Integer);
    procedure ScrollToCurrent;
    property OnSelect: TNotifyEvent read FOnSelect write FOnSelect;
    property OnMoved: TNotifyEvent read FOnMoved write FOnMoved;
    property OnSection: TNotifyEvent read FOnSection write FOnSection;
    property OnContext: TNotifyEvent read FOnContext write FOnContext;
  end;

implementation

constructor TSlideSorter.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FCache := TList.Create;
  OnRedraw := @DoRedraw;
  OnMouseDown := @DoDown;
  OnMouseMove := @DoMove;
  OnMouseUp := @DoUp;
  OnMouseWheel := @DoWheel;
  OnDblClick := @DoDbl;
  OnKeyDown := @DoKey;
  FScrollTimer := TTimer.Create(Self);
  FScrollTimer.Enabled := False;
  FScrollTimer.Interval := 40;
  FScrollTimer.OnTimer := @DragTick;
  FDownIdx := -1;
  FDropIdx := -1;
  TabStop := True;
end;

destructor TSlideSorter.Destroy;
begin
  ClearCache;
  FCache.Free;
  inherited Destroy;
end;

procedure TSlideSorter.ClearCache;
var
  i: Integer;
begin
  for i := 0 to FCache.Count - 1 do TObject(FCache[i]).Free;
  FCache.Clear;
end;

{ the strip gets its real height after the first scroll to the current slide, which was made when it was still small:
  scroll again, so that the first slide does not start part way out of view }
procedure TSlideSorter.Resize;
begin
  inherited Resize;
  if (FEd <> nil) and (FEd.CurrentSlide <> nil) and (Height > 0) then ScrollToCurrent;
end;

procedure TSlideSorter.SetEditor(AEd: TDeckEditor);
begin
  FEd := AEd;
  FTop := 0;
  Refresh;
end;

procedure TSlideSorter.Refresh;
begin
  ClearCache;
  ClampTop;
  DiscardBitmap;
end;

procedure TSlideSorter.RefreshOne(Index: Integer);
begin
  if (Index >= 0) and (Index < FCache.Count) then
  begin
    TObject(FCache[Index]).Free;
    FCache[Index] := nil;
  end;
  DiscardBitmap;
end;

function TSlideSorter.ThumbW: Integer;
begin
  Result := Width - S_(44);
end;

function TSlideSorter.ThumbH: Integer;
begin
  if FEd = nil then Exit(ThumbW * 9 div 16);
  Result := Max(8, ThumbW * FEd.Deck.Height div FEd.Deck.Width);
end;

function TSlideSorter.SecH: Integer;
begin
  Result := S_(24);
end;

{ the slides run down the strip; a slide that starts a section has the section's name band above it }
function TSlideSorter.SlideY(I: Integer): Integer;
var
  k: Integer;
begin
  Result := S_(6) - FTop;
  for k := 0 to I do
  begin
    if FEd.Deck.Slides[k].Section <> '' then Inc(Result, SecH);
    if k < I then Inc(Result, CellH);
  end;
end;

function TSlideSorter.TotalH: Integer;
var
  k: Integer;
begin
  Result := S_(10);
  if FEd = nil then Exit;
  for k := 0 to FEd.Deck.SlideCount - 1 do
  begin
    Inc(Result, CellH);
    if FEd.Deck.Slides[k].Section <> '' then Inc(Result, SecH);
  end;
end;

{ the place a dragged slide would be put at: before the first slide whose middle is below the pointer }
function TSlideSorter.GapAt(Y: Integer): Integer;
var
  k: Integer;
begin
  Result := FEd.Deck.SlideCount;
  for k := 0 to FEd.Deck.SlideCount - 1 do
    if Y < SlideY(k) + CellH div 2 then Exit(k);
end;

procedure TSlideSorter.EndDrag;
begin
  FDragging := False;
  FDropIdx := -1;
  FDownIdx := -1;
  FScrollTimer.Enabled := False;
  Cursor := crDefault;
  DiscardBitmap;
end;

procedure TSlideSorter.DoKey(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if (Key = VK_ESCAPE) and FDragging then begin EndDrag; Key := 0; end;
end;

{ while a slide is dragged near the top or bottom edge the strip scrolls, also when the pointer is still }
procedure TSlideSorter.DragTick(Sender: TObject);
var
  zone, d, old: Integer;
begin
  if (not FDragging) or (FEd = nil) then begin FScrollTimer.Enabled := False; Exit; end;
  zone := S_(40);
  d := 0;
  if FMouseY < zone then d := -Max(2, (zone - FMouseY) div 2)
  else if FMouseY > Height - zone then d := Max(2, (FMouseY - (Height - zone)) div 2);
  if d <> 0 then
  begin
    old := FTop;
    Inc(FTop, d);
    ClampTop;
    if FTop <> old then begin FDropIdx := GapAt(FMouseY); DiscardBitmap; end;
  end;
end;

procedure TSlideSorter.DoDbl(Sender: TObject);
var
  p: TPoint;
  i: Integer;
begin
  if FEd = nil then Exit;
  p := ScreenToClient(Mouse.CursorPos);
  i := IndexAt(p.Y);
  { on the band of a section: rename it }
  if (i >= 0) and (FEd.Deck.Slides[i].Section <> '') and (p.Y < SlideY(i) - S_(2)) then
    if Assigned(FOnSection) then FOnSection(Self);
end;

function TSlideSorter.CellH: Integer;
begin
  Result := ThumbH + S_(22);
end;

procedure TSlideSorter.ClampTop;
var
  mx: Integer;
begin
  if FEd = nil then begin FTop := 0; Exit; end;
  mx := Max(0, TotalH - Height);
  FTop := Max(0, Min(FTop, mx));
end;

function TSlideSorter.IndexAt(Y: Integer): Integer;
var
  k: Integer;
begin
  Result := -1;
  if FEd = nil then Exit;
  { the band of a section counts for the slide under it }
  for k := 0 to FEd.Deck.SlideCount - 1 do
    if (Y >= SlideY(k) - IfThen(FEd.Deck.Slides[k].Section <> '', SecH, 0)) and (Y < SlideY(k) + CellH) then Exit(k);
end;

procedure TSlideSorter.ScrollToCurrent;
var
  t: Integer;
begin
  if FEd = nil then Exit;
  t := SlideY(FEd.SlideIndex) + FTop - IfThen(FEd.CurrentSlide.Section <> '', SecH, 0);
  if t < FTop then FTop := t
  else if t + CellH > FTop + Height then FTop := t + CellH - Height;
  ClampTop;
  DiscardBitmap;
end;

procedure TSlideSorter.DoRedraw(Sender: TObject; B: TBGRABitmap);
var
  i, y, tw, th, sx: Integer;
  bm: TBGRABitmap;
  c: TRect;
begin
  B.Fill(Pix(Theme.Panel));
  if FEd = nil then Exit;
  while FCache.Count < FEd.Deck.SlideCount do FCache.Add(nil);
  while FCache.Count > FEd.Deck.SlideCount do begin TObject(FCache[FCache.Count - 1]).Free; FCache.Delete(FCache.Count - 1); end;
  tw := ThumbW;
  th := ThumbH;
  sx := S_(32);
  for i := 0 to FEd.Deck.SlideCount - 1 do
  begin
    y := SlideY(i);
    if (y + CellH < 0) or (y - SecH > Height) then Continue;
    if FEd.Deck.Slides[i].Section <> '' then
    begin
      B.FillRect(S_(3), y - SecH + S_(2), Width - S_(3), y - S_(4), PixA(Theme.Accent, 28), dmDrawWithTransparency);
      B.FontName := Theme.SansName;
      B.FontHeight := S_(13);
      B.FontStyle := [];
      B.TextOut(S_(8), y - SecH + S_(4), FEd.Deck.Slides[i].Section, Pix(Theme.Accent));
    end;
    if i = FEd.SlideIndex then
      B.FillRect(0, y - S_(3), Width, y + th + S_(19), PixA(Theme.Accent, 40), dmDrawWithTransparency);
    B.FontName := Theme.SansName;
    B.FontHeight := S_(13);
    B.FontStyle := [];
    B.TextOut(S_(6), y, IntToStr(i + 1), Pix(Theme.Muted));
    if FCache[i] = nil then
    begin
      bm := TBGRABitmap.Create(tw, th, BGRAWhite);
      DrawSlide(bm, FEd.Deck, FEd.Deck.Slides[i], 0, 0, tw / FEd.Deck.Width);
      FCache[i] := bm;
    end;
    bm := TBGRABitmap(FCache[i]);
    B.PutImage(sx, y, bm, dmSet);
    if FEd.Deck.Slides[i].Hidden then
    begin
      B.FillRect(sx, y, sx + tw, y + th, PixA(Theme.Panel, 150), dmDrawWithTransparency);
      B.DrawLineAntialias(sx + tw - S_(22), y + S_(6), sx + tw - S_(6), y + S_(22), Pix(Theme.Muted), 1.5);
    end;
    c := Rect(sx - 1, y - 1, sx + tw + 1, y + th + 1);
    if i = FEd.SlideIndex then B.RectangleAntialias(c.Left, c.Top, c.Right, c.Bottom, Pix(Theme.Accent), 2)
    else B.Rectangle(c.Left, c.Top, c.Right, c.Bottom, Pix(Theme.Line), dmSet);
  end;
  if FDragging and (FDownIdx >= 0) and (FDownIdx < FCache.Count) then
  begin
    { the slide under the pointer, a little see-through }
    if FCache[FDownIdx] <> nil then
      B.PutImage(sx, FMouseY - th div 2, TBGRABitmap(FCache[FDownIdx]), dmDrawWithTransparency, 150);
    B.RectangleAntialias(sx - 1, FMouseY - th div 2 - 1, sx + tw + 1, FMouseY - th div 2 + th + 1, Pix(Theme.Accent), 1.5);
    { and the line where it would land (not shown where it would stay) }
    if (FDropIdx >= 0) and (FDropIdx <> FDownIdx) and (FDropIdx <> FDownIdx + 1) then
    begin
      if FDropIdx < FEd.Deck.SlideCount then
        y := SlideY(FDropIdx) - IfThen(FEd.Deck.Slides[FDropIdx].Section <> '', SecH, 0) - S_(5)
      else y := SlideY(FEd.Deck.SlideCount - 1) + CellH - S_(5);
      B.FillRect(S_(4), y - 1, Width - S_(4), y + 2, Pix(Theme.Accent), dmSet);
    end;
  end;
end;

procedure TSlideSorter.DoDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  i: Integer;
begin
  if (FEd = nil) or not (Button in [mbLeft, mbRight]) then Exit;
  if CanFocus then SetFocus;
  if GetParentForm(Self) <> nil then GetParentForm(Self).ActiveControl := Self;                    { Ctrl+X, C and V are for slides while the strip has the focus }
  i := IndexAt(Y);
  if i < 0 then Exit;
  if Button = mbRight then
  begin
    { select it, then ask for the menu }
    FDownIdx := -1;
    if i <> FEd.SlideIndex then
    begin
      FEd.SlideIndex := i;
      if Assigned(FOnSelect) then FOnSelect(Self);
    end;
    DiscardBitmap;
    if Assigned(FOnContext) then FOnContext(Self);
    Exit;
  end;
  FDownIdx := i;
  FDownY := Y;
  FDragging := False;
  if i <> FEd.SlideIndex then
  begin
    FEd.SlideIndex := i;
    if Assigned(FOnSelect) then FOnSelect(Self);
  end;
  DiscardBitmap;
end;

procedure TSlideSorter.DoMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
var
  i: Integer;
begin
  if (FDownIdx < 0) or not (ssLeft in Shift) then Exit;
  if not FDragging and (Abs(Y - FDownY) > S_(6)) then
  begin
    FDragging := True;
    FScrollTimer.Enabled := True;
    Cursor := crDrag;
  end;
  if FDragging then
  begin
    FMouseY := Y;
    FDropIdx := GapAt(Y);
    DiscardBitmap;
  end;
end;

procedure TSlideSorter.DoUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  was: Boolean;
  tgt: Integer;
begin
  was := FDragging;
  tgt := FDropIdx;
  if tgt > FDownIdx then Dec(tgt);           { the gap is counted with the slide still in place }
  FDragging := False;
  FDropIdx := -1;
  FScrollTimer.Enabled := False;
  Cursor := crDefault;
  if was and (FDownIdx >= 0) and (tgt >= 0) and (tgt <> FDownIdx) then
  begin
    FEd.SlideIndex := FDownIdx;
    FEd.MoveSlideTo(tgt);
    ClearCache;
    if Assigned(FOnMoved) then FOnMoved(Self);
  end;
  FDownIdx := -1;
  DiscardBitmap;
end;

procedure TSlideSorter.DoWheel(Sender: TObject; Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
begin
  Dec(FTop, WheelDelta div 2);
  ClampTop;
  DiscardBitmap;
  Handled := True;
end;

end.
