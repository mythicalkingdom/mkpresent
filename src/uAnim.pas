unit uAnim;
{$mode objfpc}{$H+}
{ The animation of a slide as a timeline: click steps, each a few effects that start at times from the click. An object may have
  an entrance, an emphasis and an exit effect; each is one entry of the slide's animation. No GUI. }

interface

uses SysUtils, Classes, Math, StrUtils, uSlide, uRich;

type
  TAnimItem = record
    Obj: TSlideObject;
    Cls: TAnimClass;
    Para: Integer;               { -1: the whole object, else the paragraph that comes in (entrance only) }
    Effect: TAnimEffect;
    Dir: Integer;
    Group: Integer;              { 0: starts by itself when the slide appears, 1..: after that many clicks }
    StartMs: Integer;            { from the start of its group }
    BaseMs: Integer;             { the time its step begins (StartMs - the delay of the effect) }
    Start: TAnimStart;           { how it starts: a paragraph after the first always on a click }
    DurMs: Integer;              { the whole effect, with all words or letters }
    UnitMs: Integer;             { one word or letter (= DurMs when the text comes at once) }
    Split: Integer;              { 0 all at once, 1 by word, 2 by letter }
    SplitPct: Integer;
    Units: Integer;              { how many words or letters there are to come }
    Dist: Integer;
    Path: string;
    Grp: Integer;                { 0: the object is the target; else all objects of the group with this number }
    Trig: Integer;               { 0: in the order of the slide; else the Uid of the object whose click starts it }
  end;
  TAnimItems = array of TAnimItem;

  { one entry of the order }
  TAnimRef = record
    Obj: TSlideObject;
    Cls: TAnimClass;
  end;
  TAnimRefs = array of TAnimRef;
  TIntArray = array of Integer;

const
  DefaultAnimMs = 500;

function EffectName(E: TAnimEffect): string;
function EffectFromName(const N: string): TAnimEffect;
function StartName(S: TAnimStart): string;
function StartFromName(const N: string): TAnimStart;
function DirName(D: Integer): string;
function ClassName_(C: TAnimClass): string;
function ClassFromName(const N: string): TAnimClass;
{ the effects that go with a class: entrance and exit have appear..zoom, emphasis has spin and grow }
function EffectFits(C: TAnimClass; E: TAnimEffect): Boolean;
{ the entries that wait for a click on an object }
function TriggerEntries(S: TSlide): TAnimRefs;
{ the Uids that trigger something on the slide }
function TriggerUids(S: TSlide): TIntArray;
{ the places (in the slide's list) of the objects that belong to the group G, in z-order }
function GroupMemberIdx(S: TSlide; G: Integer): TIntArray;
function ObjInGroup(O: TSlideObject; G: Integer): Boolean;
{ words and letters of a text (or of one paragraph, Para >= 0) }
function CountUnits(O: TSlideObject; Para, Split: Integer): Integer;
{ motion paths: the text of the path of a motion effect, and where the object is at T (0..1) of it, as fractions of the slide size }
function MotionPathText(const A: TAnim): string;
procedure PathPoint(const Path: string; T: Double; out X, Y: Double);
{ a path that is one straight line along an axis: Dir and Dist (per cent of the slide) of it }
function PathAsLine(const Path: string; out Dir, Dist: Integer): Boolean;

{ the entries of a slide in their order }
function AnimEntries(S: TSlide): TAnimRefs;
{ the order numbers become 1, 2, 3 ... without gaps }
procedure RenumberAnim(S: TSlide);
{ the effects with their times; GroupCount: how many groups (the number of clicks + 1) }
function BuildTimeline(S: TSlide; out GroupCount: Integer): TAnimItems;
function GroupEndMs(const Items: TAnimItems; Group: Integer): Integer;
{ the end of the effects of a click step (Trig = 0) or of those a click on the object Trig starts }
function RunEndMs(const Items: TAnimItems; Group, Trig: Integer): Integer;
function HasAnim(S: TSlide): Boolean;
function ObjectHasAnim(O: TSlideObject): Boolean;

implementation

const
  EffNames: array[TAnimEffect] of string = ('none', 'appear', 'fade', 'fly', 'wipe', 'zoom', 'spin', 'grow', 'line', 'circle', 'custom');
  StNames: array[TAnimStart] of string = ('click', 'with', 'after');
  DirNames: array[0..3] of string = ('left', 'top', 'right', 'bottom');
  ClsNames: array[TAnimClass] of string = ('in', 'emph', 'out', 'path');

function EffectName(E: TAnimEffect): string;
begin
  Result := EffNames[E];
end;

function EffectFromName(const N: string): TAnimEffect;
var
  e: TAnimEffect;
begin
  Result := aeNone;
  for e := Low(TAnimEffect) to High(TAnimEffect) do if EffNames[e] = N then Exit(e);
end;

function StartName(S: TAnimStart): string;
begin
  Result := StNames[S];
end;

function StartFromName(const N: string): TAnimStart;
var
  s: TAnimStart;
begin
  Result := asClick;
  for s := Low(TAnimStart) to High(TAnimStart) do if StNames[s] = N then Exit(s);
end;

function DirName(D: Integer): string;
begin
  Result := DirNames[D and 3];
end;

function ClassName_(C: TAnimClass): string;
begin
  Result := ClsNames[C];
end;

function ClassFromName(const N: string): TAnimClass;
var
  c: TAnimClass;
begin
  Result := acEntrance;
  for c := Low(TAnimClass) to High(TAnimClass) do if ClsNames[c] = N then Exit(c);
end;

function EffectFits(C: TAnimClass; E: TAnimEffect): Boolean;
begin
  if E = aeNone then Exit(True);
  if C = acEmphasis then Result := E in [aeSpin, aeGrow]
  else if C = acPath then Result := E in [aeLine, aeCircle, aeCustom]
  else Result := E in [aeAppear, aeFade, aeFly, aeWipe, aeZoom];
end;

function AnimEntries(S: TSlide): TAnimRefs;
var
  i, j, n: Integer;
  c: TAnimClass;
  o: TSlideObject;
begin
  Result := nil;
  n := 0;
  for i := 0 to S.Objects.Count - 1 do
  begin
    o := TSlideObject(S.Objects[i]);
    for c := Low(TAnimClass) to High(TAnimClass) do
    begin
      if (o.Anims[c].Effect = aeNone) or (o.Anims[c].Trigger <> 0) then Continue;
      SetLength(Result, n + 1);
      j := n;
      { stable: equal numbers keep their z-order }
      while (j > 0) and (Result[j - 1].Obj.Anims[Result[j - 1].Cls].Order > o.Anims[c].Order) do
      begin
        Result[j] := Result[j - 1];
        Dec(j);
      end;
      Result[j].Obj := o;
      Result[j].Cls := c;
      Inc(n);
    end;
  end;
end;

function TriggerEntries(S: TSlide): TAnimRefs;
var
  i, n: Integer;
  c: TAnimClass;
  o: TSlideObject;
begin
  Result := nil;
  n := 0;
  for i := 0 to S.Objects.Count - 1 do
  begin
    o := TSlideObject(S.Objects[i]);
    for c := Low(TAnimClass) to High(TAnimClass) do
    begin
      if (o.Anims[c].Effect = aeNone) or (o.Anims[c].Trigger = 0) then Continue;
      SetLength(Result, n + 1);
      Result[n].Obj := o;
      Result[n].Cls := c;
      Inc(n);
    end;
  end;
end;

function TriggerUids(S: TSlide): TIntArray;
var
  e: TAnimRefs;
  i, j: Integer;
  t: Integer;
  found: Boolean;
begin
  Result := nil;
  e := TriggerEntries(S);
  for i := 0 to High(e) do
  begin
    t := e[i].Obj.Anims[e[i].Cls].Trigger;
    found := False;
    for j := 0 to High(Result) do if Result[j] = t then found := True;
    if not found then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := t;
    end;
  end;
end;

function ObjInGroup(O: TSlideObject; G: Integer): Boolean;
var
  ch: TGroupChain;
  k: Integer;
begin
  Result := False;
  if G = 0 then Exit;
  ch := GroupChain(O);
  for k := 0 to High(ch) do if ch[k] = G then Exit(True);
end;

function GroupMemberIdx(S: TSlide; G: Integer): TIntArray;
var
  i: Integer;
begin
  Result := nil;
  for i := 0 to S.Objects.Count - 1 do
    if ObjInGroup(TSlideObject(S.Objects[i]), G) then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := i;
    end;
end;

function CountUnits(O: TSlideObject; Para, Split: Integer): Integer;
var
  p, k, a, b: Integer;
  t: UnicodeString;
  inw: Boolean;
begin
  Result := 0;
  if (O.Text = nil) or (Split = 0) then Exit;
  if Para >= 0 then begin a := Para; b := Para; end else begin a := 0; b := O.Text.ParaCount - 1; end;
  for p := a to Min(b, O.Text.ParaCount - 1) do
  begin
    t := O.Text.ParaText(p);
    inw := False;
    for k := 1 to Length(t) do
      if (t[k] = ' ') or (t[k] = #9) or (t[k] = #10) or (t[k] = #13) then inw := False
      else
      begin
        if Split = 2 then Inc(Result)
        else if not inw then Inc(Result);
        inw := True;
      end;
  end;
end;

{ ---- motion paths: M x y, L x y, C x1 y1 x2 y2 x y, Z, E; the points are fractions of the slide width and height }
type
  TPt = record X, Y: Double; end;
  TPts = array of TPt;

procedure PathPoints(const Path: string; out P: TPts);
var
  sl: TStringList;
  i, n, k: Integer;
  cx, cy, t, u, x0, y0: Double;
  c: array[0..5] of Double;
  cmd: Char;
  fs: TFormatSettings;

  function Num(j: Integer): Double;
  begin
    if j < sl.Count then Result := StrToFloatDef(sl[j], 0, fs) else Result := 0;
  end;
  procedure Put(X, Y: Double);
  begin
    SetLength(P, n + 1);
    P[n].X := X;
    P[n].Y := Y;
    Inc(n);
    cx := X;
    cy := Y;
  end;

begin
  P := nil;
  n := 0;
  fs := DefaultFormatSettings;
  fs.DecimalSeparator := '.';
  sl := TStringList.Create;
  try
    sl.Delimiter := ' ';
    sl.StrictDelimiter := True;
    sl.DelimitedText := Trim(Path);
    cx := 0;
    cy := 0;
    cmd := 'M';
    i := 0;
    while i < sl.Count do
    begin
      if (Length(sl[i]) = 1) and (sl[i][1] in ['M', 'L', 'C', 'Z', 'E']) then
      begin
        cmd := sl[i][1];
        Inc(i);
        if cmd = 'Z' then begin if n > 0 then Put(P[0].X, P[0].Y); Continue; end;
        if cmd = 'E' then Break;
      end;
      case cmd of
        'M', 'L':
          begin
            Put(Num(i), Num(i + 1));
            Inc(i, 2);
          end;
        'C':
          begin
            if n = 0 then Put(0, 0);
            x0 := cx;
            y0 := cy;
            for k := 0 to 5 do c[k] := Num(i + k);
            for k := 1 to 16 do
            begin
              t := k / 16;
              u := 1 - t;
              Put(u * u * u * x0 + 3 * u * u * t * c[0] + 3 * u * t * t * c[2] + t * t * t * c[4],
                u * u * u * y0 + 3 * u * u * t * c[1] + 3 * u * t * t * c[3] + t * t * t * c[5]);
            end;
            Inc(i, 6);
          end;
      else Inc(i);
      end;
    end;
  finally
    sl.Free;
  end;
end;

procedure PathPoint(const Path: string; T: Double; out X, Y: Double);
var
  p: TPts;
  i: Integer;
  tot, at, seg, f: Double;
begin
  X := 0;
  Y := 0;
  PathPoints(Path, p);
  if Length(p) = 0 then Exit;
  if T <= 0 then begin X := p[0].X; Y := p[0].Y; Exit; end;
  tot := 0;
  for i := 1 to High(p) do tot := tot + Sqrt(Sqr(p[i].X - p[i - 1].X) + Sqr(p[i].Y - p[i - 1].Y));
  if (T >= 1) or (tot <= 0) then begin X := p[High(p)].X; Y := p[High(p)].Y; Exit; end;
  at := T * tot;
  for i := 1 to High(p) do
  begin
    seg := Sqrt(Sqr(p[i].X - p[i - 1].X) + Sqr(p[i].Y - p[i - 1].Y));
    if (at <= seg) and (seg > 0) then
    begin
      f := at / seg;
      X := p[i - 1].X + (p[i].X - p[i - 1].X) * f;
      Y := p[i - 1].Y + (p[i].Y - p[i - 1].Y) * f;
      Exit;
    end;
    at := at - seg;
  end;
  X := p[High(p)].X;
  Y := p[High(p)].Y;
end;

function Fx(V: Double): string;
var
  fs: TFormatSettings;
begin
  fs := DefaultFormatSettings;
  fs.DecimalSeparator := '.';
  Result := FormatFloat('0.####', V, fs);
end;

function MotionPathText(const A: TAnim): string;
var
  d, r: Double;
const
  K = 0.5523;
begin
  d := Max(1, A.Dist) / 100;
  case A.Effect of
    aeLine:
      case A.Dir and 3 of
        0: Result := 'M 0 0 L ' + Fx(-d) + ' 0 E';
        1: Result := 'M 0 0 L 0 ' + Fx(-d) + ' E';
        2: Result := 'M 0 0 L ' + Fx(d) + ' 0 E';
      else Result := 'M 0 0 L 0 ' + Fx(d) + ' E';
      end;
    aeCircle:
      begin
        r := d / 2;
        Result := 'M 0 0 C 0 ' + Fx(-K * r) + ' ' + Fx(r - K * r) + ' ' + Fx(-r) + ' ' + Fx(r) + ' ' + Fx(-r) +
          ' C ' + Fx(r + K * r) + ' ' + Fx(-r) + ' ' + Fx(2 * r) + ' ' + Fx(-K * r) + ' ' + Fx(2 * r) + ' 0' +
          ' C ' + Fx(2 * r) + ' ' + Fx(K * r) + ' ' + Fx(r + K * r) + ' ' + Fx(r) + ' ' + Fx(r) + ' ' + Fx(r) +
          ' C ' + Fx(r - K * r) + ' ' + Fx(r) + ' 0 ' + Fx(K * r) + ' 0 0 E';
      end;
  else Result := A.Path;
  end;
end;

function PathAsLine(const Path: string; out Dir, Dist: Integer): Boolean;
var
  p: TPts;
begin
  Result := False;
  Dir := 0;
  Dist := 25;
  PathPoints(Path, p);
  if (Length(p) <> 2) or (Abs(p[0].X) > 0.0005) or (Abs(p[0].Y) > 0.0005) then Exit;
  if (Abs(p[1].Y) < 0.0005) and (Abs(p[1].X) >= 0.005) then
  begin
    Result := True;
    Dir := IfThen(p[1].X < 0, 0, 2);
    Dist := Round(Abs(p[1].X) * 100);
  end
  else if (Abs(p[1].X) < 0.0005) and (Abs(p[1].Y) >= 0.005) then
  begin
    Result := True;
    Dir := IfThen(p[1].Y < 0, 1, 3);
    Dist := Round(Abs(p[1].Y) * 100);
  end;
end;

procedure RenumberAnim(S: TSlide);
var
  e: TAnimRefs;
  i: Integer;
begin
  e := AnimEntries(S);
  for i := 0 to High(e) do e[i].Obj.Anims[e[i].Cls].Order := i + 1;
end;

function ObjectHasAnim(O: TSlideObject): Boolean;
var
  c: TAnimClass;
begin
  for c := Low(TAnimClass) to High(TAnimClass) do if O.Anims[c].Effect <> aeNone then Exit(True);
  Result := False;
end;

function HasAnim(S: TSlide): Boolean;
var
  i: Integer;
begin
  for i := 0 to S.Objects.Count - 1 do
    if ObjectHasAnim(TSlideObject(S.Objects[i])) then Exit(True);
  Result := False;
end;

function BuildTimeline(S: TSlide; out GroupCount: Integer): TAnimItems;
var
  e, te: TAnimRefs;
  tu: TIntArray;
  i, p, np, grp, base, gmax, st, dur, n, tb, tmax: Integer;
  o: TSlideObject;

  procedure Fill(var It: TAnimItem; AObj: TSlideObject; ACls: TAnimClass; APara: Integer; AStart: TAnimStart; AGroup, ABase, AStartMs: Integer);
  var
    a: TAnim;
  begin
    a := AObj.Anims[ACls];
    It.Obj := AObj;
    It.Cls := ACls;
    It.Para := APara;
    It.Effect := a.Effect;
    It.Dir := a.Dir;
    It.Group := AGroup;
    It.StartMs := AStartMs;
    It.BaseMs := ABase;
    It.Start := AStart;
    It.UnitMs := a.DurMs;
    if a.Effect = aeAppear then It.UnitMs := 0;
    It.Split := 0;
    It.SplitPct := a.SplitPct;
    It.Units := 0;
    if (a.Split <> 0) and (ACls in [acEntrance, acExit]) and (AObj.Kind <> okTable) and (AObj.Text <> nil) and (a.Effect <> aeNone) then
    begin
      n := CountUnits(AObj, APara, a.Split);
      if n > 0 then
      begin
        It.Split := a.Split;
        It.Units := n;
      end;
    end;
    It.DurMs := It.UnitMs;
    if It.Split <> 0 then It.DurMs := It.UnitMs + Round((It.Units - 1) * It.UnitMs * It.SplitPct / 100);
    It.Dist := a.Dist;
    It.Path := MotionPathText(a);
    It.Trig := a.Trigger;
    It.Grp := a.Grp;
    if (It.Grp <> 0) and (Length(GroupMemberIdx(S, It.Grp)) < 2) then It.Grp := 0;
    if It.Grp <> 0 then begin It.Split := 0; It.Units := 0; It.DurMs := It.UnitMs; end;
  end;

  procedure Add(AObj: TSlideObject; ACls: TAnimClass; APara: Integer; AStart: TAnimStart);
  var
    a: TAnim;
  begin
    a := AObj.Anims[ACls];
    if AStart = asClick then
    begin
      Inc(grp);
      base := 0;
      gmax := 0;
      st := a.DelayMs;
    end
    else if AStart = asWith then st := base + a.DelayMs
    else begin base := gmax; st := base + a.DelayMs; end;
    SetLength(Result, Length(Result) + 1);
    Fill(Result[High(Result)], AObj, ACls, APara, AStart, grp, base, st);
    dur := Result[High(Result)].DurMs;
    { "with" lines up with the start of the one before; "after" waits for the end of all in the step }
    if st + dur > gmax then gmax := st + dur;
  end;

  { an effect that waits for a click on an object: from the click on, with or after the one before }
  procedure AddTrig(const R: TAnimRef; First: Boolean);
  var
    a: TAnim;
    at: TAnimStart;
  begin
    a := R.Obj.Anims[R.Cls];
    at := a.Start;
    if First or (at = asClick) then at := asWith;
    if at = asAfter then begin tb := tmax; st := tb + a.DelayMs; end
    else begin tb := 0; st := a.DelayMs; end;
    SetLength(Result, Length(Result) + 1);
    Fill(Result[High(Result)], R.Obj, R.Cls, -1, at, 0, tb, st);
    if st + Result[High(Result)].DurMs > tmax then tmax := st + Result[High(Result)].DurMs;
  end;

var
  t, j: Integer;
begin
  Result := nil;
  grp := 0;
  base := 0;
  gmax := 0;
  e := AnimEntries(S);
  for i := 0 to High(e) do
  begin
    o := e[i].Obj;
    if (e[i].Cls = acEntrance) and o.Anims[acEntrance].ByPara and (o.Anims[acEntrance].Grp = 0) and (o.Kind = okText) and (o.Text <> nil) and (o.Text.ParaCount > 1) then
    begin
      np := o.Text.ParaCount;
      for p := 0 to np - 1 do
        if p = 0 then Add(o, e[i].Cls, p, o.Anims[acEntrance].Start) else Add(o, e[i].Cls, p, asClick);
    end
    else Add(o, e[i].Cls, -1, o.Anims[e[i].Cls].Start);
  end;
  GroupCount := grp + 1;
  { the effects that wait for a click on an object }
  te := TriggerEntries(S);
  tu := TriggerUids(S);
  for t := 0 to High(tu) do
  begin
    tmax := 0;
    n := 0;
    for j := 0 to High(te) do
      if te[j].Obj.Anims[te[j].Cls].Trigger = tu[t] then
      begin
        AddTrig(te[j], n = 0);
        Inc(n);
      end;
  end;
end;

function RunEndMs(const Items: TAnimItems; Group, Trig: Integer): Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to High(Items) do
    if (Items[i].Trig = Trig) and ((Trig <> 0) or (Items[i].Group = Group)) and (Items[i].StartMs + Items[i].DurMs > Result) then
      Result := Items[i].StartMs + Items[i].DurMs;
end;

function GroupEndMs(const Items: TAnimItems; Group: Integer): Integer;
begin
  Result := RunEndMs(Items, Group, 0);
end;

end.
