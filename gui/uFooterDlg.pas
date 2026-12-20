unit uFooterDlg;
{$mode objfpc}{$H+}
{ Insert > Header and Footer: whether a slide shows its number, the date and a footer text. }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, LCLType, BCButton, uTheme, uFlat;

type
  TFooterChoice = record
    Number, Date, Footer: Boolean;
    FooterText: string;
    AllSlides: Boolean;
  end;

{ Has*: whether the layout of the slide has a place for it (a choice without a place is disabled) }
function FooterDialog(Owner: TComponent; HasNumber, HasDate, HasFooter: Boolean; var Choice: TFooterChoice): Boolean;

implementation

function FooterDialog(Owner: TComponent; HasNumber, HasDate, HasFooter: Boolean; var Choice: TFooterChoice): Boolean;
var
  f: TForm;
  cN, cD, cF: TCheckBox;
  eF: TEdit;
  r: TModalResult;
  function Check(const Cap: string; y: Integer; Has, On: Boolean): TCheckBox;
  begin
    Result := TCheckBox.Create(f);
    Result.Parent := f;
    Result.Caption := Cap;
    Result.Font.Height := -S_(15);
    Result.Enabled := Has;
    Result.Checked := Has and On;
    Result.SetBounds(S_(20), y, S_(300), S_(24));
  end;
begin
  Result := False;
  f := TForm.CreateNew(Owner);
  try
    f.Scaled := False;
    f.Caption := 'Header and Footer';
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(440);
    f.ClientHeight := S_(250);
    ThemeDialog(f);
    FlatLabel(f, 'Show on the slide', S_(20), S_(14));
    cN := Check('Slide number', S_(44), HasNumber, Choice.Number);
    cD := Check('Date', S_(74), HasDate, Choice.Date);
    cF := Check('Footer text', S_(104), HasFooter, Choice.Footer);
    eF := FlatField(f, S_(40), S_(134), S_(380));
    eF.Text := Choice.FooterText;
    eF.Enabled := HasFooter;
    if not (HasNumber or HasDate or HasFooter) then
      FlatLabel(f, 'The layout of this slide has no place for them (Master > Edit Master and Layouts).', S_(20), S_(172));
    FlatButton(f, 'This Slide', S_(130), S_(200), S_(100), True, mrOk);
    FlatButton(f, 'All Slides', S_(238), S_(200), S_(100), False, mrYes);
    FlatButton(f, 'Cancel', S_(346), S_(200), S_(80), False, mrCancel);
    r := f.ShowModal;
    CloseFlatPopups;
    if (r <> mrOk) and (r <> mrYes) then Exit;
    Choice.Number := cN.Checked;
    Choice.Date := cD.Checked;
    Choice.Footer := cF.Checked;
    Choice.FooterText := Trim(eF.Text);
    Choice.AllSlides := r = mrYes;
    Result := True;
  finally
    f.Free;
  end;
end;

end.
