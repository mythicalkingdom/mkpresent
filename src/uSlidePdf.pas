unit uSlidePdf;
{$mode objfpc}{$H+}
{ PDF export of a deck: one page per slide, the page as big as the slide. Text frames are laid out with uLayout (as a
  flat strip as wide as the frame), measured with the real TrueType fonts they are written with, the same way
  MKWrite's uPdf does it for pages.

  TECH DEBT: the font lookup, the measurer and the line drawing below are adapted copies of the private parts of
  mkwrite's uPdf. They are to be replaced by the shared unit when the common source folder exists (docs/DESIGN.md). }

interface

uses SysUtils, Classes, uRich, uLayout, uSlide;

type
  ESlidePdfError = class(Exception);

  TSlidePdfOptions = record
    IncludeHidden: Boolean;      { hidden slides are skipped unless this is set }
  end;

procedure ExportDeckPdf(Deck: TDeck; const FileName: string); overload;
procedure ExportDeckPdf(Deck: TDeck; const FileName: string; const Opt: TSlidePdfOptions); overload;

implementation

uses Math, fppdf, fpttf, FPImage, FPReadPNG, FPReadJPEG;

const
  PxToPt = 0.75;          { layout pixels are 1/96 inch, PDF points are 1/72 inch }
  Fallbacks: array[0..6] of string = ('Liberation Sans', 'DejaVu Sans', 'Arial', 'Liberation Serif', 'DejaVu Serif',
    'Times New Roman', 'FreeSerif');

var
  CacheReady: Boolean = False;

function PdfPoints(const a: TCharAttrs): Integer;
begin
  Result := (a.SizeHalfPt + 1) div 2;
  if Result < 1 then Result := 1;
end;

procedure EnsureFontCache;
begin
  if CacheReady then Exit;
  gTTFontCache.DPI := 96;                 { widths come out in layout pixels }
  gTTFontCache.ReadStandardFonts;
  gTTFontCache.BuildFontCache;
  CacheReady := True;
end;

type
  TPdfFonts = class
  private
    FItems: TStringList;
  public
    constructor Create;
    destructor Destroy; override;
    function Find(const Name: string; Bold, Italic: Boolean): TFPFontCacheItem;
  end;

  TPdfMeasurer = class(TTextMeasurer)
  private
    FFonts: TPdfFonts;
  public
    constructor Create(AFonts: TPdfFonts);
    function Width(const a: TCharAttrs; const s: UnicodeString): Integer; override;
    procedure Metrics(const a: TCharAttrs; out Asc, Desc: Integer); override;
  end;

constructor TPdfFonts.Create;
begin
  inherited Create;
  FItems := TStringList.Create;
  FItems.CaseSensitive := False;
  FItems.Sorted := True;
end;

destructor TPdfFonts.Destroy;
begin
  FItems.Free;
  inherited Destroy;
end;

function TPdfFonts.Find(const Name: string; Bold, Italic: Boolean): TFPFontCacheItem;
var
  key: string;
  i, k: Integer;
  fam: string;
begin
  key := Format('%s|%d|%d', [Name, Ord(Bold), Ord(Italic)]);
  k := FItems.IndexOf(key);
  if k >= 0 then Exit(TFPFontCacheItem(FItems.Objects[k]));
  EnsureFontCache;
  Result := gTTFontCache.Find(Name, Bold, Italic);
  if Result = nil then Result := gTTFontCache.Find(Name, False, False);
  i := 0;
  while (Result = nil) and (i <= High(Fallbacks)) do
  begin
    fam := Fallbacks[i];
    Result := gTTFontCache.Find(fam, Bold, Italic);
    if Result = nil then Result := gTTFontCache.Find(fam, False, False);
    Inc(i);
  end;
  if (Result = nil) and (gTTFontCache.Count > 0) then Result := gTTFontCache.Items[0];
  if Result = nil then raise ESlidePdfError.Create('No TrueType fonts were found on this system');
  FItems.AddObject(key, Result);
end;

constructor TPdfMeasurer.Create(AFonts: TPdfFonts);
begin
  inherited Create;
  FFonts := AFonts;
end;

function TPdfMeasurer.Width(const a: TCharAttrs; const s: UnicodeString): Integer;
begin
  if s = '' then Exit(0);
  Result := Round(FFonts.Find(a.FontName, ffBold in a.Flags, ffItalic in a.Flags).TextWidth(UTF8Encode(s), PdfPoints(a)));
end;

procedure TPdfMeasurer.Metrics(const a: TCharAttrs; out Asc, Desc: Integer);
var
  it: TFPFontCacheItem;
  upm: Integer;
  px: Double;
begin
  it := FFonts.Find(a.FontName, ffBold in a.Flags, ffItalic in a.Flags);
  upm := it.FontData.Head.UnitsPerEm;
  if upm <= 0 then upm := 1000;
  px := PdfPoints(a) * 96 / 72;
  Asc := Round(it.FontData.Ascender * px / upm);
  Desc := Round(Abs(it.FontData.Descender) * px / upm + 0.1 * px);
  if Asc < 1 then Asc := 1;
end;

type
  TSlideWriter = class
  private
    FPdf: TPDFDocument;
    FFonts: TPdfFonts;
    FMeas: TPdfMeasurer;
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
      FPage.SetFont(FontIndex(Arr[i].MarkerAttrs), PdfPoints(Arr[i].MarkerAttrs));
      FPage.SetColor(Arr[i].MarkerAttrs.Color and $FFFFFF, False);
      FPage.WriteText((ox + Arr[i].MarkerX) * PxToPt, (oy + Arr[i].Y + Arr[i].Asc) * PxToPt, UTF8Encode(Arr[i].Marker));
    end;
    for n := 0 to High(Arr[i].Segs) do
    begin
      s := Arr[i].Segs[n];
      if s.Image <> 0 then Continue;       { pictures sit on the slide as objects, not in the text }
      if s.IsTab and (s.Leader <> '') then
      begin
        FPage.SetFont(FontIndex(s.Attrs), PdfPoints(s.Attrs));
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
      FPage.SetFont(FontIndex(s.Attrs), PdfPoints(s.Attrs));
      FPage.SetColor(s.Attrs.Color and $FFFFFF, False);
      FPage.WriteText((ox + Arr[i].X0 + s.X) * PxToPt, (oy + Arr[i].Y + Arr[i].Asc - s.Attrs.Rise) * PxToPt,
        UTF8Encode(s.Text), 0, ffUnderline in s.Attrs.Flags, ffStrike in s.Attrs.Flags);
    end;
  end;
end;

procedure TSlideWriter.Frame(O: TSlideObject; const R: TRect100; Deck: TDeck);
var
  lay: TLayout;
  ps: TPageSetup;
  inset, availH, spare, dy: Integer;
begin
  if (O.Text = nil) or O.Text.IsEmpty then Exit;
  ps := O.Text.PageSetup;
  ps.Width := Mm100ToTwips(Max(R.W - 2 * O.Inset, 100));
  O.Text.SetPageQuiet(ps);
  lay := TLayout.Create(O.Text, FMeas);
  try
    lay.Flat := True;
    lay.Run;
    inset := Mm100ToPx(O.Inset);
    availH := Mm100ToPx(R.H) - 2 * inset;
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
  end;
end;

procedure TSlideWriter.Shape(O: TSlideObject; const R: TRect100);
var
  x, y, w, h, lw: Single;
begin
  x := Mm100ToPt(R.X); y := Mm100ToPt(R.Y); w := Mm100ToPt(R.W); h := Mm100ToPt(R.H);
  lw := Mm100ToPt(O.LineWidth);
  if O.HasFill then FPage.SetColor(O.FillColor and $FFFFFF, False);
  if O.HasLine then FPage.SetColor(O.LineColor and $FFFFFF, True);
  if not (O.HasFill or O.HasLine) then Exit;
  if O.Kind = okRect then
    FPage.DrawRect(x, y + h, w, h, lw, O.HasFill, O.HasLine)
  else
    FPage.DrawEllipse(x + w / 2, y + h / 2, w, h, lw, O.HasFill, O.HasLine);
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
begin
  if S <> nil then r := Deck.RectOf(S, O) else r := O.Geom;
  case O.Kind of
    okText: Frame(O, r, Deck);
    okPicture: Pic(O, r);
    okRect, okEllipse: Shape(O, r);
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
