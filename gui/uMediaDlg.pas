unit uMediaDlg;
{$mode objfpc}{$H+}
{ The times of a video or sound: where it starts and where it stops. }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, Dialogs, LCLType, uTheme, uFlat, uMedia;

{ StartMs, EndMs: milliseconds; EndMs 0 = to the end. False when cancelled. }
function MediaTimesDialog(Owner: TComponent; var StartMs, EndMs: Integer): Boolean;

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

function MediaTimesDialog(Owner: TComponent; var StartMs, EndMs: Integer): Boolean;
var
  f: TForm;
  eStart, eEnd: TEdit;
  s, e: Integer;
  ok: Boolean;
begin
  Result := False;
  f := TForm.CreateNew(Owner);
  try
    f.Scaled := False;
    f.Caption := 'Video and Sound Times';
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(500);
    ThemeDialog(f);
    FlatLabel(f, 'Start at', S_(20), S_(26));
    eStart := FlatField(f, S_(120), S_(20), S_(120));
    eStart.Text := FormatMediaTime(StartMs);
    eStart.OnKeyDown := @EnterKey.KeyDown;
    FlatLabel(f, 'End at', S_(20), S_(78));
    eEnd := FlatField(f, S_(120), S_(72), S_(120));
    eEnd.Text := FormatMediaTime(EndMs);
    eEnd.OnKeyDown := @EnterKey.KeyDown;
    FlatLabel(f, 'Seconds (90) or minutes:seconds (1:30). Empty: the whole file.', S_(20), S_(122));
    f.ClientHeight := S_(210);
    FlatButton(f, 'OK', S_(300), S_(160), S_(86), True, mrOk);
    FlatButton(f, 'Cancel', S_(394), S_(160), S_(86), False, mrCancel);
    f.ActiveControl := eStart;
    repeat
      ok := True;
      if f.ShowModal <> mrOk then Break;
      if not ParseMediaTime(eStart.Text, s) or not ParseMediaTime(eEnd.Text, e) then
      begin
        ShowMessage('A time is seconds (90) or minutes:seconds (1:30).');
        ok := False;
      end
      else if (e > 0) and (e <= s) then
      begin
        ShowMessage('The end must be after the start.');
        ok := False;
      end
      else
      begin
        StartMs := s;
        EndMs := e;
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
