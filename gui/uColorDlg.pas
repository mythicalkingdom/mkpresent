unit uColorDlg;
{$mode objfpc}{$H+}
{ Choosing a colour: one of the colours of the deck's theme (it follows the theme when that changes), a colour of its own,
  or none. }

interface

uses
  Classes, SysUtils, Graphics, Forms, Controls, StdCtrls, ExtCtrls, Dialogs, LCLType, BCButton, uTheme, uFlat, uSlide;

type
  TColorChoice = record
    Slot: Integer;          { 0..7: a colour of the theme; -1: Color is its own }
    Color: Cardinal;        { $RRGGBB }
    None: Boolean;
  end;

{ Cur is what it is now (the slot is marked) }
function ColorChoiceDialog(Owner: TComponent; const Title: string; const Theme: TDeckTheme; AllowNone: Boolean;
  const Cur: TColorChoice; out Choice: TColorChoice): Boolean;

implementation

type
  TColorForm = class(TForm)
  public
    Theme: TDeckTheme;
    Pick: TColorChoice;
    procedure SwatchClick(Sender: TObject);
    procedure CustomClick(Sender: TObject);
    procedure NoneClick(Sender: TObject);
  end;

function ToTColor(C: Cardinal): TColor;
begin
  Result := RGBToColor((C shr 16) and $FF, (C shr 8) and $FF, C and $FF);
end;

procedure TColorForm.SwatchClick(Sender: TObject);
begin
  Pick.Slot := TComponent(Sender).Tag;
  Pick.Color := Theme.Colors[Pick.Slot];
  Pick.None := False;
  ModalResult := mrOk;
end;

procedure TColorForm.CustomClick(Sender: TObject);
var
  cd: TColorDialog;
begin
  cd := TColorDialog.Create(Self);
  try
    cd.Color := ToTColor(Pick.Color);
    if cd.Execute then
    begin
      Pick.Slot := -1;
      Pick.Color := (Cardinal(Red(cd.Color)) shl 16) or (Cardinal(Green(cd.Color)) shl 8) or Blue(cd.Color);
      Pick.None := False;
      ModalResult := mrOk;
    end;
  finally
    cd.Free;
  end;
end;

procedure TColorForm.NoneClick(Sender: TObject);
begin
  Pick.None := True;
  ModalResult := mrOk;
end;

function ColorChoiceDialog(Owner: TComponent; const Title: string; const Theme: TDeckTheme; AllowNone: Boolean;
  const Cur: TColorChoice; out Choice: TColorChoice): Boolean;
var
  f: TColorForm;
  i, x, y: Integer;
  p: TPanel;
  b: TBCButton;
begin
  Result := False;
  Choice := Cur;
  f := TColorForm.CreateNew(Owner);
  try
    f.Scaled := False;
    f.Caption := Title;
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(400);
    f.ClientHeight := S_(240);
    ThemeDialog(f);
    f.Theme := Theme;
    f.Pick := Cur;
    FlatLabel(f, 'Colours of the theme (they follow it when it changes)', S_(20), S_(14));
    for i := 0 to 7 do
    begin
      x := S_(20) + (i mod 4) * S_(94);
      y := S_(44) + (i div 4) * S_(66);
      p := TPanel.Create(f);
      p.Parent := f;
      p.SetBounds(x, y, S_(84), S_(34));
      p.BevelOuter := bvNone;
      p.ParentBackground := False;
      p.Color := ToTColor(Theme.Colors[i]);
      p.Tag := i;
      p.Cursor := crHandPoint;
      p.OnClick := @f.SwatchClick;
      p.BorderStyle := bsSingle;
      if (not Cur.None) and (Cur.Slot = i) then
      begin
        p.BevelOuter := bvLowered;
        p.BevelWidth := 3;
      end;
      FlatLabel(f, ThemeColorName(i), x, y + S_(38));
    end;
    b := FlatButton(f, 'Custom Colour...', S_(20), S_(184), S_(140), False);
    b.OnClick := @f.CustomClick;
    if AllowNone then
    begin
      b := FlatButton(f, 'None', S_(168), S_(184), S_(70), False);
      b.OnClick := @f.NoneClick;
    end;
    FlatButton(f, 'Cancel', S_(294), S_(184), S_(86), False, mrCancel);
    if f.ShowModal <> mrOk then Exit;
    CloseFlatPopups;
    Choice := f.Pick;
    Result := True;
  finally
    f.Free;
  end;
end;

end.
