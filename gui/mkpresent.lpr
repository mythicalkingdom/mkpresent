program mkpresent;
{$mode objfpc}{$H+}
{ mkpresent - a presentation program (Lazarus / LCL), the sibling of mkwrite }
uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Interfaces, Forms, uPresentMain;

var
  MainForm: TMainForm;

begin
  RequireDerivedFormResource := False;
  Application.Title := 'mkpresent';
  Application.Initialize;
  Application.CreateForm(TMainForm, MainForm);
  Application.Run;
end.
