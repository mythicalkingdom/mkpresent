unit uThemeDlg;
{$mode objfpc}{$H+}
{ The theme of a deck: eight named colours and the heading and body fonts. }

interface

uses
  Classes, SysUtils, Graphics, Forms, Controls, StdCtrls, ExtCtrls, Dialogs, LCLType, BCButton, uTheme, uFlat, uSlide;

function ThemeEditDialog(Owner: TComponent; var T: TDeckTheme): Boolean;

implementation

type
  TThemeForm = class(TForm)
  public
    Swatch: array[0..7] of TPanel;
    Hex: array[0..7] of TEdit;
    Head, Body: TFlatCombo;
    Busy: Boolean;
    procedure SwatchClick(Sender: TObject);
    procedure HexChange(Sender: TObject);
    procedure ResetClick(Sender: TObject);
    procedure Show_(const T: TDeckTheme);
  end;

function ToTColor(C: Cardinal): TColor;
begin
  Result := RGBToColor((C shr 16) and $FF, (C shr 8) and $FF, C and $FF);
end;

function FromTColor(C: TColor): Cardinal;
begin
  Result := (Cardinal(Red(C)) shl 16) or (Cardinal(Green(C)) shl 8) or Blue(C);
end;

procedure TThemeForm.Show_(const T: TDeckTheme);
var
  i: Integer;
begin
  Busy := True;
  for i := 0 to 7 do
  begin
    Swatch[i].Color := ToTColor(T.Colors[i]);
    Hex[i].Text := IntToHex(T.Colors[i], 6);
  end;
  Head.Text := T.HeadFont;
  Body.Text := T.BodyFont;
  Busy := False;
end;

procedure TThemeForm.SwatchClick(Sender: TObject);
var
  cd: TColorDialog;
  i: Integer;
begin
  i := TComponent(Sender).Tag;
  cd := TColorDialog.Create(Self);
  try
    cd.Color := Swatch[i].Color;
    if cd.Execute then
    begin
      Swatch[i].Color := cd.Color;
      Busy := True;
      Hex[i].Text := IntToHex(FromTColor(cd.Color), 6);
      Busy := False;
    end;
  finally
    cd.Free;
  end;
end;

procedure TThemeForm.HexChange(Sender: TObject);
var
  i: Integer;
  v: Int64;
begin
  if Busy then Exit;
  i := TComponent(Sender).Tag;
  if (Length(Hex[i].Text) = 6) and TryStrToInt64('$' + Hex[i].Text, v) then Swatch[i].Color := ToTColor(v);
end;

procedure TThemeForm.ResetClick(Sender: TObject);
begin
  Show_(DefaultTheme);
end;

function ThemeEditDialog(Owner: TComponent; var T: TDeckTheme): Boolean;
var
  f: TThemeForm;
  i: Integer;
  v: Int64;
  b: TBCButton;
  y: Integer;
begin
  Result := False;
  f := TThemeForm.CreateNew(Owner);
  try
    f.Scaled := False;
    f.Caption := 'Theme';
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(460);
    f.ClientHeight := S_(500);
    ThemeDialog(f);
    FlatLabel(f, 'Colours', S_(20), S_(14));
    for i := 0 to 7 do
    begin
      y := S_(46) + i * S_(34);
      FlatLabel(f, ThemeColorName(i), S_(20), y + S_(5));
      f.Swatch[i] := TPanel.Create(f);
      f.Swatch[i].Parent := f;
      f.Swatch[i].SetBounds(S_(150), y, S_(60), S_(26));
      f.Swatch[i].BevelOuter := bvNone;
      f.Swatch[i].BorderStyle := bsSingle;
      f.Swatch[i].ParentBackground := False;
      f.Swatch[i].Tag := i;
      f.Swatch[i].Cursor := crHandPoint;
      f.Swatch[i].OnClick := @f.SwatchClick;
      f.Hex[i] := FlatField(f, S_(224), y, S_(100));
      f.Hex[i].Tag := i;
      f.Hex[i].MaxLength := 6;
      f.Hex[i].OnChange := @f.HexChange;
    end;
    y := S_(46) + 8 * S_(34) + S_(10);
    FlatLabel(f, 'Heading font', S_(20), y + S_(5));
    f.Head := TFlatCombo.Create(f);
    f.Head.Parent := f;
    f.Head.SetBounds(S_(150), y, S_(290), S_(32));
    f.Head.Items.Assign(Screen.Fonts);
    f.Head.Editable := True;
    Inc(y, S_(40));
    FlatLabel(f, 'Body font', S_(20), y + S_(5));
    f.Body := TFlatCombo.Create(f);
    f.Body.Parent := f;
    f.Body.SetBounds(S_(150), y, S_(290), S_(32));
    f.Body.Items.Assign(Screen.Fonts);
    f.Body.Editable := True;
    FlatLabel(f, 'Whatever uses a colour or font follows its change.', S_(20), S_(412));
    b := FlatButton(f, 'Standard Theme', S_(20), S_(452), S_(140), False);
    b.OnClick := @f.ResetClick;
    FlatButton(f, 'OK', S_(262), S_(452), S_(86), True, mrOk);
    FlatButton(f, 'Cancel', S_(356), S_(452), S_(86), False, mrCancel);
    f.Show_(T);
    if f.ShowModal <> mrOk then Exit;
    CloseFlatPopups;
    for i := 0 to 7 do
      if (Length(f.Hex[i].Text) = 6) and TryStrToInt64('$' + f.Hex[i].Text, v) then T.Colors[i] := v;
    if Trim(f.Head.Text) <> '' then T.HeadFont := Trim(f.Head.Text);
    if Trim(f.Body.Text) <> '' then T.BodyFont := Trim(f.Body.Text);
    Result := True;
  finally
    f.Free;
  end;
end;

end.
