unit uAnim;
{$mode objfpc}{$H+}
{ The animation of a slide as a timeline: click steps, each a few effects that start at times from the click. An object may have
  an entrance, an emphasis and an exit effect; each is one entry of the slide's animation. No GUI. }

interface

uses SysUtils, Classes, uSlide, uRich;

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
    DurMs: Integer;
  end;
  TAnimItems = array of TAnimItem;

  { one entry of the order }
  TAnimRef = record
    Obj: TSlideObject;
    Cls: TAnimClass;
  end;
  TAnimRefs = array of TAnimRef;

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

{ the entries of a slide in their order }
function AnimEntries(S: TSlide): TAnimRefs;
{ the order numbers become 1, 2, 3 ... without gaps }
procedure RenumberAnim(S: TSlide);
{ the effects with their times; GroupCount: how many groups (the number of clicks + 1) }
function BuildTimeline(S: TSlide; out GroupCount: Integer): TAnimItems;
function GroupEndMs(const Items: TAnimItems; Group: Integer): Integer;
function HasAnim(S: TSlide): Boolean;
function ObjectHasAnim(O: TSlideObject): Boolean;

implementation

const
  EffNames: array[TAnimEffect] of string = ('none', 'appear', 'fade', 'fly', 'wipe', 'zoom', 'spin', 'grow');
  StNames: array[TAnimStart] of string = ('click', 'with', 'after');
  DirNames: array[0..3] of string = ('left', 'top', 'right', 'bottom');
  ClsNames: array[TAnimClass] of string = ('in', 'emph', 'out');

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
      if o.Anims[c].Effect = aeNone then Continue;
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
  e: TAnimRefs;
  i, p, np, grp, base, gmax, st, dur: Integer;
  o: TSlideObject;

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
    dur := a.DurMs;
    if a.Effect = aeAppear then dur := 0;
    SetLength(Result, Length(Result) + 1);
    with Result[High(Result)] do
    begin
      Obj := AObj;
      Cls := ACls;
      Para := APara;
      Effect := a.Effect;
      Dir := a.Dir;
      Group := grp;
      StartMs := st;
      BaseMs := base;
      Start := AStart;
      DurMs := dur;
    end;
    { "with" lines up with the start of the one before; "after" waits for the end of all in the step }
    if st + dur > gmax then gmax := st + dur;
  end;

begin
  Result := nil;
  grp := 0;
  base := 0;
  gmax := 0;
  e := AnimEntries(S);
  for i := 0 to High(e) do
  begin
    o := e[i].Obj;
    if (e[i].Cls = acEntrance) and o.Anims[acEntrance].ByPara and (o.Kind = okText) and (o.Text <> nil) and (o.Text.ParaCount > 1) then
    begin
      np := o.Text.ParaCount;
      for p := 0 to np - 1 do
        if p = 0 then Add(o, e[i].Cls, p, o.Anims[acEntrance].Start) else Add(o, e[i].Cls, p, asClick);
    end
    else Add(o, e[i].Cls, -1, o.Anims[e[i].Cls].Start);
  end;
  GroupCount := grp + 1;
end;

function GroupEndMs(const Items: TAnimItems; Group: Integer): Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to High(Items) do
    if (Items[i].Group = Group) and (Items[i].StartMs + Items[i].DurMs > Result) then Result := Items[i].StartMs + Items[i].DurMs;
end;

end.
