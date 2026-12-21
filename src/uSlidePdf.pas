unit uSlidePdf;
{$mode objfpc}{$H+}
{ PDF export of a deck: one page per slide, the page as big as the slide. Text frames are laid out with uLayout (as a
  flat strip as wide as the frame), measured with the real TrueType fonts they are written with, the same way
  MKWrite's uPdf does it for pages.

  TECH DEBT: the font lookup, the measurer and the line drawing below are adapted copies of the private parts of
  mkwrite's uPdf. They are to be replaced by the shared unit when the common source folder exists (docs/DESIGN.md). }

interface

uses SysUtils, Classes, uRich, uLayout, uSlide, uFontMeasure;

type
  ESlidePdfError = EFontError;

  TSlidePdfOptions = record
    IncludeHidden: Boolean;      { hidden slides are skipped unless this is set }
  end;

procedure ExportDeckPdf(Deck: TDeck; const FileName: string); overload;
procedure ExportDeckPdf(Deck: TDeck; const FileName: string; const Opt: TSlidePdfOptions); overload;

implementation

uses Math, fppdf, fpttf, FPImage, FPReadPNG, FPReadJPEG, uAutofit;

const
  PxToPt = 0.75;          { layout pixels are 1/96 inch, PDF points are 1/72 inch }

type
  TSlideWriter = class
  private
    FPdf: TPDFDocument;
    FFonts: TPdfFonts;
    FMeas: TPdfMeasurer;
    FScale: Double;              { autofit of the frame being drawn }
    FPage: TPDFPage;
    FImgCache: TStringList;           { object -> PDF picture number }
    function PdfImage(O: TSlideObject): Integer;
    function FontIndex(const a: TCharAttrs): Integer;
    procedure Lines(const Arr: TLineArray; ox, oy: Integer);
    procedure Frame(O: TSlideObject; const R: TRect100; Deck: TDeck);
    procedure Shape(O: TSlideObject; const R: TRect100);
    procedure Pic(O: TSlideObject; const R: TRect100);
    procedure Obj(Deck: TDeck; S: TSlide; O: TSlideObject);
  public
    constructor Create(APdf: TPDFDocument; AFonts: TPdfFonts);
    destructor Destroy; override;
    procedure Slide(Deck: TDeck; S: TSlide);
  end;

constructor TSlideWriter.Create(APdf: TPDFDocument; AFonts: TPdfFonts);
begin
  inherited Create;
  FPdf := APdf;
  FFonts := AFonts;
  FMeas := TPdfMeasurer.Create(AFonts);
  FScale := 1.0;
  FImgCache := TStringList.Create;
end;

destructor TSlideWriter.Destroy;
begin
  FImgCache.Free;
  FMeas.Free;
  inherited Destroy;
end;

function TSlideWriter.FontIndex(const a: TCharAttrs): Integer;
var
  it: TFPFontCacheItem;
begin
  it := FFonts.Find(a.FontName, ffBold in a.Flags, ffItalic in a.Flags);
  Result := FPdf.AddFont(it.FileName, it.PostScriptName);
end;

function TSlideWriter.PdfImage(O: TSlideObject): Integer;
var
  ms: TMemoryStream;
  key: string;
  k: Integer;
begin
  key := IntToStr(PtrUInt(O));
  k := FImgCache.IndexOf(key);
  if k >= 0 then Exit(PtrInt(FImgCache.Objects[k]));
  Result := -1;
  if O.ImageData <> '' then
  begin
    ms := TMemoryStream.Create;
    try
      ms.WriteBuffer(O.ImageData[1], Length(O.ImageData));
      ms.Position := 0;
      try
        if O.ImageMime = 'image/png' then Result := FPdf.Images.AddFromStream(ms, TFPReaderPNG, False)
        else Result := FPdf.Images.AddFromStream(ms, TFPReaderJPEG, False);
      except
        Result := -1;        { a picture that cannot be read is left out }
      end;
    finally
      ms.Free;
    end;
  end;
  FImgCache.AddObject(key, TObject(PtrInt(Result)));
end;

procedure TSlideWriter.Lines(const Arr: TLineArray; ox, oy: Integer);
var
  i, n: Integer;
  s: TSeg;
begin
  for i := 0 to High(Arr) do
  begin
    if Arr[i].Shade <> 0 then
    begin
      FPage.SetColor(Arr[i].Shade and $FFFFFF, False);
      FPage.DrawRect((ox + Arr[i].BdL) * PxToPt, (oy + Arr[i].Y + Arr[i].H) * PxToPt, (Arr[i].BdR - Arr[i].BdL) * PxToPt,
        Arr[i].H * PxToPt, 0, True, False);
    end;
    if Arr[i].Marker <> '' then
    begin
      FPage.SetFont(FontIndex(Arr[i].MarkerAttrs), PdfPoints(ScaledAttrs(Arr[i].MarkerAttrs, FScale)));
      FPage.SetColor(Arr[i].MarkerAttrs.Color and $FFFFFF, False);
      FPage.WriteText((ox + Arr[i].MarkerX) * PxToPt, (oy + Arr[i].Y + Arr[i].Asc) * PxToPt, UTF8Encode(Arr[i].Marker));
    end;
    for n := 0 to High(Arr[i].Segs) do
    begin
      s := Arr[i].Segs[n];
      if s.Image <> 0 then Continue;       { pictures sit on the slide as objects, not in the text }
      if s.IsTab and (s.Leader <> '') then
      begin
        FPage.SetFont(FontIndex(s.Attrs), PdfPoints(ScaledAttrs(s.Attrs, FScale)));
        FPage.SetColor(s.Attrs.Color and $FFFFFF, False);
        FPage.WriteText((ox + Arr[i].X0 + s.X + s.LeaderX) * PxToPt, (oy + Arr[i].Y + Arr[i].Asc) * PxToPt,
          UTF8Encode(s.Leader), 0, False, False);
        Continue;
      end;
      if (s.Text = '') or s.IsTab then Continue;
      if (s.Attrs.Highlight <> 0) and (s.W > 0) then
      begin
        FPage.SetColor(s.Attrs.Highlight and $FFFFFF, True);
        FPage.DrawLine((ox + Arr[i].X0 + s.X) * PxToPt, (oy + Arr[i].Y + Arr[i].H / 2) * PxToPt,
          (ox + Arr[i].X0 + s.X + s.W) * PxToPt, (oy + Arr[i].Y + Arr[i].H / 2) * PxToPt, Arr[i].H * PxToPt);
      end;
      FPage.SetFont(FontIndex(s.Attrs), PdfPoints(ScaledAttrs(s.Attrs, FScale)));
      FPage.SetColor(s.Attrs.Color and $FFFFFF, False);
      FPage.WriteText((ox + Arr[i].X0 + s.X) * PxToPt, (oy + Arr[i].Y + Arr[i].Asc - s.Attrs.Rise) * PxToPt,
        UTF8Encode(s.Text), 0, ffUnderline in s.Attrs.Flags, ffStrike in s.Attrs.Flags);
    end;
  end;
end;

procedure TSlideWriter.Frame(O: TSlideObject; const R: TRect100; Deck: TDeck);
var
  lay: TLayout;
  sm: TScaledMeasurer;
  ps: TPageSetup;
  inset, availH, spare, dy: Integer;
begin
  if (O.Text = nil) or O.Text.IsEmpty then Exit;
  ps := O.Text.PageSetup;
  ps.Width := Mm100ToTwips(Max(R.W - 2 * O.Inset, 100));
  O.Text.SetPageQuiet(ps);
  inset := Mm100ToPx(O.Inset);
  availH := Mm100ToPx(R.H) - 2 * inset;
  FScale := 1.0;
  if O.Autofit then FScale := FitScale(O.Text, FMeas, availH);
  sm := TScaledMeasurer.Create(FMeas, FScale);
  lay := TLayout.Create(O.Text, sm);
  try
    lay.Flat := True;
    lay.SpaceScale := FScale;
    lay.PageNo := Deck.IndexOfSlide(FieldSlide) + 1;
    lay.PageTotal := Deck.SlideCount;
    lay.Run;
    spare := availH - lay.PageH;
    case O.Anchor of
      vaMiddle: dy := Max(spare div 2, 0);
      vaBottom: dy := Max(spare, 0);
    else
      dy := 0;
    end;
    Lines(lay.Lines, Mm100ToPx(R.X) + inset, Mm100ToPx(R.Y) + inset + dy);
  finally
    lay.Free;
    sm.Free;
    FScale := 1.0;
  end;
end;

procedure TSlideWriter.Shape(O: TSlideObject; const R: TRect100);
var
  x, y, w, h, lw, ang, hl: Single;
  p: array[0..2] of TPDFCoord;
  procedure Pt(i: Integer; ax, ay: Single);
  begin
    p[i].X := ax;
    p[i].Y := ay;
  end;
  procedure Tri(Fill, Stroke: Boolean);
  begin
    FPage.ResetPath;
    FPage.MoveTo(p[0].X, p[0].Y);
    FPage.DrawPolyLine([p[0], p[1], p[2]], lw);
    FPage.ClosePath;
    if Fill and Stroke then FPage.FillStrokePath else FPage.StrokePath;
  end;
begin
  x := Mm100ToPt(R.X); y := Mm100ToPt(R.Y); w := Mm100ToPt(R.W); h := Mm100ToPt(R.H);
  lw := Mm100ToPt(O.LineWidth);
  if O.Kind in [okLine, okArrow] then
  begin
    if not O.HasLine then Exit;
    FPage.SetColor(O.LineColor and $FFFFFF, True);
    if O.Kind = okLine then FPage.DrawLine(x, y, x + w, y + h, lw)
    else
    begin
      ang := ArcTan2(h, w);
      hl := Max(lw * 5, 12.0);
      FPage.DrawLine(x, y, x + w - Cos(ang) * hl * 0.8, y + h - Sin(ang) * hl * 0.8, lw);
      FPage.SetColor(O.LineColor and $FFFFFF, False);
      Pt(0, x + w, y + h);
      Pt(1, x + w - Cos(ang) * hl + Sin(ang) * hl * 0.45, y + h - Sin(ang) * hl - Cos(ang) * hl * 0.45);
      Pt(2, x + w - Cos(ang) * hl - Sin(ang) * hl * 0.45, y + h - Sin(ang) * hl + Cos(ang) * hl * 0.45);
      Tri(True, True);
    end;
    Exit;
  end;
  if O.HasFill then FPage.SetColor(O.FillColor and $FFFFFF, False);
  if O.HasLine then FPage.SetColor(O.LineColor and $FFFFFF, True)
  else if O.HasFill then FPage.SetColor(O.FillColor and $FFFFFF, True);
  if not (O.HasFill or O.HasLine) then Exit;
  case O.Kind of
    okRect: FPage.DrawRect(x, y + h, w, h, lw, O.HasFill, O.HasLine);
    okRoundRect: FPage.DrawRoundedRect(x, y + h, w, h, Min(w, h) * 0.16667, lw, O.HasFill, O.HasLine);
    okTriangle:
      begin
        Pt(0, x + w / 2, y);
        Pt(1, x + w, y + h);
        Pt(2, x, y + h);
        Tri(O.HasFill, True);
      end;
  else
    FPage.DrawEllipse(x + w / 2, y + h / 2, w, h, lw, O.HasFill, O.HasLine);
  end;
end;

procedure TSlideWriter.Pic(O: TSlideObject; const R: TRect100);
var
  k: Integer;
begin
  k := PdfImage(O);
  if k >= 0 then
    FPage.DrawImage(Mm100ToPt(R.X), Mm100ToPt(R.Y + R.H), Mm100ToPt(R.W), Mm100ToPt(R.H), k);
end;

procedure TSlideWriter.Obj(Deck: TDeck; S: TSlide; O: TSlideObject);
var
  r: TRect100;
  cell: TSlideObject;
  i: Integer;
begin
  if S <> nil then r := Deck.RectOf(S, O) else r := O.Geom;
  case O.Kind of
    okText: Frame(O, r, Deck);
    okPicture: Pic(O, r);
    okTable:
      for i := 0 to O.Cells.Count - 1 do
      begin
        cell := TSlideObject(O.Cells[i]);
        if cell.HasFill then
        begin
          FPage.SetColor(cell.FillColor and $FFFFFF, False);
          FPage.DrawRect(Mm100ToPt(cell.Geom.X), Mm100ToPt(cell.Geom.Y + cell.Geom.H), Mm100ToPt(cell.Geom.W), Mm100ToPt(cell.Geom.H), 0, True, False);
        end;
        Frame(cell, cell.Geom, Deck);
        if cell.HasLine then
        begin
          FPage.SetColor(cell.LineColor and $FFFFFF, True);
          FPage.DrawRect(Mm100ToPt(cell.Geom.X), Mm100ToPt(cell.Geom.Y + cell.Geom.H), Mm100ToPt(cell.Geom.W), Mm100ToPt(cell.Geom.H),
            Mm100ToPt(cell.LineWidth), False, True);
        end;
      end;
    okRect, okEllipse, okRoundRect, okTriangle, okLine, okArrow: Shape(O, r);
  end;
end;

procedure TSlideWriter.Slide(Deck: TDeck; S: TSlide);
var
  pp: TPDFPaper;
  m: TMaster;
  i: Integer;
  bg: Cardinal;
begin
  FPage := FPdf.Pages.AddPage;
  pp.W := Round(Mm100ToPt(Deck.Width));
  pp.H := Round(Mm100ToPt(Deck.Height));
  FillChar(pp.Printable, SizeOf(pp.Printable), 0);
  FPage.Paper := pp;
  FPage.UnitOfMeasure := uomPixels;      { fcl-pdf's "pixels" are points }
  FPdf.Sections[0].AddPage(FPage);

  FieldSlide := S;
  m := Deck.FindMaster(S.Master);
  if S.HasBg then bg := S.Bg
  else if m <> nil then bg := m.Background
  else bg := $FFFFFF;
  FPage.SetColor(bg and $FFFFFF, False);
  FPage.DrawRect(0, pp.H, pp.W, pp.H, 0, True, False);

  if m <> nil then
    for i := 0 to m.Decor.Count - 1 do Obj(Deck, nil, TSlideObject(m.Decor[i]));
  for i := 0 to S.Objects.Count - 1 do Obj(Deck, S, TSlideObject(S.Objects[i]));
end;

procedure ExportDeckPdf(Deck: TDeck; const FileName: string);
var
  o: TSlidePdfOptions;
begin
  o.IncludeHidden := False;
  ExportDeckPdf(Deck, FileName, o);
end;

procedure ExportDeckPdf(Deck: TDeck; const FileName: string; const Opt: TSlidePdfOptions);
var
  Pdf: TPDFDocument;
  Fonts: TPdfFonts;
  W: TSlideWriter;
  i: Integer;
  fs: TFileStream;
  ms: TMemoryStream;
begin
  Pdf := TPDFDocument.Create(nil);
  Fonts := TPdfFonts.Create;
  W := TSlideWriter.Create(Pdf, Fonts);
  try
    Pdf.Options := [poPageOriginAtTop, poCompressText, poCompressFonts, poSubsetFont];
    Pdf.Infos.Producer := 'mkpresent';
    Pdf.Infos.Title := Deck.Title;
    Pdf.Infos.CreationDate := Now;
    Pdf.StartDocument;
    Pdf.Sections.AddSection;
    for i := 0 to Deck.SlideCount - 1 do
      if (not Deck.Slides[i].Hidden) or Opt.IncludeHidden then W.Slide(Deck, Deck.Slides[i]);
    ms := TMemoryStream.Create;
    try
      Pdf.SaveToStream(ms);
      fs := TFileStream.Create(FileName, fmCreate);
      try
        ms.Position := 0;
        fs.CopyFrom(ms, ms.Size);
      finally
        fs.Free;
      end;
    finally
      ms.Free;
    end;
  finally
    W.Free;
    Fonts.Free;
    Pdf.Free;
  end;
end;

end.
