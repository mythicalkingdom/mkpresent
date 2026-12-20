unit uSplitDlg;
{$mode objfpc}{$H+}
{ Insert from a helper: how the text is spread over new slides, and with which layout. }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, LCLType, BCButton, uTheme, uFlat, uSlideHelper;

function SplitDialog(Owner: TComponent; var Opt: TSplitOptions; Layouts: TStrings): Boolean;

implementation

function SplitDialog(Owner: TComponent; var Opt: TSplitOptions; Layouts: TStrings): Boolean;
var
  f: TForm;
  cMode, cLayout: TFlatCombo;
  eCount: TEdit;
  n: Integer;
begin
  Result := False;
  f := TForm.CreateNew(Owner);
  try
    f.Scaled := False;
    f.Caption := 'Insert as Slides';
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(440);
    f.ClientHeight := S_(250);
    ThemeDialog(f);
    FlatLabel(f, 'Spread the text over', S_(20), S_(20));
    cMode := TFlatCombo.Create(f);
    cMode.Parent := f;
    cMode.SetBounds(S_(20), S_(44), S_(400), S_(32));
    cMode.Items.Add('One slide with all of it');
    cMode.Items.Add('One slide for each paragraph');
    cMode.Items.Add('A number of paragraphs on each slide');
    cMode.ItemIndex := Ord(Opt.Mode);
    FlatLabel(f, 'Paragraphs on a slide', S_(20), S_(94));
    eCount := FlatField(f, S_(250), S_(88), S_(80));
    eCount.Text := IntToStr(Opt.Count);
    FlatLabel(f, 'Layout of the new slides', S_(20), S_(140));
    cLayout := TFlatCombo.Create(f);
    cLayout.Parent := f;
    cLayout.SetBounds(S_(250), S_(134), S_(170), S_(32));
    cLayout.Items.Assign(Layouts);
    cLayout.ItemIndex := Layouts.IndexOf(Opt.Layout);
    FlatLabel(f, 'A helper that decides the slides itself chooses its own layouts.', S_(20), S_(184));
    FlatButton(f, 'OK', S_(240), S_(206), S_(86), True, mrOk);
    FlatButton(f, 'Cancel', S_(334), S_(206), S_(86), False, mrCancel);
    if f.ShowModal <> mrOk then Exit;
    CloseFlatPopups;
    if cMode.ItemIndex >= 0 then Opt.Mode := TSplitMode(cMode.ItemIndex);
    n := StrToIntDef(Trim(eCount.Text), Opt.Count);
    if n < 1 then n := 1;
    Opt.Count := n;
    if cLayout.ItemIndex >= 0 then Opt.Layout := Layouts[cLayout.ItemIndex];
    Result := True;
  finally
    f.Free;
  end;
end;

end.
