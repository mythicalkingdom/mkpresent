unit uOdp;
{$mode objfpc}{$H+}
{ OpenDocument Presentation (.odp) load and save for a TDeck. No GUI dependencies.

  The text of the frames is not written by this unit. All the text frames of a deck (and the speaker notes) are put,
  one after the other and each behind a marker paragraph, into one TRichDoc that carries the deck's styles; mkwrite's
  SaveOdt writes that as a text document, and the paragraphs, spans and styles it wrote are cut apart at the markers
  and put into the frames of the slides. LoadOdp does it the other way round: the text of the frames is handed to
  mkwrite's LoadOdt as one text document and the paragraphs are dealt out to the frames. So a frame's text means in a
  slide exactly what it means in a document, and this unit needs no knowledge of paragraph styles.

  What mkpresent has that ODP has no place for goes in the foreign namespace mkp (urn:mkpresent:1), which other
  programs ignore: the kind of a placeholder, and the layout of a master page (an ODP master page is a master and a
  layout in one, so each layout of a master is written as a master page of its own, and mkp:master and mkp:layout say
  which two it is). Positions of layouts are kept exactly (as fractions of the slide) so a size change reflows them.

  Load also reads what Impress writes, as far as the model can hold it; the rest is dropped and listed in Warnings. }

interface

uses Classes, SysUtils, uSlide, uDeckTheme;

procedure SaveOdp(Deck: TDeck; const FileName: string; Warnings: TStrings = nil);
procedure LoadOdp(Deck: TDeck; const FileName: string; Warnings: TStrings = nil);

implementation

uses DOM, XMLRead, Zipper, zstream, Math, StrUtils, uRich, uOdt, uTable, uMedia, uShapes, uRotate, uGradient, uImageConv, uImage, uAnim;

const
  MIME = 'application/vnd.oasis.opendocument.presentation';
  MIME_TEXT = 'application/vnd.oasis.opendocument.text';
  NS_MKP = 'urn:mkpresent:1';
  MarkerPre = '@@MKP';
  MarkerPost = '@@';

var
  FS: TFormatSettings;

{ ===================================================================== small things }

function Utf(const s: UnicodeString): string;
begin
  Result := UTF8Encode(s);
end;

function XmlEsc(const t: string; IsAttr: Boolean): string;
var
  i: Integer;
begin
  Result := '';
  for i := 1 to Length(t) do
    case t[i] of
      '&': Result := Result + '&amp;';
      '<': Result := Result + '&lt;';
      '>': Result := Result + '&gt;';
      '"': if IsAttr then Result := Result + '&quot;' else Result := Result + '"';
      #9, #10, #13: if IsAttr then Result := Result + '&#' + IntToStr(Ord(t[i])) + ';' else Result := Result + t[i];
    else
      Result := Result + t[i];
    end;
end;

function Attr(el: TDOMNode; const name: string): string;
begin
  Result := '';
  if (el is TDOMElement) then Result := Utf(TDOMElement(el).GetAttribute(UnicodeString(name)));
end;

function HasAttr(el: TDOMNode; const name: string): Boolean;
begin
  Result := (el is TDOMElement) and TDOMElement(el).HasAttribute(UnicodeString(name));
end;

function TagOf(n: TDOMNode): string;
begin
  if (n <> nil) and (n.NodeType = ELEMENT_NODE) then Result := Utf(TDOMElement(n).TagName) else Result := '';
end;

function ChildEl(parent: TDOMNode; const tag: string): TDOMElement;
var
  c: TDOMNode;
begin
  Result := nil;
  if parent = nil then Exit;
  c := parent.FirstChild;
  while c <> nil do
  begin
    if TagOf(c) = tag then Exit(TDOMElement(c));
    c := c.NextSibling;
  end;
end;

