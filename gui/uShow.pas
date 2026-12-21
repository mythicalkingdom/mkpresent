unit uShow;
{$mode objfpc}{$H+}
{ The slide show: a full-screen window for the audience and, if wanted, a presenter view (this slide, the next, the notes,
  the time). Keys as in PowerPoint and Impress: space, Enter, arrows, Page keys move; B and W blank the screen; a number
  and Enter go to that slide; Home and End; Esc ends. A slide arrives with its own transition and the show goes on by
  itself after its auto-advance time. Hidden slides are skipped. }

interface

uses Classes, SysUtils, Math, Forms, Controls, Graphics, Dialogs, ExtCtrls, LCLType, BGRABitmap, BGRABitmapTypes, BGRAVirtualScreen,
  Types, Process, LCLIntf,{$IFDEF LCLGTK2} Gtk2, Gdk2, Gdk2x,{$ENDIF} uSlide, uSlideDraw, uTransFx, uMedia, uRotate, uAnim;

{ Start: the slide to begin with; Presenter: also open the presenter view }
procedure RunSlideShow(Owner: TComponent; Deck: TDeck; Start: Integer; Presenter: Boolean; OnlySlide: Boolean = False);

{ Rehearse: the show without automatic advance; the time spent on each slide is offered at the end as its timing. True when the deck was changed. }
function RehearseTimings(Owner: TComponent; Deck: TDeck; Presenter: Boolean): Boolean;

implementation

