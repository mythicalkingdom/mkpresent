unit uPptxOut;
{$mode objfpc}{$H+}
{ PowerPoint export (.pptx, Office Open XML, ECMA-376): SavePptx(Deck, FileName).

  What is written:
  - the slide size, the theme (the eight colours and the two fonts become the theme part, objects that use a theme colour
    refer to it), one slide master per master with its layouts, so "Layout" and "Reset" work in PowerPoint
  - slides with placeholders that name their place on the layout (a placeholder that has no place of its own writes no
    position and follows its layout), text boxes, rectangles, ellipses, pictures, backgrounds, speaker notes, hidden slides
  - text with every paragraph and run written with its resolved formatting (size, font, colour, bold ... of the style
    it has here), so PowerPoint and others that do not know our style names show what MKPresent shows; the slide
    number and the date are fields; frames that shrink their text get normAutofit with the font scale the editor found
  What is not written: styles by name (PowerPoint has no counterpart for most), links in text, paragraph borders and
  shading. Such losses are listed in Report (when given). }

interface

uses Classes, SysUtils, uSlide;

procedure SavePptx(Deck: TDeck; const FileName: string; Report: TStrings = nil);

implementation

uses Math, StrUtils, DateUtils, Zipper, uRich, uLayout, uAutofit, uFontMeasure, uMedia, uTable, uShapes, uRotate, uGradient, uAnim;

