unit uAnim;
{$mode objfpc}{$H+}
{ The animation of a slide as a timeline: click steps, each a few effects that start at times from the click. No GUI. }

interface

uses SysUtils, Classes, uSlide, uRich;

type
  TAnimItem = record
    Obj: TSlideObject;
    Para: Integer;               { -1: the whole object, else the paragraph that comes in }
    Effect: TAnimEffect;
    Dir: Integer;
    Group: Integer;              { 0: starts by itself when the slide appears, 1..: after that many clicks }
    StartMs: Integer;            { from the start of its group }
    BaseMs: Integer;             { the time its step begins (StartMs - the delay of the effect) }
    Start: TAnimStart;           { how it starts: a paragraph after the first always on a click }
    DurMs: Integer;
  end;
  TAnimItems = array of TAnimItem;

const
  DefaultAnimMs = 500;

function EffectName(E: TAnimEffect): string;
function EffectFromName(const N: string): TAnimEffect;
function StartName(S: TAnimStart): string;
function StartFromName(const N: string): TAnimStart;
function DirName(D: Integer): string;

{ the animated objects of a slide in their order }
function AnimObjects(S: TSlide): TList;
{ the order numbers become 1, 2, 3 ... without gaps }
procedure RenumberAnim(S: TSlide);
{ the effects with their times; GroupCount: how many groups (the number of clicks + 1) }
function BuildTimeline(S: TSlide; out GroupCount: Integer): TAnimItems;
function GroupEndMs(const Items: TAnimItems; Group: Integer): Integer;
function HasAnim(S: TSlide): Boolean;

implementation

const
  EffNames: array[TAnimEffect] of string = ('none', 'appear', 'fade', 'fly', 'wipe', 'zoom');
  StNames: array[TAnimStart] of string = ('click', 'with', 'after');
  DirNames: array[0..3] of string = ('left', 'top', 'right', 'bottom');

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

function AnimObjects(S: TSlide): TList;
var
  i, j: Integer;
  o: TSlideObject;
begin
  Result := TList.Create;
  for i := 0 to S.Objects.Count - 1 do
  begin
    o := TSlideObject(S.Objects[i]);
    if o.Anim.Effect = aeNone then Continue;
    j := Result.Count;
    while (j > 0) and (TSlideObject(Result[j - 1]).Anim.Order > o.Anim.Order) do Dec(j);     { stable: equal numbers keep their z-order }
    Result.Insert(j, o);
  end;
end;

procedure RenumberAnim(S: TSlide);
var
  l: TList;
  i: Integer;
begin
  l := AnimObjects(S);
  try
    for i := 0 to l.Count - 1 do TSlideObject(l[i]).Anim.Order := i + 1;
  finally
    l.Free;
  end;
end;

function HasAnim(S: TSlide): Boolean;
var
  i: Integer;
begin
  for i := 0 to S.Objects.Count - 1 do
    if TSlideObject(S.Objects[i]).Anim.Effect <> aeNone then Exit(True);
  Result := False;
end;

function BuildTimeline(S: TSlide; out GroupCount: Integer): TAnimItems;
var
  l: TList;
  i, p, np, grp, base, gmax, st, dur, n: Integer;
  o: TSlideObject;
  start: TAnimStart;

  procedure Add(AObj: TSlideObject; APara: Integer; AStart: TAnimStart);
  begin
    if AStart = asClick then
    begin
      Inc(grp);
      base := 0;
      gmax := 0;
      st := AObj.Anim.DelayMs;
    end
    else if AStart = asWith then st := base + AObj.Anim.DelayMs
    else begin base := gmax; st := base + AObj.Anim.DelayMs; end;
    dur := AObj.Anim.DurMs;
    if AObj.Anim.Effect = aeAppear then dur := 0;
    SetLength(Result, Length(Result) + 1);
    with Result[High(Result)] do
    begin
      Obj := AObj;
      Para := APara;
      Effect := AObj.Anim.Effect;
      Dir := AObj.Anim.Dir;
      Group := grp;
      StartMs := st;
      BaseMs := base;
      Start := AStart;
      DurMs := dur;
    end;
    { "with" lines up with the start of the one before; "after" waits for the end of the one before }
    if st + dur > gmax then gmax := st + dur;
    Inc(n);
  end;

begin
  Result := nil;
  grp := 0;
  base := 0;
  gmax := 0;
  n := 0;
  l := AnimObjects(S);
  try
    for i := 0 to l.Count - 1 do
    begin
      o := TSlideObject(l[i]);
      if o.Anim.ByPara and (o.Kind = okText) and (o.Text <> nil) and (o.Text.ParaCount > 1) then
      begin
        np := o.Text.ParaCount;
        for p := 0 to np - 1 do
          if p = 0 then Add(o, p, o.Anim.Start) else Add(o, p, asClick);
      end
      else Add(o, -1, o.Anim.Start);
    end;
  finally
    l.Free;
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
