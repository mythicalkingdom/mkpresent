unit uTransDlg;
{$mode objfpc}{$H+}
{ Slide > Transition: how the slide arrives in the slide show, and whether the show goes on by itself. }

interface

uses
  Classes, SysUtils, Math, Forms, Controls, StdCtrls, uTheme, uFlat, uSlide;

type
  TTransChoice = record
    Kind: TTransKind;
    Dir: TTransDir;
    Speed: TTransSpeed;
    AdvanceSecs: Integer;
    AllSlides: Boolean;
  end;

function TransitionDialog(Owner: TComponent; var Choice: TTransChoice): Boolean;

implementation

function TransitionDialog(Owner: TComponent; var Choice: TTransChoice): Boolean;
var
  f: TForm;
  cK, cD, cS: TFlatCombo;
  eA: TEdit;
  r: TModalResult;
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
    f.Caption := 'Transition';
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(410);
    f.ClientHeight := S_(270);
    ThemeDialog(f);
    cK := Combo('Effect', S_(18), ['None', 'Fade', 'Dissolve', 'Push', 'Wipe', 'Cover'], Ord(Choice.Kind));
    cD := Combo('Comes from', S_(58), ['Left', 'Right', 'Top', 'Bottom'], Ord(Choice.Dir));
    cS := Combo('Speed', S_(98), ['Slow', 'Medium', 'Fast'], Ord(Choice.Speed));
    FlatLabel(f, 'Go on after', S_(20), S_(144));
    eA := FlatField(f, S_(150), S_(138), S_(70));
    eA.Text := IntToStr(Choice.AdvanceSecs);
    FlatLabel(f, 'seconds (0 = on click)', S_(230), S_(144));
    FlatButton(f, 'This Slide', S_(110), S_(216), S_(100), True, mrOk);
    FlatButton(f, 'All Slides', S_(218), S_(216), S_(100), False, mrYes);
    FlatButton(f, 'Cancel', S_(326), S_(216), S_(70), False, mrCancel);
    r := f.ShowModal;
    CloseFlatPopups;
    if (r <> mrOk) and (r <> mrYes) then Exit;
    Choice.Kind := TTransKind(Max(0, cK.ItemIndex));
    Choice.Dir := TTransDir(Max(0, cD.ItemIndex));
    Choice.Speed := TTransSpeed(Max(0, cS.ItemIndex));
    Choice.AdvanceSecs := Max(0, StrToIntDef(Trim(eA.Text), 0));
    Choice.AllSlides := r = mrYes;
    Result := True;
  finally
    f.Free;
  end;
end;

end.
