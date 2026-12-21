unit uTableDlg;
{$mode objfpc}{$H+}
{ Insert > Table: how many rows and columns. }

interface

uses
  Classes, SysUtils, Math, Forms, Controls, StdCtrls, uTheme, uFlat;

function TableDialog(Owner: TComponent; var Rows, Cols: Integer): Boolean;

implementation

function TableDialog(Owner: TComponent; var Rows, Cols: Integer): Boolean;
var
  f: TForm;
  eR, eC: TEdit;
begin
  Result := False;
  f := TForm.CreateNew(Owner);
  try
    f.Scaled := False;
    f.Caption := 'Insert Table';
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(300);
    f.ClientHeight := S_(160);
    ThemeDialog(f);
    FlatLabel(f, 'Rows', S_(20), S_(26));
    eR := FlatField(f, S_(110), S_(20), S_(70));
    eR.Text := IntToStr(Rows);
    FlatLabel(f, 'Columns', S_(20), S_(66));
    eC := FlatField(f, S_(110), S_(60), S_(70));
    eC.Text := IntToStr(Cols);
    FlatButton(f, 'Insert', S_(110), S_(112), S_(80), True, mrOk);
    FlatButton(f, 'Cancel', S_(200), S_(112), S_(80), False, mrCancel);
    if f.ShowModal <> mrOk then Exit;
    Rows := Max(1, Min(30, StrToIntDef(Trim(eR.Text), 3)));
    Cols := Max(1, Min(12, StrToIntDef(Trim(eC.Text), 3)));
    Result := True;
  finally
    f.Free;
  end;
end;

end.