{ our own serializer: FPC's XMLWrite indents elements, which inside a paragraph would turn into spaces }
procedure WriteNode(n: TDOMNode; var outp: string);
var
  i: Integer;
  c, a: TDOMNode;
begin
  case n.NodeType of
    ELEMENT_NODE:
      begin
        outp := outp + '<' + Utf(TDOMElement(n).TagName);
        for i := 0 to n.Attributes.Length - 1 do
        begin
          a := n.Attributes.Item[i];
          outp := outp + ' ' + Utf(a.NodeName) + '="' + XmlEsc(Utf(a.NodeValue), True) + '"';
        end;
        c := n.FirstChild;
        if c = nil then outp := outp + '/>'
        else
        begin
          outp := outp + '>';
          while c <> nil do begin WriteNode(c, outp); c := c.NextSibling; end;
          outp := outp + '</' + Utf(TDOMElement(n).TagName) + '>';
        end;
      end;
    TEXT_NODE: outp := outp + XmlEsc(Utf(n.NodeValue), False);
  end;
end;

function NodeStr(n: TDOMNode): string;
begin
  Result := '';
  if n <> nil then WriteNode(n, Result);
end;

function InnerStr(n: TDOMNode): string;
var
  c: TDOMNode;
begin
  Result := '';
  if n = nil then Exit;
  c := n.FirstChild;
  while c <> nil do begin WriteNode(c, Result); c := c.NextSibling; end;
end;

function ParseXml(ms: TMemoryStream): TXMLDocument;
var
  parser: TDOMParser;
  src: TXMLInputSource;
begin
  ms.Position := 0;
  parser := TDOMParser.Create;
  try
    parser.Options.PreserveWhitespace := True;
    src := TXMLInputSource.Create(ms);
    try
      parser.Parse(src, Result);
    finally
      src.Free;
    end;
  finally
    parser.Free;
  end;
end;

procedure PutString(ms: TMemoryStream; const str: string);
begin
  if str <> '' then ms.WriteBuffer(str[1], Length(str));
  ms.Position := 0;
end;

{ style names as ODF wants them: letters, digits and _ - only, the rest as _hex_ }
function EncName(const n: string): string;
var
  u: UnicodeString;
  i: Integer;
  c: WideChar;
begin
  u := UTF8Decode(n);
  Result := '';
  for i := 1 to Length(u) do
  begin
    c := u[i];
    if ((c >= 'A') and (c <= 'Z')) or ((c >= 'a') and (c <= 'z')) or (c = '_') or
       ((i > 1) and (((c >= '0') and (c <= '9')) or (c = '-'))) then
      Result := Result + string(c)
    else
      Result := Result + '_' + LowerCase(IntToHex(Ord(c), 2)) + '_';
  end;
  if Result = '' then Result := '_';
end;

{ a length of the file in 1/100 mm: 12cm, 120mm, 1in, 72pt, 16px, 3pc }
function ParseMm100(const str: string; out v: Integer): Boolean;
var
  s, num, un: string;
  i: Integer;
  f: Double;
begin
  Result := False;
  s := LowerCase(Trim(str));
  i := 1;
  while (i <= Length(s)) and (s[i] in ['0'..'9', '.', '-', '+']) do Inc(i);
  num := Copy(s, 1, i - 1);
  un := Trim(Copy(s, i, MaxInt));
  if not TryStrToFloat(num, f, FS) then Exit;
  if un = 'cm' then f := f * 1000
  else if un = 'mm' then f := f * 100
  else if un = 'in' then f := f * 2540
  else if un = 'pt' then f := f * 2540 / 72
  else if un = 'pc' then f := f * 2540 / 6
  else if un = 'px' then f := f * 2540 / 96
  else Exit;
  v := Round(f);
  Result := True;
end;

{ the adjust values of a shape (corner size, arrow head ...) }
function AdjAttr(O: TSlideObject): string;
begin
  Result := '';
  if O.HasAdj and (ShapeAdjCount(O.Kind) > 0) then
    Result := ' mkp:adj="' + IntToStr(O.Adj[0]) + ' ' + IntToStr(O.Adj[1]) + '"';
end;

{ the dash styles of an outline: ours are named mkp-dash-N (N = the dash), so they read back; LibreOffice draws them from the definitions }
function DashStyles: string;
begin
  Result := '<draw:stroke-dash draw:name="mkp-dash-1" draw:display-name="Dash" draw:style="rect" draw:dots1="1" draw:dots1-length="400%" draw:distance="300%"/>' +
    '<draw:stroke-dash draw:name="mkp-dash-2" draw:display-name="Dot" draw:style="rect" draw:dots1="1" draw:dots1-length="100%" draw:distance="200%"/>' +
    '<draw:stroke-dash draw:name="mkp-dash-3" draw:display-name="Dash Dot" draw:style="rect" draw:dots1="1" draw:dots1-length="400%" draw:dots2="1" draw:dots2-length="100%" draw:distance="300%"/>' +
    '<draw:stroke-dash draw:name="mkp-dash-4" draw:display-name="Long Dash" draw:style="rect" draw:dots1="1" draw:dots1-length="800%" draw:distance="300%"/>';
end;

function DashFromName(const N: string): TLineDash;
var
  k: Integer;
begin
  Result := ldDash;
  if Copy(N, 1, 9) = 'mkp-dash-' then
  begin
    k := StrToIntDef(Copy(N, 10, 3), 1);
    if (k >= 1) and (k <= Ord(High(TLineDash))) then Result := TLineDash(k);
  end;
end;

function Mm(v: Integer): string;
begin
  Result := FormatFloat('0.##', v / 100, FS) + 'mm';
end;

function ColorStr(c: Cardinal): string;
begin
  Result := '#' + LowerCase(IntToHex(c and $FFFFFF, 6));
end;

function ParseColor(const s: string; out c: Cardinal): Boolean;
var
  v: Integer;
begin
  Result := (Length(s) = 7) and (s[1] = '#') and TryStrToInt('$' + Copy(s, 2, 6), v);
  if Result then c := v;
end;

function AnchorStr(a: TVAnchor): string;
begin
  case a of
    vaMiddle: Result := 'middle';
    vaBottom: Result := 'bottom';
  else
    Result := 'top';
  end;
end;

function ParseAnchor(const s: string): TVAnchor;
begin
  if s = 'middle' then Result := vaMiddle
  else if s = 'bottom' then Result := vaBottom
  else Result := vaTop;
end;

function ClassOf(const Kind: string): string;
begin
  if Kind = 'title' then Result := 'title'
  else if Kind = 'subtitle' then Result := 'subtitle'
  else if Kind = 'body' then Result := 'outline'
  else if Kind = 'footer' then Result := 'footer'
  else if Kind = 'number' then Result := 'page-number'
  else if Kind = 'date' then Result := 'date-time'
  else Result := '';
end;

function KindOfClass(const c: string): string;
begin
  if c = 'title' then Result := 'title'
  else if c = 'subtitle' then Result := 'subtitle'
  else if c = 'outline' then Result := 'body'
  else if c = 'footer' then Result := 'footer'
  else if c = 'page-number' then Result := 'number'
  else if c = 'date-time' then Result := 'date'
  else Result := '';
end;

function ImageExt(const Mime: string): string;
begin
  if Mime = 'image/png' then Result := 'png'
  else if IsMediaMime(Mime) then Result := MediaExtOfMime(Mime)
  else Result := 'jpg';
end;

{ ===================================================================== zip in memory }

type
  TZipSink = class
    Names: TStringList;
    constructor Create;
    destructor Destroy; override;
    procedure OnCreate(Sender: TObject; var AStream: TStream; AItem: TFullZipFileEntry);
    procedure OnDone(Sender: TObject; var AStream: TStream; AItem: TFullZipFileEntry);
    function Get(const Name: string): TMemoryStream;
  end;

constructor TZipSink.Create;
begin
  Names := TStringList.Create;
  Names.CaseSensitive := True;
end;

destructor TZipSink.Destroy;
var
  i: Integer;
begin
  for i := 0 to Names.Count - 1 do Names.Objects[i].Free;
  Names.Free;
  inherited Destroy;
end;

procedure TZipSink.OnCreate(Sender: TObject; var AStream: TStream; AItem: TFullZipFileEntry);
begin
  AStream := TMemoryStream.Create;
end;

procedure TZipSink.OnDone(Sender: TObject; var AStream: TStream; AItem: TFullZipFileEntry);
begin
  AStream.Position := 0;
  Names.AddObject(AItem.ArchiveFileName, AStream);
end;

function TZipSink.Get(const Name: string): TMemoryStream;
var
  i: Integer;
begin
  i := Names.IndexOf(Name);
  if i < 0 then Result := nil else
  begin
    Result := TMemoryStream(Names.Objects[i]);
    Result.Position := 0;
  end;
end;

procedure ReadZip(const FileName: string; Sink: TZipSink);
var
  uz: TUnZipper;
begin
  uz := TUnZipper.Create;
  try
    uz.FileName := FileName;
    uz.OnCreateStream := @Sink.OnCreate;
    uz.OnDoneStream := @Sink.OnDone;
    uz.UnZipAllFiles;
  finally
    uz.Free;
  end;
end;

function TempName(const Tag: string): string;
begin
  Result := IncludeTrailingPathDelimiter(GetTempDir) + 'mkpresent-' + Tag + '-' + IntToStr(GetProcessID) + '.odt';
end;

{ the xmlns: attributes of a root element, as text, and the ones the document needs added if missing }
function NamespaceDecls(root: TDOMNode): string;
const
  Std: array[0..13] of array[0..1] of string = (
    ('office', 'urn:oasis:names:tc:opendocument:xmlns:office:1.0'),
    ('style', 'urn:oasis:names:tc:opendocument:xmlns:style:1.0'),
    ('text', 'urn:oasis:names:tc:opendocument:xmlns:text:1.0'),
    ('table', 'urn:oasis:names:tc:opendocument:xmlns:table:1.0'),
    ('draw', 'urn:oasis:names:tc:opendocument:xmlns:drawing:1.0'),
    ('fo', 'urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0'),
    ('xlink', 'http://www.w3.org/1999/xlink'),
    ('dc', 'http://purl.org/dc/elements/1.1/'),
    ('meta', 'urn:oasis:names:tc:opendocument:xmlns:meta:1.0'),
    ('number', 'urn:oasis:names:tc:opendocument:xmlns:datastyle:1.0'),
    ('svg', 'urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0'),
    ('presentation', 'urn:oasis:names:tc:opendocument:xmlns:presentation:1.0'),
    ('mkp', NS_MKP),
    ('mkw', 'urn:mkwrite:1'));
var
  i: Integer;
  have: TStringList;
  n: string;
begin
  have := TStringList.Create;
  try
    Result := '';
    if root <> nil then
      for i := 0 to root.Attributes.Length - 1 do
      begin
        n := Utf(root.Attributes.Item[i].NodeName);
        if Copy(n, 1, 6) = 'xmlns:' then
        begin
          have.Add(Copy(n, 7, MaxInt));
          Result := Result + ' ' + n + '="' + XmlEsc(Utf(root.Attributes.Item[i].NodeValue), True) + '"';
        end;
      end;
    for i := 0 to High(Std) do
      if have.IndexOf(Std[i][0]) < 0 then Result := Result + ' xmlns:' + Std[i][0] + '="' + Std[i][1] + '"';
  finally
    have.Free;
  end;
end;

function MarkerText(n: Integer): string;
begin
  Result := MarkerPre + IntToStr(n) + MarkerPost;
end;

function IsMarker(const t: string; out n: Integer): Boolean;
begin
  Result := (Copy(t, 1, Length(MarkerPre)) = MarkerPre) and (Copy(t, Length(t) - 1, 2) = MarkerPost) and
    TryStrToInt(Copy(t, Length(MarkerPre) + 1, Length(t) - Length(MarkerPre) - 2), n);
end;

{ ===================================================================== save }

type
  TSaver = class
  public
    Deck: TDeck;
    Warnings: TStrings;
    Slots: TList;                { the text documents: frames of the slides, then the notes; the marker number is the index }
    SlotOf: TStringList;         { object address -> slot number }
    SlotText: array of string;   { the paragraphs of each slot as XML, cut out of the carrier }
    Images: TList;               { the picture objects, written to Pictures/ }
    BgPics: TList;               { objects made to carry the picture of a background (owned here) }
    GrNames, GrXml: TStringList; { graphic styles in use: key -> name, and their XML }
    DpXml: string;               { drawing page styles of slides that differ from their master }
    procedure Warn(const msg: string);
    function Slot(Doc: TRichDoc): Integer;
    function GraphicStyle(O: TSlideObject): string;
    function TableStyle(const Family, Key, Props: string): string;
    function CellStyle(C: TSlideObject): string;
    function PicName(O: TSlideObject): string;
    function BgAttrs(Color: Cardinal; ASlot: Integer; const G: TGradient; const Image: RawByteString; const Mime: string): string;
    function Geometry(const R: TRect100): string;
    function GeometryRot(const R: TRect100; O: TSlideObject): string;
    function ObjectXml(S: TSlide; O: TSlideObject; InMaster: Boolean): string;
    function MasterPages(Fonts: string): string;
    function PagesXml: string;
  end;

procedure TSaver.Warn(const msg: string);
begin
  if (Warnings <> nil) and (Warnings.IndexOf(msg) < 0) then Warnings.Add(msg);
end;

function TSaver.Slot(Doc: TRichDoc): Integer;
begin
  Result := Slots.Count;
  Slots.Add(Doc);
end;

function TSaver.GraphicStyle(O: TSlideObject): string;
var
  key, x, imime: string;
  k, iw, ih: Integer;
  nw, nh: Double;
begin
  key := Format('%d|%d|%d|%d|%d|%d|%d|%d|%d|%d', [Ord(O.Kind = okText), Ord(O.Anchor), O.Inset, Ord(O.HasFill), Integer(O.FillColor),
    Ord(O.HasLine), Integer(O.LineColor), O.LineWidth, O.FillSlot, O.LineSlot]) + '|d' + IntToStr(Ord(O.LineDash));
  if O.Grad.Active then key := key + '|' + GradientToStr(O.Grad);
  if (O.Kind = okPicture) and ((O.CropL or O.CropT or O.CropR or O.CropB) <> 0) then
    key := key + Format('|c%d,%d,%d,%d,%d', [O.CropL, O.CropT, O.CropR, O.CropB, Length(O.ImageData)]);
  k := GrNames.IndexOf(key);
  if k >= 0 then Exit(GrNames.ValueFromIndex[k]);
  Result := 'mkpgr' + IntToStr(GrNames.Count + 1);
  GrNames.Add(key + '=' + Result);
  x := '<style:style style:name="' + Result + '" style:family="graphic"><style:graphic-properties';
  if O.HasFill then x := x + ' draw:fill="solid" draw:fill-color="' + ColorStr(IfThen(O.Grad.Active, GradientAverage(O.Grad), O.FillColor)) + '"' else x := x + ' draw:fill="none"';
  if O.HasFill and O.Grad.Active then x := x + ' mkp:grad="' + GradientToStr(O.Grad) + '"';
  if (O.Kind = okPicture) and ((O.CropL or O.CropT or O.CropR or O.CropB) <> 0) and ImageInfo(O.ImageData, imime, iw, ih) then
  begin
    { the cut in the size the picture has by itself (96 dpi): what LibreOffice reads }
    nw := iw * 25.4 / 96;
    nh := ih * 25.4 / 96;
    x := x + ' fo:clip="rect(' + FormatFloat('0.###', nh * O.CropT / 100000, FS) + 'mm, ' + FormatFloat('0.###', nw * O.CropR / 100000, FS) + 'mm, ' +
      FormatFloat('0.###', nh * O.CropB / 100000, FS) + 'mm, ' + FormatFloat('0.###', nw * O.CropL / 100000, FS) + 'mm)"';
  end;
  if O.HasFill and (O.FillSlot >= 0) then x := x + ' mkp:fillslot="' + IntToStr(O.FillSlot) + '"';
  if O.HasLine and (O.LineSlot >= 0) then x := x + ' mkp:lineslot="' + IntToStr(O.LineSlot) + '"';
  if O.HasLine then
    x := x + IfThen(O.LineDash = ldSolid, ' draw:stroke="solid"', ' draw:stroke="dash" draw:stroke-dash="mkp-dash-' + IntToStr(Ord(O.LineDash)) + '"') + ' svg:stroke-width="' + Mm(O.LineWidth) + '" svg:stroke-color="' + ColorStr(O.LineColor) + '"'
  else x := x + ' draw:stroke="none"';
  if O.Kind = okText then
    x := x + ' draw:textarea-vertical-align="' + AnchorStr(O.Anchor) + '" draw:auto-grow-height="false" draw:auto-grow-width="false"' +
      ' fo:padding-top="' + Mm(O.Inset) + '" fo:padding-bottom="' + Mm(O.Inset) + '" fo:padding-left="' + Mm(O.Inset) +
      '" fo:padding-right="' + Mm(O.Inset) + '"';
  x := x + '/></style:style>';
  GrXml.Add(x);
end;

{ an automatic style of a table's column, row or cell, one per distinct Key }
function TSaver.TableStyle(const Family, Key, Props: string): string;
var
  k: Integer;
begin
  k := GrNames.IndexOf(Family + '|' + Key);
  if k >= 0 then Exit(GrNames.ValueFromIndex[k]);
  Result := 'mkpt' + IntToStr(GrNames.Count + 1);
  GrNames.Add(Family + '|' + Key + '=' + Result);
  GrXml.Add('<style:style style:name="' + Result + '" style:family="' + Family + '">' + Props + '</style:style>');
end;

function TSaver.CellStyle(C: TSlideObject): string;
var
  x: string;
begin
  x := '<style:table-cell-properties style:vertical-align="' + AnchorStr(C.Anchor) + '" fo:padding="' + Mm(C.Inset) + '"';
  if C.HasFill then x := x + ' fo:background-color="' + ColorStr(C.FillColor) + '" mkp:fillslot="' + IntToStr(C.FillSlot) + '"'
  else x := x + ' fo:background-color="transparent"';
  if C.HasLine then x := x + ' fo:border="' + Mm(C.LineWidth) + ' solid ' + ColorStr(C.LineColor) + '" mkp:lineslot="' + IntToStr(C.LineSlot) + '"'
  else x := x + ' fo:border="none"';
  x := x + '/>';
  Result := TableStyle('table-cell', x, x);
end;

function TSaver.PicName(O: TSlideObject): string;
var
  k: Integer;
begin
  k := Images.IndexOf(O);
  if k < 0 then k := Images.Add(O);
  Result := 'Pictures/img' + IntToStr(k + 1) + '.' + ImageExt(O.ImageMime);
end;

{ the attributes of a drawing page for a background: colour (the middle colour of a gradient), and our own gradient and picture }
function TSaver.BgAttrs(Color: Cardinal; ASlot: Integer; const G: TGradient; const Image: RawByteString; const Mime: string): string;
var
  o: TSlideObject;
begin
  if G.Active then Color := GradientAverage(G);
  Result := ' draw:background-size="border" draw:fill="solid" draw:fill-color="' + ColorStr(Color) + '" mkp:bgslot="' + IntToStr(ASlot) + '"';
  if G.Active then Result := Result + ' mkp:grad="' + GradientToStr(G) + '"';
  if Image <> '' then
  begin
    o := TSlideObject.Create(okPicture);
    o.ImageData := Image;
    o.ImageMime := Mime;
    BgPics.Add(o);
    Result := Result + ' mkp:bgimage="' + PicName(o) + '"';
  end;
end;

function DotFs: TFormatSettings;
begin
  Result := DefaultFormatSettings;
  Result.DecimalSeparator := '.';
end;

{ a turned shape or picture: size and draw:transform = rotate (the angle in radians, counter-clockwise as ODF has it) and translate
  (the corner of the box, before it is turned about the origin of the slide) }
function TSaver.GeometryRot(const R: TRect100; O: TSlideObject): string;
var
  tx, ty: Double;
begin
  if (O.Rotation = 0) or not Rotatable(O) then Exit(Geometry(R));
  { the box turned about its own top left corner, then moved: the middle of the turned box is where it should be }
  RotatePoint(0, 0, O.Rotation, R.W / 2, R.H / 2, tx, ty);
  Result := ' svg:width="' + Mm(R.W) + '" svg:height="' + Mm(R.H) + '" draw:transform="rotate (' +
    FormatFloat('0.#####', -O.Rotation * Pi / 180, DotFs) + ') translate (' + Mm(Round(R.X + R.W / 2 - tx)) + ' ' +
    Mm(Round(R.Y + R.H / 2 - ty)) + ')"';
end;

{ the effects of an object as text: one part for each of entrance, emphasis, exit, "class,effect,dir,start,duration,delay,order,paragraphs" }
function AnimAttr(O: TSlideObject): string;
var
  c: TAnimClass;
begin
  Result := '';
  for c := Low(TAnimClass) to High(TAnimClass) do
    with O.Anims[c] do
      if Effect <> aeNone then
      begin
        if Result <> '' then Result := Result + ';';
        Result := Result + ClassName_(c) + ',' + EffectName(Effect) + ',' + IntToStr(Dir) + ',' + StartName(Start) + ',' + IntToStr(DurMs) + ',' +
          IntToStr(DelayMs) + ',' + IntToStr(Order) + ',' + IntToStr(Ord(ByPara)) + ',' + IntToStr(Dist) + ',' + IntToStr(Split) + ',' +
          IntToStr(SplitPct) + ',' + IntToStr(Trigger) + ',' + IfThen(Path <> '', StringReplace(Path, ' ', '_', [rfReplaceAll]), '-') + ',' + IntToStr(Grp);
      end;
end;

procedure ReadAnimAttr(const S: string; O: TSlideObject);
var
  parts, f: TStringList;
  i: Integer;
  c: TAnimClass;
begin
  parts := TStringList.Create;
  f := TStringList.Create;
  try
    parts.Delimiter := ';';
    parts.StrictDelimiter := True;
    parts.DelimitedText := S;
    for i := 0 to parts.Count - 1 do
    begin
      f.CommaText := parts[i];
      if f.Count < 8 then Continue;
      c := ClassFromName(f[0]);
      with O.Anims[c] do
      begin
        Effect := EffectFromName(f[1]);
        if not EffectFits(c, Effect) then Effect := aeNone;
        Dir := StrToIntDef(f[2], 0) and 3;
        Start := StartFromName(f[3]);
        DurMs := StrToIntDef(f[4], DefaultAnimMs);
        DelayMs := StrToIntDef(f[5], 0);
        Order := StrToIntDef(f[6], 0);
        ByPara := (f[7] = '1') and (c = acEntrance);
        Dist := 25;
        SplitPct := 10;
        if f.Count >= 13 then
        begin
          Dist := StrToIntDef(f[8], 25);
          Split := StrToIntDef(f[9], 0) and 3;
          SplitPct := StrToIntDef(f[10], 10);
          Trigger := StrToIntDef(f[11], 0);
          if f[12] <> '-' then Path := StringReplace(f[12], '_', ' ', [rfReplaceAll]);
        end;
        if f.Count >= 14 then Grp := StrToIntDef(f[13], 0);
      end;
    end;
  finally
    f.Free;
    parts.Free;
  end;
end;

function TSaver.Geometry(const R: TRect100): string;
begin
  Result := ' svg:x="' + Mm(R.X) + '" svg:y="' + Mm(R.Y) + '" svg:width="' + Mm(R.W) + '" svg:height="' + Mm(R.H) + '"';
end;

function TSaver.ObjectXml(S: TSlide; O: TSlideObject; InMaster: Boolean): string;
var
  r: TRect100;
  layer, cls, x: string;
  n, k, j: Integer;
  cl: TSlideObject;
begin
  if S <> nil then r := Deck.RectOf(S, O) else r := O.Geom;
  if InMaster then layer := 'backgroundobjects' else layer := 'layout';
  x := ' draw:style-name="' + GraphicStyle(O) + '" draw:layer="' + layer + '"' + IfThen(O.Group <> 0, ' mkp:group="' + IntToStr(O.Group) + '"', '') +
    IfThen(O.GroupUp <> '', ' mkp:gup="' + O.GroupUp + '"', '') +
    IfThen(O.Uid <> 0, ' mkp:uid="' + IntToStr(O.Uid) + '"', '') +
    IfThen(ObjectHasAnim(O), ' mkp:anim="' + AnimAttr(O) + '"', '');
  case O.Kind of
    okText:
      begin
        Result := '<draw:frame' + x + GeometryRot(r, O);
        cls := ClassOf(O.Placeholder);
        if cls <> '' then Result := Result + ' presentation:class="' + cls + '"';
        if O.Placeholder <> '' then
        begin
          Result := Result + ' mkp:ph="' + XmlEsc(O.Placeholder, True) + '" mkp:phindex="' + IntToStr(O.PhIndex) + '"';
          if O.HasGeom then Result := Result + ' mkp:geom="own"' else Result := Result + ' presentation:user-transformed="false"';
        end;
        if O.Autofit then Result := Result + ' mkp:autofit="1"';
        n := Slot(O.Text);
        Result := Result + '><draw:text-box>@@SLOT' + IntToStr(n) + '@@</draw:text-box></draw:frame>';
      end;
    okTable:
      begin
        Result := '<draw:frame' + x + Geometry(r) + '><table:table>';
        for k := 0 to O.Cols - 1 do
          Result := Result + '<table:table-column table:style-name="' +
            TableStyle('table-column', IntToStr(O.ColW[k]), '<style:table-column-properties style:column-width="' + Mm(O.ColW[k]) + '"/>') + '"/>';
        for k := 0 to O.Rows - 1 do
        begin
          Result := Result + '<table:table-row table:style-name="' +
            TableStyle('table-row', IntToStr(O.RowMin[k]), '<style:table-row-properties style:min-row-height="' + Mm(O.RowMin[k]) + '"/>') + '">';
          for j := 0 to O.Cols - 1 do
          begin
            cl := O.CellAt(k, j);
            Result := Result + IfThen(cl.Covered, '<table:covered-table-cell', '<table:table-cell') +
              ' table:style-name="' + CellStyle(cl) + '"';
            if not cl.Covered and (cl.ColSpan > 1) then Result := Result + ' table:number-columns-spanned="' + IntToStr(cl.ColSpan) + '"';
            if not cl.Covered and (cl.RowSpan > 1) then Result := Result + ' table:number-rows-spanned="' + IntToStr(cl.RowSpan) + '"';
            Result := Result + ' office:value-type="string">@@SLOT' + IntToStr(Slot(cl.Text)) + '@@' +
              IfThen(cl.Covered, '</table:covered-table-cell>', '</table:table-cell>');
          end;
          Result := Result + '</table:table-row>';
        end;
        Result := Result + '</table:table></draw:frame>';
      end;
    okMedia:
      Result := '<draw:frame' + x + Geometry(r) + IfThen(O.MediaStart > 0, ' mkp:start="' + IntToStr(O.MediaStart) + '"', '') +
        IfThen(O.MediaEnd > 0, ' mkp:end="' + IntToStr(O.MediaEnd) + '"', '') + '><draw:plugin xlink:href="' + PicName(O) +
        '" xlink:type="simple" xlink:show="embed" xlink:actuate="onLoad" draw:mime-type="' + O.ImageMime + '"/>' +
        '<svg:desc>' + XmlEsc(O.Alt, False) + '</svg:desc></draw:frame>';
    okPicture:
      Result := '<draw:frame' + x + GeometryRot(r, O) + IfThen((O.CropL or O.CropT or O.CropR or O.CropB) <> 0,
        ' mkp:crop="' + IntToStr(O.CropL) + ',' + IntToStr(O.CropT) + ',' + IntToStr(O.CropR) + ',' + IntToStr(O.CropB) + '"', '') +
        '><draw:image xlink:href="' + PicName(O) +
        '" xlink:type="simple" xlink:show="embed" xlink:actuate="onLoad"/>' +
        '<svg:desc>' + XmlEsc(O.Alt, False) + '</svg:desc></draw:frame>';
    okRect:
      Result := '<draw:rect' + x + GeometryRot(r, O) + '/>';
    okEllipse:
      Result := '<draw:ellipse' + x + GeometryRot(r, O) + '/>';
    okRoundRect, okTriangle, okDiamond, okRightArrow, okStar, okCross, okLeftArrow, okUpArrow, okDownArrow, okLeftRightArrow, okPentagon, okHexagon, okOctagon, okChevron, okHomePlate, okParallelogram, okTrapezoid, okRightTriangle, okStar4, okStar6, okCallout:
      if O.Kind = okRoundRect then
        Result := '<draw:custom-shape' + x + GeometryRot(r, O) + AdjAttr(O) + ' mkp:shape="roundrect"><draw:enhanced-geometry draw:type="round-rectangle" ' +
          'svg:viewBox="0 0 21600 21600"/></draw:custom-shape>'
      else
        Result := '<draw:custom-shape' + x + GeometryRot(r, O) + AdjAttr(O) + ' mkp:shape="' + ShapeName(O.Kind) + '"><draw:enhanced-geometry draw:type="' +
          ShapeOdpType(O.Kind) + '" svg:viewBox="0 0 21600 21600"/></draw:custom-shape>';
    okLine, okArrow:
      Result := '<draw:line' + x + ' svg:x1="' + Mm(IfThen(O.FlipH, r.X + r.W, r.X)) + '" svg:y1="' + Mm(IfThen(O.FlipV, r.Y + r.H, r.Y)) +
        '" svg:x2="' + Mm(IfThen(O.FlipH, r.X, r.X + r.W)) + '" svg:y2="' + Mm(IfThen(O.FlipV, r.Y, r.Y + r.H)) + '"' +
        IfThen(O.Kind = okArrow, ' mkp:arrow="1"', '') + '/>';
  end;
end;

function TSaver.MasterPages(Fonts: string): string;
var
  mi, li, pi, oi: Integer;
  m: TMaster;
  pd: TPlaceholderDef;
  r: TRect100;
  cls, dp, dx: string;
begin
  Result := '';
  for mi := 0 to Deck.MasterCount - 1 do
  begin
    m := Deck.Masters[mi];
    dp := 'mkpdpM' + IntToStr(mi + 1);
    DpXml := DpXml + '<style:style style:name="' + dp + '" style:family="drawing-page"><style:drawing-page-properties' +
      BgAttrs(m.Background, m.BackgroundSlot, m.BgGrad, m.BgImage, m.BgImageMime) +
      IfThen(m.HasTextColor, ' mkp:textcolor="' + IntToHex(m.TextColor, 6) + '" mkp:textslot="' + IntToStr(m.TextColorSlot) + '"', '') +
      '/></style:style>';
    for li := 0 to High(m.Layouts) do
    begin
      Result := Result + '<style:master-page style:name="' + EncName(m.Name + '-' + m.Layouts[li].Name) + '"' +
        ' style:display-name="' + XmlEsc(m.Name + ' - ' + m.Layouts[li].Name, True) + '" style:page-layout-name="mkpPM1"' +
        ' draw:style-name="' + dp + '" mkp:master="' + XmlEsc(m.Name, True) + '" mkp:layout="' + XmlEsc(m.Layouts[li].Name, True) + '">';
      for oi := 0 to m.Decor.Count - 1 do
        if TSlideObject(m.Decor[oi]).DecorLayout = '' then Result := Result + ObjectXml(nil, TSlideObject(m.Decor[oi]), True)
        else if TSlideObject(m.Decor[oi]).DecorLayout = m.Layouts[li].Name then
        begin
          dx := ObjectXml(nil, TSlideObject(m.Decor[oi]), True);
          if Pos(' ', dx) > 0 then Insert(' mkp:dl="1"', dx, Pos(' ', dx));
          Result := Result + dx;
        end;
      for pi := 0 to High(m.Layouts[li].Places) do
      begin
        pd := m.Layouts[li].Places[pi];
        r := Deck.FracToRect(pd.Geom);
        cls := ClassOf(pd.Kind);
        Result := Result + '<draw:frame draw:layer="backgroundobjects"' + Geometry(r);
        if cls <> '' then Result := Result + ' presentation:class="' + cls + '"';
        Result := Result + ' presentation:placeholder="true" mkp:ph="' + XmlEsc(pd.Kind, True) + '" mkp:phindex="' + IntToStr(pd.Index) + '"' +
          ' mkp:fl="' + IntToStr(pd.Geom.L) + '" mkp:ft="' + IntToStr(pd.Geom.T) + '" mkp:fw="' + IntToStr(pd.Geom.W) +
          '" mkp:fh="' + IntToStr(pd.Geom.H) + '" mkp:style="' + XmlEsc(pd.Style, True) + '" mkp:anchor="' + AnchorStr(pd.Anchor) +
          '"' + IfThen(pd.Optional, ' mkp:optional="1"', '') + '><draw:text-box/></draw:frame>';
      end;
      Result := Result + '</style:master-page>';
    end;
  end;
end;

function TSaver.PagesXml: string;
var
  si, oi: Integer;
  s: TSlide;
  m: TMaster;
  li, n: Integer;
  dp, pg: string;
  o: TSlideObject;
begin
  Result := '';
  for si := 0 to Deck.SlideCount - 1 do
  begin
    s := Deck.Slides[si];
    m := Deck.FindMaster(s.Master);
    if (m = nil) or not m.FindLayout(s.Layout, li) then
    begin
      Warn('Slide ' + IntToStr(si + 1) + ' has a layout that does not exist');
      Continue;
    end;
    dp := '';
    if s.HasBg or s.Hidden or (s.TransKind <> tkNone) or (s.AdvanceSecs > 0) then
    begin
      dp := 'mkpdp' + IntToStr(si + 1);
      DpXml := DpXml + '<style:style style:name="' + dp + '" style:family="drawing-page"><style:drawing-page-properties';
      if s.Hidden then DpXml := DpXml + ' presentation:visibility="hidden"';
      if s.TransKind <> tkNone then
        DpXml := DpXml + ' mkp:trans="' + TransKindNames[s.TransKind] + '" mkp:transdir="' + TransDirNames[s.TransDir] + '" presentation:transition-speed="' +
          TransSpeedNames[s.TransSpeed] + '"';
      if s.AdvanceSecs > 0 then
        DpXml := DpXml + ' presentation:transition-type="automatic" presentation:duration="PT' + FormatFloat('00', s.AdvanceSecs div 3600) + 'H' +
          FormatFloat('00', s.AdvanceSecs div 60 mod 60) + 'M' + FormatFloat('00', s.AdvanceSecs mod 60) + 'S"';
      if s.HasBg then DpXml := DpXml + BgAttrs(s.Bg, s.BgSlot, s.BgGrad, s.BgImage, s.BgImageMime);
      DpXml := DpXml + '/></style:style>';
    end;
    pg := '<draw:page draw:name="page' + IntToStr(si + 1) + '"';
    if dp <> '' then pg := pg + ' draw:style-name="' + dp + '"';
    if s.Section <> '' then pg := pg + ' mkp:section="' + XmlEsc(s.Section, True) + '"';
    pg := pg + ' draw:master-page-name="' + EncName(m.Name + '-' + m.Layouts[li].Name) + '"' +
      ' mkp:master="' + XmlEsc(m.Name, True) + '" mkp:layout="' + XmlEsc(m.Layouts[li].Name, True) + '">';
    Result := Result + pg;
    for oi := 0 to s.Objects.Count - 1 do
    begin
      o := TSlideObject(s.Objects[oi]);
      Result := Result + ObjectXml(s, o, False);
    end;
    n := Slot(s.Notes);
    Result := Result + '<presentation:notes><draw:frame presentation:class="notes" svg:x="' + Mm(1000) + '" svg:y="' + Mm(11000) +
      '" svg:width="' + Mm(Deck.Width - 2000) + '" svg:height="' + Mm(8000) + '"><draw:text-box>@@SLOT' + IntToStr(n) +
      '@@</draw:text-box></draw:frame></presentation:notes></draw:page>';
  end;
end;

procedure SaveOdp(Deck: TDeck; const FileName: string; Warnings: TStrings);
var
  sv: TSaver;
  carrier: TRichDoc;
  tmp: string;
  sink: TZipSink;
  cdoc, sdoc: TXMLDocument;
  txt, el, c, p, rt: TDOMNode;
  ms: TMemoryStream;
  paras: TParaArray;
  mk: TPara;
  i, k, n, cur: Integer;
  x, content, styles, fonts, ns, pagesX, masterX, manifest, metaX, pics, autoC, stylesX, nsText: string;
  z: TZipper;
  streams: TList;
  mimeS, mf, mc, ms2, mmeta, im: TMemoryStream;
  fontNames: TStringList;
  slotNo: Integer;
  fd: TDOMNode;

  procedure AddFonts(root: TDOMNode);
  var
    d, f: TDOMNode;
    nm: string;
  begin
    d := ChildEl(root, 'office:font-face-decls');
    if d = nil then Exit;
    f := d.FirstChild;
    while f <> nil do
    begin
      nm := Attr(f, 'style:name');
      if (TagOf(f) = 'style:font-face') and (fontNames.IndexOf(nm) < 0) then
      begin
        fontNames.Add(nm);
        fonts := fonts + NodeStr(f);
      end;
      f := f.NextSibling;
    end;
  end;

begin
  sv := TSaver.Create;
  carrier := TRichDoc.Create;
  sink := TZipSink.Create;
  fontNames := TStringList.Create;
  streams := TList.Create;
  z := TZipper.Create;
  mimeS := TMemoryStream.Create; mf := TMemoryStream.Create; mc := TMemoryStream.Create; ms2 := TMemoryStream.Create;
  mmeta := TMemoryStream.Create;
  cdoc := nil; sdoc := nil;
  tmp := TempName('save');
  try
    sv.Deck := Deck;
    sv.Warnings := Warnings;
    sv.Slots := TList.Create;
    sv.SlotOf := TStringList.Create;
    sv.Images := TList.Create;
    sv.BgPics := TList.Create;
    sv.GrNames := TStringList.Create;
    sv.GrXml := TStringList.Create;

    { 1. the pages and master pages as XML, with a place (@@SLOTn@@) for the text of each frame }
    pagesX := sv.PagesXml;
    masterX := sv.MasterPages('');

    { 2. the text of all the slots in one text document, behind markers }
    carrier.ApplyStyleSheet(Deck.Styles.StyleSheet, nil);
    carrier.DefaultAttrs := Deck.Styles.DefaultAttrs;
    carrier.DefaultStyle := Deck.Styles.DefaultStyle;
    paras := nil;
    for i := 0 to sv.Slots.Count - 1 do
    begin
      mk := Default(TPara);
      mk.StyleName := 'Normal';
      SetLength(mk.Runs, 1);
      mk.Runs[0].Text := UTF8Decode(MarkerText(i));
      mk.Runs[0].Fmt := EmptyFormat;
      SetLength(paras, Length(paras) + 1);
      paras[High(paras)] := mk;
      for k := 0 to TRichDoc(sv.Slots[i]).ParaCount - 1 do
      begin
        SetLength(paras, Length(paras) + 1);
        paras[High(paras)] := TRichDoc(sv.Slots[i]).ParaAt(k);
      end;
    end;
    if Length(paras) > 0 then carrier.ReplaceAll(paras);
    SaveOdt(carrier, tmp);

    { 3. cut the text document apart }
    ReadZip(tmp, sink);
    if (sink.Get('content.xml') = nil) or (sink.Get('styles.xml') = nil) then raise Exception.Create('The text of the deck could not be written');
    cdoc := ParseXml(sink.Get('content.xml'));
    sdoc := ParseXml(sink.Get('styles.xml'));
    SetLength(sv.SlotText, sv.Slots.Count);
    txt := ChildEl(ChildEl(cdoc.DocumentElement, 'office:body'), 'office:text');
    cur := -1;
    if txt <> nil then
    begin
      c := txt.FirstChild;
      while c <> nil do
      begin
        if (TagOf(c) = 'text:p') and IsMarker(Utf(c.TextContent), n) then cur := n
        else if (cur >= 0) and (cur < Length(sv.SlotText)) then sv.SlotText[cur] := sv.SlotText[cur] + NodeStr(c);
        c := c.NextSibling;
      end;
    end;
    for i := 0 to High(sv.SlotText) do
    begin
      { an empty frame is still a frame with a paragraph in it }
      pagesX := StringReplace(pagesX, '@@SLOT' + IntToStr(i) + '@@', sv.SlotText[i], []);
      masterX := StringReplace(masterX, '@@SLOT' + IntToStr(i) + '@@', sv.SlotText[i], []);
    end;

    ns := NamespaceDecls(cdoc.DocumentElement);
    fonts := '';
    AddFonts(cdoc.DocumentElement);
    AddFonts(sdoc.DocumentElement);

    { 4. content.xml }
    autoC := InnerStr(ChildEl(cdoc.DocumentElement, 'office:automatic-styles'));
    content := '<?xml version="1.0" encoding="UTF-8"?>'#10 +
      '<office:document-content' + ns + ' office:version="1.2">' +
      '<office:scripts/><office:font-face-decls>' + fonts + '</office:font-face-decls>' +
      '<office:automatic-styles>' + autoC + sv.GrXml.Text + sv.DpXml + '</office:automatic-styles>' +
      '<office:body><office:presentation mkp:theme="' + XmlEsc(ThemeToStr(Deck.Theme), True) + '">' + pagesX + '</office:presentation></office:body></office:document-content>';
    PutString(mc, content);

    { 5. styles.xml: the named styles of the text, the page, the master pages }
    stylesX := '<?xml version="1.0" encoding="UTF-8"?>'#10 +
      '<office:document-styles' + ns + ' office:version="1.2">' +
      '<office:font-face-decls>' + fonts + '</office:font-face-decls>' +
      '<office:styles>' + InnerStr(ChildEl(sdoc.DocumentElement, 'office:styles')) + DashStyles + '</office:styles>' +
      '<office:automatic-styles><style:page-layout style:name="mkpPM1"><style:page-layout-properties' +
      ' fo:page-width="' + Mm(Deck.Width) + '" fo:page-height="' + Mm(Deck.Height) + '" fo:margin-top="0mm" fo:margin-bottom="0mm"' +
      ' fo:margin-left="0mm" fo:margin-right="0mm" style:print-orientation="' + IfThen(Deck.Width >= Deck.Height, 'landscape', 'portrait') +
      '"/></style:page-layout>' + sv.DpXml + sv.GrXml.Text + autoC + '</office:automatic-styles>' +
      '<office:master-styles>' + masterX + '</office:master-styles></office:document-styles>';
    PutString(ms2, stylesX);

    { 6. the rest of the package }
    PutString(mmeta, '<?xml version="1.0" encoding="UTF-8"?>'#10 +
      '<office:document-meta xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:dc="http://purl.org/dc/elements/1.1/"' +
      ' xmlns:meta="urn:oasis:names:tc:opendocument:xmlns:meta:1.0" office:version="1.2"><office:meta>' +
      '<meta:generator>mkpresent</meta:generator><dc:title>' + XmlEsc(Deck.Title, False) + '</dc:title></office:meta></office:document-meta>');
    PutString(mimeS, MIME);
    pics := '';
    for i := 0 to sv.Images.Count - 1 do
      pics := pics + ' <manifest:file-entry manifest:full-path="Pictures/img' + IntToStr(i + 1) + '.' +
        ImageExt(TSlideObject(sv.Images[i]).ImageMime) + '" manifest:media-type="' + TSlideObject(sv.Images[i]).ImageMime + '"/>'#10;
    PutString(mf, '<?xml version="1.0" encoding="UTF-8"?>'#10 +
      '<manifest:manifest xmlns:manifest="urn:oasis:names:tc:opendocument:xmlns:manifest:1.0" manifest:version="1.2">'#10 +
      ' <manifest:file-entry manifest:full-path="/" manifest:media-type="' + MIME + '"/>'#10 +
      ' <manifest:file-entry manifest:full-path="content.xml" manifest:media-type="text/xml"/>'#10 +
      ' <manifest:file-entry manifest:full-path="styles.xml" manifest:media-type="text/xml"/>'#10 +
      ' <manifest:file-entry manifest:full-path="meta.xml" manifest:media-type="text/xml"/>'#10 +
      pics + '</manifest:manifest>'#10);
    z.Entries.AddFileEntry(mimeS, 'mimetype').CompressionLevel := clnone;
    z.Entries.AddFileEntry(mf, 'META-INF/manifest.xml');
    z.Entries.AddFileEntry(mc, 'content.xml');
    z.Entries.AddFileEntry(ms2, 'styles.xml');
    z.Entries.AddFileEntry(mmeta, 'meta.xml');
    for i := 0 to sv.Images.Count - 1 do
    begin
      im := TMemoryStream.Create;
      streams.Add(im);
      with TSlideObject(sv.Images[i]) do
        if ImageData <> '' then im.WriteBuffer(ImageData[1], Length(ImageData));
      im.Position := 0;
      z.Entries.AddFileEntry(im, 'Pictures/img' + IntToStr(i + 1) + '.' + ImageExt(TSlideObject(sv.Images[i]).ImageMime));
    end;
    if FileExists(FileName) then DeleteFile(FileName);
    z.SaveToFile(FileName);
  finally
    for i := 0 to streams.Count - 1 do TObject(streams[i]).Free;
    streams.Free;
    z.Free;
    mimeS.Free; mf.Free; mc.Free; ms2.Free; mmeta.Free;
    cdoc.Free; sdoc.Free;
    fontNames.Free;
    sink.Free;
    carrier.Free;
    if FileExists(tmp) then DeleteFile(tmp);
    if sv.Slots <> nil then sv.Slots.Free;
    sv.SlotOf.Free;
    for i := 0 to sv.BgPics.Count - 1 do TSlideObject(sv.BgPics[i]).Free;
    sv.BgPics.Free;
    sv.Images.Free;
    sv.GrNames.Free;
    sv.GrXml.Free;
    sv.Free;
  end;
end;

{ ===================================================================== load }

type
  TFrameRef = record
    O: TSlideObject;
    Notes: TRichDoc;       { or: the notes of a slide }
    Text: string;          { the XML of its paragraphs }
  end;

  TLoader = class
  public
    Deck: TDeck;
    Warnings: TStrings;
    Zip: TZipSink;
    Styles: TStringList;               { name -> the style's graphic or drawing-page properties element (not owned) }
    Refs: array of TFrameRef;
    procedure Warn(const msg: string);
    procedure IndexStyles(root: TDOMNode);
    function Props(const StyleName, Tag: string): TDOMElement;
    procedure ReadObject(el: TDOMNode; Slide: TSlide; Decor: TList; Master: TMaster);
    procedure ReadTable(Frame: TDOMNode; Slide: TSlide; Decor: TList);
    procedure ReadBgExtras(Gp: TDOMNode; out G: TGradient; out Image: RawByteString; out Mime: string);
    function AddRef(O: TSlideObject; Notes: TRichDoc; Frame: TDOMNode): Integer;
  end;

procedure TLoader.Warn(const msg: string);
begin
  if (Warnings <> nil) and (Warnings.IndexOf(msg) < 0) then Warnings.Add(msg);
end;

procedure TLoader.IndexStyles(root: TDOMNode);
var
  grp, c: TDOMNode;
  g: Integer;
const
  Groups: array[0..1] of string = ('office:styles', 'office:automatic-styles');
begin
  for g := 0 to 1 do
  begin
    grp := ChildEl(root, Groups[g]);
    if grp = nil then Continue;
    c := grp.FirstChild;
    while c <> nil do
    begin
      if TagOf(c) = 'style:style' then Styles.AddObject(Attr(c, 'style:family') + '/' + Attr(c, 'style:name'), c);
      c := c.NextSibling;
    end;
  end;
end;

{ the graphic-properties (or drawing-page-properties) of a style, following parent styles }
function TLoader.Props(const StyleName, Tag: string): TDOMElement;
var
  k, depth, fi: Integer;
  fam: string;
  st: TDOMNode;
  nm: string;
begin
  Result := nil;
  nm := StyleName;
  for depth := 0 to 5 do
  begin
    if nm = '' then Exit;
    k := -1;
    fi := 0;
    while (k < 0) and (fi <= 5) do
    begin
      case fi of
        0: fam := 'graphic';
        1: fam := 'drawing-page';
        2: fam := 'presentation';
        3: fam := 'table-cell';
        4: fam := 'table-column';
      else
        fam := 'table-row';
      end;
      k := Styles.IndexOf(fam + '/' + nm);
      Inc(fi);
    end;
    if k < 0 then Exit;
    st := TDOMNode(Styles.Objects[k]);
    Result := ChildEl(st, Tag);
    if Result <> nil then Exit;
    nm := Attr(st, 'style:parent-style-name');
  end;
end;

{ PT01H02M03S -> seconds (0 if it is not that) }
function ParseIsoSecs(const S: string): Integer;
var
  i, n: Integer;
  c: Char;
begin
  Result := 0;
  n := 0;
  if Copy(S, 1, 2) <> 'PT' then Exit;
  for i := 3 to Length(S) do
  begin
    c := S[i];
    if c in ['0'..'9'] then n := n * 10 + Ord(c) - 48
    else
    begin
      case c of
        'H': Inc(Result, n * 3600);
        'M': Inc(Result, n * 60);
        'S': Inc(Result, n);
      end;
      n := 0;
    end;
  end;
end;

function TLoader.AddRef(O: TSlideObject; Notes: TRichDoc; Frame: TDOMNode): Integer;
var
  tb: TDOMNode;
  n: Integer;
begin
  n := Length(Refs);
  SetLength(Refs, n + 1);
  Refs[n].O := O;
  Refs[n].Notes := Notes;
  tb := ChildEl(Frame, 'draw:text-box');
  Refs[n].Text := InnerStr(tb);
  Result := n;
end;

procedure TLoader.ReadBgExtras(Gp: TDOMNode; out G: TGradient; out Image: RawByteString; out Mime: string);
var
  href: string;
  ims: TStream;
begin
  G := NoGradient;
  Image := '';
  Mime := '';
  if HasAttr(Gp, 'mkp:grad') then G := GradientFromStr(Attr(Gp, 'mkp:grad'));
  href := Attr(Gp, 'mkp:bgimage');
  if href <> '' then
  begin
    ims := Zip.Get(href);
    if ims <> nil then
    begin
      SetLength(Image, ims.Size);
      if ims.Size > 0 then ims.ReadBuffer(Image[1], ims.Size);
      if LowerCase(ExtractFileExt(href)) = '.png' then Mime := 'image/png' else Mime := 'image/jpeg';
    end;
  end;
end;

procedure TLoader.ReadTable(Frame: TDOMNode; Slide: TSlide; Decor: TList);
var
  tbl, n, rowN, cellN: TDOMNode;
  t, cell: TSlideObject;
  gp: TDOMElement;
  widths, rowmins: array of Integer;
  cells: TList;
  nrow, ncol, v, rep, i, k: Integer;
  r: TRect100;
  c: Cardinal;
  b: string;
  parts: TStringList;
begin
  tbl := ChildEl(Frame, 'table:table');
  r := Rect100(0, 0, 0, 0);
  if ParseMm100(Attr(Frame, 'svg:x'), v) then r.X := v;
  if ParseMm100(Attr(Frame, 'svg:y'), v) then r.Y := v;
  if ParseMm100(Attr(Frame, 'svg:width'), v) then r.W := v;
  if ParseMm100(Attr(Frame, 'svg:height'), v) then r.H := v;
  widths := nil;
  rowmins := nil;
  cells := TList.Create;
  nrow := 0;
  try
    n := tbl.FirstChild;
    while n <> nil do
    begin
      if TagOf(n) = 'table:table-column' then
      begin
        gp := Props(Attr(n, 'table:style-name'), 'style:table-column-properties');
        v := 1000;
        if gp <> nil then ParseMm100(Attr(gp, 'style:column-width'), v);
        rep := StrToIntDef(Attr(n, 'table:number-columns-repeated'), 1);
        for i := 1 to Min(rep, 64) do
        begin
          SetLength(widths, Length(widths) + 1);
          widths[High(widths)] := v;
        end;
      end
      else if TagOf(n) = 'table:table-row' then
      begin
        gp := Props(Attr(n, 'table:style-name'), 'style:table-row-properties');
        v := 900;
        if gp <> nil then
          if not ParseMm100(Attr(gp, 'style:min-row-height'), v) then ParseMm100(Attr(gp, 'style:row-height'), v);
        SetLength(rowmins, Length(rowmins) + 1);
        rowmins[High(rowmins)] := v;
        Inc(nrow);
        cellN := n.FirstChild;
        while cellN <> nil do
        begin
          if (TagOf(cellN) = 'table:table-cell') or (TagOf(cellN) = 'table:covered-table-cell') then
          begin
            cell := TSlideObject.Create(okText);
            cell.HasGeom := True;
            cell.Anchor := vaMiddle;
            cell.Inset := 150;
            cell.Covered := TagOf(cellN) = 'table:covered-table-cell';
            cell.ColSpan := Max(1, StrToIntDef(Attr(cellN, 'table:number-columns-spanned'), 1));
            cell.RowSpan := Max(1, StrToIntDef(Attr(cellN, 'table:number-rows-spanned'), 1));
            gp := Props(Attr(cellN, 'table:style-name'), 'style:table-cell-properties');
            if gp <> nil then
            begin
              cell.Anchor := ParseAnchor(Attr(gp, 'style:vertical-align'));
              if ParseMm100(Attr(gp, 'fo:padding'), v) then cell.Inset := v;
              if ParseColor(Attr(gp, 'fo:background-color'), c) then
              begin
                cell.HasFill := True;
                cell.FillColor := c;
                cell.FillSlot := StrToIntDef(Attr(gp, 'mkp:fillslot'), -1);
              end;
              b := Attr(gp, 'fo:border');
              if (b <> '') and (b <> 'none') then
              begin
                parts := TStringList.Create;
                try
                  parts.Delimiter := ' ';
                  parts.StrictDelimiter := True;
                  parts.DelimitedText := b;
                  if parts.Count >= 3 then
                  begin
                    cell.HasLine := True;
                    if ParseMm100(parts[0], v) then cell.LineWidth := v;
                    if ParseColor(parts[2], c) then cell.LineColor := c;
                    cell.LineSlot := StrToIntDef(Attr(gp, 'mkp:lineslot'), -1);
                  end;
                finally
                  parts.Free;
                end;
              end;
            end;
            cells.Add(cell);
            { the cell's text is dealt out with the other frames }
            k := Length(Refs);
            SetLength(Refs, k + 1);
            Refs[k].O := cell;
            Refs[k].Notes := nil;
            Refs[k].Text := InnerStr(cellN);
          end;
          cellN := cellN.NextSibling;
        end;
      end;
      n := n.NextSibling;
    end;
    ncol := Length(widths);
    if (nrow = 0) or (ncol = 0) or (cells.Count <> nrow * ncol) then
    begin
      Warn('A table that is not a plain grid was left out');
      for i := 0 to cells.Count - 1 do TSlideObject(cells[i]).Free;
      { its Refs stay, pointing at freed cells: mark them empty }
      for i := 0 to High(Refs) do
        if (Refs[i].O <> nil) and (cells.IndexOf(Refs[i].O) >= 0) then begin Refs[i].O := nil; Refs[i].Notes := nil; Refs[i].Text := ''; end;
      Exit;
    end;
    t := TSlideObject.Create(okTable);
    t.HasGeom := True;
    t.Geom := r;
    t.Rows := nrow;
    t.Cols := ncol;
    t.ColW := widths;
    t.RowMin := rowmins;
    for i := 0 to cells.Count - 1 do
    begin
      TSlideObject(cells[i]).Owner := t;
      t.Cells.Add(TObject(cells[i]));
    end;
    if Slide <> nil then Slide.Objects.Add(t) else Decor.Add(t);
  finally
    cells.Free;
  end;
end;

procedure TLoader.ReadObject(el: TDOMNode; Slide: TSlide; Decor: TList; Master: TMaster);
var
  tag, cls, st: string;
  o: TSlideObject;
  gp: TDOMElement;
  r: TRect100;
  v: Integer;
  c: Cardinal;
  img, href: string;
  ims: TMemoryStream;
  desc: TDOMNode;
  cl: TStringList;
  fh, fv: Boolean;
  pk: TObjKind;
  rotdeg: Integer;

  { draw:transform: rotate (radians, counter-clockwise) and translate; r holds the size, and gets the place of the unturned box }
  procedure ApplyTransform;
  var
    tr, num: string;
    p, q, k: Integer;
    a, tx, ty, cx, cy: Double;
    parts: TStringList;
    v: Integer;
  begin
    rotdeg := 0;
    tr := Attr(el, 'draw:transform');
    p := Pos('rotate', tr);
    if (tr = '') or (p = 0) then Exit;
    q := PosEx('(', tr, p);
    k := PosEx(')', tr, q);
    if (q = 0) or (k = 0) then Exit;
    num := Trim(Copy(tr, q + 1, k - q - 1));
    a := StrToFloatDef(num, 0, DotFs);
    tx := 0; ty := 0;
    p := Pos('translate', tr);
    if p > 0 then
    begin
      q := PosEx('(', tr, p);
      k := PosEx(')', tr, q);
      parts := TStringList.Create;
      try
        parts.Delimiter := ' ';
        parts.StrictDelimiter := True;
        parts.DelimitedText := Trim(StringReplace(Copy(tr, q + 1, k - q - 1), ',', ' ', [rfReplaceAll]));
        for k := parts.Count - 1 downto 0 do if parts[k] = '' then parts.Delete(k);
        if (parts.Count >= 2) then
        begin
          if ParseMm100(parts[0], v) then tx := v;
          if ParseMm100(parts[1], v) then ty := v;
        end;
      finally
        parts.Free;
      end;
    end;
    { the box is turned (clockwise by -a) about its own corner and then shifted by the translation: that is where its middle ends up }
    RotatePoint(0, 0, -a * 180 / Pi, r.W / 2, r.H / 2, cx, cy);
    cx := cx + tx;
    cy := cy + ty;
    rotdeg := NormAngle(Round(-a * 180 / Pi));
    r.X := Round(cx - r.W / 2);
    r.Y := Round(cy - r.H / 2);
  end;

  procedure Geom;
  var
    t: Integer;
  begin
    r := Rect100(0, 0, 0, 0);
    if ParseMm100(Attr(el, 'svg:x'), t) then r.X := t;
    if ParseMm100(Attr(el, 'svg:y'), t) then r.Y := t;
    if ParseMm100(Attr(el, 'svg:width'), t) then r.W := t;
    if ParseMm100(Attr(el, 'svg:height'), t) then r.H := t;
    ApplyTransform;
  end;

  procedure Look(O: TSlideObject);
  begin
    if Rotatable(O) then O.Rotation := rotdeg;
    gp := Props(Attr(el, 'draw:style-name'), 'style:graphic-properties');
    if gp = nil then Exit;
    O.HasFill := Attr(gp, 'draw:fill') = 'solid';
    if ParseColor(Attr(gp, 'draw:fill-color'), c) then O.FillColor := c;
    O.HasLine := (Attr(gp, 'draw:stroke') = 'solid') or (Attr(gp, 'draw:stroke') = 'dash');
    O.LineDash := ldSolid;
    if Attr(gp, 'draw:stroke') = 'dash' then O.LineDash := DashFromName(Attr(gp, 'draw:stroke-dash'));
    if ParseColor(Attr(gp, 'svg:stroke-color'), c) then O.LineColor := c;
    if ParseMm100(Attr(gp, 'svg:stroke-width'), v) then O.LineWidth := v;
    if HasAttr(gp, 'mkp:fillslot') then O.FillSlot := StrToIntDef(Attr(gp, 'mkp:fillslot'), -1);
    if O.HasFill and HasAttr(gp, 'mkp:grad') then
    begin
      O.Grad := GradientFromStr(Attr(gp, 'mkp:grad'));
      if O.Grad.Active then begin O.FillColor := O.Grad.Stops[0].Color; O.FillSlot := -1; end;
    end;
    if HasAttr(gp, 'mkp:lineslot') then O.LineSlot := StrToIntDef(Attr(gp, 'mkp:lineslot'), -1);
    if HasAttr(gp, 'draw:textarea-vertical-align') then O.Anchor := ParseAnchor(Attr(gp, 'draw:textarea-vertical-align'));
    if ParseMm100(Attr(gp, 'fo:padding-left'), v) then O.Inset := v;
  end;

begin
  rotdeg := 0;
  tag := TagOf(el);
  st := Attr(el, 'draw:style-name');
  if tag = 'draw:frame' then
  begin
    Geom;
    if ChildEl(el, 'draw:text-box') <> nil then
    begin
      o := TSlideObject.Create(okText);
      Look(o);
      o.HasFill := o.HasFill and (Attr(Props(st, 'style:graphic-properties'), 'draw:fill') = 'solid');
      cls := Attr(el, 'presentation:class');
      o.Autofit := Attr(el, 'mkp:autofit') = '1';
      if HasAttr(el, 'mkp:ph') then
      begin
        o.Placeholder := Attr(el, 'mkp:ph');
        o.Rotation := 0;
        o.PhIndex := StrToIntDef(Attr(el, 'mkp:phindex'), 0);
        o.HasGeom := Attr(el, 'mkp:geom') = 'own';
      end
      else if KindOfClass(cls) <> '' then
      begin
        o.Placeholder := KindOfClass(cls);
        o.Rotation := 0;
        o.HasGeom := True;
      end
      else o.HasGeom := True;
      o.Geom := r;
      if Slide <> nil then Slide.Objects.Add(o) else Decor.Add(o);
      AddRef(o, nil, el);
    end
    else if ChildEl(el, 'table:table') <> nil then
    begin
      ReadTable(el, Slide, Decor);
    end
    else if ChildEl(el, 'draw:plugin') <> nil then
    begin
      o := TSlideObject.Create(okMedia);
      o.HasGeom := True;
      o.Geom := r;
      o.MediaStart := StrToIntDef(Attr(el, 'mkp:start'), 0);
      o.MediaEnd := StrToIntDef(Attr(el, 'mkp:end'), 0);
      href := Attr(ChildEl(el, 'draw:plugin'), 'xlink:href');
      o.ImageMime := Attr(ChildEl(el, 'draw:plugin'), 'draw:mime-type');
      ims := Zip.Get(href);
      if (ims <> nil) and IsMediaMime(o.ImageMime) then
      begin
        SetLength(o.ImageData, ims.Size);
        if ims.Size > 0 then ims.ReadBuffer(o.ImageData[1], ims.Size);
        desc := ChildEl(el, 'svg:desc');
        if desc <> nil then o.Alt := Utf(desc.TextContent);
        if Slide <> nil then Slide.Objects.Add(o) else Decor.Add(o);
      end
      else
      begin
        o.Free;
        Warn('A plug-in object (or a media file that is missing) was left out');
      end;
    end
    else if ChildEl(el, 'draw:image') <> nil then
    begin
      o := TSlideObject.Create(okPicture);
      Look(o);
      o.HasGeom := True;
      o.Geom := r;
      href := Attr(ChildEl(el, 'draw:image'), 'xlink:href');
      ims := Zip.Get(href);
      if ims <> nil then
      begin
        SetLength(o.ImageData, ims.Size);
        if ims.Size > 0 then ims.ReadBuffer(o.ImageData[1], ims.Size);
        if not NormalizeImage(o.ImageData, o.ImageMime) then
        begin
          Warn('A picture of a kind that cannot be converted here was left out.');
          o.Free;
          Exit;
        end;
        if HasAttr(el, 'mkp:crop') then
        begin
          cl := TStringList.Create;
          try
            cl.CommaText := Attr(el, 'mkp:crop');
            if cl.Count = 4 then
            begin
              o.CropL := StrToIntDef(cl[0], 0); o.CropT := StrToIntDef(cl[1], 0);
              o.CropR := StrToIntDef(cl[2], 0); o.CropB := StrToIntDef(cl[3], 0);
            end;
          finally
            cl.Free;
          end;
        end;
      end
      else Warn('A picture is missing from the file: ' + href);
      desc := ChildEl(el, 'svg:desc');
      if desc <> nil then o.Alt := Utf(desc.TextContent);
      if Slide <> nil then Slide.Objects.Add(o) else Decor.Add(o);
    end
    else
      Warn('An object of a kind mkpresent does not have yet was left out');
  end
  else if (tag = 'draw:rect') or (tag = 'draw:ellipse') then
  begin
    Geom;
    if tag = 'draw:rect' then o := TSlideObject.Create(okRect) else o := TSlideObject.Create(okEllipse);
    Look(o);
    o.HasGeom := True;
    o.Geom := r;
    if Slide <> nil then Slide.Objects.Add(o) else Decor.Add(o);
  end
  else if tag = 'draw:custom-shape' then
  begin
    Geom;
    desc := ChildEl(el, 'draw:enhanced-geometry');
    if (Attr(el, 'mkp:shape') = 'roundrect') or (Attr(desc, 'draw:type') = 'round-rectangle') then o := TSlideObject.Create(okRoundRect)
    else if ShapeKindOfName(Attr(el, 'mkp:shape'), pk) or ShapeKindOfOdpType(Attr(desc, 'draw:type'), pk) then o := TSlideObject.Create(pk)
    else if Attr(desc, 'draw:type') = 'ellipse' then o := TSlideObject.Create(okEllipse)
    else o := TSlideObject.Create(okRect);
    Look(o);
    o.HasGeom := True;
    o.Geom := r;
    if HasAttr(el, 'mkp:adj') and (ShapeAdjCount(o.Kind) > 0) then
    begin
      o.HasAdj := True;
      o.Adj[0] := StrToIntDef(ExtractWord(1, Attr(el, 'mkp:adj'), [' ']), ShapeAdjDefault(o.Kind, 0));
      o.Adj[1] := StrToIntDef(ExtractWord(2, Attr(el, 'mkp:adj'), [' ']), ShapeAdjDefault(o.Kind, 1));
    end;
    if Slide <> nil then Slide.Objects.Add(o) else Decor.Add(o);
  end
  else if tag = 'draw:line' then
  begin
    r := Rect100(0, 0, 0, 0);
    if ParseMm100(Attr(el, 'svg:x1'), v) then r.X := v;
    if ParseMm100(Attr(el, 'svg:y1'), v) then r.Y := v;
    if ParseMm100(Attr(el, 'svg:x2'), v) then r.W := v - r.X;
    if ParseMm100(Attr(el, 'svg:y2'), v) then r.H := v - r.Y;
    fh := r.W < 0;
    fv := r.H < 0;
    if fh then begin r.X := r.X + r.W; r.W := -r.W; end;
    if fv then begin r.Y := r.Y + r.H; r.H := -r.H; end;
    if Attr(el, 'mkp:arrow') = '1' then o := TSlideObject.Create(okArrow) else o := TSlideObject.Create(okLine);
    o.FlipH := fh;
    o.FlipV := fv;
    Look(o);
    o.HasFill := False;
    o.HasGeom := True;
    o.Geom := r;
    if Slide <> nil then Slide.Objects.Add(o) else Decor.Add(o);
  end
  else if (tag <> '') and (Copy(tag, 1, 5) = 'draw:') and (tag <> 'draw:page-thumbnail') then
    Warn('An object of a kind mkpresent does not have yet was left out (' + tag + ')');
end;

procedure LoadOdp(Deck: TDeck; const FileName: string; Warnings: TStrings);
var
  ld: TLoader;
  cdoc, sdoc, mdoc, carrierDoc: TXMLDocument;
  sroot, croot, ms, pg, c, body, pres, nb, mp: TDOMNode;
  i, j, k, n, mi, li, t, gi: Integer;
  al: TStringList;
  nm, mname, lname, ns, x, tmp, auto, fonts, bodyX, pagelay: string;
  m: TMaster;
  sl: TSlide;
  decorSeen: TStringList;
  pd: TPlaceholderDef;
  gp: TDOMElement;
  col: Cardinal;
  carrier: TRichDoc;
  mem, mc, mf, ms2, mmime: TMemoryStream;
  z: TZipper;
  paras: TParaArray;
  slotParas: array of TParaArray;
  cur: Integer;
  fr: TDOMNode;
  hidden: Boolean;
  w, h: Integer;
  masterByPage: TStringList;     { master-page name -> master name + #1 + layout name }
  warn: TStrings;
  decor: TList;
  o: TSlideObject;
  foreign: Boolean;
  pl: TDOMNode;
  title: TDOMNode;
  meta: TMemoryStream;
  mt: TDOMDocument;

  procedure ReadMasterPage(mpEl: TDOMNode);
  var
    pname, mn, ln, cls, kind, dpn: string;
    mm: TMaster;
    tcv: Int64;
    L: Integer;
    f: TDOMNode;
    pdef: TPlaceholderDef;
    r: TRect100;
    tt, tw: Integer;
    first: Boolean;
    dl: TList;
    c0: Integer;
    q: Integer;
    gp2: TDOMElement;
  begin
    pname := Attr(mpEl, 'style:name');
    if HasAttr(mpEl, 'mkp:master') then
    begin
      mn := Attr(mpEl, 'mkp:master');
      ln := Attr(mpEl, 'mkp:layout');
    end
    else
    begin
      mn := Attr(mpEl, 'style:display-name');
      if mn = '' then mn := pname;
      ln := 'Default';
    end;
    mm := Deck.FindMaster(mn);
    first := mm = nil;
    if first then mm := Deck.AddMaster(mn);
    masterByPage.Values[pname] := mn + #1 + ln;
    dpn := Attr(mpEl, 'draw:style-name');
    gp2 := ld.Props(dpn, 'style:drawing-page-properties');
    if (gp2 <> nil) and (Attr(gp2, 'draw:fill') = 'solid') and ParseColor(Attr(gp2, 'draw:fill-color'), col) then
    begin
      mm.Background := col;
      mm.BackgroundSlot := StrToIntDef(Attr(gp2, 'mkp:bgslot'), -1);
      ld.ReadBgExtras(gp2, mm.BgGrad, mm.BgImage, mm.BgImageMime);
    end;
    if (gp2 <> nil) and HasAttr(gp2, 'mkp:textcolor') and TryStrToInt64('$' + Attr(gp2, 'mkp:textcolor'), tcv) then
    begin
      mm.HasTextColor := True;
      mm.TextColor := tcv and $FFFFFF;
      mm.TextColorSlot := StrToIntDef(Attr(gp2, 'mkp:textslot'), -1);
    end;
    L := mm.AddLayout(ln);
    dl := TList.Create;
    try
      f := mpEl.FirstChild;
      while f <> nil do
      begin
        if TagOf(f) = 'draw:frame' then
        begin
          cls := Attr(f, 'presentation:class');
          if HasAttr(f, 'mkp:ph') or ((cls <> '') and (KindOfClass(cls) <> '') and (ChildEl(f, 'draw:text-box') <> nil)) then
          begin
            pdef := Default(TPlaceholderDef);
            if HasAttr(f, 'mkp:ph') then
            begin
              pdef.Kind := Attr(f, 'mkp:ph');
              pdef.Index := StrToIntDef(Attr(f, 'mkp:phindex'), 0);
            end
            else
            begin
              pdef.Kind := KindOfClass(cls);
              pdef.Index := 0;
            end;
            if HasAttr(f, 'mkp:fl') then
            begin
              pdef.Geom := Frac(StrToIntDef(Attr(f, 'mkp:fl'), 0), StrToIntDef(Attr(f, 'mkp:ft'), 0),
                StrToIntDef(Attr(f, 'mkp:fw'), 0), StrToIntDef(Attr(f, 'mkp:fh'), 0));
              pdef.Style := Attr(f, 'mkp:style');
              pdef.Anchor := ParseAnchor(Attr(f, 'mkp:anchor'));
              pdef.Optional := Attr(f, 'mkp:optional') = '1';
            end
            else
            begin
              r := Rect100(0, 0, 0, 0);
              if ParseMm100(Attr(f, 'svg:x'), tt) then r.X := tt;
              if ParseMm100(Attr(f, 'svg:y'), tt) then r.Y := tt;
              if ParseMm100(Attr(f, 'svg:width'), tt) then r.W := tt;
              if ParseMm100(Attr(f, 'svg:height'), tt) then r.H := tt;
              pdef.Geom := Frac(Round(r.X * FracOne / Max(Deck.Width, 1)), Round(r.Y * FracOne / Max(Deck.Height, 1)),
                Round(r.W * FracOne / Max(Deck.Width, 1)), Round(r.H * FracOne / Max(Deck.Height, 1)));
              if pdef.Kind = 'title' then pdef.Style := 'Title'
              else if pdef.Kind = 'subtitle' then pdef.Style := 'Subtitle'
              else if pdef.Kind = 'body' then pdef.Style := 'Body 1'
              else pdef.Style := 'Normal';
            end;
            SetLength(mm.Layouts[L].Places, Length(mm.Layouts[L].Places) + 1);
            mm.Layouts[L].Places[High(mm.Layouts[L].Places)] := pdef;
          end
          else if first or HasAttr(f, 'mkp:dl') then
          begin
            c0 := dl.Count;
            ld.ReadObject(f, nil, dl, mm);
            if HasAttr(f, 'mkp:dl') then
              for q := c0 to dl.Count - 1 do TSlideObject(dl[q]).DecorLayout := ln;
          end;
        end
        else if (first or HasAttr(f, 'mkp:dl')) and ((TagOf(f) = 'draw:rect') or (TagOf(f) = 'draw:ellipse') or (TagOf(f) = 'draw:custom-shape') or
          (TagOf(f) = 'draw:line')) then
        begin
          c0 := dl.Count;
          ld.ReadObject(f, nil, dl, mm);
          if HasAttr(f, 'mkp:dl') then
            for q := c0 to dl.Count - 1 do TSlideObject(dl[q]).DecorLayout := ln;
        end;
        f := f.NextSibling;
      end;
      for q := 0 to dl.Count - 1 do mm.Decor.Add(TSlideObject(dl[q]));
    finally
      dl.Free;
    end;
  end;

begin
  ld := TLoader.Create;
  ld.Deck := Deck;
  ld.Warnings := Warnings;
  ld.Zip := TZipSink.Create;
  ld.Styles := TStringList.Create;
  masterByPage := TStringList.Create;
  cdoc := nil; sdoc := nil; carrierDoc := nil;
  carrier := TRichDoc.Create;
  tmp := TempName('load');
  z := TZipper.Create;
  mc := TMemoryStream.Create; mf := TMemoryStream.Create; ms2 := TMemoryStream.Create; mmime := TMemoryStream.Create;
  try
    ReadZip(FileName, ld.Zip);
    if (ld.Zip.Get('content.xml') = nil) or (ld.Zip.Get('styles.xml') = nil) then
      raise Exception.Create('Not an OpenDocument presentation');
    cdoc := ParseXml(ld.Zip.Get('content.xml'));
    sdoc := ParseXml(ld.Zip.Get('styles.xml'));
    croot := cdoc.DocumentElement;
    sroot := sdoc.DocumentElement;
    ld.IndexStyles(sroot);
    ld.IndexStyles(croot);

    Deck.ClearContent;

    { the title }
    if ld.Zip.Get('meta.xml') <> nil then
    begin
      mt := ParseXml(ld.Zip.Get('meta.xml'));
      try
        title := nil;
        pl := mt.DocumentElement;
        if pl <> nil then
        begin
          pl := ChildEl(pl, 'office:meta');
          title := ChildEl(pl, 'dc:title');
        end;
        if title <> nil then Deck.Title := Utf(title.TextContent);
      finally
        mt.Free;
      end;
    end;

    { the size, from the page layout of the first master page }
    ms := ChildEl(sroot, 'office:master-styles');
    if ms <> nil then
    begin
      mp := ms.FirstChild;
      while (mp <> nil) and (TagOf(mp) <> 'style:master-page') do mp := mp.NextSibling;
      if mp <> nil then
      begin
        pagelay := Attr(mp, 'style:page-layout-name');
        pl := ChildEl(sroot, 'office:automatic-styles');
        if pl <> nil then
        begin
          c := pl.FirstChild;
          while c <> nil do
          begin
            if (TagOf(c) = 'style:page-layout') and (Attr(c, 'style:name') = pagelay) then
            begin
              gp := ChildEl(c, 'style:page-layout-properties');
              if (gp <> nil) and ParseMm100(Attr(gp, 'fo:page-width'), w) and ParseMm100(Attr(gp, 'fo:page-height'), h) then
              begin
                Deck.Width := w;
                Deck.Height := h;
              end;
            end;
            c := c.NextSibling;
          end;
        end;
      end;
      { the master pages }
      mp := ms.FirstChild;
      while mp <> nil do
      begin
        if TagOf(mp) = 'style:master-page' then ReadMasterPage(mp);
        mp := mp.NextSibling;
      end;
    end;
    if Deck.MasterCount = 0 then
    begin
      m := Deck.AddMaster('Default');
      m.AddLayout('Blank');
      masterByPage.Values['Standard'] := 'Default'#1'Blank';
    end;

    { the slides }
    body := ChildEl(croot, 'office:body');
    pres := ChildEl(body, 'office:presentation');
    if pres = nil then raise Exception.Create('Not an OpenDocument presentation');
    if HasAttr(pres, 'mkp:theme') then ThemeFromStr(Attr(pres, 'mkp:theme'), Deck.Theme);
    pg := pres.FirstChild;
    while pg <> nil do
    begin
      if TagOf(pg) = 'draw:page' then
      begin
        nm := masterByPage.Values[Attr(pg, 'draw:master-page-name')];
        if HasAttr(pg, 'mkp:master') then
        begin
          mname := Attr(pg, 'mkp:master');
          lname := Attr(pg, 'mkp:layout');
        end
        else if nm <> '' then
        begin
          mname := Copy(nm, 1, Pos(#1, nm) - 1);
          lname := Copy(nm, Pos(#1, nm) + 1, MaxInt);
        end
        else
        begin
          mname := Deck.Masters[0].Name;
          lname := Deck.Masters[0].Layouts[0].Name;
        end;
        sl := TSlide.Create;
        sl.Master := mname;
        sl.Layout := lname;
        sl.Section := Attr(pg, 'mkp:section');
        gp := ld.Props(Attr(pg, 'draw:style-name'), 'style:drawing-page-properties');
        if gp <> nil then
        begin
          sl.Hidden := Attr(gp, 'presentation:visibility') = 'hidden';
          sl.TransKind := TransKindFromName(Attr(gp, 'mkp:trans'));
          sl.TransDir := TransDirFromName(Attr(gp, 'mkp:transdir'));
          if sl.TransKind <> tkNone then sl.TransSpeed := TransSpeedFromName(Attr(gp, 'presentation:transition-speed'));
          if Attr(gp, 'presentation:transition-type') = 'automatic' then sl.AdvanceSecs := ParseIsoSecs(Attr(gp, 'presentation:duration'));
          if (Attr(gp, 'draw:fill') = 'solid') and ParseColor(Attr(gp, 'draw:fill-color'), col) then
          begin
            sl.HasBg := True;
            sl.Bg := col;
            sl.BgSlot := StrToIntDef(Attr(gp, 'mkp:bgslot'), -1);
            ld.ReadBgExtras(gp, sl.BgGrad, sl.BgImage, sl.BgImageMime);
          end;
        end;
        { Deck owns slides through its list: add before reading so the objects can refer to it }
        c := pg.FirstChild;
        while c <> nil do
        begin
          if TagOf(c) = 'presentation:notes' then
          begin
            fr := c.FirstChild;
            while fr <> nil do
            begin
              if (TagOf(fr) = 'draw:frame') and (Attr(fr, 'presentation:class') = 'notes') then ld.AddRef(nil, sl.Notes, fr);
              fr := fr.NextSibling;
            end;
          end
          else
          begin
            gi := sl.Objects.Count;
            ld.ReadObject(c, sl, nil, nil);
            if (sl.Objects.Count > gi) and (Attr(c, 'mkp:uid') <> '') then
              TSlideObject(sl.Objects[sl.Objects.Count - 1]).Uid := StrToIntDef(Attr(c, 'mkp:uid'), 0);
            if (sl.Objects.Count > gi) and (Attr(c, 'mkp:anim') <> '') then
              ReadAnimAttr(Attr(c, 'mkp:anim'), TSlideObject(sl.Objects[sl.Objects.Count - 1]));
            if (sl.Objects.Count > gi) and (Attr(c, 'mkp:group') <> '') then
            begin
              TSlideObject(sl.Objects[sl.Objects.Count - 1]).Group := StrToIntDef(Attr(c, 'mkp:group'), 0);
              TSlideObject(sl.Objects[sl.Objects.Count - 1]).GroupUp := Attr(c, 'mkp:gup');
            end;
          end;
          c := c.NextSibling;
        end;
        Deck.AdoptSlide(sl);
      end;
      pg := pg.NextSibling;
    end;

    { the text of every frame: one text document, handed to LoadOdt }
    bodyX := '';
    for i := 0 to High(ld.Refs) do
      bodyX := bodyX + '<text:p>' + MarkerText(i) + '</text:p>' + ld.Refs[i].Text;
    ns := NamespaceDecls(croot);
    PutString(mc, '<?xml version="1.0" encoding="UTF-8"?>'#10 +
      '<office:document-content' + ns + ' office:version="1.2"><office:font-face-decls>' +
      InnerStr(ChildEl(croot, 'office:font-face-decls')) + '</office:font-face-decls><office:automatic-styles>' +
      InnerStr(ChildEl(croot, 'office:automatic-styles')) + '</office:automatic-styles><office:body><office:text>' + bodyX +
      '</office:text></office:body></office:document-content>');
    { styles: the file's own, so the named styles of the text are found; the master pages stay (they are ignored there) }
    ld.Zip.Get('styles.xml').Position := 0;
    ms2.CopyFrom(ld.Zip.Get('styles.xml'), ld.Zip.Get('styles.xml').Size);
    ms2.Position := 0;
    PutString(mmime, MIME_TEXT);
    PutString(mf, '<?xml version="1.0" encoding="UTF-8"?>'#10 +
      '<manifest:manifest xmlns:manifest="urn:oasis:names:tc:opendocument:xmlns:manifest:1.0" manifest:version="1.2">'#10 +
      ' <manifest:file-entry manifest:full-path="/" manifest:media-type="' + MIME_TEXT + '"/>'#10 +
      ' <manifest:file-entry manifest:full-path="content.xml" manifest:media-type="text/xml"/>'#10 +
      ' <manifest:file-entry manifest:full-path="styles.xml" manifest:media-type="text/xml"/>'#10 +
      '</manifest:manifest>'#10);
    z.Entries.AddFileEntry(mmime, 'mimetype').CompressionLevel := clnone;
    z.Entries.AddFileEntry(mf, 'META-INF/manifest.xml');
    z.Entries.AddFileEntry(mc, 'content.xml');
    z.Entries.AddFileEntry(ms2, 'styles.xml');
    if FileExists(tmp) then DeleteFile(tmp);
    z.SaveToFile(tmp);
    LoadOdt(carrier, tmp, Warnings);

    { the deck's style sheet is the one of the text }
    Deck.Styles.ApplyStyleSheet(carrier.StyleSheet, nil);
    Deck.Styles.DefaultAttrs := carrier.DefaultAttrs;
    Deck.Styles.DefaultStyle := carrier.DefaultStyle;
    Deck.Styles.ClearUndo;
    Deck.SyncStyles;

    { deal the paragraphs out to the frames }
    SetLength(slotParas, Length(ld.Refs));
    cur := -1;
    for i := 0 to carrier.ParaCount - 1 do
    begin
      if IsMarker(Utf(carrier.ParaText(i)), n) then begin cur := n; Continue; end;
      if (cur >= 0) and (cur <= High(slotParas)) then
      begin
        SetLength(slotParas[cur], Length(slotParas[cur]) + 1);
        slotParas[cur][High(slotParas[cur])] := carrier.ParaAt(i);
      end;
    end;
    for i := 0 to High(ld.Refs) do
    begin
      if Length(slotParas[i]) = 0 then Continue;
      if ld.Refs[i].O <> nil then ld.Refs[i].O.Text.ReplaceAll(slotParas[i])
      else ld.Refs[i].Notes.ReplaceAll(slotParas[i]);
    end;
    LayoutAllTables(Deck);
  finally
    mc.Free; mf.Free; ms2.Free; mmime.Free;
    z.Free;
    if FileExists(tmp) then DeleteFile(tmp);
    carrier.Free;
    cdoc.Free; sdoc.Free;
    masterByPage.Free;
    ld.Styles.Free;
    ld.Zip.Free;
    ld.Free;
  end;
end;

initialization
  FS := DefaultFormatSettings;
  FS.DecimalSeparator := '.';
end.
