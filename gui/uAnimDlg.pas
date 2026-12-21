unit uAnimDlg;
{$mode objfpc}{$H+}
{ Arrange > Animation: how the selected objects come onto the slide, what they do there and how they leave, in the show. }

interface

uses
  Classes, SysUtils, Math, StrUtils, Forms, Controls, StdCtrls, Dialogs, uTheme, uFlat, uSlide, uAnim;

type
  TAnimPos = array[TAnimClass] of Integer;

{ A: the effects now; Pos: the place of each in the Count entries of the slide (a new one: Count + 1);
  TextObject: the object is a text with several paragraphs (an entrance can come paragraph by paragraph); Single: one object is
  selected (the order can be set). False when cancelled. }
{ Names: the objects that can be clicked to start an effect; Trig: for each kind 0 (in the order of the slide) or 1 + the place in Names }
function AnimationDialog(Owner: TComponent; var A: TAnimSet; var Pos, Trig: TAnimPos; Names: TStrings; Count: Integer; TextObject, Single: Boolean): Boolean;

implementation

function SecText(Ms: Integer): string;
begin
  Result := FormatFloat('0.##', Ms / 1000, DefaultFormatSettings);
end;

function ParseSecs(const S: string; out Ms: Integer): Boolean;
var
  d: Double;
  t: string;
begin
  t := StringReplace(Trim(S), ',', '.', []);
  if t = '' then begin Ms := 0; Exit(True); end;
  Result := TryStrToFloat(t, d, DefaultFormatSettings) and (d >= 0) and (d <= 600);
  if Result then Ms := Round(d * 1000);
end;

const
  InOut: array[0..5] of TAnimEffect = (aeNone, aeAppear, aeFade, aeFly, aeWipe, aeZoom);
  Emph: array[0..2] of TAnimEffect = (aeNone, aeSpin, aeGrow);
  Mot: array[0..3] of TAnimEffect = (aeNone, aeLine, aeCircle, aeCustom);

type
  { the dialog while it is open: the kind box changes which effect the fields show, so what was typed is kept for each kind }
  TState = class
    F: TForm;
    cK, cE, cD, cS, cP, cT: TFlatCombo;
    eDur, eDelay, eOrd, eSize, eGap: TEdit;
    Work: TAnimSet;
    WPos, WTrig: TAnimPos;
    Names: TStrings;
    Cur: TAnimClass;
    TextObject: Boolean;
    function Combo(const Cap: string; Y: Integer; const Items: array of string): TFlatCombo;
    procedure FillEffects;
    function EffectOfIndex(I: Integer): TAnimEffect;
    function IndexOfEffect(E: TAnimEffect): Integer;
    function Store: Boolean;
    procedure Load;
    procedure KindSelected(Sender: TObject);
    procedure Refresh(Sender: TObject);
  end;

function TState.Combo(const Cap: string; Y: Integer; const Items: array of string): TFlatCombo;
var
  i: Integer;
begin
  FlatLabel(F, Cap, S_(20), Y + S_(6));
  Result := TFlatCombo.Create(F);
  Result.Parent := F;
  Result.SetBounds(S_(150), Y, S_(230), S_(32));
  for i := 0 to High(Items) do Result.Items.Add(Items[i]);
  Result.ItemIndex := 0;
end;

procedure TState.FillEffects;
begin
  cE.Items.Clear;
  cE.Items.Add('None');
  if Cur = acEmphasis then
  begin
    cE.Items.Add('Spin');
    cE.Items.Add('Grow and Shrink');
  end
  else if Cur = acPath then
  begin
    cE.Items.Add('Line');
    cE.Items.Add('Circle');
    cE.Items.Add('Custom path (from a file)');
  end
  else
  begin
    cE.Items.Add(IfThen(Cur = acExit, 'Disappear', 'Appear'));
    cE.Items.Add('Fade');
    cE.Items.Add(IfThen(Cur = acExit, 'Fly Out', 'Fly In'));
    cE.Items.Add('Wipe');
    cE.Items.Add('Zoom');
  end;
end;

function TState.EffectOfIndex(I: Integer): TAnimEffect;
begin
  I := Max(0, I);
  if Cur = acEmphasis then Result := Emph[Min(I, High(Emph))]
  else if Cur = acPath then Result := Mot[Min(I, High(Mot))]
  else Result := InOut[Min(I, High(InOut))];
end;

function TState.IndexOfEffect(E: TAnimEffect): Integer;
var
  k: Integer;
