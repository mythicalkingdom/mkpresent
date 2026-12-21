unit uLineDlg;
{$mode objfpc}{$H+}
{ Shape > Outline Style: how thick an outline is and whether it is solid, dashed or dotted. }

interface

uses
  Classes, SysUtils, Math, Forms, Controls, StdCtrls, Dialogs, uTheme, uFlat, uSlide;

{ WidthPt: the thickness in points; Dash: the pattern. False when cancelled. }
function LineStyleDialog(Owner: TComponent; var WidthPt: Double; var Dash: TLineDash): Boolean;

implementation

function LineStyleDialog(Owner: TComponent; var WidthPt: Double; var Dash: TLineDash): Boolean;
var
  f: TForm;
  eW: TEdit;
  cD: TFlatCombo;
  d: Double;
  ok: Boolean;
begin
  Result := False;
  f := TForm.CreateNew(Owner);
  try
    f.Scaled := False;
    f.Caption := 'Outline Style';
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(380);
    f.ClientHeight := S_(190);
    ThemeDialog(f);
    FlatLabel(f, 'Thickness', S_(20), S_(26));
    eW := FlatField(f, S_(120), S_(20), S_(80));
    eW.Text := FormatFloat('0.##', WidthPt, DefaultFormatSettings);
    FlatLabel(f, 'points', S_(210), S_(26));
    FlatLabel(f, 'Pattern', S_(20), S_(76));
    cD := TFlatCombo.Create(f);
    cD.Parent := f;
    cD.SetBounds(S_(120), S_(70), S_(240), S_(32));
    cD.Items.Add('Solid');
    cD.Items.Add('Dashes');
    cD.Items.Add('Dots');
    cD.Items.Add('Dash and dot');
    cD.Items.Add('Long dashes');
    cD.ItemIndex := Ord(Dash);
    FlatButton(f, 'OK', S_(190), S_(130), S_(80), True, mrOk);
    FlatButton(f, 'Cancel', S_(280), S_(130), S_(80), False, mrCancel);
    f.ActiveControl := eW;
    repeat
      ok := True;
      if f.ShowModal <> mrOk then Break;
      if not (TryStrToFloat(StringReplace(Trim(eW.Text), ',', '.', []), d, DefaultFormatSettings) and (d >= 0.25) and (d <= 100)) then
      begin
        ShowMessage('The thickness is a number of points from 0.25 to 100.');
        ok := False;
      end
      else
      begin
        WidthPt := d;
        Dash := TLineDash(Max(0, cD.ItemIndex));
        Result := True;
      end;
    until ok;
    CloseFlatPopups;
  finally
    f.Free;
  end;
end;

end.
