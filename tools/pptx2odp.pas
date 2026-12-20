program pptx2odp;
{$mode objfpc}{$H+}
{ pptx2odp in.pptx out.odp|out.pdf : a command line check of the PPTX import }
uses SysUtils, Classes, uSlide, uOdp, uPptxIn, uSlidePdf;
var d: TDeck; rep: TStringList;
begin
  d := TDeck.Create; rep := TStringList.Create;
  LoadPptx(d, ParamStr(1), rep);
  if LowerCase(ExtractFileExt(ParamStr(2))) = '.pdf' then ExportDeckPdf(d, ParamStr(2)) else SaveOdp(d, ParamStr(2));
  Write(rep.Text);
  WriteLn(d.SlideCount, ' slides, ', d.MasterCount, ' masters');
end.
