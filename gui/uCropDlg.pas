unit uCropDlg;
{$mode objfpc}{$H+}
{ How much of a picture is cut away on each side, in per cent. }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, Dialogs, LCLType, uTheme, uFlat;

{ Crop: left, top, right, bottom in 1/100000 of the picture. False when cancelled. }
function CropDialog(Owner: TComponent; var Crop: array of Integer): Boolean;

implementation

type
  TEnterKey = class
    procedure KeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
  end;

procedure TEnterKey.KeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_RETURN then
  begin
    (GetParentForm(Sender as TControl)).ModalResult := mrOk;
    Key := 0;
  end;
end;

var
  EnterKey: TEnterKey;

function PercentText(V: Integer): string;
begin
  Result := FormatFloat('0.##', V / 1000, DefaultFormatSettings);
end;

function ParsePercent(const S: string; out V: Integer): Boolean;
var
  d: Double;
  t: string;
begin
  t := StringReplace(Trim(S), ',', '.', []);
  if t = '' then begin V := 0; Exit(True); end;
  Result := TryStrToFloat(t, d, DefaultFormatSettings) and (d >= 0) and (d < 95);
  if Result then V := Round(d * 1000);
end;

function CropDialog(Owner: TComponent; var Crop: array of Integer): Boolean;
const
  Names: array[0..3] of string = ('Left', 'Top', 'Right', 'Bottom');
var
  f: TForm;
  e: array[0..3] of TEdit;
  v: array[0..3] of Integer;
  i: Integer;
  ok, good: Boolean;
begin
  Result := False;
  f := TForm.CreateNew(Owner);
  try
    f.Scaled := False;
    f.Caption := 'Crop Picture';
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(420);
    ThemeDialog(f);
    for i := 0 to 3 do
    begin
      FlatLabel(f, Names[i] + ' (%)', S_(20 + (i mod 2) * 200), S_(26 + (i div 2) * 52));
      e[i] := FlatField(f, S_(100 + (i mod 2) * 200), S_(20 + (i div 2) * 52), S_(80));
      e[i].Text := PercentText(Crop[i]);
      e[i].OnKeyDown := @EnterKey.KeyDown;
    end;
    FlatLabel(f, 'Cut away on each side. All 0: no crop.', S_(20), S_(126));
    f.ClientHeight := S_(212);
    FlatButton(f, 'OK', S_(220), S_(162), S_(86), True, mrOk);
    FlatButton(f, 'Cancel', S_(314), S_(162), S_(86), False, mrCancel);
    f.ActiveControl := e[0];
    repeat
      ok := True;
      if f.ShowModal <> mrOk then Break;
      good := True;
      for i := 0 to 3 do good := good and ParsePercent(e[i].Text, v[i]);
      if good and ((v[0] + v[2] >= 95000) or (v[1] + v[3] >= 95000)) then good := False;
      if not good then
      begin
        ShowMessage('Each side is a number from 0 to 95, and two opposite sides must leave some picture.');
        ok := False;
      end
      else
      begin
        for i := 0 to 3 do Crop[i] := v[i];
        Result := True;
      end;
    until ok;
    CloseFlatPopups;
  finally
    f.Free;
  end;
end;

initialization
  EnterKey := TEnterKey.Create;
finalization
  EnterKey.Free;
end.
