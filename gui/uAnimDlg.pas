unit uAnimDlg;
{$mode objfpc}{$H+}
{ Arrange > Animation: how the selected objects come onto the slide in the show. }

interface

uses
  Classes, SysUtils, Math, Forms, Controls, StdCtrls, Dialogs, uTheme, uFlat, uSlide, uAnim;

{ A: the effect now (aeNone: none); Pos: its place among the Count animations of the slide (1..Count, for a new one Count + 1);
  TextObject: the object is a text with several paragraphs (it can come paragraph by paragraph); Single: one object is selected
  (the order can be set). False when cancelled. }
function AnimationDialog(Owner: TComponent; var A: TAnim; var Pos: Integer; Count: Integer; TextObject, Single: Boolean): Boolean;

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

function AnimationDialog(Owner: TComponent; var A: TAnim; var Pos: Integer; Count: Integer; TextObject, Single: Boolean): Boolean;
var
  f: TForm;
  cE, cD, cS, cP: TFlatCombo;
  eDur, eDelay, eOrd: TEdit;
  r: TModalResult;
  dur, dly, ord_: Integer;
  ok: Boolean;
  function Combo(const Cap: string; y: Integer; const Items: array of string; Idx: Integer): TFlatCombo;
  var
    i: Integer;
  begin
    FlatLabel(f, Cap, S_(20), y + S_(6));
    Result := TFlatCombo.Create(f);
    Result.Parent := f;
    Result.SetBounds(S_(150), y, S_(230), S_(32));
    for i := 0 to High(Items) do Result.Items.Add(Items[i]);
    Result.ItemIndex := Idx;
  end;
begin
  Result := False;
  f := TForm.CreateNew(Owner);
  try
    f.Scaled := False;
    f.Caption := 'Animation';
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(410);
    f.ClientHeight := S_(400);
    ThemeDialog(f);
    cE := Combo('Effect', S_(18), ['None', 'Appear', 'Fade', 'Fly In', 'Wipe', 'Zoom'], Ord(A.Effect));
    cD := Combo('Comes from', S_(58), ['Left', 'Top', 'Right', 'Bottom'], A.Dir and 3);
    cS := Combo('Start', S_(98), ['On click', 'With previous', 'After previous'], Ord(A.Start));
    FlatLabel(f, 'Duration', S_(20), S_(150));
    eDur := FlatField(f, S_(150), S_(144), S_(70));
    eDur.Text := SecText(A.DurMs);
    FlatLabel(f, 'seconds', S_(230), S_(150));
    FlatLabel(f, 'Delay', S_(20), S_(190));
    eDelay := FlatField(f, S_(150), S_(184), S_(70));
    eDelay.Text := SecText(A.DelayMs);
    FlatLabel(f, 'seconds', S_(230), S_(190));
    cP := Combo('Text', S_(222), ['All at once', 'By paragraph'], Ord(A.ByPara and TextObject));
    cP.Enabled := TextObject;
    FlatLabel(f, 'Order', S_(20), S_(270));
    eOrd := FlatField(f, S_(150), S_(264), S_(70));
    eOrd.Text := IntToStr(Pos);
    eOrd.Enabled := Single;
    FlatLabel(f, 'of ' + IntToStr(Max(Count, Pos)) + ' in this slide', S_(230), S_(270));
    FlatLabel(f, 'Effects come in this order, one click each.', S_(20), S_(304));
    FlatLabel(f, 'With/After previous: no click.', S_(20), S_(326));
    FlatButton(f, 'OK', S_(230), S_(350), S_(76), True, mrOk);
    FlatButton(f, 'Cancel', S_(314), S_(350), S_(76), False, mrCancel);
    repeat
      ok := True;
      r := f.ShowModal;
      if r <> mrOk then Break;
      if not (ParseSecs(eDur.Text, dur) and ParseSecs(eDelay.Text, dly)) then
      begin
        ShowMessage('A time is seconds, for example 0.5.');
        ok := False;
        Continue;
      end;
      ord_ := StrToIntDef(Trim(eOrd.Text), Pos);
      A.Effect := TAnimEffect(Max(0, cE.ItemIndex));
      A.Dir := Max(0, cD.ItemIndex);
      A.Start := TAnimStart(Max(0, cS.ItemIndex));
      A.DurMs := IfThen(dur > 0, dur, DefaultAnimMs);
      A.DelayMs := dly;
      A.ByPara := TextObject and (cP.ItemIndex = 1);
      Pos := Max(1, ord_);
      Result := True;
    until ok;
    CloseFlatPopups;
  finally
    f.Free;
  end;
end;

end.