begin
  Result := 0;
  if Cur = acEmphasis then begin for k := 0 to High(Emph) do if Emph[k] = E then Result := k; end
  else if Cur = acPath then begin for k := 0 to High(Mot) do if Mot[k] = E then Result := k; end
  else for k := 0 to High(InOut) do if InOut[k] = E then Result := k;
end;

{ the fields into the working copy of the kind that is shown }
function TState.Store: Boolean;
var
  dur, dly, tx, sz, gap: Integer;
begin
  Result := ParseSecs(eDur.Text, dur) and ParseSecs(eDelay.Text, dly);
  sz := StrToIntDef(Trim(eSize.Text), 25);
  gap := StrToIntDef(Trim(eGap.Text), 10);
  Result := Result and (sz >= 1) and (sz <= 300) and (gap >= 1) and (gap <= 100);
  if not Result then Exit;
  Work[Cur].Effect := EffectOfIndex(cE.ItemIndex);
  Work[Cur].Dir := Max(0, cD.ItemIndex);
  Work[Cur].Start := TAnimStart(Max(0, cS.ItemIndex));
  Work[Cur].DurMs := IfThen(dur > 0, dur, DefaultAnimMs);
  Work[Cur].DelayMs := dly;
  tx := Max(0, cP.ItemIndex);
  Work[Cur].ByPara := TextObject and (Cur = acEntrance) and (tx in [1, 4, 5]);
  if tx in [2, 4] then Work[Cur].Split := 1 else if tx in [3, 5] then Work[Cur].Split := 2 else Work[Cur].Split := 0;
  Work[Cur].SplitPct := gap;
  Work[Cur].Dist := sz;
  if Work[Cur].Effect <> aeCustom then Work[Cur].Path := '';
  if (Work[Cur].Effect = aeCustom) and (Work[Cur].Path = '') then Work[Cur].Effect := aeNone;
  WTrig[Cur] := Max(0, cT.ItemIndex);
  WPos[Cur] := Max(1, StrToIntDef(Trim(eOrd.Text), WPos[Cur]));
  if Work[Cur].Effect = aeNone then Work[Cur] := Default(TAnim);
end;

procedure TState.Load;
begin
  FillEffects;
  cE.ItemIndex := IndexOfEffect(Work[Cur].Effect);
  cD.ItemIndex := Work[Cur].Dir and 3;
  cS.ItemIndex := Ord(Work[Cur].Start);
  eDur.Text := SecText(IfThen(Work[Cur].DurMs > 0, Work[Cur].DurMs, DefaultAnimMs));
  eDelay.Text := SecText(Work[Cur].DelayMs);
  if Work[Cur].ByPara and TextObject then cP.ItemIndex := IfThen(Work[Cur].Split = 0, 1, IfThen(Work[Cur].Split = 1, 4, 5))
  else cP.ItemIndex := Work[Cur].Split + IfThen(Work[Cur].Split = 0, 0, 1);
  eSize.Text := IntToStr(IfThen(Work[Cur].Dist > 0, Work[Cur].Dist, 25));
  eGap.Text := IntToStr(IfThen(Work[Cur].SplitPct > 0, Work[Cur].SplitPct, 10));
  cT.ItemIndex := Min(WTrig[Cur], cT.Items.Count - 1);
  eOrd.Text := IntToStr(WPos[Cur]);
  Refresh(nil);
end;

{ what the effect chosen needs: direction, size, text options, the order }
procedure TState.Refresh(Sender: TObject);
var
  e: TAnimEffect;
  tx: Integer;
begin
  e := EffectOfIndex(cE.ItemIndex);
  cD.Enabled := e in [aeFly, aeWipe, aeLine];
  eSize.Enabled := e in [aeLine, aeCircle];
  cP.Enabled := TextObject and (Cur in [acEntrance, acExit]) and (e <> aeNone);
  tx := Max(0, cP.ItemIndex);
  eGap.Enabled := cP.Enabled and (tx >= 2);
  eOrd.Enabled := eOrd.Enabled and (cT.ItemIndex <= 0);
end;

procedure TState.KindSelected(Sender: TObject);
var
  nk: TAnimClass;
begin
  nk := TAnimClass(Max(0, cK.ItemIndex));
  if nk = Cur then Exit;
  if not Store then
  begin
    cK.ItemIndex := Ord(Cur);
    ShowMessage('A time is seconds, for example 0.5.');
    Exit;
  end;
  Cur := nk;
  Load;
end;

