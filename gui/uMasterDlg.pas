unit uMasterDlg;
{$mode objfpc}{$H+}
{ Choosing the master of a slide, or of all slides. }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, LCLType, BCButton, uTheme, uFlat;

{ AllSlides: the second button was used }
function MasterChoiceDialog(Owner: TComponent; Names: TStrings; const Current: string; out Chosen: string;
  out AllSlides: Boolean): Boolean;

implementation

function MasterChoiceDialog(Owner: TComponent; Names: TStrings; const Current: string; out Chosen: string;
  out AllSlides: Boolean): Boolean;
var
  f: TForm;
  c: TFlatCombo;
  r: TModalResult;
begin
  Result := False;
  Chosen := Current;
  AllSlides := False;
  f := TForm.CreateNew(Owner);
  try
    f.Scaled := False;
    f.Caption := 'Master';
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(440);
    f.ClientHeight := S_(160);
    ThemeDialog(f);
    FlatLabel(f, 'Master for the slide', S_(20), S_(20));
    c := TFlatCombo.Create(f);
    c.Parent := f;
    c.SetBounds(S_(20), S_(46), S_(400), S_(32));
    c.Items.Assign(Names);
    c.ItemIndex := Names.IndexOf(Current);
    FlatButton(f, 'This Slide', S_(130), S_(106), S_(100), True, mrOk);
    FlatButton(f, 'All Slides', S_(238), S_(106), S_(100), False, mrYes);
    FlatButton(f, 'Cancel', S_(346), S_(106), S_(80), False, mrCancel);
    r := f.ShowModal;
    CloseFlatPopups;
    if (r <> mrOk) and (r <> mrYes) then Exit;
    if c.ItemIndex < 0 then Exit;
    Chosen := Names[c.ItemIndex];
    AllSlides := r = mrYes;
    Result := True;
  finally
    f.Free;
  end;
end;

end.