type
  TPart = record
    Name: string;
    Data: string;
    CType: string;           { '' = a Default by extension (media) }
  end;

  TRels = class
  public
    Items: TStringList;      { id=type|target|external }
    function Add(const Typ, Target: string; External: Boolean = False): string;
    function Xml: string;
    constructor Create;
    destructor Destroy; override;
  end;

  TPptx = class
  private
    FDeck: TDeck;
    FReport: TStrings;
    FParts: array of TPart;
    FMediaNames: TStringList;     { file names of the pictures written, with their bytes in FMediaData (same index) }
    FMediaData: array of RawByteString;
    FMediaN: Integer;
    FMeasFonts: TPdfFonts;
    FMeas: TPdfMeasurer;
    FGrpIds: TStringList;         { group number -> the id of its <p:grpSp>, for the animation of the slide }
    FObjIds: TStringList;         { object address -> shape id, for the animation of the slide }
    FNextId: Integer;             { shape ids of the part being written }
    FSlideNo: Integer;            { for the number field }
    FRels: TRels;                 { of the part being written }
    FLayoutMasterNo: Integer;
    FLineRatio: Double;           { PowerPoint's single line is 1.2 times the font size; ours is (ascent + descent) of the measuring font }
    FRatios: TStringList;         { font -> ratio }
    FGeom: array of record Has: Boolean; ML, Ind: Int64; end;     { per paragraph of the document being written: where our layout puts a list item }
    FGeomPara: Integer;
    FSpace: Double;               { the spacing between paragraphs of a frame whose text shrinks: PowerPoint does not scale it with the font }
    procedure AddPart(const AName, AData, ACType: string);
    function MediaFor(O: TSlideObject): string;
    function NewId: Integer;
    function Rep(const Msg: string): Boolean;
    { text }
    function ColorXml(RGB: Cardinal; Slot: Integer): string;
    function FontRef(const Name: string): string;
    function LineRatio(const a: TCharAttrs): Double;
    function RunSlot(D: TRichDoc; Para: Integer; const R: TRun): Integer;
    function LinkXml(const URL: string): string;
    function RPrXml(const Tag: string; const a: TCharAttrs; Slot: Integer; Extra: string = ''): string;
    procedure MeasureGeom(D: TRichDoc; WidthTw: Integer);
    function PPrAttrs(const ps: TParaStyle; Level: Boolean): string;
    function PPrKids(const ps: TParaStyle): string;
    function ParasXml(D: TRichDoc; M: TMaster): string;
    function LookDoc(M: TMaster; const StyleName: string): TRichDoc;
    function LvlXml(const Tag: string; M: TMaster; const StyleName: string): string;
    function BodyPr(O: TSlideObject; Scale: Double): string;
    function FrameScale(S: TSlide; O: TSlideObject; const R: TRect100): Double;
    { shapes }
    function FillXml(O: TSlideObject): string;
    function LineXml(O: TSlideObject): string;
    function XfrmXml(const R: TRect100; Rot: Integer = 0): string;
    function GroupRangeXml(S: TSlide; M: TMaster; LayoutIdx, First, Last, Depth: Integer): string;
    function CellXml(C: TSlideObject; M: TMaster; const TcAttrs: string): string;
    function SectionsXml: string;
    function ObjectXml(S: TSlide; M: TMaster; LayoutIdx: Integer; O: TSlideObject; InMaster: Boolean): string;
    function PhXml(M: TMaster; LayoutIdx: Integer; const Kind: string; Index: Integer): string;
    function BgXml(RGB: Cardinal; Slot: Integer; const G: TGradient; const Image: RawByteString; const Mime: string): string;
    function GradXml(const G: TGradient): string;
    function TimingXml(S: TSlide): string;
    { parts }
    function ThemeXml(const AName: string): string;
    function MasterXml(M: TMaster; MasterNo: Integer; FirstLayoutId: Int64): string;
    function LayoutXml(M: TMaster; Idx: Integer): string;
    function SlideXml(S: TSlide; SlideNo: Integer; HasNotes: Boolean): string;
    function TransitionXml(S: TSlide): string;
    function NotesXml(S: TSlide; SlideNo: Integer): string;
    function NotesMasterXml: string;
    function PresentationXml(const MasterRIds, SlideRIds: array of string; NotesRId: string): string;
  public
    constructor Create(ADeck: TDeck; AReport: TStrings);
    destructor Destroy; override;
    procedure Save(const FileName: string);
  end;

const
  NsA = 'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"';
  NsR = 'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"';
  NsP = 'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"';
  XmlHead = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'#10;
  RelNs = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/';
  SchemeNames: array[0..7] of string = ('dk1', 'lt1', 'accent1', 'accent2', 'accent3', 'accent4', 'accent5', 'accent6');

function Emu(V100: Integer): Int64;
begin
  Result := Int64(V100) * 360;
end;

function Esc(const s: UnicodeString): string;
var
  i: Integer;
  t: UnicodeString;
begin
  t := '';
  for i := 1 to Length(s) do
    case s[i] of
      '&': t := t + '&amp;';
      '<': t := t + '&lt;';
      '>': t := t + '&gt;';
      '"': t := t + '&quot;';
      #0..#8, #11, #12, #14..#31: ;       { not allowed in XML }
    else t := t + s[i];
    end;
  Result := UTF8Encode(t);
end;

function EscA(const s: string): string;
begin
  Result := Esc(UTF8Decode(s));
end;

function Hex6(C: Cardinal): string;
begin
  Result := IntToHex(C and $FFFFFF, 6);
end;

{ --------------------------------------------------------------------------------------------------- relationships }
constructor TRels.Create;
begin
  inherited Create;
  Items := TStringList.Create;
end;

destructor TRels.Destroy;
begin
  Items.Free;
  inherited Destroy;
end;

function TRels.Add(const Typ, Target: string; External: Boolean): string;
var
  i: Integer;
  key: string;
begin
  key := Typ + '|' + Target + '|' + BoolToStr(External, '1', '0');
  for i := 0 to Items.Count - 1 do
    if Items.ValueFromIndex[i] = key then Exit(Items.Names[i]);
  Result := 'rId' + IntToStr(Items.Count + 1);
  Items.Add(Result + '=' + key);
end;

function TRels.Xml: string;
var
  i: Integer;
  parts: TStringArray;
  v: string;
begin
  Result := XmlHead + '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">';
  for i := 0 to Items.Count - 1 do
  begin
    v := Items.ValueFromIndex[i];
    parts := v.Split('|');
    Result := Result + '<Relationship Id="' + Items.Names[i] + '" Type="' + IfThen(Copy(parts[0], 1, 4) = 'http', parts[0], RelNs + parts[0]) + '" Target="' + EscA(parts[1]) + '"';
    if parts[2] = '1' then Result := Result + ' TargetMode="External"';
    Result := Result + '/>';
  end;
  Result := Result + '</Relationships>';
end;

{ --------------------------------------------------------------------------------------------------- the writer }
constructor TPptx.Create(ADeck: TDeck; AReport: TStrings);
begin
  inherited Create;
  FSpace := 1.0;
  FLineRatio := 1.0;
  FGeomPara := -1;
  FRatios := TStringList.Create;
  FDeck := ADeck;
  FReport := AReport;
  FMediaNames := TStringList.Create;
  FMeasFonts := TPdfFonts.Create;
  FMeas := TPdfMeasurer.Create(FMeasFonts);
end;

destructor TPptx.Destroy;
begin
  FMeas.Free;
  FMeasFonts.Free;
  FMediaNames.Free;
  FRatios.Free;
  inherited Destroy;
end;

procedure TPptx.AddPart(const AName, AData, ACType: string);
var
  n: Integer;
begin
  n := Length(FParts);
  SetLength(FParts, n + 1);
  FParts[n].Name := AName;
  FParts[n].Data := AData;
  FParts[n].CType := ACType;
end;

function TPptx.Rep(const Msg: string): Boolean;
begin
  Result := True;
  if (FReport <> nil) and (FReport.IndexOf(Msg) < 0) then FReport.Add(Msg);
end;

function TPptx.NewId: Integer;
begin
  Inc(FNextId);
  Result := FNextId;
end;

{ the part of a picture that is cut away: a:srcRect, in 1/1000 of a per cent }
function CropXml(O: TSlideObject): string;
begin
  if (O.CropL or O.CropT or O.CropR or O.CropB) = 0 then Exit('');
  Result := '<a:srcRect';
  if O.CropL <> 0 then Result := Result + ' l="' + IntToStr(O.CropL) + '"';
  if O.CropT <> 0 then Result := Result + ' t="' + IntToStr(O.CropT) + '"';
  if O.CropR <> 0 then Result := Result + ' r="' + IntToStr(O.CropR) + '"';
  if O.CropB <> 0 then Result := Result + ' b="' + IntToStr(O.CropB) + '"';
  Result := Result + '/>';
end;

function TPptx.MediaFor(O: TSlideObject): string;
var
  i: Integer;
  ext: string;
begin
  for i := 0 to FMediaNames.Count - 1 do
    if FMediaData[i] = O.ImageData then Exit(FMediaNames[i]);
  if O.ImageMime = 'image/jpeg' then ext := 'jpeg' else ext := 'png';
  Inc(FMediaN);
  Result := 'image' + IntToStr(FMediaN) + '.' + ext;
  FMediaNames.Add(Result);
  SetLength(FMediaData, FMediaNames.Count);
  FMediaData[FMediaNames.Count - 1] := O.ImageData;
  AddPart('ppt/media/' + Result, O.ImageData, '');
end;

{ --------------------------------------------------------------------------------------------------- text }
function TPptx.ColorXml(RGB: Cardinal; Slot: Integer): string;
begin
  if (Slot >= 0) and (Slot <= 7) then Result := '<a:solidFill><a:schemeClr val="' + SchemeNames[Slot] + '"/></a:solidFill>'
  else Result := '<a:solidFill><a:srgbClr val="' + Hex6(RGB) + '"/></a:solidFill>';
end;

{ the theme fonts stand for themselves, so a font change of the theme in PowerPoint reaches the text }
function TPptx.FontRef(const Name: string): string;
begin
  if (Name = '') or SameText(Name, FDeck.Theme.BodyFont) then Result := '+mn-lt'
  else if SameText(Name, FDeck.Theme.HeadFont) then Result := '+mj-lt'
  else Result := EscA(Name);
end;

{ how much taller a line of this font is in PowerPoint than in our layout, as a factor for the line spacing: what we
  write is chosen so that PowerPoint's lines are where ours are }
function TPptx.LineRatio(const a: TCharAttrs): Double;
var
  key: string;
  k, asc, desc: Integer;
  b: TCharAttrs;
begin
  key := a.FontName + IfThen(ffBold in a.Flags, '|b', '') + IfThen(ffItalic in a.Flags, '|i', '');
  k := FRatios.IndexOf(key);
  if k >= 0 then Exit(StrToFloat(FRatios.ValueFromIndex[k]));
  Result := 1.0;
  try
    b := a;
    b.SizeHalfPt := 200;
    FMeas.Metrics(b, asc, desc);
    Result := (asc + desc) / (100 * 96 / 72) / 1.2;
    if (Result < 0.6) or (Result > 1.3) then Result := 1.0;
  except
    Result := 1.0;
  end;
  FRatios.Add(key + '=' + FloatToStr(Result));
end;

{ the colour of a style (and the styles it is based on) is a theme colour? Found: Slot is -1 (its own colour) or 0..7 }
function ChainColor(D: TRichDoc; const Name: string; out Slot: Integer): Boolean;
var
  idx, depth: Integer;
  sd: TStyleDef;
begin
  Result := False;
  Slot := -1;
  idx := -1;
  if (Name = '') or not D.FindStyle(Name, idx) then Exit;
  depth := 0;
  while depth < 20 do
  begin
    Inc(depth);
    sd := D.StyleAt(idx);
    if cfColor in sd.Char.Has then
    begin
      Slot := sd.Char.ColorSlot - 1;
      Exit(True);
    end;
    if (sd.BasedOn = '') or not D.FindStyle(sd.BasedOn, idx) then Exit;
  end;
end;

function TPptx.RunSlot(D: TRichDoc; Para: Integer; const R: TRun): Integer;
begin
  if cfColor in R.Fmt.Props.Has then Exit(R.Fmt.Props.ColorSlot - 1);
  if (R.Fmt.Style <> '') and ChainColor(D, R.Fmt.Style, Result) then Exit;
  if ChainColor(D, D.ParaStyleName(Para), Result) then Exit;
  Result := -1;
end;

{ <a:rPr> (or defRPr, endParaRPr) of resolved attributes }
{ the link of a run: a relationship of the part being written, out to the address }
function TPptx.LinkXml(const URL: string): string;
var
  n: Integer;
begin
  Result := '';
  if (URL = '') or (FRels = nil) then Exit;
  if Copy(URL, 1, 1) = '#' then
  begin
    { a jump to slide N }
    n := StrToIntDef(Copy(URL, 2, MaxInt), 0);
    if n > 0 then
      Result := '<a:hlinkClick r:id="' + FRels.Add('slide', '../slides/slide' + IntToStr(n) + '.xml') + '" action="ppaction://hlinksldjump"/>';
    Exit;
  end;
  Result := '<a:hlinkClick r:id="' + FRels.Add('http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink', StringReplace(URL, '|', '%7C', [rfReplaceAll]), True) + '"/>';
end;

function TPptx.RPrXml(const Tag: string; const a: TCharAttrs; Slot: Integer; Extra: string): string;
var
  at, kids: string;
begin
  at := ' lang="en-US" sz="' + IntToStr(Max(100, a.SizeHalfPt * 50)) + '"';
  if ffBold in a.Flags then at := at + ' b="1"' else at := at + ' b="0"';
  if ffItalic in a.Flags then at := at + ' i="1"' else at := at + ' i="0"';
  if ffUnderline in a.Flags then at := at + ' u="sng"' else at := at + ' u="none"';
  if ffStrike in a.Flags then at := at + ' strike="sngStrike"' else at := at + ' strike="noStrike"';
  if ffSuper in a.Flags then at := at + ' baseline="30000"'
  else if ffSub in a.Flags then at := at + ' baseline="-25000"';
  at := at + ' dirty="0"';
  kids := ColorXml(a.Color, Slot);
  if a.Highlight <> 0 then kids := kids + '<a:highlight><a:srgbClr val="' + Hex6(a.Highlight) + '"/></a:highlight>';
  kids := kids + '<a:latin typeface="' + FontRef(a.FontName) + '"/><a:cs typeface="' + StringReplace(FontRef(a.FontName), '-lt', '-cs', []) + '"/>';
  Result := '<a:' + Tag + at + '>' + kids + Extra + '</a:' + Tag + '>';
end;

function TwToEmu(Tw: Integer): Int64;
begin
  Result := Int64(Tw) * 635;
end;

{ the attributes of <a:pPr>: indents, alignment, list level }
{ the indent of a list item is the layout's own (the marker hangs in front of the text at a place that depends on the level) }
procedure TPptx.MeasureGeom(D: TRichDoc; WidthTw: Integer);
var
  ps: TPageSetup;
  lay: TLayout;
  i: Integer;
begin
  SetLength(FGeom, 0);
  SetLength(FGeom, D.ParaCount);
  try
    ps := D.PageSetup;
    ps.Width := Max(WidthTw, 600);
    D.SetPageQuiet(ps);
    lay := TLayout.Create(D, FMeas);
    try
      lay.Flat := True;
      lay.Run;
      for i := 0 to High(lay.Lines) do
        if (lay.Lines[i].Marker <> '') and (lay.Lines[i].Para <= High(FGeom)) then
          with FGeom[lay.Lines[i].Para] do
          begin
            Has := True;
            ML := Int64(lay.Lines[i].X0) * 9525;
            Ind := Int64(lay.Lines[i].MarkerX - lay.Lines[i].X0) * 9525;
          end;
    finally
      lay.Free;
    end;
  except
    SetLength(FGeom, 0);
  end;
end;

function TPptx.PPrAttrs(const ps: TParaStyle; Level: Boolean): string;
begin
  if (FGeomPara >= 0) and (FGeomPara <= High(FGeom)) and FGeom[FGeomPara].Has then
    Result := ' marL="' + IntToStr(Max(0, FGeom[FGeomPara].ML)) + '" marR="' + IntToStr(Max(0, TwToEmu(ps.RightIndent))) +
      '" indent="' + IntToStr(FGeom[FGeomPara].Ind) + '"'
  else
    Result := ' marL="' + IntToStr(Max(0, TwToEmu(ps.LeftIndent))) + '" marR="' + IntToStr(Max(0, TwToEmu(ps.RightIndent))) +
      '" indent="' + IntToStr(TwToEmu(ps.FirstIndent)) + '"';
  if Level and (ps.ListKind <> lkNone) then Result := Result + ' lvl="' + IntToStr(Min(8, ps.ListLevel)) + '"';
  case ps.Align of
    pgCenter: Result := Result + ' algn="ctr"';
    pgRight: Result := Result + ' algn="r"';
    pgJustify: Result := Result + ' algn="just"';
  else Result := Result + ' algn="l"';
  end;
end;

{ spacing, bullets and tabs, in the order the schema wants }
function TPptx.PPrKids(const ps: TParaStyle): string;
var
  i: Integer;
  typ, al: string;
  f: TListFormat;
  m: UnicodeString;
begin
  Result := '<a:lnSpc><a:spcPct val="' + IntToStr(Max(10000, Round(ps.LinePercent * 1000 * FLineRatio))) + '"/></a:lnSpc>' +
    '<a:spcBef><a:spcPts val="' + IntToStr(Round(Max(0, ps.SpaceBefore) * 5 * FSpace)) + '"/></a:spcBef>' +
    '<a:spcAft><a:spcPts val="' + IntToStr(Round(Max(0, ps.SpaceAfter) * 5 * FSpace)) + '"/></a:spcAft>';
  case ps.ListKind of
    lkBullet:
      begin
        m := ListMarker(lkBullet, ps.ListLevel, 0, lfAuto, ps.ListBullet);
        Result := Result + '<a:buFont typeface="Arial"/><a:buChar char="' + Esc(Copy(m, 1, 1)) + '"/>';
      end;
    lkNumber:
      begin
        f := ps.ListFormat;
        if f = lfAuto then
          case ps.ListLevel mod 3 of
            0: f := lfDecimal;
            1: f := lfLowerAlpha;
          else f := lfLowerRoman;
          end;
        case f of
          lfDecimalParen: typ := 'arabicParenR';
          lfLowerAlpha: typ := 'alphaLcPeriod';
          lfLowerAlphaParen: typ := 'alphaLcParenR';
          lfUpperAlpha: typ := 'alphaUcPeriod';
          lfUpperRoman: typ := 'romanUcPeriod';
          lfLowerRoman: typ := 'romanLcPeriod';
        else typ := 'arabicPeriod';
        end;
        Result := Result + '<a:buFont typeface="+mj-lt"/><a:buAutoNum type="' + typ + '"';
        if ps.ListStart > 1 then Result := Result + ' startAt="' + IntToStr(ps.ListStart) + '"';
        Result := Result + '/>';
      end;
  else Result := Result + '<a:buNone/>';
  end;
  if Length(ps.Tabs) > 0 then
  begin
    Result := Result + '<a:tabLst>';
    for i := 0 to High(ps.Tabs) do
    begin
      case ps.Tabs[i].Align of
        taCenter: al := 'ctr';
        taRight: al := 'r';
        taDecimal: al := 'dec';
      else al := 'l';
      end;
      Result := Result + '<a:tab pos="' + IntToStr(TwToEmu(ps.Tabs[i].Pos)) + '" algn="' + al + '"/>';
    end;
    Result := Result + '</a:tabLst>';
  end;
end;

{ the paragraphs of a text document as <a:p> }
function TPptx.ParasXml(D: TRichDoc; M: TMaster): string;
var
  i, j, st, k: Integer;
  ps: TParaStyle;
  r: TRun;
  a: TCharAttrs;
  slot: Integer;
  u, seg: UnicodeString;
  rp: string;
  ef: TRunFormat;
  last: TCharAttrs;
  lastSlot: Integer;
begin
  Result := '';
  if Length(FGeom) <> D.ParaCount then MeasureGeom(D, 9000);
  FillChar(ef, SizeOf(ef), 0);
  for i := 0 to D.ParaCount - 1 do
  begin
    ps := D.ParaStyle(i);
    last := D.ResolveFormat(i, ef);
    lastSlot := -1;
    ChainColor(D, D.ParaStyleName(i), lastSlot);
    FLineRatio := LineRatio(last);
    FGeomPara := i;
    Result := Result + '<a:p><a:pPr' + PPrAttrs(ps, True) + '>' + PPrKids(ps) + '</a:pPr>';
    for j := 0 to D.RunCount(i) - 1 do
    begin
      r := D.Run(i, j);
      if r.Fmt.Image > 0 then begin Rep('A picture inside text is not exported (pictures are objects of the slide).'); Continue; end;
      a := D.ResolveRun(i, j);
      slot := RunSlot(D, i, r);
      last := a;
      lastSlot := slot;
      rp := RPrXml('rPr', a, slot, LinkXml(r.Fmt.Link));
      case r.Fmt.Field of
        fkPage:
          Result := Result + '<a:fld id="{B6F15528-21DE-4FAA-801E-634DDDAF4B2B}" type="slidenum">' + rp + '<a:t>' + IfThen(FSlideNo > 0, IntToStr(FSlideNo), '‹#›') + '</a:t></a:fld>';
        fkDate:
          Result := Result + '<a:fld id="{E0F6B4C2-7A1D-4F3B-9C58-1D2A6E8B3F70}" type="datetime3">' + rp + '<a:t>' +
            FormatDateTime('d mmmm yyyy', Date) + '</a:t></a:fld>';
        fkPages:
          begin
            Rep('The number of slides is written as plain text, not as a field.');
            Result := Result + '<a:r>' + rp + '<a:t>' + IntToStr(FDeck.SlideCount) + '</a:t></a:r>';
          end;
        fkNote: ;
      else
        begin
          u := r.Text;
          st := 1;
          for k := 1 to Length(u) + 1 do
            if (k > Length(u)) or (u[k] = #10) or (u[k] = #11) then
            begin
              seg := Copy(u, st, k - st);
              if seg <> '' then Result := Result + '<a:r>' + rp + '<a:t>' + Esc(seg) + '</a:t></a:r>';
              if k <= Length(u) then Result := Result + '<a:br>' + rp + '</a:br>';
              st := k + 1;
            end;
        end;
      end;
      if (r.Fmt.Link <> '') and (FRels = nil) then Rep('A link in the master or a layout is not exported.');
    end;
    Result := Result + RPrXml('endParaRPr', last, lastSlot) + '</a:p>';
  end;
  if Result = '' then Result := '<a:p><a:endParaRPr lang="en-US"/></a:p>';
end;

{ a one-paragraph document with the look of a style (for the master's text styles and the layouts) }
function TPptx.LookDoc(M: TMaster; const StyleName: string): TRichDoc;
begin
  Result := FDeck.NewFrameDoc;
  FDeck.PrepareDoc(Result, M);
  Result.SetPlainText('x');
  Result.SetParaStyle(0, 0, StyleName);
end;

{ <a:lvl1pPr ...> of the look of a style: its paragraph settings and default run properties }
function TPptx.LvlXml(const Tag: string; M: TMaster; const StyleName: string): string;
var
  d: TRichDoc;
  ps: TParaStyle;
  a: TCharAttrs;
  slot: Integer;
begin
  d := LookDoc(M, StyleName);
  try
    ps := d.ParaStyle(0);
    a := d.ResolveRun(0, 0);
    slot := RunSlot(d, 0, d.Run(0, 0));
    FLineRatio := LineRatio(a);
    MeasureGeom(d, 9000);
    FGeomPara := 0;
    Result := '<a:' + Tag + PPrAttrs(ps, False) + '>' + PPrKids(ps) + RPrXml('defRPr', a, slot) + '</a:' + Tag + '>';
    FGeomPara := -1;
    SetLength(FGeom, 0);
  finally
    d.Free;
  end;
end;

function TPptx.FrameScale(S: TSlide; O: TSlideObject; const R: TRect100): Double;
var
  ps: TPageSetup;
  availH, inset: Integer;
begin
  Result := 1.0;
  if (O.Text = nil) or O.Text.IsEmpty or not O.Autofit then Exit;
  try
    ps := O.Text.PageSetup;
    ps.Width := Mm100ToTwips(Max(R.W - 2 * O.Inset, 100));
    O.Text.SetPageQuiet(ps);
    inset := Mm100ToPx(O.Inset);
    availH := Mm100ToPx(R.H) - 2 * inset;
    Result := FitScale(O.Text, FMeas, availH);
  except
    Result := 1.0;       { no font to measure with: leave it to PowerPoint }
  end;
end;

function TPptx.BodyPr(O: TSlideObject; Scale: Double): string;
var
  anc, fit: string;
begin
  case O.Anchor of
    vaMiddle: anc := 'ctr';
    vaBottom: anc := 'b';
  else anc := 't';
  end;
  if not O.Autofit then fit := '<a:noAutofit/>'
  else if Scale < 0.9999 then fit := '<a:normAutofit fontScale="' + IntToStr(Round(Scale * 100000)) + '"/>'
  else fit := '<a:normAutofit/>';
  Result := '<a:bodyPr vert="horz" wrap="square" lIns="' + IntToStr(Emu(O.Inset)) + '" tIns="' + IntToStr(Emu(O.Inset)) +
    '" rIns="' + IntToStr(Emu(O.Inset)) + '" bIns="' + IntToStr(Emu(O.Inset)) + '" rtlCol="0" anchor="' + anc + '">' + fit + '</a:bodyPr>';
end;

{ --------------------------------------------------------------------------------------------------- shapes }
function TPptx.FillXml(O: TSlideObject): string;
begin
  if O.HasFill and O.Grad.Active then Result := GradXml(O.Grad)
  else if O.HasFill then Result := ColorXml(O.FillColor, O.FillSlot)
  else Result := '<a:noFill/>';
end;

{ the adjust values of a shape }
function AvLstXml(O: TSlideObject): string;
var
  i: Integer;
begin
  Result := '';
  if O.HasAdj then
    for i := 0 to ShapeAdjCount(O.Kind) - 1 do
      Result := Result + '<a:gd name="' + ShapeAdjName(O.Kind, i) + '" fmla="val ' + IntToStr(O.Adj[i]) + '"/>';
  { these have a further guide that PowerPoint wants to see with the first }
  if (Result <> '') and (O.Kind = okHexagon) then Result := Result + '<a:gd name="vf" fmla="val 115470"/>';
  if (Result <> '') and (O.Kind = okStar6) then Result := Result + '<a:gd name="hf" fmla="val 115470"/>';
  if Result = '' then Result := '<a:avLst/>' else Result := '<a:avLst>' + Result + '</a:avLst>';
end;

function DashXml(D: TLineDash): string;
const
  N: array[TLineDash] of string = ('', 'dash', 'sysDot', 'dashDot', 'lgDash');
begin
  if D = ldSolid then Result := '' else Result := '<a:prstDash val="' + N[D] + '"/>';
end;

function TPptx.LineXml(O: TSlideObject): string;
begin
  if O.HasLine then
    Result := '<a:ln w="' + IntToStr(Max(1, Emu(O.LineWidth))) + '">' + ColorXml(O.LineColor, O.LineSlot) + DashXml(O.LineDash) + '</a:ln>'
  else Result := '<a:ln><a:noFill/></a:ln>';
end;

function UnionRect(const A, B: TRect100): TRect100;
var
  x1, y1, x2, y2: Integer;
begin
  x1 := Min(A.X, B.X);
  y1 := Min(A.Y, B.Y);
  x2 := Max(A.X + A.W, B.X + B.W);
  y2 := Max(A.Y + A.H, B.Y + B.H);
  Result := Rect100(x1, y1, x2 - x1, y2 - y1);
end;

function TPptx.XfrmXml(const R: TRect100; Rot: Integer): string;
begin
  Result := '<a:xfrm' + IfThen(Rot <> 0, ' rot="' + IntToStr(NormAngle(Rot) * 60000) + '"', '') + '><a:off x="' + IntToStr(Emu(R.X)) + '" y="' + IntToStr(Emu(R.Y)) + '"/><a:ext cx="' + IntToStr(Emu(Max(R.W, 1))) +
    '" cy="' + IntToStr(Emu(Max(R.H, 1))) + '"/></a:xfrm>';
end;

function PhType(const Kind: string): string;
begin
  if Kind = 'title' then Result := 'title'
  else if Kind = 'subtitle' then Result := 'subTitle'
  else if Kind = 'body' then Result := 'body'
  else if Kind = 'footer' then Result := 'ftr'
  else if Kind = 'number' then Result := 'sldNum'
  else if Kind = 'date' then Result := 'dt'
  else Result := '';
end;

{ <p:ph> of a place: the type, and an idx that is the same on the layout and on the slide }
function TPptx.PhXml(M: TMaster; LayoutIdx: Integer; const Kind: string; Index: Integer): string;
var
  t: string;
  idx: Integer;
begin
  t := PhType(Kind);
  if Kind = 'title' then idx := -1
  else if Kind = 'date' then idx := 10 + 3 * Index
  else if Kind = 'footer' then idx := 11 + 3 * Index
  else if Kind = 'number' then idx := 12 + 3 * Index
  else idx := 1 + Index + Ord(Kind = 'subtitle') * 0;
  Result := '<p:ph';
  if t <> '' then Result := Result + ' type="' + t + '"';
  if Kind = 'subtitle' then Result := Result + ' idx="1"'
  else if idx >= 0 then Result := Result + ' idx="' + IntToStr(idx) + '"';
  Result := Result + '/>';
end;

{ the sections of the deck (PowerPoint 2010 extension): every slide belongs to one, so slides before the first named one go into a section of their own }
function TPptx.SectionsXml: string;
var
  i, n: Integer;
  open_: Boolean;
  nm: string;
  any: Boolean;
begin
  any := False;
  for i := 0 to FDeck.SlideCount - 1 do if FDeck.Slides[i].Section <> '' then any := True;
  if not any then Exit('');
  Result := '<p:extLst><p:ext uri="{521415D9-36F7-43E2-AB2F-B90AF26B5E84}"><p14:sectionLst xmlns:p14="http://schemas.microsoft.com/office/powerpoint/2010/main">';
  open_ := False;
  n := 0;
  for i := 0 to FDeck.SlideCount - 1 do
  begin
    nm := FDeck.Slides[i].Section;
    if (nm <> '') or ((i = 0) and not open_) then
    begin
      if open_ then Result := Result + '</p14:sldIdLst></p14:section>';
      if nm = '' then nm := 'Default Section';
      Inc(n);
      Result := Result + '<p14:section name="' + EscA(nm) + '" id="{6F8A1C00-0000-4000-8000-' + Format('%.12d', [n]) + '}"><p14:sldIdLst>';
      open_ := True;
    end;
    Result := Result + '<p14:sldId id="' + IntToStr(256 + i) + '"/>';
  end;
  if open_ then Result := Result + '</p14:sldIdLst></p14:section>';
  Result := Result + '</p14:sectionLst></p:ext></p:extLst>';
end;

function TPptx.CellXml(C: TSlideObject; M: TMaster; const TcAttrs: string): string;
  function Edge(const Tag: string): string;
  begin
    if C.HasLine then
      Result := '<a:' + Tag + ' w="' + IntToStr(Max(1, Emu(C.LineWidth))) + '">' + ColorXml(C.LineColor, C.LineSlot) + '</a:' + Tag + '>'
    else Result := '<a:' + Tag + ' w="0"><a:noFill/></a:' + Tag + '>';
  end;
begin
  MeasureGeom(C.Text, Mm100ToTwips(Max(C.Geom.W - 2 * C.Inset, 100)));
  FSpace := 1.0;
  Result := '<a:tc' + TcAttrs + '><a:txBody><a:bodyPr/><a:lstStyle/>' + ParasXml(C.Text, M) + '</a:txBody><a:tcPr marL="' + IntToStr(Emu(C.Inset)) +
    '" marR="' + IntToStr(Emu(C.Inset)) + '" marT="' + IntToStr(Emu(C.Inset)) + '" marB="' + IntToStr(Emu(C.Inset)) + '" anchor="' +
    IfThen(C.Anchor = vaMiddle, 'ctr', IfThen(C.Anchor = vaBottom, 'b', 't')) + '">' + Edge('lnL') + Edge('lnR') + Edge('lnT') + Edge('lnB');
  if C.HasFill then Result := Result + ColorXml(C.FillColor, C.FillSlot) else Result := Result + '<a:noFill/>';
  Result := Result + '</a:tcPr></a:tc>';
  SetLength(FGeom, 0);
  FGeomPara := -1;
end;

function TPptx.ObjectXml(S: TSlide; M: TMaster; LayoutIdx: Integer; O: TSlideObject; InMaster: Boolean): string;
var
  r: TRect100;
  id, nm, rid, media, ptag: string;
  ri, ci, rowh, orr, occ: Integer;
  cl: TSlideObject;
  tca: string;
  sc: Double;
  isPh, hasPos: Boolean;
begin
  if InMaster or (S = nil) then r := O.Geom else r := FDeck.RectOf(S, O);
  nm := O.Name;
  id := IntToStr(NewId);
  if FObjIds <> nil then FObjIds.Values[IntToStr(PtrUInt(O))] := id;
  isPh := (not InMaster) and (O.Placeholder <> '');
  hasPos := (not isPh) or O.HasGeom;
  if nm = '' then nm := 'Object ' + id;
  Result := '';
  case O.Kind of
    okPicture:
      begin
        if O.ImageData = '' then Exit;
        media := MediaFor(O);
        rid := FRels.Add('image', '../media/' + media);
        Result := '<p:pic><p:nvPicPr><p:cNvPr id="' + id + '" name="' + EscA(nm) + '" descr="' + EscA(O.Alt) + '"/>' +
          '<p:cNvPicPr><a:picLocks noChangeAspect="1"/></p:cNvPicPr><p:nvPr/></p:nvPicPr>' +
          '<p:blipFill><a:blip r:embed="' + rid + '"/>' + CropXml(O) + '<a:stretch><a:fillRect/></a:stretch></p:blipFill>' +
          '<p:spPr>' + XfrmXml(r, O.Rotation) + '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom>';
        if O.HasLine then Result := Result + LineXml(O);
        Result := Result + '</p:spPr></p:pic>';
      end;
    okMedia:
      begin
        { a movie or sound is a picture (the poster) that has the file hanging on it }
        media := 'media' + IntToStr(NewId) + '.' + MediaExtOfMime(O.ImageMime);
        AddPart('ppt/media/' + media, O.ImageData, '');
        ptag := 'poster' + IntToStr(NewId) + '.png';
        AddPart('ppt/media/' + ptag, MediaPosterPng(not IsVideoMime(O.ImageMime)), '');
        rid := FRels.Add(IfThen(IsVideoMime(O.ImageMime), 'video', 'audio'), '../media/' + media);
        Result := '<p:pic><p:nvPicPr><p:cNvPr id="' + id + '" name="' + EscA(nm) + '" descr="' + EscA(O.Alt) + '"/>' +
          '<p:cNvPicPr><a:picLocks noChangeAspect="1"/></p:cNvPicPr><p:nvPr><a:' + IfThen(IsVideoMime(O.ImageMime), 'videoFile', 'audioFile') +
          ' r:link="' + rid + '"/><p:extLst><p:ext uri="{DAA4B4D4-6D71-4841-9C94-3DE7FCFB9230}"><p14:media xmlns:p14="http://schemas.microsoft.com/office/powerpoint/2010/main" r:embed="' +
          FRels.Add('http://schemas.microsoft.com/office/2007/relationships/media', '../media/' + media) + '"' +
          IfThen((O.MediaStart > 0) or (O.MediaEnd > 0), '><p14:trim' + IfThen(O.MediaStart > 0, ' st="' + IntToStr(O.MediaStart) + '"', '') +
            IfThen(O.MediaEnd > 0, ' end="' + IntToStr(O.MediaEnd) + '"', '') + '/></p14:media>', '/>') +
          '</p:ext></p:extLst></p:nvPr></p:nvPicPr>' +
          '<p:blipFill><a:blip r:embed="' + FRels.Add('image', '../media/' + ptag) + '"/><a:stretch><a:fillRect/></a:stretch></p:blipFill>' +
          '<p:spPr>' + XfrmXml(r) + '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr></p:pic>';
      end;
    okTable:
      begin
        Result := '<p:graphicFrame><p:nvGraphicFramePr><p:cNvPr id="' + id + '" name="' + EscA(nm) + '"/><p:cNvGraphicFramePr>' +
          '<a:graphicFrameLocks noGrp="1"/></p:cNvGraphicFramePr><p:nvPr/></p:nvGraphicFramePr><p:xfrm><a:off x="' + IntToStr(Emu(r.X)) +
          '" y="' + IntToStr(Emu(r.Y)) + '"/><a:ext cx="' + IntToStr(Emu(Max(r.W, 1))) + '" cy="' + IntToStr(Emu(Max(r.H, 1))) +
          '"/></p:xfrm><a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/table"><a:tbl><a:tblPr/><a:tblGrid>';
        for ci := 0 to O.Cols - 1 do Result := Result + '<a:gridCol w="' + IntToStr(Emu(O.ColW[ci])) + '"/>';
        Result := Result + '</a:tblGrid>';
        for ri := 0 to O.Rows - 1 do
        begin
          { the height of a row: that of a cell that lies in this row only, else a share of the merged cell }
          rowh := 0;
          for ci := 0 to O.Cols - 1 do
            with O.CellAt(ri, ci) do
              if not Covered then
                if RowSpan <= 1 then rowh := Max(rowh, Geom.H)
                else if rowh = 0 then rowh := Geom.H div RowSpan;
          Result := Result + '<a:tr h="' + IntToStr(Emu(rowh)) + '">';
          for ci := 0 to O.Cols - 1 do
          begin
            cl := O.CellAt(ri, ci);
            tca := '';
            if cl.Covered then
            begin
              OwnerOf(O, ri, ci, orr, occ);
              if occ < ci then tca := tca + ' hMerge="1"';
              if orr < ri then tca := tca + ' vMerge="1"';
            end
            else
            begin
              if cl.ColSpan > 1 then tca := tca + ' gridSpan="' + IntToStr(cl.ColSpan) + '"';
              if cl.RowSpan > 1 then tca := tca + ' rowSpan="' + IntToStr(cl.RowSpan) + '"';
            end;
            Result := Result + CellXml(cl, M, tca);
          end;
          Result := Result + '</a:tr>';
        end;
        Result := Result + '</a:tbl></a:graphicData></a:graphic></p:graphicFrame>';
      end;
    okLine, okArrow:
      begin
        Result := '<p:cxnSp><p:nvCxnSpPr><p:cNvPr id="' + id + '" name="' + EscA(nm) + '"/><p:cNvCxnSpPr/><p:nvPr/></p:nvCxnSpPr><p:spPr>' +
          StringReplace(XfrmXml(r), '<a:xfrm>', '<a:xfrm' + IfThen(O.FlipH, ' flipH="1"', '') + IfThen(O.FlipV, ' flipV="1"', '') + '>', []) +
          '<a:prstGeom prst="line"><a:avLst/></a:prstGeom>';
        if O.HasLine then
          Result := Result + '<a:ln w="' + IntToStr(Max(1, Emu(O.LineWidth))) + '">' + ColorXml(O.LineColor, O.LineSlot) + DashXml(O.LineDash) +
            IfThen(O.Kind = okArrow, '<a:tailEnd type="triangle"/>', '') + '</a:ln>'
        else Result := Result + '<a:ln><a:noFill/></a:ln>';
        Result := Result + '</p:spPr></p:cxnSp>';
      end;
    okRect, okEllipse, okRoundRect, okTriangle, okDiamond, okRightArrow, okStar, okCross, okLeftArrow, okUpArrow, okDownArrow, okLeftRightArrow, okPentagon, okHexagon, okOctagon, okChevron, okHomePlate, okParallelogram, okTrapezoid, okRightTriangle, okStar4, okStar6, okCallout:
      begin
        case O.Kind of
          okEllipse: ptag := 'ellipse';
          okRoundRect: ptag := 'roundRect';
          okTriangle, okDiamond, okRightArrow, okStar, okCross, okLeftArrow, okUpArrow, okDownArrow, okLeftRightArrow, okPentagon, okHexagon, okOctagon, okChevron, okHomePlate, okParallelogram, okTrapezoid, okRightTriangle, okStar4, okStar6, okCallout: ptag := ShapePrst(O.Kind);
        else ptag := 'rect';
        end;
        Result := '<p:sp><p:nvSpPr><p:cNvPr id="' + id + '" name="' + EscA(nm) + '"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr>' + XfrmXml(r, O.Rotation) +
          '<a:prstGeom prst="' + ptag + '">' + AvLstXml(O) + '</a:prstGeom>' + FillXml(O) + LineXml(O) + '</p:spPr>' +
          '<p:txBody><a:bodyPr rtlCol="0" anchor="ctr"/><a:lstStyle/><a:p><a:endParaRPr lang="en-US"/></a:p></p:txBody></p:sp>';
      end;
    okText:
      begin
        if O.Text = nil then Exit;
        sc := FrameScale(S, O, r);
        Result := '<p:sp><p:nvSpPr><p:cNvPr id="' + id + '" name="' + EscA(nm) + '"/>';
        if isPh then Result := Result + '<p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr><p:nvPr>' + PhXml(M, LayoutIdx, O.Placeholder, O.PhIndex) + '</p:nvPr>'
        else Result := Result + '<p:cNvSpPr txBox="1"/><p:nvPr/>';
        Result := Result + '</p:nvSpPr><p:spPr>';
        if hasPos then Result := Result + XfrmXml(r, O.Rotation);
        if not isPh then Result := Result + '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom>';
        if O.HasFill or not isPh then Result := Result + FillXml(O);
        if O.HasLine then Result := Result + LineXml(O);
        MeasureGeom(O.Text, Mm100ToTwips(Max(r.W - 2 * O.Inset, 100)));
        FSpace := sc;
        Result := Result + '</p:spPr><p:txBody>' + BodyPr(O, sc) + '<a:lstStyle/>' + ParasXml(O.Text, M) + '</p:txBody></p:sp>';
        FSpace := 1.0;
        SetLength(FGeom, 0);
        FGeomPara := -1;
        Result := StringReplace(Result, '<p:spPr></p:spPr>', '<p:spPr/>', []);
      end;
  end;
end;

{ a gradient fill: stops, and a line at an angle or a path from the middle }
function TPptx.GradXml(const G: TGradient): string;
var
  i: Integer;
  c: string;
begin
  Result := '<a:gradFill rotWithShape="1"><a:gsLst>';
  for i := 0 to G.Count - 1 do
  begin
    c := ColorXml(G.Stops[i].Color, G.Stops[i].Slot);       { <a:solidFill>X</a:solidFill> }
    c := Copy(c, Length('<a:solidFill>') + 1, Length(c) - Length('<a:solidFill></a:solidFill>'));
    Result := Result + '<a:gs pos="' + IntToStr(G.Stops[i].Pos) + '">' + c + '</a:gs>';
  end;
  Result := Result + '</a:gsLst>';
  if G.Radial then
    Result := Result + '<a:path path="circle"><a:fillToRect l="50000" t="50000" r="50000" b="50000"/></a:path>'
  else
    Result := Result + '<a:lin ang="' + IntToStr((G.Angle mod 360) * 60000) + '" scaled="0"/>';
  Result := Result + '</a:gradFill>';
end;

function TPptx.BgXml(RGB: Cardinal; Slot: Integer; const G: TGradient; const Image: RawByteString; const Mime: string): string;
var
  pic: TSlideObject;
  rid: string;
begin
  if (Image <> '') and (FRels <> nil) then
  begin
    pic := TSlideObject.Create(okPicture);
    try
      pic.ImageData := Image;
      pic.ImageMime := Mime;
      rid := FRels.Add('image', '../media/' + MediaFor(pic));
    finally
      pic.Free;
    end;
    Result := '<p:bg><p:bgPr><a:blipFill dpi="0" rotWithShape="1"><a:blip r:embed="' + rid +
      '"/><a:srcRect/><a:stretch><a:fillRect/></a:stretch></a:blipFill><a:effectLst/></p:bgPr></p:bg>';
  end
  else if G.Active then Result := '<p:bg><p:bgPr>' + GradXml(G) + '<a:effectLst/></p:bgPr></p:bg>'
  else Result := '<p:bg><p:bgPr>' + ColorXml(RGB, Slot) + '<a:effectLst/></p:bgPr></p:bg>';
end;

{ --------------------------------------------------------------------------------------------------- parts }
const
  GrpHead = '<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x="0" y="0"/>' +
    '<a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>';

function TPptx.ThemeXml(const AName: string): string;
var
  c: array[0..7] of string;
  i: Integer;
  function Clr(const Tag, Hex: string): string;
  begin
    Result := '<a:' + Tag + '><a:srgbClr val="' + Hex + '"/></a:' + Tag + '>';
  end;
  function Fonts(const Tag, Face: string): string;
  begin
    Result := '<a:' + Tag + '><a:latin typeface="' + EscA(Face) + '"/><a:ea typeface=""/><a:cs typeface=""/></a:' + Tag + '>';
  end;
  function Ln(W: Integer): string;
  begin
    Result := '<a:ln w="' + IntToStr(W) + '" cap="flat" cmpd="sng" algn="ctr"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill>' +
      '<a:prstDash val="solid"/><a:miter lim="800000"/></a:ln>';
  end;
const
  Fill = '<a:solidFill><a:schemeClr val="phClr"/></a:solidFill>';
begin
  for i := 0 to 7 do c[i] := Hex6(FDeck.Theme.Colors[i]);
  Result := XmlHead + '<a:theme ' + NsA + ' name="' + EscA(AName) + '"><a:themeElements><a:clrScheme name="' + EscA(AName) + '">' +
    Clr('dk1', c[0]) + Clr('lt1', c[1]) + Clr('dk2', c[0]) + Clr('lt2', c[1]) +
    Clr('accent1', c[2]) + Clr('accent2', c[3]) + Clr('accent3', c[4]) + Clr('accent4', c[5]) + Clr('accent5', c[6]) + Clr('accent6', c[7]) +
    Clr('hlink', c[3]) + Clr('folHlink', c[6]) + '</a:clrScheme>' +
    '<a:fontScheme name="' + EscA(AName) + '">' + Fonts('majorFont', FDeck.Theme.HeadFont) + Fonts('minorFont', FDeck.Theme.BodyFont) + '</a:fontScheme>' +
    '<a:fmtScheme name="Office"><a:fillStyleLst>' + Fill + Fill + Fill + '</a:fillStyleLst><a:lnStyleLst>' + Ln(6350) + Ln(12700) + Ln(19050) +
    '</a:lnStyleLst><a:effectStyleLst><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle>' +
    '<a:effectStyle><a:effectLst/></a:effectStyle></a:effectStyleLst><a:bgFillStyleLst>' + Fill + Fill + Fill + '</a:bgFillStyleLst></a:fmtScheme>' +
    '</a:themeElements><a:objectDefaults/><a:extraClrSchemeLst/></a:theme>';
end;

function FindPlaceRect(Deck: TDeck; M: TMaster; const Kind: string; out R: TRect100): Boolean;
var
  l, p: Integer;
begin
  for l := 0 to High(M.Layouts) do
    for p := 0 to High(M.Layouts[l].Places) do
      if (M.Layouts[l].Places[p].Kind = Kind) and (M.Layouts[l].Places[p].Index = 0) then
      begin
        R := Deck.FracToRect(M.Layouts[l].Places[p].Geom);
        Exit(True);
      end;
  Result := False;
end;

function IsDark(Deck: TDeck; M: TMaster): Boolean;
begin
  Result := (M.BackgroundSlot = 0) and M.HasTextColor and (M.TextColorSlot = 1);
end;

function PromptOf(const Kind: string): string;
begin
  if Kind = 'title' then Result := 'Click to edit Master title style'
  else if Kind = 'subtitle' then Result := 'Click to edit Master subtitle style'
  else Result := 'Click to edit Master text styles';
end;

function TPptx.MasterXml(M: TMaster; MasterNo: Integer; FirstLayoutId: Int64): string;
const
  Kinds: array[0..4] of string = ('title', 'body', 'date', 'footer', 'number');
  Idx: array[0..4] of string = ('', ' idx="1"', ' idx="2"', ' idx="3"', ' idx="4"');
  Styles: array[0..4] of string = ('Title', 'Body 1', 'Footer', 'Footer', 'Footer');
var
  i, k: Integer;
  r: TRect100;
  sps, ls, cm, ts: string;
  fr: TFracRect;
  def: array[0..4] of TFracRect;
  o: TSlideObject;
  d: TRichDoc;
  ps: TParaStyle;
  a: TCharAttrs;
  fld: string;
begin
  FNextId := 1;
  FSlideNo := 0;
  def[0] := Frac(500, 500, 9000, 1700); def[1] := Frac(500, 2400, 9000, 6700); def[2] := Frac(500, 9300, 2500, 550);
  def[3] := Frac(3300, 9300, 3400, 550); def[4] := Frac(8000, 9300, 1500, 550);
  sps := '';
  { decor first, the master's own places on top of it do not matter: they have no text of a slide }
  for i := 0 to M.Decor.Count - 1 do
    if TSlideObject(M.Decor[i]).DecorLayout = '' then sps := sps + ObjectXml(nil, M, -1, TSlideObject(M.Decor[i]), True);
  for k := 0 to 4 do
  begin
    if FindPlaceRect(FDeck, M, Kinds[k], r) then else r := FDeck.FracToRect(def[k]);
    d := LookDoc(M, Styles[k]);
    try
      ps := d.ParaStyle(0);
      a := d.ResolveRun(0, 0);
      fld := '';
      if Kinds[k] = 'number' then fld := '<a:fld id="{B6F15528-21DE-4FAA-801E-634DDDAF4B2B}" type="slidenum">' + RPrXml('rPr', a, RunSlot(d, 0, d.Run(0, 0))) + '<a:t>‹#›</a:t></a:fld>'
      else if Kinds[k] = 'date' then fld := '<a:fld id="{E0F6B4C2-7A1D-4F3B-9C58-1D2A6E8B3F70}" type="datetime3">' + RPrXml('rPr', a, RunSlot(d, 0, d.Run(0, 0))) + '<a:t>' + FormatDateTime('d mmmm yyyy', Date) + '</a:t></a:fld>'
      else fld := '<a:r>' + RPrXml('rPr', a, RunSlot(d, 0, d.Run(0, 0))) + '<a:t>' + PromptOf(Kinds[k]) + '</a:t></a:r>';
      sps := sps + '<p:sp><p:nvSpPr><p:cNvPr id="' + IntToStr(NewId) + '" name="' + EscA(Kinds[k]) + '"/><p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr><p:nvPr><p:ph type="' +
        PhType(Kinds[k]) + '"' + Idx[k] + '/></p:nvPr></p:nvSpPr><p:spPr>' + XfrmXml(r) + '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr>' +
        '<p:txBody><a:bodyPr vert="horz" lIns="' + IntToStr(Emu(DefaultInset)) + '" tIns="' + IntToStr(Emu(DefaultInset)) + '" rIns="' + IntToStr(Emu(DefaultInset)) +
        '" bIns="' + IntToStr(Emu(DefaultInset)) + '" rtlCol="0" anchor="' + IfThen(Kinds[k] = 'title', 'ctr', IfThen(Kinds[k] = 'body', 't', 'ctr')) +
        '"><a:normAutofit/></a:bodyPr><a:lstStyle/><a:p><a:pPr' + PPrAttrs(ps, False) + '/>' + fld + '</a:p></p:txBody></p:sp>';
    finally
      d.Free;
    end;
  end;
  if IsDark(FDeck, M) then
    cm := '<p:clrMap bg1="dk1" tx1="lt1" bg2="dk2" tx2="lt2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>'
  else
    cm := '<p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>';
  ls := '<p:sldLayoutIdLst>';
  for i := 0 to High(M.Layouts) do
    ls := ls + '<p:sldLayoutId id="' + IntToStr(FirstLayoutId + i) + '" r:id="' + FRels.Add('slideLayout', '../slideLayouts/slideLayout' + IntToStr(FLayoutMasterNo + i + 1) + '.xml') + '"/>';
  ls := ls + '</p:sldLayoutIdLst>';
  ts := '<p:txStyles><p:titleStyle>' + LvlXml('lvl1pPr', M, 'Title') + '</p:titleStyle><p:bodyStyle>';
  for i := 1 to 5 do ts := ts + LvlXml('lvl' + IntToStr(i) + 'pPr', M, 'Body ' + IntToStr(i));
  ts := ts + '</p:bodyStyle><p:otherStyle>' + LvlXml('lvl1pPr', M, 'Normal') + '</p:otherStyle></p:txStyles>';
  Result := XmlHead + '<p:sldMaster ' + NsA + ' ' + NsR + ' ' + NsP + '><p:cSld name="' + EscA(M.Name) + '">' + BgXml(M.Background, M.BackgroundSlot, M.BgGrad, M.BgImage, M.BgImageMime) +
    '<p:spTree>' + GrpHead + sps + '</p:spTree></p:cSld>' + cm + ls + ts + '</p:sldMaster>';
end;

function TPptx.LayoutXml(M: TMaster; Idx: Integer): string;
var
  p: Integer;
  pd: TPlaceholderDef;
  r: TRect100;
  sps, anc, body, ls: string;
  d: TRichDoc;
  a: TCharAttrs;
  slot: Integer;
begin
  FNextId := 1;
  FSlideNo := 0;
  sps := '';
  for p := 0 to M.Decor.Count - 1 do
    if TSlideObject(M.Decor[p]).DecorLayout = M.Layouts[Idx].Name then sps := sps + ObjectXml(nil, M, Idx, TSlideObject(M.Decor[p]), True);
  for p := 0 to High(M.Layouts[Idx].Places) do
  begin
    pd := M.Layouts[Idx].Places[p];
    r := FDeck.FracToRect(pd.Geom);
    case pd.Anchor of
      vaMiddle: anc := 'ctr';
      vaBottom: anc := 'b';
    else anc := 't';
    end;
    d := LookDoc(M, pd.Style);
    try
      a := d.ResolveRun(0, 0);
      slot := RunSlot(d, 0, d.Run(0, 0));
      ls := '<a:lstStyle>' + LvlXml('lvl1pPr', M, pd.Style) + '</a:lstStyle>';
      if pd.Kind = 'number' then
        body := '<a:fld id="{B6F15528-21DE-4FAA-801E-634DDDAF4B2B}" type="slidenum">' + RPrXml('rPr', a, slot) + '<a:t>‹#›</a:t></a:fld>'
      else if pd.Kind = 'date' then
        body := '<a:fld id="{E0F6B4C2-7A1D-4F3B-9C58-1D2A6E8B3F70}" type="datetime3">' + RPrXml('rPr', a, slot) + '<a:t>' + FormatDateTime('d mmmm yyyy', Date) + '</a:t></a:fld>'
      else
        body := '<a:r>' + RPrXml('rPr', a, slot) + '<a:t>' + PromptOf(pd.Kind) + '</a:t></a:r>';
      sps := sps + '<p:sp><p:nvSpPr><p:cNvPr id="' + IntToStr(NewId) + '" name="' + EscA(pd.Kind + ' ' + IntToStr(p + 1)) + '"/><p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr><p:nvPr>' +
        PhXml(M, Idx, pd.Kind, pd.Index) + '</p:nvPr></p:nvSpPr><p:spPr>' + XfrmXml(r) + '</p:spPr><p:txBody><a:bodyPr vert="horz" lIns="' + IntToStr(Emu(DefaultInset)) +
        '" tIns="' + IntToStr(Emu(DefaultInset)) + '" rIns="' + IntToStr(Emu(DefaultInset)) + '" bIns="' + IntToStr(Emu(DefaultInset)) + '" rtlCol="0" anchor="' + anc +
        '"><a:normAutofit/></a:bodyPr>' + ls + '<a:p><a:r>' + '' + '</a:r>' + '</a:p></p:txBody></p:sp>';
      { the paragraph: replace the empty run placeholder by the prompt }
      sps := StringReplace(sps, '<a:p><a:r></a:r></a:p></p:txBody></p:sp>', '<a:p>' + body + '</a:p></p:txBody></p:sp>', []);
    finally
      d.Free;
    end;
  end;
  Result := XmlHead + '<p:sldLayout ' + NsA + ' ' + NsR + ' ' + NsP + ' preserve="1" userDrawn="1"><p:cSld name="' + EscA(M.Layouts[Idx].Name) + '"><p:spTree>' +
    GrpHead + sps + '</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>';
end;

function TPptx.SlideXml(S: TSlide; SlideNo: Integer; HasNotes: Boolean): string;
var
  i, j, k: Integer;
  m: TMaster;
  sps, bg, show, inner: string;
  li: Integer;
  o: TSlideObject;
  gr: TRect100;
begin
  FNextId := 1;
  FSlideNo := SlideNo;
  FieldSlide := S;
  FreeAndNil(FObjIds);
  FObjIds := TStringList.Create;
  FreeAndNil(FGrpIds);
  FGrpIds := TStringList.Create;
  m := FDeck.FindMaster(S.Master);
  if m = nil then m := FDeck.Masters[0];
  if not m.FindLayout(S.Layout, li) then li := 0;
  sps := '';
  sps := GroupRangeXml(S, m, li, 0, S.Objects.Count - 1, 0);
  bg := '';
  if S.HasBg then bg := BgXml(S.Bg, S.BgSlot, S.BgGrad, S.BgImage, S.BgImageMime);
  show := '';
  if S.Hidden then show := ' show="0"';
  Result := XmlHead + '<p:sld ' + NsA + ' ' + NsR + ' ' + NsP + show + '><p:cSld>' + bg + '<p:spTree>' + GrpHead + sps + '</p:spTree></p:cSld>' +
    '<p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr>' + TransitionXml(S) + TimingXml(S) + '</p:sld>';
end;

{ the objects First..Last of a slide as shapes and groups; Depth: how many group levels around them are already open. A run of
  objects that share the group at this level is a <p:grpSp> (whose own space is the slide's, so the members keep their places). }
function TPptx.GroupRangeXml(S: TSlide; M: TMaster; LayoutIdx, First, Last, Depth: Integer): string;
var
  i, j, k, g, gid: Integer;
  o: TSlideObject;
  ch, c2: TGroupChain;
  gr: TRect100;
  inner: string;

  function Box(Q: TSlideObject): TRect100;
  begin
    Result := FDeck.RectOf(S, Q);
    if (Q.Rotation <> 0) and Rotatable(Q) then Result := RotatedBounds(Result, Q.Rotation);
  end;

begin
  Result := '';
  i := First;
  while i <= Last do
  begin
    o := TSlideObject(S.Objects[i]);
    ch := GroupChain(o);
    j := i;
    g := 0;
    if Length(ch) > Depth then
    begin
      g := ch[High(ch) - Depth];
      while j + 1 <= Last do
      begin
        c2 := GroupChain(TSlideObject(S.Objects[j + 1]));
        if (Length(c2) > Depth) and (c2[High(c2) - Depth] = g) then Inc(j) else Break;
      end;
    end;
    if (g <> 0) and (j > i) then
    begin
      gr := Box(o);
      for k := i + 1 to j do gr := UnionRect(gr, Box(TSlideObject(S.Objects[k])));
      inner := GroupRangeXml(S, M, LayoutIdx, i, j, Depth + 1);
      gid := NewId;
      if FGrpIds <> nil then FGrpIds.Values[IntToStr(g)] := IntToStr(gid);
      Result := Result + '<p:grpSp><p:nvGrpSpPr><p:cNvPr id="' + IntToStr(gid) + '" name="Group ' + IntToStr(g) +
        '"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x="' + IntToStr(Emu(gr.X)) + '" y="' + IntToStr(Emu(gr.Y)) +
        '"/><a:ext cx="' + IntToStr(Emu(Max(gr.W, 1))) + '" cy="' + IntToStr(Emu(Max(gr.H, 1))) + '"/><a:chOff x="' + IntToStr(Emu(gr.X)) +
        '" y="' + IntToStr(Emu(gr.Y)) + '"/><a:chExt cx="' + IntToStr(Emu(Max(gr.W, 1))) + '" cy="' + IntToStr(Emu(Max(gr.H, 1))) +
        '"/></a:xfrm></p:grpSpPr>' + inner + '</p:grpSp>';
    end
    else
    begin
      j := i;
      Result := Result + ObjectXml(S, M, LayoutIdx, o, False);
    end;
    i := j + 1;
  end;
end;

{ <p:timing>: the entrance effects of the slide, one <p:par> per click, in it a <p:par> per step (the effects that start together),
  in it the effects as PowerPoint writes them (preset numbers: 1 appear, 10 fade, 2 fly in, 22 wipe, 53 zoom) }
function TPptx.TimingXml(S: TSlide): string;
const
  Sub1: array[0..3] of Integer = (8, 1, 2, 4);                         { from left, top, right, bottom }
  ClsAttr: array[TAnimClass] of string = ('entr', 'emph', 'exit', 'path');
  WipeDir: array[0..3] of string = ('left', 'up', 'right', 'down');
var
  items: TAnimItems;
  gc, g, i, j, id, spid: Integer;
  body, steps, effs, bld, tgt, node, preset, filt, ax, ay, xfrom, yfrom, grpAttr: string;
  stepBase, sub, dd, dms, grpNo: Integer;
  key, par, inter, done, trigId: string;
  firstEff: Boolean;
  cls: TAnimClass;
  o: TSlideObject;
  idStr: string;
  isSp: Boolean;
  seen: TStringList;
  function NextN: Integer;
  begin
    Inc(id);
    Result := id;
  end;
  function SetXml(const T, Vis: string; Delay: Integer): string;
  begin
    Result := '<p:set><p:cBhvr><p:cTn id="' + IntToStr(NextN) + '" dur="1" fill="hold"><p:stCondLst><p:cond delay="' + IntToStr(Delay) + '"/></p:stCondLst></p:cTn>' +
      '<p:tgtEl>' + T + '</p:tgtEl><p:attrNameLst><p:attrName>style.visibility</p:attrName></p:attrNameLst></p:cBhvr><p:to><p:strVal val="' + Vis + '"/></p:to></p:set>';
  end;
  function EffXml(const T, Filter: string; Ms: Integer; const Trans: string): string;
  begin
    Result := '<p:animEffect transition="' + Trans + '" filter="' + Filter + '"><p:cBhvr><p:cTn id="' + IntToStr(NextN) + '" dur="' + IntToStr(Ms) + '"/><p:tgtEl>' + T +
      '</p:tgtEl></p:cBhvr></p:animEffect>';
  end;
  function AnimXml(const T, Attr, From, ToV: string; Ms: Integer; Hold: Boolean): string;
  begin
    Result := '<p:anim calcmode="lin" valueType="num"><p:cBhvr additive="base"><p:cTn id="' + IntToStr(NextN) + '" dur="' + IntToStr(Ms) + '"' + IfThen(Hold, ' fill="hold"', '') + '/><p:tgtEl>' + T +
      '</p:tgtEl><p:attrNameLst><p:attrName>' + Attr + '</p:attrName></p:attrNameLst></p:cBhvr><p:tavLst><p:tav tm="0"><p:val><p:strVal val="' + From +
      '"/></p:val></p:tav><p:tav tm="100000"><p:val><p:strVal val="' + ToV + '"/></p:val></p:tav></p:tavLst></p:anim>';
  end;
  { one effect as a <p:par>; empty when it cannot be written (an object in a group) }
  function EffectPar(i: Integer; CondDelay: Integer; const NodeType: string): string;
  var
    iter: string;
  begin
    Result := '';
    o := items[i].Obj;
    if items[i].Grp <> 0 then
    begin
      { the effect of a group goes to the group }
      idStr := FGrpIds.Values[IntToStr(items[i].Grp)];
      if idStr = '' then
      begin
        Rep('The animation of a group was not exported.');
        Exit;
      end;
      isSp := False;
    end
    else
    begin
      idStr := FObjIds.Values[IntToStr(PtrUInt(o))];
      if (idStr = '') or (o.Group <> 0) then
      begin
        Rep('The animation of an object that is in a group is not exported.');
        Exit;
      end;
      isSp := not (o.Kind in [okPicture, okMedia, okTable]);
    end;
    spid := StrToIntDef(idStr, 0);
    if items[i].Para >= 0 then
      tgt := '<p:spTgt spid="' + idStr + '"><p:txEl><p:pRg st="' + IntToStr(items[i].Para) + '" end="' + IntToStr(items[i].Para) + '"/></p:txEl></p:spTgt>'
    else tgt := '<p:spTgt spid="' + idStr + '"/>';
    { each effect of one shape has a build number of its own (grpId) }
    key := idStr + '/' + ClassName_(items[i].Cls);
    if seen.Values[key] = '' then
    begin
      grpNo := StrToIntDef(seen.Values[idStr], 0);
      seen.Values[idStr] := IntToStr(grpNo + 1);
      seen.Values[key] := IntToStr(grpNo);
      if isSp then
        bld := bld + '<p:bldP spid="' + idStr + '" grpId="' + IntToStr(grpNo) + '"' +
          IfThen((items[i].Para >= 0) and (items[i].Cls = acEntrance), ' build="p"', ' animBg="1"') + '/>';
    end;
    if isSp then grpAttr := ' grpId="' + seen.Values[key] + '"' else grpAttr := '';
    cls := items[i].Cls;
    dd := items[i].Dir and 3;
    dms := items[i].UnitMs;
    preset := '1';
    sub := 0;
    node := '';
    iter := '';
    if items[i].Split <> 0 then
      iter := '<p:iterate type="' + IfThen(items[i].Split = 2, 'lt', 'wd') + '"><p:tmPct val="' + IntToStr(items[i].SplitPct * 1000) + '"/></p:iterate>';
    case items[i].Effect of
      aeAppear:
        begin
          preset := '1';
          node := SetXml(tgt, IfThen(cls = acExit, 'hidden', 'visible'), 0);
        end;
      aeFade:
        begin
          preset := '10';
          if cls = acExit then node := EffXml(tgt, 'fade', dms, 'out') + SetXml(tgt, 'hidden', Max(0, dms - 1))
          else node := SetXml(tgt, 'visible', 0) + EffXml(tgt, 'fade', dms, 'in');
        end;
      aeWipe:
        begin
          preset := '22';
          sub := Sub1[dd];
          if cls = acExit then node := EffXml(tgt, 'wipe(' + WipeDir[dd] + ')', dms, 'out') + SetXml(tgt, 'hidden', Max(0, dms - 1))
          else node := SetXml(tgt, 'visible', 0) + EffXml(tgt, 'wipe(' + WipeDir[dd] + ')', dms, 'in');
        end;
      aeZoom:
        begin
          preset := '53';
          sub := 16;
          if cls = acExit then
            node := AnimXml(tgt, 'ppt_w', 'ppt_w', '0', dms, False) + AnimXml(tgt, 'ppt_h', 'ppt_h', '0', dms, False) + EffXml(tgt, 'fade', dms, 'out') +
              SetXml(tgt, 'hidden', Max(0, dms - 1))
          else
            node := SetXml(tgt, 'visible', 0) + AnimXml(tgt, 'ppt_w', '0', '#ppt_w', dms, True) + AnimXml(tgt, 'ppt_h', '0', '#ppt_h', dms, True) +
              EffXml(tgt, 'fade', dms, 'in');
        end;
      aeFly:
        begin
          preset := '2';
          sub := Sub1[dd];
          if cls = acExit then
          begin
            xfrom := 'ppt_x'; yfrom := 'ppt_y';
            case dd of
              0: xfrom := '0-ppt_w/2';
              1: yfrom := '0-ppt_h/2';
              2: xfrom := '1+ppt_w/2';
              3: yfrom := '1+ppt_h/2';
            end;
            node := AnimXml(tgt, 'ppt_x', 'ppt_x', xfrom, dms, False) + AnimXml(tgt, 'ppt_y', 'ppt_y', yfrom, dms, False) + SetXml(tgt, 'hidden', Max(0, dms - 1));
          end
          else
          begin
            xfrom := '#ppt_x'; yfrom := '#ppt_y';
            case dd of
              0: xfrom := '0-#ppt_w/2';
              1: yfrom := '0-#ppt_h/2';
              2: xfrom := '1+#ppt_w/2';
              3: yfrom := '1+#ppt_h/2';
            end;
            node := SetXml(tgt, 'visible', 0) + AnimXml(tgt, 'ppt_x', xfrom, '#ppt_x', dms, True) + AnimXml(tgt, 'ppt_y', yfrom, '#ppt_y', dms, True);
          end;
        end;
      aeLine, aeCircle, aeCustom:
        begin
          preset := '0';
          node := '<p:animMotion origin="layout" path="' + items[i].Path + '" pathEditMode="relative" ptsTypes=""><p:cBhvr><p:cTn id="' + IntToStr(NextN) +
            '" dur="' + IntToStr(dms) + '" fill="hold"/><p:tgtEl>' + tgt + '</p:tgtEl><p:attrNameLst><p:attrName>ppt_x</p:attrName><p:attrName>ppt_y</p:attrName>' +
            '</p:attrNameLst></p:cBhvr></p:animMotion>';
        end;
      aeSpin:
        begin
          preset := '8';
          node := '<p:animRot by="21600000"><p:cBhvr><p:cTn id="' + IntToStr(NextN) + '" dur="' + IntToStr(dms) + '" fill="hold"/><p:tgtEl>' + tgt +
            '</p:tgtEl><p:attrNameLst><p:attrName>r</p:attrName></p:attrNameLst></p:cBhvr></p:animRot>';
        end;
      aeGrow:
        begin
          { grows to 130 per cent and back again: half the time out, half back }
          preset := '6';
          node := '<p:animScale><p:cBhvr><p:cTn id="' + IntToStr(NextN) + '" dur="' + IntToStr(Max(1, dms div 2)) + '" autoRev="1" fill="hold"/><p:tgtEl>' + tgt +
            '</p:tgtEl></p:cBhvr><p:by x="130000" y="130000"/></p:animScale>';
        end;
    end;
    Result := Result + '<p:par><p:cTn id="' + IntToStr(NextN) + '" presetID="' + preset + '" presetClass="' + ClsAttr[cls] + '" presetSubtype="' +
      IntToStr(sub) + '" fill="hold"' + grpAttr +
      ' nodeType="' + NodeType + '"><p:stCondLst><p:cond delay="' + IntToStr(CondDelay) + '"/></p:stCondLst>' + iter + '<p:childTnLst>' + node + '</p:childTnLst></p:cTn></p:par>';
  end;
begin
  Result := '';
  items := BuildTimeline(S, gc);
  if Length(items) = 0 then Exit;
  id := 2;                                  { 1 is the root, 2 the main sequence }
  body := '';
  bld := '';
  done := '';
  seen := TStringList.Create;
  try
    for g := 0 to gc - 1 do
    begin
      steps := '';
      stepBase := -1;
      effs := '';
      for i := 0 to High(items) do
      begin
        if (items[i].Group <> g) or (items[i].Trig <> 0) then Continue;
        par := EffectPar(i, items[i].StartMs - items[i].BaseMs,
          IfThen(items[i].Start = asClick, 'clickEffect', IfThen(items[i].Start = asWith, 'withEffect', 'afterEffect')));
        if par = '' then Continue;
        if (stepBase <> items[i].BaseMs) and (effs <> '') then
        begin
          steps := steps + '<p:par><p:cTn id="' + IntToStr(NextN) + '" fill="hold"><p:stCondLst><p:cond delay="' + IntToStr(stepBase) + '"/></p:stCondLst><p:childTnLst>' +
            effs + '</p:childTnLst></p:cTn></p:par>';
          effs := '';
        end;
        stepBase := items[i].BaseMs;
        effs := effs + par;
      end;
      if effs <> '' then
        steps := steps + '<p:par><p:cTn id="' + IntToStr(NextN) + '" fill="hold"><p:stCondLst><p:cond delay="' + IntToStr(Max(0, stepBase)) + '"/></p:stCondLst><p:childTnLst>' +
          effs + '</p:childTnLst></p:cTn></p:par>';
      if steps = '' then Continue;
      body := body + '<p:par><p:cTn id="' + IntToStr(NextN) + '" fill="hold"><p:stCondLst><p:cond delay="indefinite"/>' +
        IfThen(g = 0, '<p:cond evt="onBegin" delay="0"><p:tn val="2"/></p:cond>', '') + '</p:stCondLst><p:childTnLst>' + steps + '</p:childTnLst></p:cTn></p:par>';
    end;
    { the effects a click on an object starts: a sequence of their own for each object }
    inter := '';
    for i := 0 to High(items) do
    begin
      if (items[i].Trig = 0) or (Pos(',' + IntToStr(items[i].Trig) + ',', done) > 0) then Continue;
      done := done + ',' + IntToStr(items[i].Trig) + ',';
      trigId := '';
      for j := 0 to S.Objects.Count - 1 do
        if TSlideObject(S.Objects[j]).Uid = items[i].Trig then trigId := FObjIds.Values[IntToStr(PtrUInt(S.Objects[j]))];
      if trigId = '' then begin Rep('An animation that starts when an object is clicked lost that object.'); Continue; end;
      effs := '';
      firstEff := True;
      for j := i to High(items) do
        if items[j].Trig = items[i].Trig then
        begin
          par := EffectPar(j, items[j].StartMs, IfThen(firstEff, 'clickEffect', IfThen(items[j].Start = asAfter, 'afterEffect', 'withEffect')));
          if par <> '' then firstEff := False;
          effs := effs + par;
        end;
      if effs = '' then Continue;
      inter := inter + '<p:seq concurrent="1" nextAc="seek"><p:cTn id="' + IntToStr(NextN) + '" restart="whenNotActive" fill="hold" evtFilter="cancelBubble" nodeType="interactiveSeq">' +
        '<p:stCondLst><p:cond evt="onClick" delay="0"><p:tgtEl><p:spTgt spid="' + trigId + '"/></p:tgtEl></p:cond></p:stCondLst>' +
        '<p:endSync evt="end" delay="0"><p:rtn val="all"/></p:endSync><p:childTnLst><p:par><p:cTn id="' + IntToStr(NextN) + '" fill="hold"><p:stCondLst><p:cond delay="0"/></p:stCondLst>' +
        '<p:childTnLst><p:par><p:cTn id="' + IntToStr(NextN) + '" fill="hold"><p:stCondLst><p:cond delay="0"/></p:stCondLst><p:childTnLst>' + effs +
        '</p:childTnLst></p:cTn></p:par></p:childTnLst></p:cTn></p:par></p:childTnLst></p:cTn>' +
        '<p:nextCondLst><p:cond evt="onClick" delay="0"><p:tgtEl><p:spTgt spid="' + trigId + '"/></p:tgtEl></p:cond></p:nextCondLst></p:seq>';
    end;
  finally
    seen.Free;
  end;
  if (body = '') and (inter = '') then Exit;
  Result := '<p:timing><p:tnLst><p:par><p:cTn id="1" dur="indefinite" restart="never" nodeType="tmRoot"><p:childTnLst>' +
    '<p:seq concurrent="1" nextAc="seek"><p:cTn id="2" dur="indefinite" nodeType="mainSeq"><p:childTnLst>' + body + '</p:childTnLst></p:cTn>' +
    '<p:prevCondLst><p:cond evt="onPrev" delay="0"><p:tgtEl><p:sldTgt/></p:tgtEl></p:cond></p:prevCondLst>' +
    '<p:nextCondLst><p:cond evt="onNext" delay="0"><p:tgtEl><p:sldTgt/></p:tgtEl></p:cond></p:nextCondLst></p:seq>' + inter + '</p:childTnLst></p:cTn></p:par></p:tnLst>' +
    IfThen(bld <> '', '<p:bldLst>' + bld + '</p:bldLst>', '') + '</p:timing>';
end;

{ <p:transition>: PowerPoint knows speeds, not seconds; the direction of push, wipe and cover is the way the movement goes }
function TPptx.TransitionXml(S: TSlide): string;
const
  Spd: array[TTransSpeed] of string = ('slow', 'med', 'fast');
  Dirs: array[TTransDir] of string = ('r', 'l', 'd', 'u');      { from the left: it moves to the right }
var
  at, kid: string;
begin
  Result := '';
  if (S.TransKind = tkNone) and (S.AdvanceSecs <= 0) then Exit;
  at := '';
  if S.TransKind <> tkNone then at := ' spd="' + Spd[S.TransSpeed] + '"';
  if S.AdvanceSecs > 0 then at := at + ' advTm="' + IntToStr(S.AdvanceSecs * 1000) + '"';
  case S.TransKind of
    tkFade: kid := '<p:fade/>';
    tkDissolve: kid := '<p:dissolve/>';
    tkPush: kid := '<p:push dir="' + Dirs[S.TransDir] + '"/>';
    tkWipe: kid := '<p:wipe dir="' + Dirs[S.TransDir] + '"/>';
    tkCover: kid := '<p:cover dir="' + Dirs[S.TransDir] + '"/>';
  else kid := '';
  end;
  Result := '<p:transition' + at + '>' + kid + '</p:transition>';
end;

function TPptx.NotesXml(S: TSlide; SlideNo: Integer): string;
begin
  FNextId := 1;
  FSlideNo := SlideNo;
  Result := XmlHead + '<p:notes ' + NsA + ' ' + NsR + ' ' + NsP + '><p:cSld><p:spTree>' + GrpHead +
    '<p:sp><p:nvSpPr><p:cNvPr id="2" name="Slide Image Placeholder 1"/><p:cNvSpPr><a:spLocks noGrp="1" noRot="1" noChangeAspect="1"/></p:cNvSpPr>' +
    '<p:nvPr><p:ph type="sldImg"/></p:nvPr></p:nvSpPr><p:spPr/></p:sp>' +
    '<p:sp><p:nvSpPr><p:cNvPr id="3" name="Notes Placeholder 2"/><p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr><p:nvPr><p:ph type="body" idx="1"/></p:nvPr></p:nvSpPr>' +
    '<p:spPr/><p:txBody><a:bodyPr/><a:lstStyle/>' + ParasXml(S.Notes, nil) + '</p:txBody></p:sp></p:spTree></p:cSld>' +
    '<p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:notes>';
end;

function TPptx.NotesMasterXml: string;
begin
  Result := XmlHead + '<p:notesMaster ' + NsA + ' ' + NsR + ' ' + NsP + '><p:cSld><p:bg><p:bgRef idx="1001"><a:schemeClr val="bg1"/></p:bgRef></p:bg><p:spTree>' + GrpHead +
    '<p:sp><p:nvSpPr><p:cNvPr id="2" name="Slide Image Placeholder 1"/><p:cNvSpPr><a:spLocks noGrp="1" noRot="1" noChangeAspect="1"/></p:cNvSpPr>' +
    '<p:nvPr><p:ph type="sldImg" idx="2"/></p:nvPr></p:nvSpPr><p:spPr><a:xfrm><a:off x="685800" y="1143000"/><a:ext cx="5486400" cy="3086100"/></a:xfrm>' +
    '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:noFill/><a:ln w="12700"><a:solidFill><a:prstClr val="black"/></a:solidFill></a:ln></p:spPr></p:sp>' +
    '<p:sp><p:nvSpPr><p:cNvPr id="3" name="Notes Placeholder 2"/><p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr><p:nvPr><p:ph type="body" sz="quarter" idx="3"/></p:nvPr></p:nvSpPr>' +
    '<p:spPr><a:xfrm><a:off x="685800" y="4400550"/><a:ext cx="5486400" cy="3600450"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr>' +
    '<p:txBody><a:bodyPr vert="horz" lIns="91440" tIns="45720" rIns="91440" bIns="45720" rtlCol="0"/><a:lstStyle/><a:p><a:pPr lvl="0"/>' +
    '<a:r><a:rPr lang="en-US"/><a:t>Click to edit Master text styles</a:t></a:r></a:p></p:txBody></p:sp></p:spTree></p:cSld>' +
    '<p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>' +
    '<p:notesStyle><a:lvl1pPr marL="0" algn="l" defTabSz="914400" rtl="0" eaLnBrk="1" latinLnBrk="0" hangingPunct="1"><a:defRPr sz="1200" kern="1200"><a:solidFill><a:schemeClr val="tx1"/></a:solidFill>' +
    '<a:latin typeface="+mn-lt"/></a:defRPr></a:lvl1pPr></p:notesStyle></p:notesMaster>';
end;

function TPptx.PresentationXml(const MasterRIds, SlideRIds: array of string; NotesRId: string): string;
var
  i: Integer;
begin
  Result := XmlHead + '<p:presentation ' + NsA + ' ' + NsR + ' ' + NsP + ' saveSubsetFonts="1"><p:sldMasterIdLst>';
  for i := 0 to High(MasterRIds) do Result := Result + '<p:sldMasterId id="' + IntToStr(Int64(2147483648) + i * 1000) + '" r:id="' + MasterRIds[i] + '"/>';
  Result := Result + '</p:sldMasterIdLst>';
  if NotesRId <> '' then Result := Result + '<p:notesMasterIdLst><p:notesMasterId r:id="' + NotesRId + '"/></p:notesMasterIdLst>';
  Result := Result + '<p:sldIdLst>';
  for i := 0 to High(SlideRIds) do Result := Result + '<p:sldId id="' + IntToStr(256 + i) + '" r:id="' + SlideRIds[i] + '"/>';
  Result := Result + '</p:sldIdLst><p:sldSz cx="' + IntToStr(Emu(FDeck.Width)) + '" cy="' + IntToStr(Emu(FDeck.Height)) + '"/>' +
    '<p:notesSz cx="6858000" cy="9144000"/>' + SectionsXml + '</p:presentation>';
end;

{ --------------------------------------------------------------------------------------------------- the file }
procedure PutZip(z: TZipper; const Name, Content: string; Keep: TList);
var
  ms: TMemoryStream;
begin
  ms := TMemoryStream.Create;
  Keep.Add(ms);
  if Content <> '' then ms.WriteBuffer(Content[1], Length(Content));
  ms.Position := 0;
  z.Entries.AddFileEntry(ms, Name);
end;

procedure TPptx.Save(const FileName: string);
var
  mi, li, si, nl, themeNo: Integer;
  pres: TRels;
  mr: array of string;
  sr: array of string;
  notesR, ct, nm, sx: string;
  layoutBase: array of Integer;
  lrels, srels, nrels: TRels;
  m: TMaster;
  s: TSlide;
  anyNotes: Boolean;
  z: TZipper;
  keep: TList;
  i, noteN: Integer;
  hasN: Boolean;
begin
  if FDeck.MasterCount = 0 then raise Exception.Create('The deck has no master');
  FDeck.SyncStyles;
  pres := TRels.Create;
  SetLength(mr, FDeck.MasterCount);
  SetLength(layoutBase, FDeck.MasterCount);
  nl := 0;
  for mi := 0 to FDeck.MasterCount - 1 do begin layoutBase[mi] := nl; Inc(nl, Length(FDeck.Masters[mi].Layouts)); end;
  try
    { masters, their layouts and themes }
    for mi := 0 to FDeck.MasterCount - 1 do
    begin
      m := FDeck.Masters[mi];
      themeNo := mi + 1;
      mr[mi] := pres.Add('slideMaster', 'slideMasters/slideMaster' + IntToStr(mi + 1) + '.xml');
      FLayoutMasterNo := layoutBase[mi];
      FRels := TRels.Create;
      try
        FRels.Add('theme', '../theme/theme' + IntToStr(themeNo) + '.xml');
        AddPart('ppt/slideMasters/slideMaster' + IntToStr(mi + 1) + '.xml', MasterXml(m, mi + 1, Int64(2147483648) + mi * 1000 + 1),
          'application/vnd.openxmlformats-officedocument.presentationml.slideMaster+xml');
        AddPart('ppt/slideMasters/_rels/slideMaster' + IntToStr(mi + 1) + '.xml.rels', FRels.Xml, '');
      finally
        FreeAndNil(FRels);
      end;
      AddPart('ppt/theme/theme' + IntToStr(themeNo) + '.xml', ThemeXml(m.Name), 'application/vnd.openxmlformats-officedocument.theme+xml');
      for li := 0 to High(m.Layouts) do
      begin
        lrels := TRels.Create;
        FRels := lrels;
        try
          lrels.Add('slideMaster', '../slideMasters/slideMaster' + IntToStr(mi + 1) + '.xml');
          AddPart('ppt/slideLayouts/slideLayout' + IntToStr(layoutBase[mi] + li + 1) + '.xml', LayoutXml(m, li),
            'application/vnd.openxmlformats-officedocument.presentationml.slideLayout+xml');
          AddPart('ppt/slideLayouts/_rels/slideLayout' + IntToStr(layoutBase[mi] + li + 1) + '.xml.rels', lrels.Xml, '');
        finally
          FRels := nil;
          lrels.Free;
        end;
      end;
    end;
    { notes master and its theme, when any slide has notes }
    anyNotes := False;
    for si := 0 to FDeck.SlideCount - 1 do
      if not FDeck.Slides[si].Notes.IsEmpty then anyNotes := True;
    notesR := '';
    if anyNotes then
    begin
      notesR := pres.Add('notesMaster', 'notesMasters/notesMaster1.xml');
      nrels := TRels.Create;
      try
        nrels.Add('theme', '../theme/theme' + IntToStr(FDeck.MasterCount + 1) + '.xml');
        AddPart('ppt/notesMasters/notesMaster1.xml', NotesMasterXml, 'application/vnd.openxmlformats-officedocument.presentationml.notesMaster+xml');
        AddPart('ppt/notesMasters/_rels/notesMaster1.xml.rels', nrels.Xml, '');
      finally
        nrels.Free;
      end;
      AddPart('ppt/theme/theme' + IntToStr(FDeck.MasterCount + 1) + '.xml', ThemeXml('Notes'), 'application/vnd.openxmlformats-officedocument.theme+xml');
    end;
    { slides }
    SetLength(sr, FDeck.SlideCount);
    noteN := 0;
    for si := 0 to FDeck.SlideCount - 1 do
    begin
      s := FDeck.Slides[si];
      mi := FDeck.MasterIndex(s.Master);
      if mi < 0 then mi := 0;
      m := FDeck.Masters[mi];
      if not m.FindLayout(s.Layout, li) then li := 0;
      sr[si] := pres.Add('slide', 'slides/slide' + IntToStr(si + 1) + '.xml');
      hasN := not s.Notes.IsEmpty;
      srels := TRels.Create;
      FRels := srels;
      try
        srels.Add('slideLayout', '../slideLayouts/slideLayout' + IntToStr(layoutBase[mi] + li + 1) + '.xml');
        sx := SlideXml(s, si + 1, hasN);
        if hasN then
        begin
          Inc(noteN);
          srels.Add('notesSlide', '../notesSlides/notesSlide' + IntToStr(noteN) + '.xml');
        end;
        AddPart('ppt/slides/slide' + IntToStr(si + 1) + '.xml', sx, 'application/vnd.openxmlformats-officedocument.presentationml.slide+xml');
        AddPart('ppt/slides/_rels/slide' + IntToStr(si + 1) + '.xml.rels', srels.Xml, '');
      finally
        FRels := nil;
        srels.Free;
      end;
      if hasN then
      begin
        nrels := TRels.Create;
        try
          nrels.Add('notesMaster', '../notesMasters/notesMaster1.xml');
          nrels.Add('slide', '../slides/slide' + IntToStr(si + 1) + '.xml');
          AddPart('ppt/notesSlides/notesSlide' + IntToStr(noteN) + '.xml', NotesXml(s, si + 1), 'application/vnd.openxmlformats-officedocument.presentationml.notesSlide+xml');
          AddPart('ppt/notesSlides/_rels/notesSlide' + IntToStr(noteN) + '.xml.rels', nrels.Xml, '');
        finally
          nrels.Free;
        end;
      end;
    end;
    FieldSlide := nil;
    pres.Add('theme', 'theme/theme1.xml');
    AddPart('ppt/presentation.xml', PresentationXml(mr, sr, notesR), 'application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml');
    AddPart('ppt/_rels/presentation.xml.rels', pres.Xml, '');
    AddPart('docProps/core.xml', XmlHead + '<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" ' +
      'xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">' +
      '<dc:title>' + EscA(FDeck.Title) + '</dc:title><dc:creator>mkpresent</dc:creator><dcterms:created xsi:type="dcterms:W3CDTF">' +
      FormatDateTime('yyyy-mm-dd"T"hh:nn:ss"Z"', LocalTimeToUniversal(Now)) + '</dcterms:created></cp:coreProperties>',
      'application/vnd.openxmlformats-package.core-properties+xml');
    AddPart('docProps/app.xml', XmlHead + '<Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties"><Application>mkpresent</Application>' +
      '<Slides>' + IntToStr(FDeck.SlideCount) + '</Slides></Properties>', 'application/vnd.openxmlformats-officedocument.extended-properties+xml');
  finally
    pres.Free;
  end;
  AddPart('_rels/.rels', XmlHead + '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' +
    '<Relationship Id="rId1" Type="' + RelNs + 'officeDocument" Target="ppt/presentation.xml"/>' +
    '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>' +
    '<Relationship Id="rId3" Type="' + RelNs + 'extended-properties" Target="docProps/app.xml"/></Relationships>', '');
  ct := XmlHead + '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>' +
    '<Default Extension="xml" ContentType="application/xml"/><Default Extension="png" ContentType="image/png"/><Default Extension="jpeg" ContentType="image/jpeg"/>' +
    '<Default Extension="mp4" ContentType="video/mp4"/><Default Extension="mov" ContentType="video/quicktime"/><Default Extension="webm" ContentType="video/webm"/>' +
    '<Default Extension="ogv" ContentType="video/ogg"/><Default Extension="avi" ContentType="video/x-msvideo"/><Default Extension="mp3" ContentType="audio/mpeg"/>' +
    '<Default Extension="m4a" ContentType="audio/mp4"/><Default Extension="wav" ContentType="audio/wav"/><Default Extension="ogg" ContentType="audio/ogg"/>' +
    '<Default Extension="oga" ContentType="audio/ogg"/>';
  for i := 0 to High(FParts) do
    if FParts[i].CType <> '' then ct := ct + '<Override PartName="/' + FParts[i].Name + '" ContentType="' + FParts[i].CType + '"/>';
  ct := ct + '</Types>';
  z := TZipper.Create;
  keep := TList.Create;
  try
    PutZip(z, '[Content_Types].xml', ct, keep);
    for i := 0 to High(FParts) do
    begin
      nm := FParts[i].Name;
      PutZip(z, nm, FParts[i].Data, keep);
    end;
    if FileExists(FileName) then DeleteFile(FileName);
    z.SaveToFile(FileName);
  finally
    for i := 0 to keep.Count - 1 do TObject(keep[i]).Free;
    keep.Free;
    z.Free;
  end;
end;

procedure SavePptx(Deck: TDeck; const FileName: string; Report: TStrings);
var
  w: TPptx;
begin
  w := TPptx.Create(Deck, Report);
  try
    w.Save(FileName);
  finally
    w.Free;
  end;
end;

end.