function AnimationDialog(Owner: TComponent; var A: TAnimSet; var Pos, Trig: TAnimPos; Names: TStrings; Count: Integer; TextObject, Single: Boolean): Boolean;
var
  st: TState;
  r: TModalResult;
  c: TAnimClass;
  i: Integer;
begin
  Result := False;
  st := TState.Create;
  try
    st.Work := A;
    st.WPos := Pos;
    st.WTrig := Trig;
    st.Names := Names;
    st.TextObject := TextObject;
    for c := Low(TAnimClass) to High(TAnimClass) do
    begin
      if st.Work[c].DurMs <= 0 then st.Work[c].DurMs := DefaultAnimMs;
      if st.WPos[c] <= 0 then st.WPos[c] := Count + 1;
    end;
    st.Cur := acEntrance;
    st.F := TForm.CreateNew(Owner);
    try
      st.F.Scaled := False;
      st.F.Caption := 'Animation';
      st.F.BorderStyle := bsDialog;
      st.F.Position := poOwnerFormCenter;
      st.F.ClientWidth := S_(430);
      st.F.ClientHeight := S_(600);
      ThemeDialog(st.F);
      st.cK := st.Combo('Kind', S_(18), ['Entrance (comes in)', 'Emphasis (while there)', 'Exit (goes out)', 'Motion path']);
      st.cK.OnSelect := @st.KindSelected;
      st.cE := st.Combo('Effect', S_(58), ['None']);
      st.cE.OnSelect := @st.Refresh;
      st.cD := st.Combo('Direction', S_(98), ['Left', 'Top', 'Right', 'Bottom']);
      FlatLabel(st.F, 'Size', S_(20), S_(150));
      st.eSize := FlatField(st.F, S_(150), S_(144), S_(70));
      FlatLabel(st.F, '% of the slide (path)', S_(230), S_(150));
      st.cS := st.Combo('Start', S_(184), ['On click', 'With previous', 'After previous']);
      st.cT := st.Combo('Starts by', S_(224), ['Order of the slide']);
      for i := 0 to Names.Count - 1 do st.cT.Items.Add('Click on ' + Names[i]);
      st.cT.ItemIndex := 0;
      st.cT.OnSelect := @st.Refresh;
      FlatLabel(st.F, 'Duration', S_(20), S_(280));
      st.eDur := FlatField(st.F, S_(150), S_(274), S_(70));
      FlatLabel(st.F, 'seconds', S_(230), S_(280));
      FlatLabel(st.F, 'Delay', S_(20), S_(320));
      st.eDelay := FlatField(st.F, S_(150), S_(314), S_(70));
      FlatLabel(st.F, 'seconds', S_(230), S_(320));
      st.cP := st.Combo('Text', S_(352), ['All at once', 'By paragraph', 'By word', 'By letter', 'By paragraph, by word', 'By paragraph, by letter']);
      st.cP.OnSelect := @st.Refresh;
      FlatLabel(st.F, 'Next word', S_(20), S_(400));
      st.eGap := FlatField(st.F, S_(150), S_(394), S_(70));
      FlatLabel(st.F, '% of the duration later', S_(230), S_(400));
      FlatLabel(st.F, 'Order', S_(20), S_(440));
      st.eOrd := FlatField(st.F, S_(150), S_(434), S_(70));
      st.eOrd.Enabled := Single;
      FlatLabel(st.F, 'of ' + IntToStr(Count) + ' now', S_(230), S_(440));
      FlatLabel(st.F, 'Effects come in this order, one click each.', S_(20), S_(480));
      FlatLabel(st.F, 'With/After previous: no click.', S_(20), S_(502));
      FlatLabel(st.F, 'Starts by a click on an object: in the show only.', S_(20), S_(524));
      FlatButton(st.F, 'OK', S_(250), S_(556), S_(76), True, mrOk);
      FlatButton(st.F, 'Cancel', S_(334), S_(556), S_(76), False, mrCancel);
      st.Load;
      repeat
        r := st.F.ShowModal;
        if r <> mrOk then Break;
        if not st.Store then
        begin
          ShowMessage('Check the numbers: times are seconds, for example 0.5; size 1-300; the gap 1-100.');
          Continue;
        end;
        A := st.Work;
        Pos := st.WPos;
        Trig := st.WTrig;
        Result := True;
        Break;
      until False;
      CloseFlatPopups;
    finally
      st.F.Free;
    end;
  finally
    st.Free;
  end;
end;

end.
