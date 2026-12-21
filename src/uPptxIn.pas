unit uPptxIn;
{$mode objfpc}{$H+}
{ PowerPoint import (.pptx): LoadPptx(Deck, FileName, Report).

  Read: the slide size; the theme (colours and fonts); every slide master with its background, its shapes (decor) and its
  layouts (their placeholders); the slides with placeholders, text boxes, shapes that hold text, rectangles, ellipses and
  pictures (PNG, JPEG), backgrounds, hidden slides, transitions, speaker notes, the slide number and date fields.
  Text gets its formatting resolved along the way PowerPoint does it (the shape, the layout, the master, the master's text
  styles, the presentation's defaults) and is stored as direct formatting on paragraphs of MKPresent's styles by kind (Title,
  Body 1-5 ...), so it looks as it did.
  Not read (listed in Report): tables, charts, SmartArt, groups' scaling, other picture formats, animations, equations,
  shapes other than rectangles and ellipses (drawn as rectangles when they hold text, else left out), text effects. }

interface

uses Classes, SysUtils, uSlide;

procedure LoadPptx(Deck: TDeck; const FileName: string; Report: TStrings = nil);

implementation

uses Math, StrUtils, Zipper, DOM, XMLRead, uRich, uTable, uMedia, uShapes, uRotate, uGradient, uImageConv, uAnim;

const
  NoVal = -2147483647;

type
  TCol = record
    Has: Boolean;
    RGB: Cardinal;
    Slot: Integer;           { -1 or a slot of our theme }
  end;

  { a background as a file says it: a colour, a gradient or a picture }
  TBg = record
    Has: Boolean;
    RGB: Cardinal;
    Slot: Integer;
    Grad: TGradient;
    Image: RawByteString;
    Mime: string;
  end;

  { everything a level of text can say, each field unset until some level of the chain says it }
  TLvl = record
    sz: Integer;             { half points, 0 = unset }
    b, i, u, strike: Integer;   { -1 unset, 0, 1 }
    base: Integer;           { baseline per cent, NoVal = unset }
    col: TCol;
    font: string;
    marL, ind: Int64;        { EMU }
    algn: string;
    lnPct: Integer;          { 0 = unset }
    spcBef, spcAft: Integer; { twips, NoVal = unset }
    bu: Integer;             { 0 unset, 1 none, 2 char, 3 auto number }
    buChar: WideChar;
    buType: string;
    buStart: Integer;
  end;

  TNodes = array of TDOMNode;
  TRelMap = class
  public
    Ids, Types, Targets, Raw: TStringList;      { Raw: the Target as written (the address of an external link) }
    constructor Create;
    destructor Destroy; override;
  end;

  TImporter = class
  private
    FDeck: TDeck;
    FReport: TStrings;
    FFiles: TStringList;               { name -> TMemoryStream }
    FDocs: TStringList;                { name -> TXMLDocument, parsed once }
    FRelCache: TStringList;
    FThemeRGB: array[0..11] of Cardinal;   { dk1 lt1 dk2 lt2 accent1-6 hlink folHlink }
    FMajor, FMinor: string;
    FClrMap: TStringList;              { of the master being read: bg1=lt1 ... }
    FPresDefault: TDOMNode;
    FMasterNode: TDOMNode;             { the p:sldMaster being read }
    FLayoutNode: TDOMNode;             { the layout of the slide being read, else nil }
    FCurMaster: TMaster;
    FCurPart: string;
    FSlideParts: TStringList;   { the slide parts in deck order, for links that jump to a slide }
    FGroupSeq: Integer;
    FShapeIds: TStringList;     { shape id -> object, of the slide being read }
    FShapeGrp: TStringList;     { shape id of a group -> its group number }
    FMasterNames, FLayoutNames: TStringList;
    procedure Warn(const Msg: string);
    function Doc(const Name: string): TXMLDocument;
    function Rels(const Part: string): TRelMap;
    function RelTarget(const Part, Id: string): string;
    function RelByType(const Part, Typ: string): string;
    function BlobOf(const Name: string): RawByteString;
    procedure ReadTheme(const Name: string);
    procedure ReadClrMap(Master: TDOMNode);
    function SchemeToRGB(const Name: string; out RGB: Cardinal; out Slot: Integer): Boolean;
    function ReadColor(Parent: TDOMNode): TCol;
    procedure ReadGrad(Node: TDOMNode; out G: TGradient);
    function ReadBg(Root: TDOMNode; const Part: string): TBg;
    function MakeChain(const Items: array of TDOMNode): TNodes;
    procedure ReadPPr(N: TDOMNode; var L: TLvl; Override: Boolean);
    procedure ReadRPr(N: TDOMNode; var L: TLvl; Override: Boolean);
    procedure ReadLevel(Lst: TDOMNode; Level: Integer; var L: TLvl);
    function PhNode(Root: TDOMNode; const PhType: string; const Idx: string; Exact: Boolean): TDOMNode;
    function StyleFor(const PhType: string; Level: Integer): string;
    function TextParas(TxBody: TDOMNode; const Chain: TNodes; const PhType: string; IsPh: Boolean): TParaArray;
    function GeomOf(Sp, LayoutPh, MasterPh: TDOMNode; Dx, Dy: Int64; out R: TRect100): Boolean;
    procedure ReadTable(Frame, Tbl: TDOMNode; S: TSlide; Decor: TList; Dx, Dy: Int64);
    procedure ReadShapes(Tree: TDOMNode; S: TSlide; M: TMaster; Decor: TList; Dx, Dy: Int64; const Part: string);
    procedure ReadMaster(const Name: string; Idx: Integer);
    procedure ReadSlide(const Name: string; Idx: Integer; var NoteCount: Integer);
    procedure MapShape(N: TDOMNode; O: TSlideObject);
    procedure ReadTiming(Root: TDOMNode; S: TSlide);
    function MasterOfLayout(const LayoutPart: string): string;
  public
    constructor Create(ADeck: TDeck; AReport: TStrings);
    destructor Destroy; override;
    procedure Load(const FileName: string);
  end;

{ ------------------------------------------------------------------------------------------------ helpers }
function El(N: TDOMNode; const Name: string): TDOMNode;
var
  c: TDOMNode;
begin
  Result := nil;
  if N = nil then Exit;
  c := N.FirstChild;
  while c <> nil do
  begin
    if (c.NodeType = ELEMENT_NODE) and (c.NodeName = Name) then Exit(c);
    c := c.NextSibling;
  end;
end;

function At(N: TDOMNode; const Name: string): string;
begin
  Result := '';
  if (N <> nil) and (N.NodeType = ELEMENT_NODE) then Result := UTF8Encode(TDOMElement(N).GetAttribute(UnicodeString(Name)));
end;

function HasAt(N: TDOMNode; const Name: string): Boolean;
begin
  Result := (N <> nil) and (N.NodeType = ELEMENT_NODE) and TDOMElement(N).hasAttribute(UnicodeString(Name));
end;

function AtInt(N: TDOMNode; const Name: string; Def: Int64): Int64;
begin
  Result := StrToInt64Def(At(N, Name), Def);
end;

{ the adjust values in an <a:avLst> }
procedure ReadAdj(O: TSlideObject; Av: TDOMNode);
var
  g: TDOMNode;
  i: Integer;
  nm, f: string;
begin
  if (Av = nil) or (ShapeAdjCount(O.Kind) = 0) then Exit;
  g := Av.FirstChild;
  while g <> nil do
  begin
    if g.NodeName = 'a:gd' then
    begin
      nm := At(g, 'name');
      f := At(g, 'fmla');
      if Copy(f, 1, 4) = 'val ' then
        for i := 0 to ShapeAdjCount(O.Kind) - 1 do
          if nm = ShapeAdjName(O.Kind, i) then
          begin
            if not O.HasAdj then
            begin
              O.HasAdj := True;
              O.Adj[0] := ShapeAdjDefault(O.Kind, 0);
              O.Adj[1] := ShapeAdjDefault(O.Kind, 1);
            end;
            O.Adj[i] := StrToIntDef(Copy(f, 5, 20), O.Adj[i]);
          end;
    end;
    g := g.NextSibling;
  end;
end;

{ the dash of an <a:ln> }
function DashOf(Ln: TDOMNode): TLineDash;
var
  v: string;
begin
  Result := ldSolid;
  if Ln = nil then Exit;
  v := At(El(Ln, 'a:prstDash'), 'val');
  if (v = 'dash') or (v = 'sysDash') then Result := ldDash
  else if (v = 'dot') or (v = 'sysDot') then Result := ldDot
  else if (Pos('dashdot', LowerCase(v)) > 0) then Result := ldDashDot
  else if (v = 'lgDash') then Result := ldLongDash;
end;

constructor TRelMap.Create;
begin
  inherited Create;
  Ids := TStringList.Create;
  Types := TStringList.Create;
  Targets := TStringList.Create;
  Raw := TStringList.Create;
end;

destructor TRelMap.Destroy;
begin
  Ids.Free;
  Types.Free;
  Targets.Free;
  Raw.Free;
  inherited Destroy;
end;

function PathOf(const Name: string): string;
var
  i: Integer;
begin
  i := RPos('/', Name);
  if i = 0 then Result := '' else Result := Copy(Name, 1, i);
end;

function Normalize(const P: string): string;
var
  parts, out: TStringList;
  i: Integer;
begin
  parts := TStringList.Create;
  out := TStringList.Create;
  try
    parts.Delimiter := '/';
    parts.StrictDelimiter := True;
    parts.DelimitedText := P;
    for i := 0 to parts.Count - 1 do
      if (parts[i] = '..') then begin if out.Count > 0 then out.Delete(out.Count - 1); end
      else if (parts[i] <> '.') and (parts[i] <> '') then out.Add(parts[i]);
    Result := '';
    for i := 0 to out.Count - 1 do
    begin
      if i > 0 then Result := Result + '/';
      Result := Result + out[i];
    end;
  finally
    parts.Free;
    out.Free;
  end;
end;

type
  TZipSink = class
  public
    Names: TStringList;
    procedure OnCreate(Sender: TObject; var AStream: TStream; AItem: TFullZipFileEntry);
    procedure OnDone(Sender: TObject; var AStream: TStream; AItem: TFullZipFileEntry);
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

{ ------------------------------------------------------------------------------------------------ the package }
constructor TImporter.Create(ADeck: TDeck; AReport: TStrings);
begin
  inherited Create;
  FDeck := ADeck;
  FReport := AReport;
  FFiles := TStringList.Create;
  FDocs := TStringList.Create;
  FRelCache := TStringList.Create;
  FClrMap := TStringList.Create;
  FMasterNames := TStringList.Create;
  FLayoutNames := TStringList.Create;
end;

destructor TImporter.Destroy;
var
  i: Integer;
begin
  for i := 0 to FFiles.Count - 1 do FFiles.Objects[i].Free;
  for i := 0 to FDocs.Count - 1 do FDocs.Objects[i].Free;
  for i := 0 to FRelCache.Count - 1 do FRelCache.Objects[i].Free;
  FFiles.Free;
  FDocs.Free;
  FRelCache.Free;
  FClrMap.Free;
  FMasterNames.Free;
  FLayoutNames.Free;
  FShapeIds.Free;
  FShapeGrp.Free;
  inherited Destroy;
end;

procedure TImporter.Warn(const Msg: string);
begin
  if (FReport <> nil) and (FReport.IndexOf(Msg) < 0) then FReport.Add(Msg);
end;

function TImporter.Doc(const Name: string): TXMLDocument;
var
  i: Integer;
  ms: TMemoryStream;
  src: TXMLInputSource;
  parser: TDOMParser;
begin
  i := FDocs.IndexOf(Name);
  if i >= 0 then Exit(TXMLDocument(FDocs.Objects[i]));
  Result := nil;
  i := FFiles.IndexOf(Name);
  if i < 0 then Exit;
  ms := TMemoryStream(FFiles.Objects[i]);
  ms.Position := 0;
  Result := nil;
  src := TXMLInputSource.Create(ms);
  parser := TDOMParser.Create;
  try
    try
      parser.Options.PreserveWhitespace := True;
      parser.Parse(src, Result);
    except
      Result := nil;
    end;
  finally
    parser.Free;
    src.Free;
  end;
  FDocs.AddObject(Name, Result);
end;

function TImporter.Rels(const Part: string): TRelMap;
var
  i: Integer;
  d: TXMLDocument;
  n: TDOMNode;
  relName: string;
begin
  i := FRelCache.IndexOf(Part);
  if i >= 0 then Exit(TRelMap(FRelCache.Objects[i]));
  Result := TRelMap.Create;
  FRelCache.AddObject(Part, Result);
  relName := PathOf(Part) + '_rels/' + Copy(Part, Length(PathOf(Part)) + 1, MaxInt) + '.rels';
  d := Doc(relName);
  if d = nil then Exit;
  n := d.DocumentElement.FirstChild;
  while n <> nil do
  begin
    if n.NodeName = 'Relationship' then
    begin
      Result.Ids.Add(At(n, 'Id'));
      Result.Types.Add(At(n, 'Type'));
      Result.Raw.Add(At(n, 'Target'));
      if At(n, 'TargetMode') = 'External' then Result.Targets.Add('')
      else if Copy(At(n, 'Target'), 1, 1) = '/' then Result.Targets.Add(Copy(At(n, 'Target'), 2, MaxInt))
      else Result.Targets.Add(Normalize(PathOf(Part) + At(n, 'Target')));
    end;
    n := n.NextSibling;
  end;
end;

function TImporter.RelTarget(const Part, Id: string): string;
var
  r: TRelMap;
  i: Integer;
begin
  Result := '';
  r := Rels(Part);
  i := r.Ids.IndexOf(Id);
  if i >= 0 then Result := r.Targets[i];
end;

function TImporter.RelByType(const Part, Typ: string): string;
var
  r: TRelMap;
  i: Integer;
begin
  Result := '';
  r := Rels(Part);
  for i := 0 to r.Ids.Count - 1 do
    if Copy(r.Types[i], Length(r.Types[i]) - Length(Typ) + 1, MaxInt) = Typ then Exit(r.Targets[i]);
end;

function TImporter.BlobOf(const Name: string): RawByteString;
var
  i: Integer;
  ms: TMemoryStream;
begin
  Result := '';
  i := FFiles.IndexOf(Name);
  if i < 0 then Exit;
  ms := TMemoryStream(FFiles.Objects[i]);
  SetLength(Result, ms.Size);
  if ms.Size > 0 then Move(ms.Memory^, Result[1], ms.Size);
end;

{ ------------------------------------------------------------------------------------------------ colours }
procedure ReadHex(const S: string; out C: Cardinal);
begin
  C := Cardinal(StrToInt64Def('$' + S, 0)) and $FFFFFF;
end;

procedure TImporter.ReadTheme(const Name: string);
const
  Names: array[0..11] of string = ('dk1', 'lt1', 'dk2', 'lt2', 'accent1', 'accent2', 'accent3', 'accent4', 'accent5', 'accent6', 'hlink', 'folHlink');
var
  d: TXMLDocument;
  cs, c, v, fs: TDOMNode;
  i: Integer;
begin
  d := Doc(Name);
  if d = nil then Exit;
  cs := El(El(El(d.DocumentElement, 'a:themeElements'), 'a:clrScheme'), 'a:dk1');
  cs := El(El(d.DocumentElement, 'a:themeElements'), 'a:clrScheme');
  for i := 0 to 11 do
  begin
    c := El(cs, 'a:' + Names[i]);
    if c = nil then Continue;
    v := c.FirstChild;
    while (v <> nil) and (v.NodeType <> ELEMENT_NODE) do v := v.NextSibling;
    if v = nil then Continue;
    if v.NodeName = 'a:srgbClr' then ReadHex(At(v, 'val'), FThemeRGB[i])
    else if v.NodeName = 'a:sysClr' then ReadHex(At(v, 'lastClr'), FThemeRGB[i]);
  end;
  fs := El(El(d.DocumentElement, 'a:themeElements'), 'a:fontScheme');
  FMajor := At(El(El(fs, 'a:majorFont'), 'a:latin'), 'typeface');
  FMinor := At(El(El(fs, 'a:minorFont'), 'a:latin'), 'typeface');
end;

procedure TImporter.ReadClrMap(Master: TDOMNode);
var
  m: TDOMNode;
  i: Integer;
begin
  FClrMap.Clear;
  m := El(Master, 'p:clrMap');
  if m = nil then Exit;
  for i := 0 to m.Attributes.Length - 1 do
    FClrMap.Values[UTF8Encode(m.Attributes[i].NodeName)] := UTF8Encode(m.Attributes[i].NodeValue);
end;

function TImporter.SchemeToRGB(const Name: string; out RGB: Cardinal; out Slot: Integer): Boolean;
var
  n: string;
  k: Integer;
begin
  n := Name;
  if FClrMap.Values[n] <> '' then n := FClrMap.Values[n];
  Result := True;
  Slot := -1;
  RGB := 0;
  if n = 'dk1' then begin RGB := FThemeRGB[0]; Slot := 0; end
  else if n = 'lt1' then begin RGB := FThemeRGB[1]; Slot := 1; end
  else if n = 'dk2' then RGB := FThemeRGB[2]
  else if n = 'lt2' then RGB := FThemeRGB[3]
  else if n = 'tx1' then begin RGB := FThemeRGB[0]; Slot := 0; end
  else if n = 'bg1' then begin RGB := FThemeRGB[1]; Slot := 1; end
  else if n = 'tx2' then RGB := FThemeRGB[2]
  else if n = 'bg2' then RGB := FThemeRGB[3]
  else if n = 'hlink' then RGB := FThemeRGB[10]
  else if n = 'folHlink' then RGB := FThemeRGB[11]
  else if Copy(n, 1, 6) = 'accent' then
  begin
    k := StrToIntDef(Copy(n, 7, 1), 1);
    RGB := FThemeRGB[3 + k];
    Slot := 1 + k;
  end
  else Result := False;
end;

procedure Hsl(C: Cardinal; out H, S, L: Double);
var
  r, g, b, mx, mn, d: Double;
begin
  r := ((C shr 16) and $FF) / 255; g := ((C shr 8) and $FF) / 255; b := (C and $FF) / 255;
  mx := Max(r, Max(g, b)); mn := Min(r, Min(g, b));
  L := (mx + mn) / 2;
  d := mx - mn;
  if d = 0 then begin H := 0; S := 0; Exit; end;
  if L > 0.5 then S := d / (2 - mx - mn) else S := d / (mx + mn);
  if mx = r then H := (g - b) / d + IfThen(g < b, 6, 0)
  else if mx = g then H := (b - r) / d + 2
  else H := (r - g) / d + 4;
  H := H / 6;
end;

function FromHsl(H, S, L: Double): Cardinal;
  function Hue(p, q, t: Double): Double;
  begin
    if t < 0 then t := t + 1;
    if t > 1 then t := t - 1;
    if t < 1 / 6 then Exit(p + (q - p) * 6 * t);
    if t < 1 / 2 then Exit(q);
    if t < 2 / 3 then Exit(p + (q - p) * (2 / 3 - t) * 6);
    Result := p;
  end;
var
  p, q, r, g, b: Double;
begin
  if S = 0 then begin r := L; g := L; b := L; end
  else
  begin
    if L < 0.5 then q := L * (1 + S) else q := L + S - L * S;
    p := 2 * L - q;
    r := Hue(p, q, H + 1 / 3); g := Hue(p, q, H); b := Hue(p, q, H - 1 / 3);
  end;
  Result := (Cardinal(Round(Min(1, Max(0, r)) * 255)) shl 16) or (Cardinal(Round(Min(1, Max(0, g)) * 255)) shl 8) or Cardinal(Round(Min(1, Max(0, b)) * 255));
end;

{ the colour in Parent (a:solidFill, a:ln ... holds one colour element) }
function TImporter.ReadColor(Parent: TDOMNode): TCol;
var
  v, m: TDOMNode;
  h, s, l, mod_, off: Double;
  mods: Boolean;
  sl: Integer;
begin
  Result.Has := False;
  Result.RGB := 0;
  Result.Slot := -1;
  v := El(Parent, 'a:srgbClr');
  if v <> nil then begin ReadHex(At(v, 'val'), Result.RGB); Result.Has := True; end
  else
  begin
    v := El(Parent, 'a:schemeClr');
    if v <> nil then
    begin
      Result.Has := SchemeToRGB(At(v, 'val'), Result.RGB, Result.Slot);
      if (not Result.Has) and (At(v, 'val') = 'phClr') then Result.Has := False;
    end
    else
    begin
      v := El(Parent, 'a:sysClr');
      if v <> nil then begin ReadHex(At(v, 'lastClr'), Result.RGB); Result.Has := True; end;
    end;
  end;
  if (not Result.Has) or (v = nil) then Exit;
  mods := False;
  mod_ := 1; off := 0;
  m := v.FirstChild;
  while m <> nil do
  begin
    if m.NodeName = 'a:lumMod' then begin mod_ := AtInt(m, 'val', 100000) / 100000; mods := True; end
    else if m.NodeName = 'a:lumOff' then begin off := AtInt(m, 'val', 0) / 100000; mods := True; end;
    m := m.NextSibling;
  end;
  if mods then
  begin
    Hsl(Result.RGB, h, s, l);
    Result.RGB := FromHsl(h, s, Min(1, Max(0, l * mod_ + off)));
    Result.Slot := -1;
  end;
  sl := Result.Slot;
  Result.Slot := sl;
end;

{ a:gradFill: the stops, the angle of a linear one, a path one is drawn from the middle out }
procedure TImporter.ReadGrad(Node: TDOMNode; out G: TGradient);
var
  lst, gs: TDOMNode;
  c: TCol;
begin
  G := NoGradient;
  if Node = nil then Exit;
  lst := El(Node, 'a:gsLst');
  if lst <> nil then
  begin
    gs := lst.FirstChild;
    while gs <> nil do
    begin
      if gs.NodeName = 'a:gs' then
      begin
        c := ReadColor(gs);
        if c.Has then GradientAddStop(G, Round(AtInt(gs, 'pos', 0)), c.RGB, c.Slot);
      end;
      gs := gs.NextSibling;
    end;
  end;
  if El(Node, 'a:path') <> nil then G.Radial := True
  else G.Angle := (Round(AtInt(El(Node, 'a:lin'), 'ang', 0) / 60000) + 360) mod 360;
end;

function TImporter.ReadBg(Root: TDOMNode; const Part: string): TBg;
var
  bg, pr, gf, bf, blip: TDOMNode;
  c: TCol;
  data: RawByteString;
begin
  Result.Has := False;
  Result.RGB := 0;
  Result.Slot := -1;
  Result.Grad := NoGradient;
  Result.Image := '';
  Result.Mime := '';
  bg := El(El(Root, 'p:cSld'), 'p:bg');
  if bg = nil then Exit;
  pr := El(bg, 'p:bgPr');
  if pr = nil then
  begin
    c := ReadColor(El(bg, 'p:bgRef'));
    if c.Has then begin Result.Has := True; Result.RGB := c.RGB; Result.Slot := c.Slot; end;
    Exit;
  end;
  c := ReadColor(El(pr, 'a:solidFill'));
  if c.Has then begin Result.Has := True; Result.RGB := c.RGB; Result.Slot := c.Slot; Exit; end;
  gf := El(pr, 'a:gradFill');
  if gf <> nil then
  begin
    ReadGrad(gf, Result.Grad);
    if Result.Grad.Count > 0 then
    begin
      Result.Has := True;
      Result.RGB := Result.Grad.Stops[0].Color;
      if not Result.Grad.Active then Result.Slot := Result.Grad.Stops[0].Slot;
      Exit;
    end;
  end;
  bf := El(pr, 'a:blipFill');
  if bf <> nil then
  begin
    blip := El(bf, 'a:blip');
    data := BlobOf(RelTarget(Part, At(blip, 'r:embed')));
    if not NormalizeImage(data, Result.Mime) then Result.Mime := '';
    if Result.Mime <> '' then
    begin
      Result.Has := True;
      Result.Image := data;
      Result.RGB := $FFFFFF;
      Exit;
    end;
  end;
  Warn('A background that is a pattern or a picture of a kind not known here was read as the theme background.');
end;

{ ------------------------------------------------------------------------------------------------ text properties }
function InitLvl: TLvl;
begin
  Result := Default(TLvl);
  Result.b := -1; Result.i := -1; Result.u := -1; Result.strike := -1;
  Result.base := NoVal;
  Result.marL := NoVal; Result.ind := NoVal;
  Result.spcBef := NoVal; Result.spcAft := NoVal;
end;

procedure TImporter.ReadRPr(N: TDOMNode; var L: TLvl; Override: Boolean);
var
  c: TCol;
  t: string;
  sf, lt: TDOMNode;
  procedure Flag(const A: string; var F: Integer; const OnVal: string);
  begin
    if HasAt(N, A) and (Override or (F < 0)) then
      if (At(N, A) = '1') or (At(N, A) = 'true') or (At(N, A) = OnVal) then F := 1
      else if (At(N, A) = '0') or (At(N, A) = 'false') or (At(N, A) = 'none') or (At(N, A) = 'noStrike') then F := 0
      else F := 1;
  end;
begin
  if N = nil then Exit;
  if HasAt(N, 'sz') and (Override or (L.sz = 0)) then L.sz := Max(2, StrToIntDef(At(N, 'sz'), 1800) div 50);
  Flag('b', L.b, '1');
  Flag('i', L.i, '1');
  Flag('u', L.u, 'sng');
  Flag('strike', L.strike, 'sngStrike');
  if HasAt(N, 'baseline') and (Override or (L.base = NoVal)) then L.base := StrToIntDef(At(N, 'baseline'), 0);
  sf := El(N, 'a:solidFill');
  if sf <> nil then
  begin
    c := ReadColor(sf);
    if c.Has and (Override or not L.col.Has) then L.col := c;
  end;
  lt := El(N, 'a:latin');
  if lt <> nil then
  begin
    t := At(lt, 'typeface');
    if t = '+mj-lt' then t := FMajor else if t = '+mn-lt' then t := FMinor;
    if (t <> '') and (Override or (L.font = '')) then L.font := t;
  end;
end;

procedure TImporter.ReadPPr(N: TDOMNode; var L: TLvl; Override: Boolean);
var
  k, c: TDOMNode;
  v: Integer;
begin
  if N = nil then Exit;
  if HasAt(N, 'marL') and (Override or (L.marL = NoVal)) then L.marL := AtInt(N, 'marL', 0);
  if HasAt(N, 'indent') and (Override or (L.ind = NoVal)) then L.ind := AtInt(N, 'indent', 0);
  if HasAt(N, 'algn') and (Override or (L.algn = '')) then L.algn := At(N, 'algn');
  k := El(N, 'a:lnSpc');
  if (k <> nil) and (Override or (L.lnPct = 0)) and (El(k, 'a:spcPct') <> nil) then L.lnPct := Round(AtInt(El(k, 'a:spcPct'), 'val', 100000) / 1000);
  k := El(N, 'a:spcBef');
  if (k <> nil) and (Override or (L.spcBef = NoVal)) then
  begin
    if El(k, 'a:spcPts') <> nil then L.spcBef := AtInt(El(k, 'a:spcPts'), 'val', 0) div 5
    else if El(k, 'a:spcPct') <> nil then L.spcBef := Round(AtInt(El(k, 'a:spcPct'), 'val', 0) / 100000 * 20 * 20);
  end;
  k := El(N, 'a:spcAft');
  if (k <> nil) and (Override or (L.spcAft = NoVal)) then
  begin
    if El(k, 'a:spcPts') <> nil then L.spcAft := AtInt(El(k, 'a:spcPts'), 'val', 0) div 5
    else if El(k, 'a:spcPct') <> nil then L.spcAft := Round(AtInt(El(k, 'a:spcPct'), 'val', 0) / 100000 * 20 * 20);
  end;
  if Override or (L.bu = 0) then
  begin
    c := El(N, 'a:buNone');
    if c <> nil then L.bu := 1;
    c := El(N, 'a:buChar');
    if c <> nil then
    begin
      L.bu := 2;
      if Length(At(c, 'char')) > 0 then L.buChar := UTF8Decode(At(c, 'char'))[1];
    end;
    c := El(N, 'a:buAutoNum');
    if c <> nil then
    begin
      L.bu := 3;
      L.buType := At(c, 'type');
      v := StrToIntDef(At(c, 'startAt'), 1);
      L.buStart := v;
    end;
  end;
  ReadRPr(El(N, 'a:defRPr'), L, Override);
end;

{ the level N of one a:lstStyle-like node: later nodes of the chain only fill what is not said yet }
procedure TImporter.ReadLevel(Lst: TDOMNode; Level: Integer; var L: TLvl);
begin
  if Lst = nil then Exit;
  ReadPPr(El(Lst, 'a:lvl' + IntToStr(Level + 1) + 'pPr'), L, False);
end;

function TImporter.MakeChain(const Items: array of TDOMNode): TNodes;
var
  i, n: Integer;
begin
  SetLength(Result, 0);
  n := 0;
  for i := 0 to High(Items) do
    if Items[i] <> nil then
    begin
      SetLength(Result, n + 1);
      Result[n] := Items[i];
      Inc(n);
    end;
end;

function TImporter.PhNode(Root: TDOMNode; const PhType: string; const Idx: string; Exact: Boolean): TDOMNode;
var
  tree, sp, ph: TDOMNode;
  t, ix: string;
begin
  Result := nil;
  tree := El(El(Root, 'p:cSld'), 'p:spTree');
  if tree = nil then Exit;
  { first by idx and type, then by type alone (the title types match each other, the body types too) }
  sp := tree.FirstChild;
  while sp <> nil do
  begin
    ph := El(El(El(sp, 'p:nvSpPr'), 'p:nvPr'), 'p:ph');
    if ph <> nil then
    begin
      t := At(ph, 'type');
      ix := At(ph, 'idx');
      if t = 'ctrTitle' then t := 'title';
      if (Idx <> '') and (ix = Idx) and ((t = PhType) or Exact) then Exit(sp);
    end;
    sp := sp.NextSibling;
  end;
  if Exact then Exit;
  sp := tree.FirstChild;
  while sp <> nil do
  begin
    ph := El(El(El(sp, 'p:nvSpPr'), 'p:nvPr'), 'p:ph');
    if ph <> nil then
    begin
      t := At(ph, 'type');
      if t = 'ctrTitle' then t := 'title';
      if t = PhType then Exit(sp);
    end;
    sp := sp.NextSibling;
  end;
end;

function TImporter.StyleFor(const PhType: string; Level: Integer): string;
begin
  if PhType = 'title' then Result := 'Title'
  else if PhType = 'subTitle' then Result := 'Subtitle'
  else if (PhType = 'ftr') or (PhType = 'dt') or (PhType = 'sldNum') then Result := 'Footer'
  else if (PhType = 'body') or (PhType = '') then Result := 'Body ' + IntToStr(Min(Level + 1, 5))
  else Result := 'Normal';
end;

function ListFmtOf(const T: string): TListFormat;
begin
  if T = 'arabicParenR' then Result := lfDecimalParen
  else if T = 'alphaLcPeriod' then Result := lfLowerAlpha
  else if T = 'alphaLcParenR' then Result := lfLowerAlphaParen
  else if T = 'alphaUcPeriod' then Result := lfUpperAlpha
  else if T = 'romanUcPeriod' then Result := lfUpperRoman
  else if T = 'romanLcPeriod' then Result := lfLowerRoman
  else Result := lfDecimal;
end;

{ the paragraphs of a p:txBody; Chain is lstStyle of the shape, then of the layout, the master's place, the master's text style, the defaults }
function TImporter.TextParas(TxBody: TDOMNode; const Chain: TNodes; const PhType: string; IsPh: Boolean): TParaArray;
var
  p, r, c, hl: TDOMNode;
  lvl: Integer;
  L, RL: TLvl;
  n, k: Integer;
  para: TPara;
  run: TRun;
  txt: UnicodeString;
  ps: TParaProps;
  props: TCharProps;
  t: string;
  procedure Flush;
  begin
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := para;
    para.Runs := nil;
  end;
  procedure AddRun(const S: UnicodeString; Fld: TFieldKind);
  begin
    if (S = '') and (Fld = fkNone) then Exit;
    run := Default(TRun);
    run.Text := S;
    run.Fmt.Field := Fld;
    run.Fmt.Props := props;
    SetLength(para.Runs, Length(para.Runs) + 1);
    para.Runs[High(para.Runs)] := run;
  end;
  procedure SetProps(const R: TLvl);
  begin
    props := Default(TCharProps);
    props.Has := [cfName, cfSize, cfBold, cfItalic, cfUnderline, cfStrike];
    props.FontName := IfThen(R.font <> '', R.font, FMinor);
    props.SizeHalfPt := IfThen(R.sz > 0, R.sz, 36);
    props.Flags := [];
    if R.b = 1 then Include(props.Flags, ffBold);
    if R.i = 1 then Include(props.Flags, ffItalic);
    if R.u = 1 then Include(props.Flags, ffUnderline);
    if R.strike = 1 then Include(props.Flags, ffStrike);
    if (R.base <> NoVal) and (R.base <> 0) then
    begin
      Include(props.Has, cfSuper);
      Include(props.Has, cfSub);
      if R.base > 0 then Include(props.Flags, ffSuper) else Include(props.Flags, ffSub);
    end;
    if R.col.Has then
    begin
      Include(props.Has, cfColor);
      props.Color := R.col.RGB;
      props.ColorSlot := IfThen(R.col.Slot >= 0, R.col.Slot + 1, 0);
    end;
  end;
begin
  Result := nil;
  if TxBody = nil then Exit;
  p := TxBody.FirstChild;
  while p <> nil do
  begin
    if p.NodeName = 'a:p' then
    begin
      para := Default(TPara);
      lvl := Min(8, Max(0, StrToIntDef(At(El(p, 'a:pPr'), 'lvl'), 0)));
      L := InitLvl;
      ReadPPr(El(p, 'a:pPr'), L, True);
      for k := 0 to High(Chain) do ReadLevel(Chain[k], lvl, L);
      para.StyleName := StyleFor(PhType, lvl);
      ps := Default(TParaProps);
      ps.Has := [pfAlign, pfList];
      if L.algn = 'ctr' then ps.V.Align := pgCenter
      else if L.algn = 'r' then ps.V.Align := pgRight
      else if L.algn = 'just' then ps.V.Align := pgJustify
      else ps.V.Align := pgLeft;
      if L.lnPct > 0 then begin Include(ps.Has, pfLine); ps.V.LinePercent := Max(50, Round(L.lnPct * 1.16)); end;
      if L.spcBef <> NoVal then begin Include(ps.Has, pfBefore); ps.V.SpaceBefore := Max(0, L.spcBef); end;
      if L.spcAft <> NoVal then begin Include(ps.Has, pfAfter); ps.V.SpaceAfter := Max(0, L.spcAft); end;
      case L.bu of
        2: begin ps.V.ListKind := lkBullet; ps.V.ListLevel := lvl; ps.V.ListBullet := L.buChar; end;
        3:
          begin
            ps.V.ListKind := lkNumber;
            ps.V.ListLevel := lvl;
            ps.V.ListFormat := ListFmtOf(L.buType);
            if L.buStart > 1 then begin Include(ps.Has, pfListStart); ps.V.ListStart := L.buStart; end;
          end;
      else
        begin
          ps.V.ListKind := lkNone;
          if (L.marL <> NoVal) and (L.marL > 0) then begin Include(ps.Has, pfLeft); ps.V.LeftIndent := Round(L.marL / 635); end;
        end;
      end;
      para.Direct := ps;
      r := p.FirstChild;
      n := 0;
      while r <> nil do
      begin
        if (r.NodeName = 'a:r') or (r.NodeName = 'a:fld') or (r.NodeName = 'a:br') then
        begin
          RL := L;
          ReadRPr(El(r, 'a:rPr'), RL, True);
          SetProps(RL);
          if r.NodeName = 'a:br' then
          begin
            Flush;
            para.StyleName := StyleFor(PhType, lvl);
            para.Direct := ps;
          end
          else
          begin
            txt := '';
            c := El(r, 'a:t');
            if c <> nil then txt := c.TextContent;
            if r.NodeName = 'a:fld' then
            begin
              t := At(r, 'type');
              if t = 'slidenum' then AddRun(UnicodeString(FieldChar), fkPage)
              else if Copy(t, 1, 8) = 'datetime' then AddRun(UnicodeString(FieldChar), fkDate)
              else AddRun(txt, fkNone);
            end
            else AddRun(txt, fkNone);
            { a link on the words: the address is the target of the relationship }
            if (r.NodeName = 'a:r') and (Length(para.Runs) > 0) then
            begin
              hl := El(El(r, 'a:rPr'), 'a:hlinkClick');
              if (hl <> nil) and HasAt(hl, 'r:id') then
              begin
                k := Rels(FCurPart).Ids.IndexOf(At(hl, 'r:id'));
                if (k >= 0) and (FSlideParts <> nil) and (Rels(FCurPart).Targets[k] <> '') and (FSlideParts.IndexOf(Rels(FCurPart).Targets[k]) >= 0) then
                begin
                  para.Runs[High(para.Runs)].Fmt.Link := '#' + IntToStr(FSlideParts.IndexOf(Rels(FCurPart).Targets[k]) + 1);
                  para.Runs[High(para.Runs)].Fmt.Style := 'Hyperlink';
                end
                else if (k >= 0) and (Rels(FCurPart).Raw[k] <> '') and (Rels(FCurPart).Targets[k] = '') then
                begin
                  para.Runs[High(para.Runs)].Fmt.Link := Rels(FCurPart).Raw[k];
                  para.Runs[High(para.Runs)].Fmt.Style := 'Hyperlink';
                end;
              end;
            end;
          end;
        end;
        r := r.NextSibling;
      end;
      Flush;
    end;
    p := p.NextSibling;
  end;
  if Length(Result) = 0 then
  begin
    SetLength(Result, 1);
    Result[0] := Default(TPara);
    Result[0].StyleName := StyleFor(PhType, 0);
  end;
end;

{ ------------------------------------------------------------------------------------------------ shapes }
function EmuTo100(V: Int64): Integer;
begin
  Result := Round(V / 360);
end;

function TImporter.GeomOf(Sp, LayoutPh, MasterPh: TDOMNode; Dx, Dy: Int64; out R: TRect100): Boolean;
var
  x, off, ext: TDOMNode;
  cands: array[0..2] of TDOMNode;
  i: Integer;
begin
  Result := False;
  cands[0] := Sp; cands[1] := LayoutPh; cands[2] := MasterPh;
  for i := 0 to 2 do
  begin
    if cands[i] = nil then Continue;
    x := El(El(cands[i], 'p:spPr'), 'a:xfrm');
    if x = nil then x := El(cands[i], 'p:xfrm');
    off := El(x, 'a:off');
    ext := El(x, 'a:ext');
    if (off <> nil) and (ext <> nil) then
    begin
      R.X := EmuTo100(AtInt(off, 'x', 0) + Dx);
      R.Y := EmuTo100(AtInt(off, 'y', 0) + Dy);
      R.W := EmuTo100(AtInt(ext, 'cx', 0));
      R.H := EmuTo100(AtInt(ext, 'cy', 0));
      Exit(True);
    end;
  end;
end;

function CountKind(const A: array of string; const Kind: string): Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to High(A) do if A[i] = Kind then Inc(Result);
end;

function KindOfPh(const T: string): string;
begin
  if (T = 'title') or (T = 'ctrTitle') then Result := 'title'
  else if T = 'subTitle' then Result := 'subtitle'
  else if T = 'ftr' then Result := 'footer'
  else if T = 'sldNum' then Result := 'number'
  else if T = 'dt' then Result := 'date'
  else Result := 'body';
end;

procedure TImporter.ReadTable(Frame, Tbl: TDOMNode; S: TSlide; Decor: TList; Dx, Dy: Int64);
var
  t, cell: TSlideObject;
  xf, off, ext, g, tr, tc, tx, pr, ln, sf: TDOMNode;
  r: TRect100;
  nr, nc, i: Integer;
  header: Boolean;
  c: TCol;
  paras: TParaArray;
  props: TCharProps;
  p: Integer;
begin
  xf := El(Frame, 'p:xfrm');
  off := El(xf, 'a:off');
  ext := El(xf, 'a:ext');
  if (off = nil) or (ext = nil) then Exit;
  r := Rect100(EmuTo100(AtInt(off, 'x', 0) + Dx), EmuTo100(AtInt(off, 'y', 0) + Dy), EmuTo100(AtInt(ext, 'cx', 0)), EmuTo100(AtInt(ext, 'cy', 0)));
  t := TSlideObject.Create(okTable);
  t.HasGeom := True;
  t.Geom := r;
  nc := 0;
  g := El(Tbl, 'a:tblGrid');
  if g <> nil then g := g.FirstChild;
  while g <> nil do
  begin
    if g.NodeName = 'a:gridCol' then
    begin
      SetLength(t.ColW, nc + 1);
      t.ColW[nc] := Max(100, EmuTo100(AtInt(g, 'w', 914400)));
      Inc(nc);
    end;
    g := g.NextSibling;
  end;
  header := At(El(Tbl, 'a:tblPr'), 'firstRow') = '1';
  nr := 0;
  tr := Tbl.FirstChild;
  while tr <> nil do
  begin
    if tr.NodeName = 'a:tr' then
    begin
      SetLength(t.RowMin, nr + 1);
      t.RowMin[nr] := Max(500, EmuTo100(AtInt(tr, 'h', 370840)));
      i := 0;
      tc := tr.FirstChild;
      while tc <> nil do
      begin
        if (tc.NodeName = 'a:tc') and (i < nc) then
        begin
          cell := TSlideObject.Create(okText);
          cell.Owner := t;
          cell.HasGeom := True;
          cell.Anchor := vaTop;
          cell.Inset := 91;
          FDeck.PrepareFrame(cell, FCurMaster);
          cell.ColSpan := Max(1, AtInt(tc, 'gridSpan', 1));
          cell.RowSpan := Max(1, AtInt(tc, 'rowSpan', 1));
          cell.Covered := (At(tc, 'hMerge') = '1') or (At(tc, 'vMerge') = '1');
          tx := El(tc, 'a:txBody');
          paras := TextParas(tx, MakeChain([El(tx, 'a:lstStyle'), FPresDefault]), 'other', False);
          for p := 0 to High(paras) do paras[p].StyleName := 'Normal';
          cell.Text.ReplaceAll(paras);
          cell.Text.ClearUndo;
          pr := El(tc, 'a:tcPr');
          if HasAt(pr, 'marL') then cell.Inset := Max(0, EmuTo100(AtInt(pr, 'marL', 91440)));
          if At(pr, 'anchor') = 'ctr' then cell.Anchor := vaMiddle else if At(pr, 'anchor') = 'b' then cell.Anchor := vaBottom;
          sf := El(pr, 'a:solidFill');
          if sf <> nil then
          begin
            c := ReadColor(sf);
            if c.Has then begin cell.HasFill := True; cell.FillColor := c.RGB; cell.FillSlot := c.Slot; end;
          end
          else if (nr = 0) and header and (El(pr, 'a:noFill') = nil) then
          begin
            { the table style's header: the first accent, white bold text }
            cell.HasFill := True;
            cell.FillColor := FThemeRGB[4];
            cell.FillSlot := 2;
            props := PropsThemeColor(1, FThemeRGB[1]);
            cell.Text.ApplyChar(DocPos(0, 0), cell.Text.DocEnd, props, []);
            cell.Text.ApplyChar(DocPos(0, 0), cell.Text.DocEnd, PropsFlag(ffBold, True), []);
          end;
          ln := El(pr, 'a:lnL');
          if ln = nil then ln := El(pr, 'a:lnT');
          if (ln <> nil) and (El(ln, 'a:solidFill') <> nil) then
          begin
            c := ReadColor(El(ln, 'a:solidFill'));
            if c.Has then
            begin
              cell.HasLine := True; cell.LineColor := c.RGB; cell.LineSlot := c.Slot;
              cell.LineWidth := Max(10, EmuTo100(AtInt(ln, 'w', 12700)));
            end;
          end
          else if ln = nil then
          begin
            cell.HasLine := True; cell.LineColor := $808080; cell.LineSlot := -1; cell.LineWidth := 25;
          end;
          t.Cells.Add(cell);
          Inc(i);
        end;
        tc := tc.NextSibling;
      end;
      while i < nc do
      begin
        cell := TSlideObject.Create(okText);
        cell.Owner := t;
        cell.HasGeom := True;
        FDeck.PrepareFrame(cell, FCurMaster);
        t.Cells.Add(cell);
        Inc(i);
      end;
      Inc(nr);
    end;
    tr := tr.NextSibling;
  end;
  if (nr = 0) or (nc = 0) then begin t.Free; Exit; end;
  t.Rows := nr;
  t.Cols := nc;
  { spans that run off the grid are cut back }
  for i := 0 to t.Cells.Count - 1 do
    with TSlideObject(t.Cells[i]) do
    begin
      ColSpan := Min(ColSpan, nc - i mod nc);
      RowSpan := Min(RowSpan, nr - i div nc);
    end;
  Warn('The look of a table style is approximated.');
  if S <> nil then S.Objects.Add(t) else Decor.Add(t);
end;

procedure TImporter.ReadShapes(Tree: TDOMNode; S: TSlide; M: TMaster; Decor: TList; Dx, Dy: Int64; const Part: string);
var
  n, ph, tx, bp, sppr, fillN, gradN, lnN, crop, blip, off, ext, choff, chext, grp, tbl: TDOMNode;
  o: TSlideObject;
  r: TRect100;
  phType, phIdx, rid, target, mime, prst, anc: string;
  lp, mp: TDOMNode;
  pt: string;
  chainN: TNodes;
  c: TCol;
  gr: TGradient;
  kindOk: Boolean;
  kind0: string;
  isPh, hasText, fill: Boolean;
  tn: TDOMNode;
  pk: TObjKind;
  gcount, gk: Integer;
  ch: TDOMNode;
  sx, sy: Double;
  gx, gy: Int64;
  data: RawByteString;
  paras: TParaArray;
  lstOwn: TDOMNode;
  txtStyle: TDOMNode;
  inset: Int64;
  prevNode: TDOMNode;
  prevCount: Integer;
begin
  FCurPart := Part;
  prevNode := nil;
  prevCount := 0;
  if S <> nil then prevCount := S.Objects.Count;
  FCurMaster := M;
  n := Tree.FirstChild;
  while n <> nil do
  begin
    if (S <> nil) and (prevNode <> nil) and (prevNode.NodeName <> 'p:grpSp') and (S.Objects.Count > prevCount) then
      MapShape(prevNode, TSlideObject(S.Objects[S.Objects.Count - 1]));
    prevNode := n;
    if S <> nil then prevCount := S.Objects.Count;
    if n.NodeName = 'p:grpSp' then
    begin
      grp := El(El(n, 'p:grpSpPr'), 'a:xfrm');
      off := El(grp, 'a:off'); ext := El(grp, 'a:ext'); choff := El(grp, 'a:chOff'); chext := El(grp, 'a:chExt');
      gx := Dx; gy := Dy;
      if (off <> nil) and (choff <> nil) then
      begin
        gx := Dx + AtInt(off, 'x', 0) - AtInt(choff, 'x', 0);
        gy := Dy + AtInt(off, 'y', 0) - AtInt(choff, 'y', 0);
        sx := 1; sy := 1;
        if (chext <> nil) and (AtInt(chext, 'cx', 0) > 0) then sx := AtInt(ext, 'cx', 1) / AtInt(chext, 'cx', 1);
        if (chext <> nil) and (AtInt(chext, 'cy', 0) > 0) then sy := AtInt(ext, 'cy', 1) / AtInt(chext, 'cy', 1);
        if (Abs(sx - 1) > 0.01) or (Abs(sy - 1) > 0.01) then Warn('A group that is scaled is read without the scaling.');
      end;
      gcount := 0;
      if S <> nil then gcount := S.Objects.Count;
      ReadShapes(n, S, M, Decor, gx, gy, Part);
      { what the group held is grouped (a group inside a group is made one with it) }
      if (S <> nil) and (S.Objects.Count - gcount > 1) then
      begin
        Inc(FGroupSeq);
        for gk := gcount to S.Objects.Count - 1 do GroupAppend(TSlideObject(S.Objects[gk]), FGroupSeq);
        { an animation may be about the group: its first object stands for it }
        if (FShapeIds <> nil) and (At(El(El(n, 'p:nvGrpSpPr'), 'p:cNvPr'), 'id') <> '') then
        begin
          FShapeIds.AddObject(At(El(El(n, 'p:nvGrpSpPr'), 'p:cNvPr'), 'id'), TSlideObject(S.Objects[gcount]));
          FShapeGrp.Values[At(El(El(n, 'p:nvGrpSpPr'), 'p:cNvPr'), 'id')] := IntToStr(FGroupSeq);
        end;
      end;
    end
    else if n.NodeName = 'p:graphicFrame' then
    begin
      tbl := El(El(El(n, 'a:graphic'), 'a:graphicData'), 'a:tbl');
      if tbl <> nil then ReadTable(n, tbl, S, Decor, Dx, Dy)
      else Warn('Charts and diagrams are not imported.');
    end
    else if n.NodeName = 'p:cxnSp' then
    begin
      sppr := El(n, 'p:spPr');
      lnN := El(sppr, 'a:ln');
      prst := At(El(sppr, 'a:prstGeom'), 'prst');
      if ((prst = 'line') or (prst = 'straightConnector1')) and GeomOf(n, nil, nil, Dx, Dy, r) and (lnN <> nil) and (El(lnN, 'a:solidFill') <> nil) then
      begin
        if (El(lnN, 'a:tailEnd') <> nil) and (At(El(lnN, 'a:tailEnd'), 'type') <> 'none') then o := TSlideObject.Create(okArrow)
        else o := TSlideObject.Create(okLine);
        c := ReadColor(El(lnN, 'a:solidFill'));
        o.HasGeom := True; o.Geom := r;
        o.HasFill := False;
        o.HasLine := True; o.LineColor := c.RGB; o.LineSlot := c.Slot;
        o.LineWidth := Max(10, EmuTo100(AtInt(lnN, 'w', 12700)));
        o.LineDash := DashOf(lnN);
        o.FlipH := At(El(sppr, 'a:xfrm'), 'flipH') = '1';
        o.FlipV := At(El(sppr, 'a:xfrm'), 'flipV') = '1';
        if S <> nil then S.Objects.Add(o) else Decor.Add(o);
      end
      else Warn('Connectors other than straight lines are not imported.');
    end
    else if (n.NodeName = 'p:pic') and ((El(El(El(n, 'p:nvPicPr'), 'p:nvPr'), 'a:videoFile') <> nil) or (El(El(El(n, 'p:nvPicPr'), 'p:nvPr'), 'a:audioFile') <> nil)) then
    begin
      { a movie or sound: the file behind the poster picture }
      ph := El(El(n, 'p:nvPicPr'), 'p:nvPr');
      rid := At(El(El(El(ph, 'p:extLst'), 'p:ext'), 'p14:media'), 'r:embed');
      target := '';
      if rid <> '' then target := RelTarget(Part, rid);
      if target = '' then
      begin
        blip := El(ph, 'a:videoFile');
        if blip = nil then blip := El(ph, 'a:audioFile');
        target := RelTarget(Part, At(blip, 'r:link'));
      end;
      data := BlobOf(target);
      mime := MediaMimeOfFile(target);
      if (data <> '') and (mime <> '') and GeomOf(n, nil, nil, Dx, Dy, r) then
      begin
        o := TSlideObject.Create(okMedia);
        o.HasGeom := True; o.Geom := r; o.ImageData := data; o.ImageMime := mime;
        o.Alt := At(El(El(n, 'p:nvPicPr'), 'p:cNvPr'), 'name');
        { a trim of the file: PowerPoint's p14:trim (milliseconds) in the media extension }
        tn := El(El(El(El(El(n, 'p:nvPicPr'), 'p:nvPr'), 'p:extLst'), 'p:ext'), 'p14:media');
        tn := El(tn, 'p14:trim');
        if tn <> nil then
        begin
          o.MediaStart := Max(0, AtInt(tn, 'st', 0));
          o.MediaEnd := Max(0, AtInt(tn, 'end', 0));
        end;
        if S <> nil then S.Objects.Add(o) else Decor.Add(o);
      end
      else Warn('A video or sound that is not stored in the file (or of a kind not known here) was left out.');
    end
    else if n.NodeName = 'p:pic' then
    begin
      blip := El(El(n, 'p:blipFill'), 'a:blip');
      rid := At(blip, 'r:embed');
      target := RelTarget(Part, rid);
      data := BlobOf(target);
      kind0 := ImageKindOf(data);
      kindOk := NormalizeImage(data, mime);
      if kindOk and (kind0 <> 'png') and (kind0 <> 'jpeg') then
        Warn('Pictures of another kind (GIF, BMP, TIFF, SVG, EMF, WMF) were turned into PNG.')
      else if (not kindOk) and (Length(data) > 8) then
        Warn('A picture that cannot be converted here (' + IfThen(kind0 = '', 'unknown kind', kind0) + ') was left out.');
      if kindOk and GeomOf(n, nil, nil, Dx, Dy, r) then
      begin
        if S <> nil then o := FDeck.AddPicture(S, data, r, At(El(El(n, 'p:nvPicPr'), 'p:cNvPr'), 'descr'))
        else
        begin
          o := TSlideObject.Create(okPicture);
          o.HasGeom := True; o.Geom := r; o.ImageData := data;
          o.ImageMime := mime;
          Decor.Add(o);
        end;
        o.ImageMime := mime;
        crop := El(El(n, 'p:blipFill'), 'a:srcRect');
        if crop <> nil then
        begin
          o.CropL := Max(0, Min(90000, AtInt(crop, 'l', 0)));
          o.CropT := Max(0, Min(90000, AtInt(crop, 't', 0)));
          o.CropR := Max(0, Min(90000, AtInt(crop, 'r', 0)));
          o.CropB := Max(0, Min(90000, AtInt(crop, 'b', 0)));
          if (o.CropL + o.CropR >= 100000) or (o.CropT + o.CropB >= 100000) then begin o.CropL := 0; o.CropT := 0; o.CropR := 0; o.CropB := 0; end;
        end;
        o.Rotation := NormAngle(Round(AtInt(El(El(n, 'p:spPr'), 'a:xfrm'), 'rot', 0) / 60000));
      end
    end
    else if n.NodeName = 'p:sp' then
    begin
      ph := El(El(El(n, 'p:nvSpPr'), 'p:nvPr'), 'p:ph');
      isPh := ph <> nil;
      phType := At(ph, 'type');
      phIdx := At(ph, 'idx');
      if phType = 'ctrTitle' then phType := 'title';
      if isPh and (phType = '') then phType := 'body';
      tx := El(n, 'p:txBody');
      sppr := El(n, 'p:spPr');
      lp := nil; mp := nil;
      if isPh and (S <> nil) then
      begin
        lp := PhNode(FLayoutNode, phType, phIdx, False);
        mp := PhNode(FMasterNode, phType, phIdx, False);
      end
      else if isPh then mp := nil;
      hasText := False;
      if tx <> nil then
      begin
        ch := tx.FirstChild;
        while ch <> nil do
        begin
          if (ch.NodeName = 'a:p') and (El(ch, 'a:r') <> nil) or ((ch.NodeName = 'a:p') and (El(ch, 'a:fld') <> nil)) then hasText := True;
          ch := ch.NextSibling;
        end;
      end;
      { a master's own placeholders are not decor: the layouts hold the places }
      if isPh and (S = nil) then begin n := n.NextSibling; Continue; end;
      prst := At(El(sppr, 'a:prstGeom'), 'prst');
      fillN := El(sppr, 'a:solidFill');
      gradN := nil;
      if fillN = nil then gradN := El(sppr, 'a:gradFill');
      lnN := El(sppr, 'a:ln');
      { a place takes fill and outline from its layout and master when it has none of its own }
      if isPh and (fillN = nil) and (El(sppr, 'a:noFill') = nil) then
      begin
        fillN := El(El(lp, 'p:spPr'), 'a:solidFill');
        if (fillN = nil) and (El(El(lp, 'p:spPr'), 'a:noFill') = nil) then fillN := El(El(mp, 'p:spPr'), 'a:solidFill');
      end;
      if isPh and (lnN = nil) then
      begin
        lnN := El(El(lp, 'p:spPr'), 'a:ln');
        if lnN = nil then lnN := El(El(mp, 'p:spPr'), 'a:ln');
      end;
      fill := (fillN <> nil) or (gradN <> nil);
      if (not isPh) and (not hasText) and (not fill) and ((lnN = nil) or (El(lnN, 'a:solidFill') = nil)) then
      begin
        n := n.NextSibling;
        Continue;
      end;
      if not GeomOf(n, lp, mp, Dx, Dy, r) then
      begin
        n := n.NextSibling;
        Continue;
      end;
      if (not isPh) and (not hasText) then
      begin
        if prst = 'ellipse' then o := TSlideObject.Create(okEllipse)
        else if prst = 'roundRect' then o := TSlideObject.Create(okRoundRect)
        else if ShapeKindOfPrst(prst, pk) then o := TSlideObject.Create(pk)
        else
        begin
          o := TSlideObject.Create(okRect);
          if (prst <> '') and (prst <> 'rect') then Warn('Shapes other than rectangles, rounded rectangles, ellipses, triangles, diamonds, block arrows, stars and crosses are drawn as rectangles.');
        end;
        o.HasGeom := True; o.Geom := r;
        ReadAdj(o, El(El(El(n, 'p:spPr'), 'a:prstGeom'), 'a:avLst'));
        o.Rotation := NormAngle(Round(AtInt(El(El(n, 'p:spPr'), 'a:xfrm'), 'rot', 0) / 60000));
      end
      else
      begin
        o := TSlideObject.Create(okText);
        o.HasGeom := True; o.Geom := r;
        if not isPh then o.Rotation := NormAngle(Round(AtInt(El(El(n, 'p:spPr'), 'a:xfrm'), 'rot', 0) / 60000));
        FDeck.PrepareFrame(o, M);
        o.Inset := DefaultInset;
        bp := El(tx, 'a:bodyPr');
        if HasAt(bp, 'lIns') then o.Inset := Max(0, EmuTo100(AtInt(bp, 'lIns', 91440)));
        anc := At(bp, 'anchor');
        if anc = 'ctr' then o.Anchor := vaMiddle else if anc = 'b' then o.Anchor := vaBottom else o.Anchor := vaTop;
        o.Autofit := El(bp, 'a:normAutofit') <> nil;
        lstOwn := El(tx, 'a:lstStyle');
        if S <> nil then txtStyle := nil else txtStyle := nil;
        if isPh then
        begin
          if (phType = 'title') then txtStyle := El(El(FMasterNode, 'p:txStyles'), 'p:titleStyle')
          else if (phType = 'ftr') or (phType = 'dt') or (phType = 'sldNum') then txtStyle := El(El(FMasterNode, 'p:txStyles'), 'p:otherStyle')
          else txtStyle := El(El(FMasterNode, 'p:txStyles'), 'p:bodyStyle');
          chainN := MakeChain([lstOwn, El(El(lp, 'p:txBody'), 'a:lstStyle'), El(El(mp, 'p:txBody'), 'a:lstStyle'), txtStyle, FPresDefault]);
          o.Placeholder := KindOfPh(phType);
          o.PhIndex := 0;
          o.Name := o.Placeholder;
          if (o.Placeholder = 'body') and (StrToIntDef(phIdx, 1) > 1) then o.PhIndex := 0;
          if (lp <> nil) and (lp <> n) and (El(El(lp, 'p:txBody'), 'a:bodyPr') <> nil) then
          begin
            if not HasAt(bp, 'anchor') then
            begin
              anc := At(El(El(lp, 'p:txBody'), 'a:bodyPr'), 'anchor');
              if anc = 'ctr' then o.Anchor := vaMiddle else if anc = 'b' then o.Anchor := vaBottom;
            end;
          end;
        end
        else
          chainN := MakeChain([lstOwn, FPresDefault]);
        paras := TextParas(tx, chainN, IfThen(isPh, phType, 'other'), isPh);
        o.Text.ReplaceAll(paras);
        o.Text.ClearUndo;
      end;
      if o.Kind <> okText then begin o.HasFill := False; end;
      if fill and (gradN <> nil) then
      begin
        ReadGrad(gradN, gr);
        if gr.Count > 0 then
        begin
          o.HasFill := True;
          o.FillColor := gr.Stops[0].Color;
          o.FillSlot := gr.Stops[0].Slot;
          if gr.Active then begin o.Grad := gr; o.FillSlot := -1; end;
        end;
      end
      else if fill then
      begin
        c := ReadColor(fillN);
        if c.Has then begin o.HasFill := True; o.FillColor := c.RGB; o.FillSlot := c.Slot; end;
      end
      else if (o.Kind <> okText) and (not isPh) then begin o.HasFill := False; end;
      if (lnN <> nil) and (El(lnN, 'a:solidFill') <> nil) then
      begin
        c := ReadColor(El(lnN, 'a:solidFill'));
        if c.Has then
        begin
          o.HasLine := True; o.LineColor := c.RGB; o.LineSlot := c.Slot;
          o.LineWidth := Max(10, EmuTo100(AtInt(lnN, 'w', 12700)));
          o.LineDash := DashOf(lnN);
        end;
      end;
      if S <> nil then S.Objects.Add(o) else Decor.Add(o);
    end;
    n := n.NextSibling;
  end;
  if (S <> nil) and (prevNode <> nil) and (prevNode.NodeName <> 'p:grpSp') and (S.Objects.Count > prevCount) then
    MapShape(prevNode, TSlideObject(S.Objects[S.Objects.Count - 1]));
end;

procedure TImporter.MapShape(N: TDOMNode; O: TSlideObject);
var
  c: TDOMNode;
  id: string;
begin
  c := El(El(N, 'p:nvSpPr'), 'p:cNvPr');
  if c = nil then c := El(El(N, 'p:nvPicPr'), 'p:cNvPr');
  if c = nil then c := El(El(N, 'p:nvGraphicFramePr'), 'p:cNvPr');
  if c = nil then Exit;
  id := At(c, 'id');
  if (id <> '') and (FShapeIds <> nil) then FShapeIds.AddObject(id, O);
end;

{ the entrance effects of the main sequence (appear, fade, fly in, wipe, zoom); the rest is reported as lost }
procedure TImporter.ReadTiming(Root: TDOMNode; S: TSlide);
var
  tim, main: TDOMNode;
  order, lost, other, curTrig: Integer;
  seen: TStringList;

  procedure Walk(N: TDOMNode); forward;

  function FindMain(N: TDOMNode): TDOMNode;
  var
    c: TDOMNode;
  begin
    Result := nil;
    if N = nil then Exit;
    if (N.NodeName = 'p:cTn') and (At(N, 'nodeType') = 'mainSeq') then Exit(N);
    c := N.FirstChild;
    while (c <> nil) and (Result = nil) do
    begin
      Result := FindMain(c);
      c := c.NextSibling;
    end;
  end;

  function FindDesc(N: TDOMNode; const Name: string): TDOMNode;
  var
    c: TDOMNode;
  begin
    Result := nil;
    if N = nil then Exit;
    c := N.FirstChild;
    while (c <> nil) and (Result = nil) do
    begin
      if c.NodeName = Name then Result := c else Result := FindDesc(c, Name);
      c := c.NextSibling;
    end;
  end;

  function EffectDur(Ctn: TDOMNode): Integer;
  var
    c: TDOMNode;
    d: Integer;
  begin
    Result := 0;
    if Ctn = nil then Exit;
    c := Ctn.FirstChild;
    while c <> nil do
    begin
      if (c.NodeName = 'p:cTn') and (At(c, 'dur') <> '') and (At(c, 'dur') <> 'indefinite') then
      begin
        d := Round(AtInt(c, 'dur', 0));
        if d > Result then Result := d;
      end;
      Result := Max(Result, EffectDur(c));
      c := c.NextSibling;
    end;
  end;

  procedure Effect(Ctn: TDOMNode);
  var
    cls, nt, sid: string;
    pid, sub, para, dly: Integer;
    tg, tx, rg, mo, it, tp: TDOMNode;
    o: TSlideObject;
    k: Integer;
    a: TAnim;
    ac: TAnimClass;
  begin
    cls := At(Ctn, 'presetClass');
    if cls = '' then Exit;
    if cls = 'entr' then ac := acEntrance
    else if cls = 'exit' then ac := acExit
    else if cls = 'emph' then ac := acEmphasis
    else if cls = 'path' then ac := acPath
    else begin Inc(lost); Exit; end;
    tg := FindDesc(Ctn, 'p:spTgt');
    if tg = nil then Exit;
    sid := At(tg, 'spid');
    k := FShapeIds.IndexOf(sid);
    if k < 0 then begin Inc(other); Exit; end;
    o := TSlideObject(FShapeIds.Objects[k]);
    para := -1;
    tx := El(tg, 'p:txEl');
    if tx <> nil then
    begin
      rg := El(tx, 'p:pRg');
      if rg <> nil then para := Round(AtInt(rg, 'st', 0));
    end;
    if (para > 0) and (ac = acEntrance) and (seen.IndexOf(sid + 'in') >= 0) then Exit;               { the later paragraphs follow the first }
    if seen.IndexOf(sid + ClassName_(ac)) >= 0 then begin Inc(other); Exit; end;
    seen.Add(sid + ClassName_(ac));
    pid := Round(AtInt(Ctn, 'presetID', 0));
    sub := Round(AtInt(Ctn, 'presetSubtype', 0));
    nt := At(Ctn, 'nodeType');
    a := Default(TAnim);
    if ac = acPath then
    begin
      mo := FindDesc(Ctn, 'p:animMotion');
      if (mo = nil) or (At(mo, 'path') = '') then begin Inc(lost); Exit; end;
      if PathAsLine(At(mo, 'path'), a.Dir, a.Dist) then a.Effect := aeLine
      else
      begin
        a.Effect := aeCustom;
        a.Path := At(mo, 'path');
      end;
    end
    else if ac = acEmphasis then
    begin
      case pid of
        8: a.Effect := aeSpin;
        6: a.Effect := aeGrow;
      else
        begin
          Inc(lost);
          Exit;
        end;
      end;
    end
    else
      case pid of
        1: a.Effect := aeAppear;
        10: a.Effect := aeFade;
        22: a.Effect := aeWipe;
        2: a.Effect := aeFly;
        53: a.Effect := aeZoom;
      else
        begin
          a.Effect := aeFade;
          Inc(other);
        end;
      end;
    if ac <> acPath then
      case sub of
        1: a.Dir := 1;
        2: a.Dir := 2;
        4: a.Dir := 3;
      else a.Dir := 0;
      end;
    if a.Dist <= 0 then a.Dist := 25;
    a.SplitPct := 10;
    it := FindDesc(Ctn, 'p:iterate');
    if (it <> nil) and (ac in [acEntrance, acExit]) then
    begin
      if At(it, 'type') = 'lt' then a.Split := 2 else if At(it, 'type') = 'wd' then a.Split := 1;
      tp := FindDesc(it, 'p:tmPct');
      if tp <> nil then a.SplitPct := Max(1, Min(100, Round(AtInt(tp, 'val', 10000) / 1000)));
    end;
    if nt = 'withEffect' then a.Start := asWith else if nt = 'afterEffect' then a.Start := asAfter else a.Start := asClick;
    dly := 0;
    if El(Ctn, 'p:stCondLst') <> nil then dly := Round(AtInt(El(El(Ctn, 'p:stCondLst'), 'p:cond'), 'delay', 0));
    a.DelayMs := Max(0, dly);
    a.DurMs := EffectDur(Ctn);
    if (a.DurMs = 0) and (a.Effect <> aeAppear) then a.DurMs := DefaultAnimMs;
    if a.Effect = aeAppear then a.DurMs := DefaultAnimMs;
    a.Trigger := curTrig;
    a.Grp := StrToIntDef(FShapeGrp.Values[sid], 0);
    if a.Grp <> 0 then begin a.ByPara := False; a.Split := 0; end;
    if curTrig = 0 then begin Inc(order); a.Order := order; end;
    a.ByPara := (para >= 0) and (o.Kind = okText) and (ac = acEntrance) and (curTrig = 0) and (a.Grp = 0);
    o.Anims[ac] := a;
  end;

  { the effects that start when a shape is clicked }
  procedure Inter(N: TDOMNode);
  var
    c, tg: TDOMNode;
    k, j, mx: Integer;
    o: TSlideObject;
  begin
    c := N.FirstChild;
    while c <> nil do
    begin
      if (c.NodeName = 'p:cTn') and (At(c, 'nodeType') = 'interactiveSeq') then
      begin
        tg := FindDesc(El(c, 'p:stCondLst'), 'p:spTgt');
        k := -1;
        if tg <> nil then k := FShapeIds.IndexOf(At(tg, 'spid'));
        if k >= 0 then
        begin
          o := TSlideObject(FShapeIds.Objects[k]);
          if o.Uid = 0 then
          begin
            mx := 0;
            for j := 0 to S.Objects.Count - 1 do mx := Max(mx, TSlideObject(S.Objects[j]).Uid);
            o.Uid := mx + 1;
          end;
          curTrig := o.Uid;
          Walk(c);
          curTrig := 0;
        end
        else Inc(lost);
      end
      else Inter(c);
      c := c.NextSibling;
    end;
  end;

  procedure Walk(N: TDOMNode);
  var
    c: TDOMNode;
  begin
    c := N.FirstChild;
    while c <> nil do
    begin
      if c.NodeName = 'p:cTn' then Effect(c);
      Walk(c);
      c := c.NextSibling;
    end;
  end;

begin
  tim := El(Root, 'p:timing');
  if tim = nil then Exit;
  main := FindMain(tim);
  if main = nil then Exit;
  order := 0;
  curTrig := 0;
  lost := 0;
  other := 0;
  seen := TStringList.Create;
  try
    Walk(main);
    Inter(tim);
  finally
    seen.Free;
  end;
  if lost > 0 then Warn('Emphasis effects other than spin and grow/shrink are not imported.');
  if other > 0 then Warn('Some animations are replaced by a fade, and only one animation of each kind per object is kept.');
end;


{ ------------------------------------------------------------------------------------------------ masters and slides }
function TImporter.MasterOfLayout(const LayoutPart: string): string;
begin
  Result := RelByType(LayoutPart, 'slideMaster');
end;

procedure TImporter.ReadMaster(const Name: string; Idx: Integer);
var
  d: TXMLDocument;
  root, bg, tree, sp, ph, bp, mp, idN: TDOMNode;
  m: TMaster;
  c: TCol;
  bgi: TBg;
  decor, ldecor: TList;
  i, li, k: Integer;
  nm, lpart, lname, phType, kind, anc: string;
  r: TRect100;
  cnt: array of string;
  vaa: TVAnchor;
  ids: TStringList;
begin
  d := Doc(Name);
  if d = nil then Exit;
  root := d.DocumentElement;
  FMasterNode := root;
  FLayoutNode := nil;
  ReadClrMap(root);
  nm := At(El(root, 'p:cSld'), 'name');
  if (nm = '') or (FDeck.FindMaster(nm) <> nil) then nm := 'Master ' + IntToStr(Idx + 1);
  m := FDeck.AddMaster(nm);
  FMasterNames.Values[Name] := nm;
  m.Background := FThemeRGB[1];
  m.BackgroundSlot := 1;
  bgi := ReadBg(root, Name);
  if bgi.Has then
  begin
    m.Background := bgi.RGB;
    m.BackgroundSlot := bgi.Slot;
    m.BgGrad := bgi.Grad;
    m.BgImage := bgi.Image;
    m.BgImageMime := bgi.Mime;
  end;
  decor := TList.Create;
  try
    tree := El(El(root, 'p:cSld'), 'p:spTree');
    if tree <> nil then ReadShapes(tree, nil, m, decor, 0, 0, Name);
    for i := 0 to decor.Count - 1 do m.Decor.Add(TSlideObject(decor[i]));
  finally
    decor.Free;
  end;
  ids := TStringList.Create;
  try
    idN := El(root, 'p:sldLayoutIdLst');
    if idN <> nil then
    begin
      sp := idN.FirstChild;
      while sp <> nil do
      begin
        if sp.NodeName = 'p:sldLayoutId' then ids.Add(At(sp, 'r:id'));
        sp := sp.NextSibling;
      end;
    end;
    for i := 0 to ids.Count - 1 do
    begin
      lpart := RelTarget(Name, ids[i]);
      d := Doc(lpart);
      if d = nil then Continue;
      lname := At(El(d.DocumentElement, 'p:cSld'), 'name');
      if (lname = '') or m.FindLayout(lname, k) then lname := 'Layout ' + IntToStr(i + 1);
      li := m.AddLayout(lname);
      FLayoutNames.Values[lpart] := lname;
      SetLength(cnt, 0);
      tree := El(El(d.DocumentElement, 'p:cSld'), 'p:spTree');
      sp := nil;
      if tree <> nil then sp := tree.FirstChild;
      while sp <> nil do
      begin
        ph := El(El(El(sp, 'p:nvSpPr'), 'p:nvPr'), 'p:ph');
        if (sp.NodeName = 'p:sp') and (ph <> nil) then
        begin
          phType := At(ph, 'type');
          if phType = 'ctrTitle' then phType := 'title';
          if phType = '' then phType := 'body';
          if (phType <> 'sldImg') and (phType <> 'hdr') then
          begin
            kind := KindOfPh(phType);
            mp := PhNode(root, phType, At(ph, 'idx'), False);
            if GeomOf(sp, nil, mp, 0, 0, r) then
            begin
              bp := El(El(sp, 'p:txBody'), 'a:bodyPr');
              anc := At(bp, 'anchor');
              if (anc = '') and (mp <> nil) then anc := At(El(El(mp, 'p:txBody'), 'a:bodyPr'), 'anchor');
              if anc = 'ctr' then vaa := vaMiddle else if anc = 'b' then vaa := vaBottom else vaa := vaTop;
              SetLength(cnt, Length(cnt) + 1);
              cnt[High(cnt)] := kind;
              m.AddPlace(li, kind, CountKind(cnt, kind) - 1, Round(r.X / FDeck.Width * FracOne), Round(r.Y / FDeck.Height * FracOne),
                Round(r.W / FDeck.Width * FracOne), Round(r.H / FDeck.Height * FracOne), StyleFor(phType, 0), vaa,
                (kind = 'footer') or (kind = 'date') or (kind = 'number'));
            end;
          end;
        end;
        sp := sp.NextSibling;
      end;
      { the other shapes of a layout (logos, bars, frames) are drawn under the slides of that layout }
      if tree <> nil then
      begin
        ldecor := TList.Create;
        try
          ReadShapes(tree, nil, m, ldecor, 0, 0, lpart);
          for k := 0 to ldecor.Count - 1 do
          begin
            TSlideObject(ldecor[k]).DecorLayout := lname;
            m.Decor.Add(TSlideObject(ldecor[k]));
          end;
        finally
          ldecor.Free;
        end;
      end;
    end;
  finally
    ids.Free;
  end;
  if Length(m.Layouts) = 0 then m.AddLayout('Blank');
end;

procedure TImporter.ReadSlide(const Name: string; Idx: Integer; var NoteCount: Integer);
var
  bgi: TBg;
  d: TXMLDocument;
  root, bg, tree, tr, kid, sp, ph, tx: TDOMNode;
  nd: TXMLDocument;
  lpart, mpart, ntarget, dirs, spd: string;
  m: TMaster;
  sl: TSlide;
  c: TCol;
  paras: TParaArray;
  i, j, cntKind, li: Integer;
  o: TSlideObject;
begin
  d := Doc(Name);
  if d = nil then Exit;
  root := d.DocumentElement;
  lpart := RelByType(Name, 'slideLayout');
  mpart := MasterOfLayout(lpart);
  if Doc(mpart) = nil then begin Warn('A slide without a master was left out.'); Exit; end;
  d := Doc(mpart);
  FMasterNode := d.DocumentElement;
  d := Doc(lpart);
  FLayoutNode := d.DocumentElement;
  d := Doc(Name);
  ReadClrMap(FMasterNode);
  m := FDeck.FindMaster(FMasterNames.Values[mpart]);
  if m = nil then m := FDeck.Masters[0];
  sl := TSlide.Create;
  sl.Master := m.Name;
  sl.Layout := FLayoutNames.Values[lpart];
  if not m.FindLayout(sl.Layout, li) then sl.Layout := m.Layouts[0].Name;
  sl.Hidden := At(root, 'show') = '0';
  bgi := ReadBg(root, Name);
  if (not bgi.Has) and (FLayoutNode <> nil) then bgi := ReadBg(FLayoutNode, lpart);     { the layout's own background }
  if bgi.Has then
  begin
    sl.HasBg := True;
    sl.Bg := bgi.RGB;
    sl.BgSlot := bgi.Slot;
    sl.BgGrad := bgi.Grad;
    sl.BgImage := bgi.Image;
    sl.BgImageMime := bgi.Mime;
  end;
  FDeck.AdoptSlide(sl);
  FDeck.PrepareDoc(sl.Notes);
  tree := El(El(root, 'p:cSld'), 'p:spTree');
  FreeAndNil(FShapeIds);
  FShapeIds := TStringList.Create;
  FreeAndNil(FShapeGrp);
  FShapeGrp := TStringList.Create;
  if tree <> nil then ReadShapes(tree, sl, m, nil, 0, 0, Name);
  ReadTiming(root, sl);
  for i := 0 to sl.Objects.Count - 1 do
  begin
    o := TSlideObject(sl.Objects[i]);
    if o.Placeholder = '' then Continue;
    cntKind := 0;
    for j := 0 to i - 1 do
      if TSlideObject(sl.Objects[j]).Placeholder = o.Placeholder then Inc(cntKind);
    o.PhIndex := cntKind;
  end;
  tr := El(root, 'p:transition');
  if tr = nil then tr := El(El(El(root, 'mc:AlternateContent'), 'mc:Choice'), 'p:transition');
  if tr <> nil then
  begin
    spd := At(tr, 'spd');
    if spd = 'slow' then sl.TransSpeed := tsSlow else if spd = 'fast' then sl.TransSpeed := tsFast else sl.TransSpeed := tsMedium;
    if HasAt(tr, 'advTm') then sl.AdvanceSecs := Round(AtInt(tr, 'advTm', 0) / 1000);
    kid := tr.FirstChild;
    while (kid <> nil) and (kid.NodeType <> ELEMENT_NODE) do kid := kid.NextSibling;
    if kid <> nil then
    begin
      dirs := At(kid, 'dir');
      if kid.NodeName = 'p:fade' then sl.TransKind := tkFade
      else if kid.NodeName = 'p:dissolve' then sl.TransKind := tkDissolve
      else if kid.NodeName = 'p:push' then sl.TransKind := tkPush
      else if kid.NodeName = 'p:wipe' then sl.TransKind := tkWipe
      else if kid.NodeName = 'p:cover' then sl.TransKind := tkCover
      else if kid.NodeName <> 'p:cut' then begin sl.TransKind := tkFade; Warn('Some transitions are replaced by a fade.'); end;
      if dirs = 'r' then sl.TransDir := tdLeft
      else if dirs = 'd' then sl.TransDir := tdTop
      else if dirs = 'u' then sl.TransDir := tdBottom
      else sl.TransDir := tdRight;
    end;
  end;
  ntarget := RelByType(Name, 'notesSlide');
  if ntarget <> '' then
  begin
    nd := Doc(ntarget);
    if nd <> nil then
    begin
      sp := El(El(nd.DocumentElement, 'p:cSld'), 'p:spTree');
      if sp <> nil then sp := sp.FirstChild;
      while sp <> nil do
      begin
        ph := El(El(El(sp, 'p:nvSpPr'), 'p:nvPr'), 'p:ph');
        tx := El(sp, 'p:txBody');
        if (ph <> nil) and (At(ph, 'type') = 'body') and (tx <> nil) then
        begin
          paras := TextParas(tx, MakeChain([El(tx, 'a:lstStyle'), FPresDefault]), 'notes', False);
          sl.Notes.ReplaceAll(paras);
          sl.Notes.ClearUndo;
          Inc(NoteCount);
          Break;
        end;
        sp := sp.NextSibling;
      end;
    end;
  end;
end;

procedure TImporter.Load(const FileName: string);
var
  sink: TZipSink;
  uz: TUnZipper;
  i, notes: Integer;
  root, n, sz: TDOMNode;
  pres: TXMLDocument;
  pname, thm: string;
  mparts, sparts, sids: TStringList;
  th: TDeckTheme;
  sec: TDOMNode;
  k: Integer;
begin
  sink := TZipSink.Create;
  sink.Names := FFiles;
  uz := TUnZipper.Create;
  try
    uz.FileName := FileName;
    uz.OnCreateStream := @sink.OnCreate;
    uz.OnDoneStream := @sink.OnDone;
    uz.UnZipAllFiles;
  finally
    uz.Free;
    sink.Free;
  end;
  pname := 'ppt/presentation.xml';
  pres := Doc(pname);
  if pres = nil then raise Exception.Create('This is not a PowerPoint file (no ppt/presentation.xml)');
  root := pres.DocumentElement;
  sz := El(root, 'p:sldSz');
  FDeck.Width := Max(1000, EmuTo100(AtInt(sz, 'cx', 9144000)));
  FDeck.Height := Max(1000, EmuTo100(AtInt(sz, 'cy', 6858000)));
  FPresDefault := El(root, 'p:defaultTextStyle');
  for i := 0 to 11 do FThemeRGB[i] := 0;
  FThemeRGB[1] := $FFFFFF;
  FMajor := 'Liberation Sans';
  FMinor := 'Liberation Sans';
  mparts := TStringList.Create;
  sparts := TStringList.Create;
  sids := TStringList.Create;
  try
    n := El(root, 'p:sldMasterIdLst');
    if n <> nil then n := n.FirstChild;
    while n <> nil do
    begin
      if n.NodeName = 'p:sldMasterId' then mparts.Add(RelTarget(pname, At(n, 'r:id')));
      n := n.NextSibling;
    end;
    n := El(root, 'p:sldIdLst');
    if n <> nil then n := n.FirstChild;
    while n <> nil do
    begin
      if n.NodeName = 'p:sldId' then begin sparts.Add(RelTarget(pname, At(n, 'r:id'))); sids.Add(At(n, 'id')); end;
      n := n.NextSibling;
    end;
    if mparts.Count = 0 then raise Exception.Create('The file has no slide master');
    thm := RelByType(mparts[0], 'theme');
    ReadTheme(thm);
    th := DefaultTheme;
    th.Colors[0] := FThemeRGB[0];
    th.Colors[1] := FThemeRGB[1];
    for i := 0 to 5 do th.Colors[2 + i] := FThemeRGB[4 + i];
    if FMajor <> '' then th.HeadFont := FMajor;
    if FMinor <> '' then th.BodyFont := FMinor;
    FDeck.Theme := th;
    FDeck.ClearContent;
    for i := 0 to mparts.Count - 1 do ReadMaster(mparts[i], i);
    notes := 0;
    FSlideParts := sparts;
    for i := 0 to sparts.Count - 1 do ReadSlide(sparts[i], i, notes);
    FSlideParts := nil;
    { sections: the first slide of each names it }
    n := El(El(El(root, 'p:extLst'), 'p:ext'), 'p14:sectionLst');
    if n <> nil then
    begin
      sz := n.FirstChild;
      while sz <> nil do
      begin
        if sz.NodeName = 'p14:section' then
        begin
          sec := El(El(sz, 'p14:sldIdLst'), 'p14:sldId');
          if sec <> nil then
          begin
            k := sids.IndexOf(At(sec, 'id'));
            if (k >= 0) and (k < FDeck.SlideCount) then FDeck.Slides[k].Section := At(sz, 'name');
          end;
        end;
        sz := sz.NextSibling;
      end;
    end;
  finally
    mparts.Free;
    sparts.Free;
    sids.Free;
  end;
  FDeck.SyncStyles;
  LayoutAllTables(FDeck);
end;

procedure LoadPptx(Deck: TDeck; const FileName: string; Report: TStrings);
var
  im: TImporter;
begin
  im := TImporter.Create(Deck, Report);
  try
    im.Load(FileName);
  finally
    im.Free;
  end;
end;

end.
