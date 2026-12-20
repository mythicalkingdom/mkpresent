program md2pptx;
{$mode objfpc}{$H+}
{ md2pptx in.md|in.odp out.pptx : a command line check of the PPTX export }
uses SysUtils, Classes, uSlide, uSlideMd, uOdp, uPptxOut, uSlidePdf;
var d: TDeck; rep, w: TStringList;
begin
  d := TDeck.Create; rep := TStringList.Create; w := TStringList.Create;
  if LowerCase(ExtractFileExt(ParamStr(1))) = '.odp' then LoadOdp(d, ParamStr(1), w)
  else ImportOutlineFile(d, ParamStr(1), DefaultOutlineOptions);
  SavePptx(d, ParamStr(2), rep);
  if ParamCount > 2 then ExportDeckPdf(d, ParamStr(3));
  Write(rep.Text);
end.