type
  TShow = class;

  TShowForm = class(TForm)
  public
    Ctl: TShow;
    VS: TBGRAVirtualScreen;
    IsPresenter: Boolean;
    procedure Redraw(Sender: TObject; B: TBGRABitmap);
    procedure KeyDownH(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure KeyPressH(Sender: TObject; var Key: Char);
    procedure MouseDownH(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure MouseMoveH(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure MouseLeaveH(Sender: TObject);
    procedure ResizeH(Sender: TObject);
    procedure ShowH(Sender: TObject);
  end;

  TShow = class
  public
    Deck: TDeck;
    Vis: array of Integer;       { the slides that are shown (not hidden), by number in the deck }
    Pos: Integer;                { index in Vis; Length(Vis) = the end screen }
    Mode: Integer;               { 0 slide, 1 black, 2 white }
    NumBuf: string;
    Aud, Pres: TShowForm;
    Player: TProcess;            { the player of the video or sound that plays now, nil = none }
    MediaForm: TForm;            { a window without frame over the place of a video: the player draws into it (a panel would share the window of the show) }
    OnlySlide: Boolean;          { a preview of the animation of one slide: the show ends after it }
    MediaFile: string;
    Timer: TTimer;
    { audience pictures }
    CurBmp, FromBmp, Frame: TBGRABitmap;
    Animating: Boolean;
    AnimKind: TTransKind;
    AnimDir: TTransDir;
    AnimT0: QWord;
    AnimMs: Integer;
    { the animation of the slide that is shown: groups of effects, one group for each click }
    AnimItems: TAnimItems;
    AnimGroups: Integer;
    AnimDone: Integer;           { the groups before this one are shown }
    AnimRun: Boolean;            { the group AnimDone is playing }
    AnimGT0: QWord;              { when it started, 0 = waiting for the transition to end }
    ItemDone: array of Boolean;  { the effects that wait for a click on an object: have they played }
    TrigUid: Integer;            { the object whose click started the effects that play now, 0 = a step of the slide }
    AnimFirst: Integer;          { the first group that has an effect in the order of the slide }
    AudCopy: TBGRABitmap;        { the last picture of the audience screen: the presenter view shows it small }
    AudGen, PresGen: Integer;    { changes when the audience picture does }
    Scratch: TBGRABitmap;        { a text that comes by word or letter is drawn again for each picture }
    RunIdx: array of Integer;    { the effects of the group that plays, by place in the slide }
    Segs, Layers: array of TBGRABitmap;   { what is still around the effects, and the objects that come in }
    Boxes: array of TRect;
    SegW, SegH: Integer;
    Deadline: QWord;             { when the show goes on by itself, 0 = never }
    Started: QWord;
    Rehearse: Boolean;           { recording the time on each slide }
    RehMs: array of Int64;       { by place in Vis: the last visit, -1 = not visited }
    SlideT0: QWord;
    NextBmp: TBGRABitmap;        { presenter view caches }
    CurSmall: TBGRABitmap;
    CacheKey: string;
    LastSec: QWord;
    LaserOn: Boolean;            { the pointer is a red dot (key L), clicks do not go on }
    LaserIn: Boolean;            { the pointer is over a slide picture }
    LaserX, LaserY: Double;      { where it is on the slide, 0 .. 1 }
    PresPic: TRect;              { where the presenter view draws the current slide }
    destructor Destroy; override;
    procedure LaserAt(Fx, Fy: Double; Inside: Boolean);
    procedure LaserDraw(B: TBGRABitmap; const R: TRect);
    function SlideBox(W, H: Integer): TRect;
    procedure AnimSetup(Fully: Boolean);
    function AnimGateFn(O: TSlideObject; out Lo, Hi: Integer): Boolean;
    function AnimOffsetFn(O: TSlideObject; out Fx, Fy: Double): Boolean;
    function IsDone(I: Integer): Boolean;
    function ItemCovers(I: Integer; O: TSlideObject): Boolean;
    function NextClickText: string;
    function TriggerAt(X, Y, W, H: Integer): Integer;
    function TriggerStart(Uid: Integer): Boolean;
    procedure AnimFreeRun;
    procedure AnimBuildRun(W, H: Integer);
    procedure AnimFinish;
    function AnimStep: Boolean;               { a click: plays or completes a step; False when the slide has no more }
    procedure Tick(Sender: TObject);
    procedure NextSlide;
    function RenderSlide(Idx, W, H: Integer): TBGRABitmap;
    procedure Invalidate;
    procedure ResetCaches;
    procedure GoTo_(NewPos: Integer; Animate: Boolean);
    procedure GoToSlideNumber(N: Integer);   { N: 0-based number in the deck; the next shown slide at or after it }
    procedure Next;
    procedure Prev;
    procedure Quit;
    procedure KeyDown(var Key: Word);
    procedure KeyChar(C: Char);
    procedure Click(Right: Boolean);
    { a click at X, Y of a W x H screen: plays the video or sound under it, else goes on }
    procedure ClickAt(X, Y, W, H: Integer; Right: Boolean);
    procedure PlayMedia(O: TSlideObject; const ScreenR: TRect);
    procedure StopMedia;
    function ShowMediaForm(const ScreenR: TRect): TForm;
    function SlideAt(P: Integer): TSlide;
    procedure RehearseLeave;
    procedure ArmAdvance;
    procedure DrawAudience(B: TBGRABitmap);
    procedure DrawAnimFrame(B: TBGRABitmap; W, H: Integer);
    procedure DrawPresenter(B: TBGRABitmap);
  end;

destructor TShow.Destroy;
begin
  AnimGate := nil;
  AnimOffset := nil;
  AnimFreeRun;
  StopMedia;
  CurBmp.Free;
  FromBmp.Free;
  Frame.Free;
  NextBmp.Free;
  CurSmall.Free;
  FreeAndNil(AudCopy);
  inherited Destroy;
end;

function TShow.SlideAt(P: Integer): TSlide;
begin
  if (P >= 0) and (P < Length(Vis)) then Result := Deck.Slides[Vis[P]] else Result := nil;
end;

{ the slide in a bitmap of W x H, centred on black, as large as fits }
function TShow.RenderSlide(Idx, W, H: Integer): TBGRABitmap;
var
  sc: Double;
  ox, oy: Integer;
begin
  Result := TBGRABitmap.Create(Max(W, 1), Max(H, 1), BGRABlack);
  if (Idx < 0) or (Idx >= Deck.SlideCount) then Exit;
  sc := Min(W / Deck.Width, H / Deck.Height);
  ox := (W - Round(Deck.Width * sc)) div 2;
  oy := (H - Round(Deck.Height * sc)) div 2;
  DrawSlide(Result, Deck, Deck.Slides[Idx], ox, oy, sc);
end;

procedure TShow.ResetCaches;
begin
  FreeAndNil(CurBmp);
  FreeAndNil(FromBmp);
  FreeAndNil(Frame);
  FreeAndNil(NextBmp);
  FreeAndNil(CurSmall);
  CacheKey := '';
  Animating := False;
end;

procedure TShow.Invalidate;
begin
  if Aud <> nil then Aud.VS.DiscardBitmap;
  if Pres <> nil then Pres.VS.DiscardBitmap;
end;

{ the red dot: a glow round a bright core, in the box R of the slide picture }
procedure TShow.LaserDraw(B: TBGRABitmap; const R: TRect);
var
  x, y, rad: Double;
begin
  if (not LaserOn) or (not LaserIn) then Exit;
  x := R.Left + LaserX * (R.Right - R.Left);
  y := R.Top + LaserY * (R.Bottom - R.Top);
  rad := Max(4.0, (R.Right - R.Left) / 150);
  B.FillEllipseAntialias(x, y, rad * 3.2, rad * 3.2, BGRA(255, 0, 0, 40));
  B.FillEllipseAntialias(x, y, rad * 2, rad * 2, BGRA(255, 0, 0, 90));
  B.FillEllipseAntialias(x, y, rad, rad, BGRA(255, 30, 30, 255));
  B.FillEllipseAntialias(x, y, rad * 0.45, rad * 0.45, BGRA(255, 190, 190, 255));
end;

{ where the slide is in a W x H screen (it keeps its shape) }
function TShow.SlideBox(W, H: Integer): TRect;
var
  sc: Double;
  sw, sh: Integer;
begin
  sc := Min(W / Deck.Width, H / Deck.Height);
  sw := Round(Deck.Width * sc);
  sh := Round(Deck.Height * sc);
  Result := Rect((W - sw) div 2, (H - sh) div 2, (W - sw) div 2 + sw, (H - sh) div 2 + sh);
end;

procedure TShow.LaserAt(Fx, Fy: Double; Inside: Boolean);
begin
  if not LaserOn then Exit;
  LaserIn := Inside;
  LaserX := Max(0, Min(1, Fx));
  LaserY := Max(0, Min(1, Fy));
  Invalidate;
end;

procedure TShow.RehearseLeave;
begin
  if Rehearse and (Pos >= 0) and (Pos < Length(Vis)) then RehMs[Pos] := Int64(GetTickCount64 - SlideT0);
  SlideT0 := GetTickCount64;
end;

procedure TShow.ArmAdvance;
var
  s: TSlide;
begin
  Deadline := 0;
  if Rehearse then Exit;
  s := SlideAt(Pos);
  if (s <> nil) and (s.AdvanceSecs > 0) then Deadline := GetTickCount64 + QWord(s.AdvanceSecs) * 1000;
end;

procedure TShow.GoToSlideNumber(N: Integer);
var
  i: Integer;
begin
  for i := 0 to High(Vis) do
    if Vis[i] >= N then begin GoTo_(i, True); Break; end;
end;

procedure TShow.GoTo_(NewPos: Integer; Animate: Boolean);
var
  s: TSlide;
  w, h, oldPos: Integer;
begin
  NewPos := Max(0, Min(NewPos, Length(Vis)));
  if NewPos = Pos then Exit;
  StopMedia;
  RehearseLeave;
  oldPos := Pos;
  w := Aud.VS.Width;
  h := Aud.VS.Height;
  if (CurBmp = nil) or (CurBmp.Width <> w) or (CurBmp.Height <> h) then
  begin
    FreeAndNil(CurBmp);
    if Pos < Length(Vis) then CurBmp := RenderSlide(Vis[Pos], w, h) else CurBmp := TBGRABitmap.Create(w, h, BGRABlack);
  end;
  FreeAndNil(FromBmp);
  FromBmp := CurBmp;
  CurBmp := nil;
  Pos := NewPos;
  AnimSetup(NewPos < oldPos);
  if Pos < Length(Vis) then CurBmp := RenderSlide(Vis[Pos], w, h) else CurBmp := TBGRABitmap.Create(w, h, BGRABlack);
  FreeAndNil(NextBmp);
  FreeAndNil(CurSmall);
  Mode := 0;
  s := SlideAt(Pos);
  Animating := Animate and (s <> nil) and (s.TransKind <> tkNone) and (Mode = 0);
  if Animating then
  begin
    AnimKind := s.TransKind;
    AnimDir := s.TransDir;
    AnimMs := TransitionMs(s.TransSpeed);
    AnimT0 := GetTickCount64;
  end
  else ArmAdvance;
  Invalidate;
end;

procedure TShow.NextSlide;
begin
  if (Pos >= Length(Vis)) or (OnlySlide and (Pos >= Length(Vis) - 1)) then Quit else GoTo_(Pos + 1, True);
end;

procedure TShow.Next;
begin
  if Animating then begin Animating := False; ArmAdvance; Invalidate; Exit; end;
  if (Pos < Length(Vis)) and AnimStep then begin Invalidate; Exit; end;
  NextSlide;
end;

procedure TShow.Prev;
var
  floor: Integer;
begin
  Animating := False;
  if (Length(AnimItems) > 0) and (Pos < Length(Vis)) then
  begin
    floor := 1;
    if AnimFirst = 0 then floor := 0;
    if AnimRun and (TrigUid <> 0) then begin AnimFinish; Invalidate; Exit; end;
    if AnimRun then begin AnimFinish; Dec(AnimDone); FreeAndNil(CurBmp); Invalidate; Exit; end;
    if AnimDone > floor then
    begin
      Dec(AnimDone);
      AnimFreeRun;
      FreeAndNil(CurBmp);
      Invalidate;
      Exit;
    end;
  end;
  if Pos > 0 then GoTo_(Pos - 1, False);
end;

{ ---------------------------------------------------------------------------------------------- animation }
procedure TShow.AnimSetup(Fully: Boolean);
var
  s: TSlide;
  i: Integer;
  hasMain: Boolean;
begin
  AnimFreeRun;
  AnimItems := nil;
  AnimGroups := 0;
  AnimDone := 0;
  AnimRun := False;
  AnimGT0 := 0;
  TrigUid := 0;
  ItemDone := nil;
  AnimFirst := 1;
  AnimGate := nil;
  AnimOffset := nil;
  s := SlideAt(Pos);
  if s = nil then Exit;
  AnimItems := BuildTimeline(s, AnimGroups);
  if Length(AnimItems) = 0 then Exit;
  AnimGate := @AnimGateFn;
  AnimOffset := @AnimOffsetFn;
  SetLength(ItemDone, Length(AnimItems));
  for i := 0 to High(AnimItems) do
  begin
    ItemDone[i] := Fully;
    if AnimItems[i].Trig = 0 then
      if (AnimFirst = 1) and (AnimItems[i].Group = 0) then AnimFirst := 0;
  end;
  hasMain := False;
  for i := 0 to High(AnimItems) do if AnimItems[i].Trig = 0 then hasMain := True;
  if not hasMain then AnimFirst := 1;
  if Fully or not hasMain then AnimDone := AnimGroups
  else if AnimFirst > 0 then AnimDone := 1       { nothing comes by itself: the first click starts the first step }
  else AnimRun := True;
end;

{ is the object drawn yet, and how many of its paragraphs }
function TShow.IsDone(I: Integer): Boolean;
begin
  if AnimItems[I].Trig <> 0 then Result := (I <= High(ItemDone)) and ItemDone[I]
  else Result := AnimItems[I].Group < AnimDone;
end;

{ does effect I act on the object (itself, or as a member of the group the effect is about) }
function TShow.ItemCovers(I: Integer; O: TSlideObject): Boolean;
begin
  Result := (AnimItems[I].Obj = O) or ((AnimItems[I].Grp <> 0) and ObjInGroup(O, AnimItems[I].Grp));
end;

function TShow.AnimGateFn(O: TSlideObject; out Lo, Hi: Integer): Boolean;
var
  i: Integer;
  has, hasIn, visible: Boolean;
  h: Integer;
begin
  Lo := 0;
  Hi := MaxInt;
  has := False;
  hasIn := False;
  for i := 0 to High(AnimItems) do
    if ItemCovers(i, O) then
    begin
      has := True;
      if AnimItems[i].Cls = acEntrance then hasIn := True;
    end;
  if not has then Exit(True);
  { an object that comes in is not there before; the effects that are over then bring it and take it away in their order }
  visible := not hasIn;
  if visible then h := MaxInt else h := -2;
  for i := 0 to High(AnimItems) do
    if ItemCovers(i, O) and IsDone(i) then
      case AnimItems[i].Cls of
        acEntrance:
          begin
            visible := True;
            if AnimItems[i].Para < 0 then h := MaxInt else if AnimItems[i].Para > h then h := AnimItems[i].Para;
          end;
        acExit: visible := False;
      end;
  Hi := h;
  Result := visible and (h <> -2);
end;

{ where an object is after the motion paths that are over }
function TShow.AnimOffsetFn(O: TSlideObject; out Fx, Fy: Double): Boolean;
var
  i: Integer;
  x, y: Double;
begin
  Fx := 0;
  Fy := 0;
  Result := False;
  for i := 0 to High(AnimItems) do
    if ItemCovers(i, O) and (AnimItems[i].Cls = acPath) and IsDone(i) then
    begin
      PathPoint(AnimItems[i].Path, 1, x, y);
      Fx := Fx + x;
      Fy := Fy + y;
      Result := True;
    end;
end;

{ the object under a point of the screen that starts effects when it is clicked, as its Uid; 0 when there is none }
function TShow.TriggerAt(X, Y, W, H: Integer): Integer;
var
  sc: Double;
  sx, sy, i, k: Integer;
  rx, ry: Double;
  sl: TSlide;
  o: TSlideObject;
  r: TRect100;
  pend: Boolean;
begin
  Result := 0;
  if (Pos >= Length(Vis)) or (W <= 0) or (H <= 0) or AnimRun or Animating then Exit;
  sl := Deck.Slides[Vis[Pos]];
  sc := Min(W / Deck.Width, H / Deck.Height);
  sx := Round((X - (W - Deck.Width * sc) / 2) / sc);
  sy := Round((Y - (H - Deck.Height * sc) / 2) / sc);
  for i := sl.Objects.Count - 1 downto 0 do
  begin
    o := TSlideObject(sl.Objects[i]);
    if o.Uid = 0 then Continue;
    pend := False;
    for k := 0 to High(AnimItems) do if (AnimItems[k].Trig = o.Uid) and not IsDone(k) then pend := True;
    if not pend then Continue;
    r := Deck.RectOf(sl, o);
    rx := sx;
    ry := sy;
    if (o.Rotation <> 0) and Rotatable(o) then RotatePoint(r.X + r.W / 2, r.Y + r.H / 2, -o.Rotation, sx, sy, rx, ry);
    if (rx >= r.X) and (rx <= r.X + r.W) and (ry >= r.Y) and (ry <= r.Y + r.H) then Exit(o.Uid);
  end;
end;

function TShow.TriggerStart(Uid: Integer): Boolean;
begin
  Result := False;
  if (Uid = 0) or AnimRun or Animating then Exit;
  TrigUid := Uid;
  AnimRun := True;
  AnimGT0 := GetTickCount64;
  AnimFreeRun;
  Result := True;
end;

procedure TShow.AnimFreeRun;
var
  i: Integer;
begin
  for i := 0 to High(Segs) do Segs[i].Free;
  for i := 0 to High(Layers) do Layers[i].Free;
  FreeAndNil(Scratch);
  Segs := nil;
  Layers := nil;
  Boxes := nil;
  RunIdx := nil;
end;

procedure TShow.AnimBuildRun(W, H: Integer);
var
  s: TSlide;
  i, j, k, n, t: Integer;
  z, zl: array of Integer;
  sc: Double;
  ox, oy: Integer;
  lo, hi: Integer;
  fx, fy: Double;
  gm: TIntArray;
  m: Integer;
  ob: TSlideObject;
  bx: TRect;
begin
  AnimFreeRun;
  SegW := W;
  SegH := H;
  s := SlideAt(Pos);
  if s = nil then Exit;
  n := 0;
  for i := 0 to High(AnimItems) do
    if (AnimItems[i].Trig = TrigUid) and ((TrigUid <> 0) or (AnimItems[i].Group = AnimDone)) then
    begin
      SetLength(RunIdx, n + 1);
      SetLength(z, n + 1);
      SetLength(zl, n + 1);
      RunIdx[n] := i;
      z[n] := s.Objects.IndexOf(AnimItems[i].Obj);
      zl[n] := z[n];
      if AnimItems[i].Grp <> 0 then
      begin
        { a group: from its first object to its last (they lie together) }
        gm := GroupMemberIdx(s, AnimItems[i].Grp);
        if Length(gm) > 0 then begin z[n] := gm[0]; zl[n] := gm[High(gm)]; end;
      end;
      Inc(n);
    end;
  { by place in the slide }
  for i := 1 to n - 1 do
  begin
    j := i;
    while (j > 0) and (z[j - 1] > z[j]) do
    begin
      t := z[j]; z[j] := z[j - 1]; z[j - 1] := t;
      t := zl[j]; zl[j] := zl[j - 1]; zl[j - 1] := t;
      t := RunIdx[j]; RunIdx[j] := RunIdx[j - 1]; RunIdx[j - 1] := t;
      Dec(j);
    end;
  end;
  sc := Min(W / Deck.Width, H / Deck.Height);
  ox := (W - Round(Deck.Width * sc)) div 2;
  oy := (H - Round(Deck.Height * sc)) div 2;
  SetLength(Segs, n + 1);
  SetLength(Layers, n);
  SetLength(Boxes, n);
  for k := 0 to n do
  begin
    if k = 0 then Segs[k] := TBGRABitmap.Create(W, H, BGRABlack) else Segs[k] := TBGRABitmap.Create(W, H, BGRAPixelTransparent);
    if k = 0 then DrawSlideRange(Segs[k], Deck, s, ox, oy, sc, 0, IfThen(n > 0, z[0] - 1, MaxInt), True)
    else DrawSlideRange(Segs[k], Deck, s, ox, oy, sc, zl[k - 1] + 1, IfThen(k < n, z[k] - 1, MaxInt), False);
    { the paragraphs of a text that came on earlier clicks }
    if (k < n) and (AnimItems[RunIdx[k]].Para > 0) then
      DrawObjectAlone(Segs[k], Deck, s, AnimItems[RunIdx[k]].Obj, ox, oy, sc, 0, AnimItems[RunIdx[k]].Para - 1);
  end;
  for k := 0 to n - 1 do
  begin
    Layers[k] := TBGRABitmap.Create(W, H, BGRAPixelTransparent);
    { the objects the effect is about: one, or the members of a group }
    SetLength(gm, 0);
    if (AnimItems[RunIdx[k]].Grp <> 0) then gm := GroupMemberIdx(s, AnimItems[RunIdx[k]].Grp);
    if Length(gm) = 0 then begin SetLength(gm, 1); gm[0] := s.Objects.IndexOf(AnimItems[RunIdx[k]].Obj); end;
    Boxes[k] := Rect(MaxInt, MaxInt, -MaxInt, -MaxInt);
    for m := 0 to High(gm) do
    begin
      ob := TSlideObject(s.Objects[gm[m]]);
      lo := 0; hi := MaxInt;
      if AnimItems[RunIdx[k]].Cls = acEntrance then
      begin
        if AnimItems[RunIdx[k]].Para >= 0 then begin lo := AnimItems[RunIdx[k]].Para; hi := lo; end;
        DrawObjectAlone(Layers[k], Deck, s, ob, ox, oy, sc, lo, hi);
      end
      else if AnimGateFn(ob, lo, hi) then       { it leaves, or does something, as it is now }
        DrawObjectAlone(Layers[k], Deck, s, ob, ox, oy, sc, lo, hi);
      bx := ObjectPixelBox(Deck, s, ob, ox, oy, sc);
      if AnimOffsetFn(ob, fx, fy) then OffsetRect(bx, Round(fx * Deck.Width * sc), Round(fy * Deck.Height * sc));
      if bx.Left < Boxes[k].Left then Boxes[k].Left := bx.Left;
      if bx.Top < Boxes[k].Top then Boxes[k].Top := bx.Top;
      if bx.Right > Boxes[k].Right then Boxes[k].Right := bx.Right;
      if bx.Bottom > Boxes[k].Bottom then Boxes[k].Bottom := bx.Bottom;
    end;
  end;
end;

procedure TShow.AnimFinish;
var
  i: Integer;
begin
  AnimRun := False;
  AnimGT0 := 0;
  if TrigUid <> 0 then
  begin
    for i := 0 to High(AnimItems) do if AnimItems[i].Trig = TrigUid then ItemDone[i] := True;
    TrigUid := 0;
  end
  else Inc(AnimDone);
  AnimFreeRun;
  FreeAndNil(CurBmp);
end;

function TShow.AnimStep: Boolean;
begin
  Result := False;
  if Length(AnimItems) = 0 then Exit;
  if AnimRun then begin AnimFinish; Exit(True); end;
  if AnimDone >= AnimGroups then Exit;
  AnimRun := True;
  AnimGT0 := GetTickCount64;
  AnimFreeRun;
  Result := True;
end;

procedure TShow.Quit;
begin
  RehearseLeave;
  StopMedia;
  Timer.Enabled := False;
  if Pres <> nil then Pres.Close;
  Aud.Close;
end;

procedure TShow.Tick(Sender: TObject);
begin
  if (Player <> nil) and not Player.Running then StopMedia;
  if (Pres <> nil) and (not Pres.Visible) and (Aud.Visible) then begin Pres.Show; Pres.BringToFront; end;
  if (Pres <> nil) and (PresGen <> AudGen) then Pres.VS.DiscardBitmap;
  if AnimRun and (not Animating) then
  begin
    if AnimGT0 = 0 then AnimGT0 := GetTickCount64;
    if GetTickCount64 - AnimGT0 >= QWord(RunEndMs(AnimItems, AnimDone, TrigUid)) then AnimFinish;
    Invalidate;
  end;
  if Animating then
  begin
    if GetTickCount64 - AnimT0 >= QWord(AnimMs) then begin Animating := False; ArmAdvance; end;
    Invalidate;
  end
  else if (Deadline > 0) and (GetTickCount64 >= Deadline) then
  begin
    Deadline := 0;
    if Pos < Length(Vis) then NextSlide;
  end;
  if (Pres <> nil) and (not Animating) and (GetTickCount64 div 1000 <> LastSec) then       { the clock }
  begin
    LastSec := GetTickCount64 div 1000;
    Pres.VS.DiscardBitmap;
  end;
end;

procedure TShow.KeyDown(var Key: Word);
var
  n, i: Integer;
begin
  case Key of
    VK_ESCAPE: Quit;
    VK_SPACE, VK_RIGHT, VK_DOWN, VK_NEXT: begin NumBuf := ''; Next; end;
    VK_LEFT, VK_UP, VK_PRIOR: begin NumBuf := ''; Prev; end;
    VK_BACK:
      if NumBuf <> '' then SetLength(NumBuf, Length(NumBuf) - 1) else Prev;
    VK_HOME: begin NumBuf := ''; GoTo_(0, False); end;
    VK_END: begin NumBuf := ''; GoTo_(Max(0, Length(Vis) - 1), False); end;
    VK_RETURN:
      if NumBuf = '' then Next
      else
      begin
        n := StrToIntDef(NumBuf, 0) - 1;
        NumBuf := '';
        for i := 0 to High(Vis) do
          if Vis[i] >= n then begin GoTo_(i, False); Break; end;
      end;
  else Exit;
  end;
  Key := 0;
  Invalidate;
end;

procedure TShow.KeyChar(C: Char);
begin
  case UpCase(C) of
    '0'..'9': if Length(NumBuf) < 4 then NumBuf := NumBuf + C;
    'B': if Mode = 1 then Mode := 0 else Mode := 1;
    'W': if Mode = 2 then Mode := 0 else Mode := 2;
    'N': Next;
    'P': Prev;
    'Q': Quit;
    'L': begin LaserOn := not LaserOn; LaserIn := False; end;
  else Exit;
  end;
  Invalidate;
end;

procedure TShow.Click(Right: Boolean);
begin
  if Right then Prev else Next;
end;

procedure TShow.ClickAt(X, Y, W, H: Integer; Right: Boolean);
var
  tu: Integer;
  sc: Double;
  sx, sy, i, px, py: Integer;
  rx, ry: Double;
  sl: TSlide;
  o: TSlideObject;
  r: TRect100;
  url: string;
begin
  if not Right then
  begin
    tu := TriggerAt(X, Y, W, H);
    if (tu <> 0) and TriggerStart(tu) then begin Invalidate; Exit; end;
  end;
  if (not Right) and (Pos < Length(Vis)) and (W > 0) and (H > 0) then
  begin
    sl := Deck.Slides[Vis[Pos]];
    sc := Min(W / Deck.Width, H / Deck.Height);
    sx := Round((X - (W - Deck.Width * sc) / 2) / sc);
    sy := Round((Y - (H - Deck.Height * sc) / 2) / sc);
    for i := sl.Objects.Count - 1 downto 0 do
    begin
      o := TSlideObject(sl.Objects[i]);
      if not (o.Kind in [okMedia, okText]) then Continue;
      r := Deck.RectOf(sl, o);
      { a turned text box: the click is turned back to where it would be on the upright box }
      px := sx;
      py := sy;
      if (o.Rotation <> 0) and Rotatable(o) then
      begin
        RotatePoint(r.X + r.W / 2, r.Y + r.H / 2, -o.Rotation, sx, sy, rx, ry);
        px := Round(rx);
        py := Round(ry);
      end;
      if (px >= r.X) and (px <= r.X + r.W) and (py >= r.Y) and (py <= r.Y + r.H) then
      begin
        if o.Kind = okMedia then
        begin
          { the box of the media object on the screen, as the slide is drawn }
          PlayMedia(o, Rect(Round((W - Deck.Width * sc) / 2 + r.X * sc), Round((H - Deck.Height * sc) / 2 + r.Y * sc),
            Round((W - Deck.Width * sc) / 2 + (r.X + r.W) * sc), Round((H - Deck.Height * sc) / 2 + (r.Y + r.H) * sc)));
          Exit;
        end;
        { a click on a link opens it (web and mail addresses only) }
        url := LinkAtSlidePoint(Deck, sl, o, px, py);
        if (Copy(url, 1, 1) = '#') and (StrToIntDef(Copy(url, 2, MaxInt), 0) > 0) then
        begin
          GoToSlideNumber(StrToInt(Copy(url, 2, MaxInt)) - 1);
          Exit;
        end;
        if (Copy(LowerCase(url), 1, 7) = 'http://') or (Copy(LowerCase(url), 1, 8) = 'https://') or (Copy(LowerCase(url), 1, 7) = 'mailto:') then
        begin
          OpenURL(url);
          Exit;
        end;
      end;
    end;
  end;
  Click(Right);
end;

{ milliseconds as seconds for a player's command line }
function SecStr(Ms: Integer): string;
begin
  Result := FormatFloat('0.###', Ms / 1000, DefaultFormatSettings);
  Result := StringReplace(Result, ',', '.', []);
end;

{ the id of the native window of a control, which a player can draw into (--wid of mpv, --drawable-xid of vlc) }
function NativeWindowId(C: TWinControl): PtrUInt;
begin
  C.HandleNeeded;
  {$IFDEF LCLGTK2}
  Result := PtrUInt(GDK_WINDOW_XID(PGtkWidget(C.Handle)^.window));
  {$ELSE}
  Result := PtrUInt(C.Handle);
  {$ENDIF}
end;

{ the window over the place of the video, in screen coordinates; keys pressed in it go to the show }
function TShow.ShowMediaForm(const ScreenR: TRect): TForm;
var
  tl: TPoint;
begin
  if MediaForm = nil then
  begin
    MediaForm := TForm.CreateNew(Aud);
    MediaForm.BorderStyle := bsNone;
    MediaForm.FormStyle := fsSystemStayOnTop;
    MediaForm.ShowInTaskBar := stNever;
    MediaForm.Color := clBlack;
    MediaForm.KeyPreview := True;
    MediaForm.OnKeyDown := @Aud.KeyDownH;
    MediaForm.OnKeyPress := @Aud.KeyPressH;
  end;
  tl := Aud.ClientToScreen(ScreenR.TopLeft);
  MediaForm.SetBounds(tl.X, tl.Y, ScreenR.Right - ScreenR.Left, ScreenR.Bottom - ScreenR.Top);
  MediaForm.Show;
  Application.ProcessMessages;
  Result := MediaForm;
end;

procedure TShow.StopMedia;
begin
  if Player <> nil then
  begin
    if Player.Running then Player.Terminate(0);
    FreeAndNil(Player);
  end;
  if MediaForm <> nil then MediaForm.Hide;
  if MediaFile <> '' then
  begin
    DeleteFile(MediaFile);
    MediaFile := '';
  end;
end;

{ the file goes to a temporary place. A video plays inside the show window (mpv or vlc draw into a panel over the place of the
  video), a sound plays without a window. When neither player is installed, ffplay or the system's player shows it on its own;
  a click on a sound that plays stops it. }
procedure TShow.PlayMedia(O: TSlideObject; const ScreenR: TRect);
var
  fs: TFileStream;
  p: TProcess;
  exe: string;
  video, was: Boolean;
  id: string;
begin
  was := Player <> nil;
  StopMedia;
  if was then Exit;                     { the second click stops what plays }
  video := IsVideoMime(O.ImageMime);
  MediaFile := IncludeTrailingPathDelimiter(GetTempDir) + 'mkpresent-media-' + IntToStr(GetProcessID) + '.' + MediaExtOfMime(O.ImageMime);
  fs := TFileStream.Create(MediaFile, fmCreate);
  try
    if O.ImageData <> '' then fs.WriteBuffer(O.ImageData[1], Length(O.ImageData));
  finally
    fs.Free;
  end;
  p := TProcess.Create(nil);
  try
    p.Options := [poNoConsole];
    exe := ExeSearch('mpv', GetEnvironmentVariable('PATH'));
    if exe <> '' then
    begin
      p.Executable := exe;
      if video then
      begin
        id := IntToStr(NativeWindowId(ShowMediaForm(ScreenR)));
        p.Parameters.Add('--wid=' + id);
        p.Parameters.Add('--no-osc');
        p.Parameters.Add('--no-input-default-bindings');
        p.Parameters.Add('--no-input-cursor');
      end
      else p.Parameters.Add('--no-video');
      if O.MediaStart > 0 then p.Parameters.Add('--start=' + SecStr(O.MediaStart));
      if O.MediaEnd > 0 then p.Parameters.Add('--end=' + SecStr(O.MediaEnd));
      p.Parameters.Add('--really-quiet');
      p.Parameters.Add(MediaFile);
    end
    else
    begin
      exe := ExeSearch('vlc', GetEnvironmentVariable('PATH'));
      if exe <> '' then
      begin
        p.Executable := exe;
        p.Parameters.Add('-I'); p.Parameters.Add('dummy');
        p.Parameters.Add('--play-and-exit');
        if O.MediaStart > 0 then p.Parameters.Add('--start-time=' + SecStr(O.MediaStart));
        if O.MediaEnd > 0 then p.Parameters.Add('--stop-time=' + SecStr(O.MediaEnd));
        if video then
        begin
          id := IntToStr(NativeWindowId(ShowMediaForm(ScreenR)));
          {$IFDEF MSWINDOWS}
          p.Parameters.Add('--drawable-hwnd=' + id);
          {$ELSE}
          p.Parameters.Add('--drawable-xid=' + id);
          {$ENDIF}
          p.Parameters.Add('--no-video-title-show');
          p.Parameters.Add('--no-mouse-events');
          p.Parameters.Add('--no-keyboard-events');
        end
        else p.Parameters.Add('--no-video');
        p.Parameters.Add(MediaFile);
      end
      else
      begin
        { nothing that can draw into the window: a player of its own (it leaves the file behind: it is still read) }
        exe := ExeSearch('ffplay', GetEnvironmentVariable('PATH'));
        if exe <> '' then
        begin
          p.Executable := exe;
          p.Parameters.Add('-autoexit');
          if O.MediaStart > 0 then begin p.Parameters.Add('-ss'); p.Parameters.Add(SecStr(O.MediaStart)); end;
          if O.MediaEnd > 0 then begin p.Parameters.Add('-t'); p.Parameters.Add(SecStr(O.MediaEnd - O.MediaStart)); end;
        end
        else
        begin
          exe := ExeSearch('xdg-open', GetEnvironmentVariable('PATH'));
          p.Executable := exe;
        end;
        p.Parameters.Add(MediaFile);
        MediaFile := '';
      end;
    end;
    if p.Executable = '' then begin p.Free; StopMedia; Exit; end;
    try
      p.Execute;
      if MediaFile <> '' then Player := p else p.Free;
    except
      p.Free;
      StopMedia;
    end;
  except
    p.Free;
    StopMedia;
  end;
end;

procedure TShow.DrawAnimFrame(B: TBGRABitmap; W, H: Integer);
var
  k: Integer;
  el, p: Double;
  sc: Double;
  sr: TRect;
  it: TAnimItem;
  fx, fy, gap, tt: Double;
  un, lo, hi: Integer;
begin
  if (Length(Segs) = 0) or (SegW <> W) or (SegH <> H) then AnimBuildRun(W, H);
  if Length(Segs) = 0 then begin B.PutImage(0, 0, CurBmp, dmSet); Exit; end;
  sc := Min(W / Deck.Width, H / Deck.Height);
  sr := Rect((W - Round(Deck.Width * sc)) div 2, (H - Round(Deck.Height * sc)) div 2, 0, 0);
  sr.Right := sr.Left + Round(Deck.Width * sc);
  sr.Bottom := sr.Top + Round(Deck.Height * sc);
  el := GetTickCount64 - AnimGT0;
  B.PutImage(0, 0, Segs[0], dmSet);
  for k := 0 to High(Layers) do
  begin
    it := AnimItems[RunIdx[k]];
    if it.DurMs <= 0 then begin if el >= it.StartMs then p := 1 else p := 0; end
    else p := (el - it.StartMs) / it.DurMs;
    p := Max(0, Min(1, p));
    if (it.Split <> 0) and (it.Cls in [acEntrance, acExit]) then
    begin
      { a text by word or letter: drawn again with the words or letters that are there now }
      if Scratch = nil then Scratch := TBGRABitmap.Create(W, H, BGRAPixelTransparent)
      else Scratch.FillRect(0, 0, W, H, BGRAPixelTransparent, dmSet);
      gap := it.UnitMs * it.SplitPct / 100;
      tt := el - it.StartMs;
      if tt < 0 then un := 0
      else if (gap <= 0) or (tt >= it.DurMs) then un := it.Units
      else un := Min(it.Units, Trunc(tt / gap) + 1);
      if it.Para >= 0 then begin lo := it.Para; hi := it.Para; end else begin lo := 0; hi := MaxInt; end;
      if it.Cls = acEntrance then DrawObjectUnits(Scratch, Deck, SlideAt(Pos), it.Obj, sr.Left, sr.Top, sc, lo, hi, it.Split, 0, un)
      else DrawObjectUnits(Scratch, Deck, SlideAt(Pos), it.Obj, sr.Left, sr.Top, sc, lo, hi, it.Split, un, MaxInt);
      B.PutImage(0, 0, Scratch, dmDrawWithTransparency);
      B.PutImage(0, 0, Segs[k + 1], dmDrawWithTransparency);
      Continue;
    end;
    case it.Cls of
      acPath:
        begin
          PathPoint(it.Path, p, fx, fy);
          B.PutImage(Round(fx * Deck.Width * sc), Round(fy * Deck.Height * sc), Layers[k], dmDrawWithTransparency);
        end;
      acEntrance: ComposeEffect(B, Layers[k], it.Effect, it.Dir, p, Boxes[k], sr);
      acExit:
        if it.Effect = aeAppear then begin if p <= 0 then B.PutImage(0, 0, Layers[k], dmDrawWithTransparency); end
        else ComposeEffect(B, Layers[k], it.Effect, it.Dir, 1 - p, Boxes[k], sr);
      acEmphasis: ComposeEmphasis(B, Layers[k], it.Effect, p, Boxes[k]);
    end;
    B.PutImage(0, 0, Segs[k + 1], dmDrawWithTransparency);
  end;
end;

procedure TShow.DrawAudience(B: TBGRABitmap);
var
  w, h: Integer;
  t: Double;
begin
  w := B.Width;
  h := B.Height;
  if Mode = 1 then begin B.FillRect(0, 0, w, h, BGRABlack, dmSet); Exit; end;
  if Mode = 2 then begin B.FillRect(0, 0, w, h, BGRAWhite, dmSet); Exit; end;
  if (CurBmp = nil) or (CurBmp.Width <> w) or (CurBmp.Height <> h) then
  begin
    FreeAndNil(CurBmp);
    FreeAndNil(FromBmp);
    Animating := False;
    if Pos < Length(Vis) then CurBmp := RenderSlide(Vis[Pos], w, h) else CurBmp := TBGRABitmap.Create(w, h, BGRABlack);
  end;
  if Animating and (FromBmp <> nil) and (FromBmp.Width = w) and (FromBmp.Height = h) then
  begin
    t := (GetTickCount64 - AnimT0) / AnimMs;
    ComposeTransition(B, FromBmp, CurBmp, AnimKind, AnimDir, t);
  end
  else if AnimRun and (AnimGT0 > 0) and (Pos < Length(Vis)) then
    DrawAnimFrame(B, w, h)
  else B.PutImage(0, 0, CurBmp, dmSet);
  if Pos >= Length(Vis) then
  begin
    B.FontHeight := Max(14, h div 30);
    B.FontName := 'DejaVu Sans';
    B.TextOut(w div 2, h div 2, 'End of the slide show. Click to exit.', BGRA(150, 150, 150), taCenter);
  end
  else if Pres <> nil then
  begin
    { the presenter view shows what the audience sees, animation and all }
    FreeAndNil(AudCopy);
    AudCopy := B.Duplicate as TBGRABitmap;
    Inc(AudGen);
  end;
  if (Pos < Length(Vis)) and LaserOn then LaserDraw(B, SlideBox(w, h));
end;

{ what the next click does, for the presenter }
function ObjLabel(O: TSlideObject): string;
begin
  Result := '';
  if (O.Text <> nil) and (O.Text.ParaCount > 0) then Result := UTF8Encode(Copy(O.Text.ParaText(0), 1, 18));
  if Result <> '' then Exit('"' + Result + '"');
  case O.Kind of
    okPicture: Result := 'picture';
    okTable: Result := 'table';
    okMedia: Result := 'video or sound';
  else Result := 'shape';
  end;
end;

function TShow.NextClickText: string;
const
  Cl: array[TAnimClass] of string = ('in', 'emphasis', 'out', 'path');
var
  g, i, n, tc: Integer;
  seenUid: TStringList;
begin
  Result := '';
  if (Length(AnimItems) = 0) or (Pos >= Length(Vis)) then Exit;
  g := AnimDone;
  if AnimRun and (TrigUid = 0) then Inc(g);
  n := 0;
  for i := 0 to High(AnimItems) do
    if (AnimItems[i].Trig = 0) and (AnimItems[i].Group = g) and (g < AnimGroups) then
    begin
      if n < 3 then
      begin
        if n > 0 then Result := Result + ', ';
        Result := Result + EffectName(AnimItems[i].Effect) + ' ' + Cl[AnimItems[i].Cls] + ' ' + ObjLabel(AnimItems[i].Obj);
      end;
      Inc(n);
    end;
  if n > 3 then Result := Result + ' +' + IntToStr(n - 3);
  if n = 0 then Result := 'next slide' else Result := 'click ' + IntToStr(Max(1, g - AnimFirst + 1)) + ': ' + Result;
  tc := 0;
  seenUid := TStringList.Create;
  try
    for i := 0 to High(AnimItems) do
      if (AnimItems[i].Trig <> 0) and not IsDone(i) and (seenUid.IndexOf(IntToStr(AnimItems[i].Trig)) < 0) then
      begin
        seenUid.Add(IntToStr(AnimItems[i].Trig));
        Inc(tc);
      end;
  finally
    seenUid.Free;
  end;
  if tc > 0 then Result := Result + '   (' + IntToStr(tc) + ' to click)';
end;

{ wrapped text in a box; returns when the box is full }
procedure WrapText(B: TBGRABitmap; const S: string; X, Y, W, H: Integer; C: TBGRAPixel);
var
  words: TStringList;
  line, trial: string;
  i, ly, lh: Integer;
  paras: TStringList;
  p: Integer;
begin
  lh := B.FontHeight * 13 div 10;
  ly := Y;
  paras := TStringList.Create;
  words := TStringList.Create;
  try
    paras.Text := S;
    for p := 0 to paras.Count - 1 do
    begin
      words.Clear;
      words.Delimiter := ' ';
      words.StrictDelimiter := True;
      words.DelimitedText := paras[p];
      line := '';
      for i := 0 to words.Count - 1 do
      begin
        if line = '' then trial := words[i] else trial := line + ' ' + words[i];
        if (B.TextSize(trial).cx > W) and (line <> '') then
        begin
          if ly + lh > Y + H then Exit;
          B.TextOut(X, ly, line, C, taLeftJustify);
          Inc(ly, lh);
          line := words[i];
        end
        else line := trial;
      end;
      if ly + lh > Y + H then Exit;
      B.TextOut(X, ly, line, C, taLeftJustify);
      Inc(ly, lh);
    end;
  finally
    words.Free;
    paras.Free;
  end;
end;

procedure TShow.DrawPresenter(B: TBGRABitmap);
var
  w, h, cw, ch, nw, nh, fh, secs: Integer;
  s: TSlide;
  key, st: string;
  asc: Double;
  ar: TRect;
  part: TBGRABitmap;
begin
  w := B.Width;
  h := B.Height;
  B.FillRect(0, 0, w, h, BGRA(32, 32, 36), dmSet);
  fh := Max(12, h div 36);
  B.FontName := 'DejaVu Sans';
  B.FontHeight := fh;
  cw := w * 6 div 10 - 30;
  ch := Round(cw * Deck.Height / Deck.Width);
  if ch > h - 90 then begin ch := h - 90; cw := Round(ch * Deck.Width / Deck.Height); end;
  nw := w - cw - 60;
  nh := Round(nw * Deck.Height / Deck.Width);
  key := IntToStr(Pos) + ':' + IntToStr(cw) + 'x' + IntToStr(ch) + ':' + IntToStr(AudGen);
  PresGen := AudGen;
  if (CurSmall = nil) or (CacheKey <> key) then
  begin
    FreeAndNil(CurSmall);
    FreeAndNil(NextBmp);
    CacheKey := key;
    if (AudCopy <> nil) and (Mode = 0) and (Pos < Length(Vis)) then
    begin
      { the audience's picture, cut to the slide and made small }
      asc := Min(AudCopy.Width / Deck.Width, AudCopy.Height / Deck.Height);
      ar := Rect((AudCopy.Width - Round(Deck.Width * asc)) div 2, (AudCopy.Height - Round(Deck.Height * asc)) div 2, 0, 0);
      ar.Right := ar.Left + Round(Deck.Width * asc);
      ar.Bottom := ar.Top + Round(Deck.Height * asc);
      part := AudCopy.GetPart(ar) as TBGRABitmap;
      try
        CurSmall := part.Resample(cw, ch, rmFineResample) as TBGRABitmap;
      finally
        part.Free;
      end;
    end
    else if Pos < Length(Vis) then CurSmall := RenderSlide(Vis[Pos], cw, ch) else CurSmall := TBGRABitmap.Create(cw, ch, BGRABlack);
    if Pos + 1 < Length(Vis) then NextBmp := RenderSlide(Vis[Pos + 1], nw, nh) else NextBmp := TBGRABitmap.Create(nw, nh, BGRA(20, 20, 20));
  end;
  B.PutImage(20, 60, CurSmall, dmSet);
  PresPic := Rect(20, 60, 20 + cw, 60 + ch);
  if (Pos < Length(Vis)) and (Mode = 0) then LaserDraw(B, PresPic);
  B.PutImage(w - nw - 20, 60, NextBmp, dmSet);
  secs := Integer((GetTickCount64 - Started) div 1000);
  st := FormatDateTime('hh:nn', Now) + '     elapsed ' + Format('%d:%.2d:%.2d', [secs div 3600, secs div 60 mod 60, secs mod 60]);
  if Pos < Length(Vis) then
    B.TextOut(20, 14, 'Slide ' + IntToStr(Vis[Pos] + 1) + ' of ' + IntToStr(Deck.SlideCount), BGRAWhite, taLeftJustify)
  else B.TextOut(20, 14, 'End of the show', BGRAWhite, taLeftJustify);
  B.TextOut(w - 20 - B.TextSize(st).cx, 14, st, BGRA(180, 220, 180), taLeftJustify);
  if NumBuf <> '' then B.TextOut(w div 2, 14, 'go to: ' + NumBuf, BGRA(240, 200, 80), taCenter);
  B.TextOut(w - nw - 20, 60 + nh + 6, 'Next', BGRA(160, 160, 160), taLeftJustify);
  if LaserOn then B.TextOut(w div 2, h - fh * 2, 'Laser pointer: move over the slide, L turns it off', BGRA(255, 110, 110), taCenter);
  st := NextClickText;
  if st <> '' then B.TextOut(20, 60 + ch + 4, 'Next ' + st, BGRA(240, 200, 80), taLeftJustify);
  s := SlideAt(Pos);
  if (s <> nil) and (not s.Notes.IsEmpty) then
    WrapText(B, UTF8Encode(s.Notes.PlainText), w - nw - 20, 60 + nh + 6 + fh * 2, nw, h - (60 + nh + fh * 2 + 20), BGRA(235, 235, 235))
  else if s <> nil then
    B.TextOut(w - nw - 20, 60 + nh + 6 + fh * 2, 'No notes', BGRA(130, 130, 130), taLeftJustify);
end;

{ ---------------------------------------------------------------------------------------------- forms }
procedure TShowForm.Redraw(Sender: TObject; B: TBGRABitmap);
begin
  if IsPresenter then Ctl.DrawPresenter(B) else Ctl.DrawAudience(B);
end;

procedure TShowForm.KeyDownH(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  Ctl.KeyDown(Key);
end;

procedure TShowForm.KeyPressH(Sender: TObject; var Key: Char);
begin
  Ctl.KeyChar(Key);
  Key := #0;
end;

procedure TShowForm.MouseMoveH(Sender: TObject; Shift: TShiftState; X, Y: Integer);
var
  r: TRect;
begin
  if not Ctl.LaserOn then Exit;
  if IsPresenter then
  begin
    r := Ctl.PresPic;
    Ctl.LaserAt((X - r.Left) / Max(1, r.Right - r.Left), (Y - r.Top) / Max(1, r.Bottom - r.Top),
      (X >= r.Left) and (X < r.Right) and (Y >= r.Top) and (Y < r.Bottom));
  end
  else
  begin
    r := Ctl.SlideBox(ClientWidth, ClientHeight);
    Ctl.LaserAt((X - r.Left) / Max(1, r.Right - r.Left), (Y - r.Top) / Max(1, r.Bottom - r.Top),
      (X >= r.Left) and (X < r.Right) and (Y >= r.Top) and (Y < r.Bottom));
  end;
end;

procedure TShowForm.MouseLeaveH(Sender: TObject);
begin
  if Ctl.LaserOn then Ctl.LaserAt(Ctl.LaserX, Ctl.LaserY, False);
end;

procedure TShowForm.MouseDownH(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  if Ctl.LaserOn then Exit;          { pointing is not for going on }
  if IsPresenter then Ctl.Click(Button = mbRight) else Ctl.ClickAt(X, Y, ClientWidth, ClientHeight, Button = mbRight);
end;

procedure TShowForm.ShowH(Sender: TObject);
begin
  if CanFocus then SetFocus;
end;

procedure TShowForm.ResizeH(Sender: TObject);
begin
  if not IsPresenter then Ctl.ResetCaches else Ctl.CacheKey := '';
end;

function MakeForm(Owner: TComponent; Show: TShow; Presenter: Boolean): TShowForm;
begin
  Result := TShowForm.CreateNew(Owner);
  Result.Ctl := Show;
  Result.IsPresenter := Presenter;
  Result.Scaled := False;
  Result.KeyPreview := True;
  Result.VS := TBGRAVirtualScreen.Create(Result);
  Result.VS.Parent := Result;
  Result.VS.Align := alClient;
  Result.VS.OnRedraw := @Result.Redraw;
  Result.VS.OnMouseDown := @Result.MouseDownH;
  Result.VS.OnMouseMove := @Result.MouseMoveH;
  Result.VS.OnMouseLeave := @Result.MouseLeaveH;
  Result.OnKeyDown := @Result.KeyDownH;
  Result.OnKeyPress := @Result.KeyPressH;
  Result.OnMouseDown := @Result.MouseDownH;
  Result.OnResize := @Result.ResizeH;
  Result.OnShow := @Result.ShowH;
end;

procedure RunShow(Owner: TComponent; Deck: TDeck; Start: Integer; Presenter: Boolean; OnlySlide: Boolean; Rehearsal: Boolean; Times: TStrings);
var
  sh: TShow;
  i, j, am, pm: Integer;
begin
  sh := TShow.Create;
  try
    sh.Deck := Deck;
    sh.OnlySlide := OnlySlide;
    sh.Rehearse := Rehearsal;
    for i := 0 to Deck.SlideCount - 1 do
      if (OnlySlide and (i = Start)) or (not OnlySlide and not Deck.Slides[i].Hidden) then
      begin
        SetLength(sh.Vis, Length(sh.Vis) + 1);
        sh.Vis[High(sh.Vis)] := i;
      end;
    if Length(sh.Vis) = 0 then Exit;
    sh.Pos := 0;
    for i := 0 to High(sh.Vis) do if sh.Vis[i] >= Start then begin sh.Pos := i; Break; end;
    sh.Started := GetTickCount64;
    sh.SlideT0 := sh.Started;
    SetLength(sh.RehMs, Length(sh.Vis));
    for i := 0 to High(sh.RehMs) do sh.RehMs[i] := -1;
    { which monitor shows what: with two, the audience gets the one that is not the main one }
    am := 0;
    pm := 0;
    for j := 0 to Screen.MonitorCount - 1 do
      if Screen.Monitors[j].Primary then pm := j;
    if Screen.MonitorCount > 1 then
      for j := 0 to Screen.MonitorCount - 1 do
        if j <> pm then begin am := j; Break; end;
    if Screen.MonitorCount = 1 then am := pm;
    sh.Aud := MakeForm(Owner, sh, False);
    sh.Aud.BorderStyle := bsNone;
    sh.Aud.Color := clBlack;
    sh.Aud.FormStyle := fsStayOnTop;
    sh.Aud.Position := poDesigned;
    sh.Aud.SetBounds(Screen.Monitors[am].Left, Screen.Monitors[am].Top, Screen.Monitors[am].Width, Screen.Monitors[am].Height);
    sh.Aud.VS.Cursor := crNone;
    sh.Aud.Cursor := crNone;
    sh.Timer := TTimer.Create(sh.Aud);
    sh.Timer.Interval := 16;
    sh.Timer.OnTimer := @sh.Tick;
    if Presenter then
    begin
      sh.Pres := MakeForm(Owner, sh, True);
      sh.Pres.Caption := 'Presenter view';
      sh.Pres.Position := poDesigned;
      if Screen.MonitorCount > 1 then
      begin
        sh.Pres.BorderStyle := bsNone;
        sh.Pres.SetBounds(Screen.Monitors[pm].Left, Screen.Monitors[pm].Top, Screen.Monitors[pm].Width, Screen.Monitors[pm].Height);
      end
      else
      begin
        sh.Pres.FormStyle := fsStayOnTop;
        sh.Pres.SetBounds(Screen.Monitors[pm].Left + 40, Screen.Monitors[pm].Top + 40, Min(1000, Screen.Monitors[pm].Width - 80), Min(620, Screen.Monitors[pm].Height - 80));
      end;
    end;
    sh.AnimSetup(False);
    sh.ArmAdvance;
    sh.Aud.Show;
    while sh.Aud.Visible and not Application.Terminated do Application.HandleMessage;
    if sh.Pres <> nil then sh.Pres.Close;
    if Times <> nil then
      for i := 0 to High(sh.Vis) do Times.Add(IntToStr(sh.Vis[i]) + '=' + IntToStr(sh.RehMs[i]));
  finally
    FieldSlide := nil;
    AnimGate := nil;
  AnimOffset := nil;
    if sh.Pres <> nil then FreeAndNil(sh.Pres);
    sh.Aud.Free;
    sh.Aud := nil;
    sh.Pres := nil;
    sh.Free;
  end;
end;

procedure RunSlideShow(Owner: TComponent; Deck: TDeck; Start: Integer; Presenter: Boolean; OnlySlide: Boolean);
begin
  RunShow(Owner, Deck, Start, Presenter, OnlySlide, False, nil);
end;

function RehearseTimings(Owner: TComponent; Deck: TDeck; Presenter: Boolean): Boolean;
var
  t: TStringList;
  i, n, total, secs: Integer;
  ms: Int64;
begin
  Result := False;
  t := TStringList.Create;
  try
    RunShow(Owner, Deck, 0, Presenter, False, True, t);
    n := 0;
    total := 0;
    for i := 0 to t.Count - 1 do
    begin
      ms := StrToInt64Def(t.ValueFromIndex[i], -1);
      if ms >= 0 then begin Inc(n); Inc(total, Max(1, (ms + 500) div 1000)); end;
    end;
    if n = 0 then Exit;
    if MessageDlg('Rehearse Timings', Format('Keep these times? %d slides, %d:%.2d in all.' + LineEnding +
      'Each slide then goes on by itself after its time.', [n, total div 60, total mod 60]), mtConfirmation, [mbYes, mbNo], 0) <> mrYes then Exit;
    for i := 0 to t.Count - 1 do
    begin
      ms := StrToInt64Def(t.ValueFromIndex[i], -1);
      if ms < 0 then Continue;
      secs := Max(1, (ms + 500) div 1000);
      Deck.Slides[StrToInt(t.Names[i])].AdvanceSecs := secs;
      Result := True;
    end;
  finally
    t.Free;
  end;
end;

end.
