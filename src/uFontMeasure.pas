unit uFontMeasure;
{$mode objfpc}{$H+}
{ Finds the TrueType font file of a name and style among the installed fonts and measures text with it. The editor lays text
  out with this, and the PDF is written with the same fonts, so what is on the screen breaks its lines where the PDF does.
  Layout units are 1/96 inch; fcl-pdf takes whole point sizes, so that is what is measured too (10.5 pt becomes 11 pt).

  TECH DEBT: adapted from the private part of mkdoc's uPdf; to be replaced by a shared unit there. }

interface

uses SysUtils, Classes, uRich, uLayout, fpttf;

type
  EFontError = class(Exception);

function PdfPoints(const a: TCharAttrs): Integer;
procedure EnsureFontCache;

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

implementation

const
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
  { the metric-compatible free fonts of the common Microsoft ones, so imported decks lay out as they did }
  if Result = nil then
  begin
    fam := '';
    if SameText(Name, 'Calibri') then fam := 'Carlito'
    else if SameText(Name, 'Cambria') then fam := 'Caladea'
    else if SameText(Name, 'Arial') then fam := 'Liberation Sans'
    else if SameText(Name, 'Times New Roman') then fam := 'Liberation Serif'
    else if SameText(Name, 'Courier New') then fam := 'Liberation Mono';
    if fam <> '' then
    begin
      Result := gTTFontCache.Find(fam, Bold, Italic);
      if Result = nil then Result := gTTFontCache.Find(fam, False, False);
    end;
  end;
  i := 0;
  while (Result = nil) and (i <= High(Fallbacks)) do
  begin
    fam := Fallbacks[i];
    Result := gTTFontCache.Find(fam, Bold, Italic);
    if Result = nil then Result := gTTFontCache.Find(fam, False, False);
    Inc(i);
  end;
  if (Result = nil) and (gTTFontCache.Count > 0) then Result := gTTFontCache.Items[0];
  if Result = nil then raise EFontError.Create('No TrueType fonts were found on this system');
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

end.
