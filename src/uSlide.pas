unit uSlide;
{$mode objfpc}{$H+}
{ The model of a presentation: a deck of slides, each a set of objects at fixed places. No GUI dependencies.

  Units: every length is 1/100 mm (what OpenDocument uses), never pixels. The slide size is a property of the deck
  (16:9 by default, nothing else in the program assumes it). A placeholder takes its place from its layout, which
  keeps it as a fraction of the slide (1/10000), so changing the size of the deck moves the placeholders that were
  not placed by hand.

  Text is MKWrite's: the text of a frame is a TRichDoc, so paragraph and character styles, parts, runs and helper
  sources are the same as in MKWrite. The deck keeps one style sheet (Styles); every frame gets a copy of it
  (SyncStyles) because a frame has a width of its own, which a header or footer story of TRichDoc cannot have. }

interface

uses SysUtils, Classes, Contnrs, uRich;

const
  Slide16x9W = 28000;           { 280 x 157.5 mm, the wide format of Impress }
  Slide16x9H = 15750;
  Slide4x3W = 28000;
  Slide4x3H = 21000;
  FracOne = 10000;              { a layout position is a fraction of the slide: 10000 = all of it }
  DefaultInset = 250;           { room between a text frame's edge and its text, 1/100 mm }
  DefaultFontName = 'Liberation Sans';

type
  TObjKind = (okText, okPicture, okRect, okEllipse, okRoundRect, okTriangle, okLine, okArrow, okTable, okMedia, okDiamond, okRightArrow, okStar, okCross, okLeftArrow, okUpArrow, okDownArrow, okLeftRightArrow, okPentagon, okHexagon, okOctagon, okChevron, okHomePlate, okParallelogram, okTrapezoid, okRightTriangle, okStar4, okStar6, okCallout);   { okMedia: video or audio; ImageData/ImageMime hold the file, Alt its name }   { a line runs from the top left to the bottom right of its box }

const
  ShapeKinds = [okRect, okEllipse, okRoundRect, okTriangle, okLine, okArrow, okDiamond, okRightArrow, okStar, okCross, okLeftArrow, okUpArrow, okDownArrow, okLeftRightArrow, okPentagon, okHexagon, okOctagon, okChevron, okHomePlate, okParallelogram, okTrapezoid, okRightTriangle, okStar4, okStar6, okCallout];

type
  TVAnchor = (vaTop, vaMiddle, vaBottom);

  TRect100 = record
    X, Y, W, H: Integer;
  end;

  TFracRect = record
    L, T, W, H: Integer;
  end;

  { a place on a layout that slides fill in: a title, a body, a footer ... }
  TPlaceholderDef = record
    Kind: string;               { 'title', 'subtitle', 'body', 'footer', 'number', open }
    Index: Integer;             { which one of that kind, from 0 }
    Geom: TFracRect;
    Style: string;              { the paragraph style new text in it gets }
    Anchor: TVAnchor;
    Optional: Boolean;          { not on a new slide: Insert > Header and Footer puts it there (the number and the date always are) }
  end;
  TPlaceholderArray = array of TPlaceholderDef;

  TLayoutDef = record
    Name: string;
    Places: TPlaceholderArray;
  end;
  TLayoutArray = array of TLayoutDef;

  { how an object comes onto the slide in the show (entrance effects only) }
  TAnimClass = (acEntrance, acEmphasis, acExit, acPath);
  { spin and grow are emphasis; line, circle and custom are motion paths; the others are entrance and exit }
  TAnimEffect = (aeNone, aeAppear, aeFade, aeFly, aeWipe, aeZoom, aeSpin, aeGrow, aeLine, aeCircle, aeCustom);
  TAnimStart = (asClick, asWith, asAfter);      { on a click, together with the one before, after the one before }

  TAnim = record
    Effect: TAnimEffect;
    Dir: Integer;                       { fly in, wipe: from 0 left, 1 top, 2 right, 3 bottom }
    Start: TAnimStart;
    DurMs, DelayMs: Integer;
    Order: Integer;                     { the place in the slide's animation; the objects of a slide are taken in this order }
    ByPara: Boolean;                    { text: one paragraph after the other, each on a click }
    Split: Integer;                     { text: 0 all at once, 1 word by word, 2 letter by letter (entrance and exit) }
    SplitPct: Integer;                  { the next word or letter starts after this per cent of the duration }
    Dist: Integer;                      { motion path line and circle: its size in per cent of the slide }
    Path: string;                       { motion path custom: "M 0 0 L 0.2 0.1 C ... E", fractions of the slide size, relative to where the object is }
    Grp: Integer;                       { 0: the object; else the group of this number (it is the group that has the effect, kept on one of its objects) }
    Trigger: Integer;                   { 0: part of the slide's order; else it plays when the object with this Uid is clicked in the show }
  end;

  TAnimSet = array[TAnimClass] of TAnim;

  { how an outline is drawn: solid, dashes, dots, dash and dot, long dashes }
  TLineDash = (ldSolid, ldDash, ldDot, ldDashDot, ldLongDash);
  TDashPattern = array of Double;      { on, off, on, off ... in line widths }

  { a gradient fill: up to eight colour stops along a line (linear) or from the middle out (radial) }
  TGradStop = record
    Pos: Integer;                       { 0 .. 100000 }
    Color: Cardinal;                    { $RRGGBB }
    Slot: Integer;                      { as FillSlot }
  end;

  TGradient = record
    Active: Boolean;
    Radial: Boolean;
    Angle: Integer;                     { linear: degrees clockwise, 0 = from left to right, 90 = from top to bottom }
    Count: Integer;
    Stops: array[0..7] of TGradStop;
  end;

  TSlideObject = class
  public
    Kind: TObjKind;
    Name: string;
    PlaceOptional: Boolean;     { in the master view: the place is Optional }
    Placeholder: string;        { '' = not a placeholder }
    PhIndex: Integer;
    HasGeom: Boolean;           { true: Geom is used; a placeholder that has none follows its layout }
    Geom: TRect100;
    Anchor: TVAnchor;
    Autofit: Boolean;           { shrink the text when it is taller than the frame }
    Inset: Integer;
    HasFill, HasLine: Boolean;
    FillColor, LineColor: Cardinal;     { $RRGGBB: always the colour to draw }
    Uid: Integer;                       { 0, or a number that is unique on the slide: the object is the trigger of an animation }
    Anims: TAnimSet;                    { how it comes in, what it does while it is there, how it goes: each may be aeNone }
    Grad: TGradient;                    { HasFill and Grad.Active: the fill is this gradient (FillColor keeps its first colour) }
    DecorLayout: string;                { an object of a master's Decor: '' = on every slide of the master, else only on slides of this layout }
    FillSlot, LineSlot: Integer;        { -1: the colour is its own; 0..7: it is that colour of the theme, and FillColor
                                          (LineColor) is kept equal to it when the theme changes }
    LineWidth: Integer;                 { 1/100 mm }
    LineDash: TLineDash;
    HasAdj: Boolean;                    { the shape's adjust values (corner size, arrow head, pointer ...) are set; else the defaults }
    Adj: array[0..1] of Integer;        { in 1/100000, as PowerPoint's adj1 and adj2 }
    Text: TRichDoc;                     { okText }
    ImageData: RawByteString;           { okPicture: the bytes of a PNG or JPEG file }
    ImageMime: string;
    ImagePxW, ImagePxH: Integer;
    Alt: string;
    CropL, CropT, CropR, CropB: Integer;  { okPicture: the part of the picture cut away on each side, 1/100000 of its width/height }
    MediaStart, MediaEnd: Integer;      { video or sound: play from / to this time in milliseconds; MediaEnd 0 = to the end }
    { okTable: a grid of cells, each a text frame of its own (a TSlideObject of kind okText with Owner = the table) whose place on
      the slide is kept up to date by uTable.LayoutTable. The table's Geom has the width and the top left; its height follows the
      text. Fill, line and anchor of a cell are the cell's own. }
    Group: Integer;                     { not 0: it is grouped with the objects of its slide that have the same number (they lie next to each other) }
    GroupUp: string;                    { the groups that hold this group, nearest first, numbers with commas: '7,9' (a group in a group) }
    Rotation: Integer;                  { a shape or picture: degrees clockwise around the middle of its box (0 .. 359) }
    FlipH, FlipV: Boolean;              { a line or arrow: it starts at the right (FlipH) / at the bottom (FlipV) of its box }
    Owner: TSlideObject;                { a cell: its table }
    ColSpan, RowSpan: Integer;          { a cell: how many columns and rows it covers (1 = just its own place) }
    Covered: Boolean;                   { a cell: it lies under the merged cell to its left or above; it has no look of its own }
    Rows, Cols: Integer;
    ColW: array of Integer;             { 1/100 mm, they add up to Geom.W }
    RowMin: array of Integer;           { the least height of a row; a row grows with its text }
    Cells: TObjectList;                 { row by row }
    constructor Create(AKind: TObjKind);
    function CellAt(Row, Col: Integer): TSlideObject;
    function FrameCount: Integer;       { how many text frames: 1, or the cells of a table, or 0 }
    function FrameText(I: Integer): TRichDoc;
    destructor Destroy; override;
  end;

  { the theme of a deck: eight named colours and two fonts. Styles and objects hold plain colours and font names; changing
    the theme (uDeckTheme.ApplyTheme) carries everything that had the old value over to the new one. }
  TDeckTheme = record
    Colors: array[0..7] of Cardinal;    { Text, Background, Accent 1-6, each $RRGGBB }
    HeadFont, BodyFont: string;         { titles; everything else }
  end;

  { an item of an undo snapshot: the theme of that moment }
  TThemeSnap = class
  public
    Theme: TDeckTheme;
  end;

  TMaster = class
  public
    Name: string;
    Background: Cardinal;               { $RRGGBB }
    BackgroundSlot: Integer;            { as FillSlot: -1 or a colour of the theme }
    BgGrad: TGradient;                  { a gradient instead of the colour }
    BgImage: RawByteString;             { a picture (PNG or JPEG) stretched over the slide, instead of the colour }
    BgImageMime: string;
    { the colour of the text on this master (a dark master needs light text): the paragraph styles that have no colour of
      their own, or the Text colour of the theme, take it for the slides of this master }
    HasTextColor: Boolean;
    TextColor: Cardinal;
    TextColorSlot: Integer;             { -1 or a colour of the theme }
    Decor: TObjectList;                 { objects drawn on every slide of this master, below the slide's own }
    Layouts: TLayoutArray;
    constructor Create(const AName: string);
    destructor Destroy; override;
    function FindLayout(const LName: string; out Idx: Integer): Boolean;
    function AddLayout(const LName: string): Integer;
    procedure AddPlace(LayoutIdx: Integer; const PKind: string; PIndex: Integer; L, T, W, H: Integer;
      const PStyle: string; PAnchor: TVAnchor = vaTop; POptional: Boolean = False);
  end;

  { how a slide arrives in the slide show: Dir is the side it comes from (wipe, push, cover) }
  TTransKind = (tkNone, tkFade, tkDissolve, tkPush, tkWipe, tkCover);
  TTransDir = (tdLeft, tdRight, tdTop, tdBottom);
  TTransSpeed = (tsSlow, tsMedium, tsFast);

  TSlide = class
  public
    TransKind: TTransKind;
    TransDir: TTransDir;
    TransSpeed: TTransSpeed;
    AdvanceSecs: Integer;               { > 0: the show goes on to the next slide by itself after this many seconds }
    Master, Layout: string;
    Objects: TObjectList;               { in drawing order, the last one on top }
    Notes: TRichDoc;                    { speaker notes }
    Hidden: Boolean;
    Section: string;            { not empty: a section of the deck starts at this slide and runs to the next one that has a name }
    HasBg: Boolean;
    Bg: Cardinal;
    BgSlot: Integer;                    { as FillSlot }
    BgGrad: TGradient;                  { with HasBg: a gradient instead of the colour }
    BgImage: RawByteString;             { with HasBg: a picture stretched over the slide }
    BgImageMime: string;
    Tag: Integer;                       { for the program's own use (not saved); copied with the slide }
    constructor Create;
    destructor Destroy; override;
    function FindPlaceholder(const Kind: string; Index: Integer): TSlideObject;
  end;

  TDeck = class
  private
    FMasters: TObjectList;
    FSlides: TObjectList;
    function GetMaster(i: Integer): TMaster;
    function GetSlide(i: Integer): TSlide;
  public
    Title: string;
    Width, Height: Integer;             { 1/100 mm }
    Styles: TRichDoc;                   { the style sheet and default font of the deck }
    Theme: TDeckTheme;
    constructor Create;
    destructor Destroy; override;

    function MasterCount: Integer;
    property Masters[i: Integer]: TMaster read GetMaster;
    function FindMaster(const Name: string): TMaster;
    function MasterIndex(const Name: string): Integer;   { -1 if there is none of that name }
    function DuplicateMaster(const Src, NewName: string): TMaster;     { a copy with a new name; nil if Src is not there or the name is taken }
    function RenameMaster(const OldName, NewName: string): Boolean;    { the slides of the master follow }
    procedure RemoveMaster(const Name: string);                         { only a master that no slide uses }
    function IndexOfSlide(S: TSlide): Integer;           { -1 if S is not in the deck }
    function AddMaster(const Name: string): TMaster;
    function SlideCount: Integer;
    property Slides[i: Integer]: TSlide read GetSlide;

    { a new slide at the end (or at Index) with the placeholders of the layout, empty }
    function AddSlide(const MasterName, LayoutName: string; Index: Integer = -1): TSlide;
    procedure AdoptSlide(S: TSlide);           { the deck owns S from now on (for loading a file) }
    procedure ClearContent;                    { no masters, no slides (the sheet and the size stay), for loading a file }
    procedure DeleteSlide(Index: Integer);
    procedure MoveSlide(From, To_: Integer);
    function AddText(S: TSlide; const R: TRect100; const Style: string = 'Normal'): TSlideObject;
    function AddShape(S: TSlide; Kind: TObjKind; const R: TRect100): TSlideObject;
    function AddMedia(S: TSlide; const Data: RawByteString; const Mime, AName: string; const R: TRect100): TSlideObject;
    function AddPicture(S: TSlide; const Data: RawByteString; const R: TRect100; const Alt: string = ''): TSlideObject;
    { new text frame for a master's decor, or a frame in any container; styled like the deck }
    function NewFrameDoc: TRichDoc;
    { copies, for duplicating a slide and for undo; the text is copied, pictures share their bytes }
    function CloneObject(O: TSlideObject): TSlideObject;
    function CloneSlide(S: TSlide): TSlide;
    function CloneMaster(M: TMaster): TMaster;          { a master with its layouts and decor, not in the deck }
    procedure AdoptMaster(M: TMaster);                   { the deck owns M from now on }
    function SnapshotSlides: TObjectList;               { a copy of all slides; the caller owns the list }
    procedure RestoreSlides(L: TObjectList);            { the deck takes the slides of L (and L's ownership of them) }
    procedure InsertSlideAt(Index: Integer; S: TSlide);
    { a new style sheet for the deck and for the text of every frame: paragraphs of renamed styles follow the new names }
    procedure ApplyStyleSheet(const Sheet: TStyleDefArray; const Renames: TStyleRenames);
    { replace the text of a frame by lines (separated by #10), each in Style }
    procedure SetText(O: TSlideObject; const Lines, Style: string);

    { where an object is: its own Geom, else its placeholder's place on the slide's layout }
    function RectOf(S: TSlide; O: TSlideObject): TRect100;
    function PlaceOf(O: TSlideObject; S: TSlide; out P: TPlaceholderDef): Boolean;
    function FracToRect(const F: TFracRect): TRect100;
    { change the slide size. ScaleContent: objects with a place of their own are stretched with the slide }
    procedure SetSize(NewW, NewH: Integer; ScaleContent: Boolean);

    { copy the deck's style sheet and default font to every text frame (after the sheet was edited) }
    procedure SyncStyles;
    { give a frame the deck's sheet and default font; M: the master of its slide, whose text colour then applies }
    procedure PrepareFrame(O: TSlideObject; M: TMaster = nil);
    procedure PrepareDoc(D: TRichDoc; M: TMaster = nil);   { the same for any text document of the deck (notes) }
    function MakePlaceholder(M: TMaster; const PD: TPlaceholderDef): TSlideObject;     { a frame for a place of a layout }
    { the number, the date and the footer of a slide: which of them it shows (those that its layout has a place for);
      FooterText '' leaves the text of the footer as it is }
    procedure SetFooterItems(S: TSlide; Number, Date, Footer: Boolean; const FooterText: string);
    procedure FooterItems(S: TSlide; out Number, Date, Footer: Boolean; out FooterText: string);
    function LayoutHas(S: TSlide; const Kind: string): Boolean;
    procedure SyncSlide(S: TSlide);                          { the frames of one slide, with the text colour of its master }
    { width of the text in a frame, in twips }
    function FrameTextWidthTw(S: TSlide; O: TSlideObject): Integer;
  end;

const
  TransKindNames: array[TTransKind] of string = ('none', 'fade', 'dissolve', 'push', 'wipe', 'cover');
  TransDirNames: array[TTransDir] of string = ('left', 'right', 'top', 'bottom');
  TransSpeedNames: array[TTransSpeed] of string = ('slow', 'medium', 'fast');
function TransitionMs(Speed: TTransSpeed): Integer;
function TransKindFromName(const N: string): TTransKind;
function TransDirFromName(const N: string): TTransDir;
function TransSpeedFromName(const N: string): TTransSpeed;

function Mm100ToTwips(v: Integer): Integer;
function Mm100ToPx(v: Integer): Integer;       { at 96 dpi, the unit of uLayout }
function Mm100ToPt(v: Integer): Double;
function Frac(L, T, W, H: Integer): TFracRect;
var
  { the slide being drawn: text on the master is the same for every slide, but the slide number field in it is not }
  FieldSlide: TSlide = nil;

function IsOptionalPlace(const PD: TPlaceholderDef): Boolean;
function DefaultTheme: TDeckTheme;
function ThemeColorName(I: Integer): string;
function Rect100(X, Y, W, H: Integer): TRect100;

{ the styles of a slide deck: Normal, Title, Subtitle, Body 1-5, Scripture (with its Reference part), Lyric, Caption,
  Footer, Note; and, for helpers, the sample styles of MKWrite (Bible Quote, Bible Reference ...) }
procedure DefineSlideStyles(Doc: TRichDoc);

const
  NoAdj = Low(Integer);                { an adjust value that is not given: the default }

type
  TGroupChain = array of Integer;

{ the adjust values of a shape as given to the drawing: NoAdj where they are the defaults }
function AdjOf(O: TSlideObject; I: Integer): Integer;

{ the pattern of a dashed line }
function DashPattern(D: TLineDash): TDashPattern;

{ the groups an object belongs to, the innermost first }
function GroupChain(O: TSlideObject): TGroupChain;
function TopGroup(O: TSlideObject): Integer;           { the outermost group, 0 = none }
procedure SetGroupChain(O: TSlideObject; const C: TGroupChain);
procedure GroupAppend(O: TSlideObject; G: Integer);     { a new group around what the object is in }
procedure GroupDropOuter(O: TSlideObject);              { leaves the outermost group }

implementation

uses Math;

function AdjOf(O: TSlideObject; I: Integer): Integer;
begin
  if O.HasAdj then Result := O.Adj[I] else Result := NoAdj;
end;

function DashPattern(D: TLineDash): TDashPattern;
begin
  Result := nil;
  case D of
    ldDash: Result := TDashPattern.Create(4, 3);
    ldDot: Result := TDashPattern.Create(1, 2);
    ldDashDot: Result := TDashPattern.Create(4, 3, 1, 3);
    ldLongDash: Result := TDashPattern.Create(8, 3);
  end;
end;

function GroupChain(O: TSlideObject): TGroupChain;
var
  sl: TStringList;
  k: Integer;
begin
  Result := nil;
  if O.Group = 0 then Exit;
  SetLength(Result, 1);
  Result[0] := O.Group;
  if O.GroupUp = '' then Exit;
  sl := TStringList.Create;
  try
    sl.Delimiter := ',';
    sl.StrictDelimiter := True;
    sl.DelimitedText := O.GroupUp;
    for k := 0 to sl.Count - 1 do
      if StrToIntDef(sl[k], 0) > 0 then
      begin
        SetLength(Result, Length(Result) + 1);
        Result[High(Result)] := StrToInt(sl[k]);
      end;
  finally
    sl.Free;
  end;
end;

procedure SetGroupChain(O: TSlideObject; const C: TGroupChain);
var
  k: Integer;
begin
  O.GroupUp := '';
  if Length(C) = 0 then begin O.Group := 0; Exit; end;
  O.Group := C[0];
  for k := 1 to High(C) do
  begin
    if O.GroupUp <> '' then O.GroupUp := O.GroupUp + ',';
    O.GroupUp := O.GroupUp + IntToStr(C[k]);
  end;
end;

function TopGroup(O: TSlideObject): Integer;
var
  c: TGroupChain;
begin
  c := GroupChain(O);
  if Length(c) = 0 then Result := 0 else Result := c[High(c)];
end;

procedure GroupAppend(O: TSlideObject; G: Integer);
var
  c: TGroupChain;
begin
  c := GroupChain(O);
  SetLength(c, Length(c) + 1);
  c[High(c)] := G;
  SetGroupChain(O, c);
end;

procedure GroupDropOuter(O: TSlideObject);
var
  c: TGroupChain;
begin
  c := GroupChain(O);
  if Length(c) > 0 then SetLength(c, Length(c) - 1);
  SetGroupChain(O, c);
end;


function TransitionMs(Speed: TTransSpeed): Integer;
begin
  case Speed of
    tsSlow: Result := 1200;
    tsFast: Result := 350;
  else Result := 700;
  end;
end;

function TransKindFromName(const N: string): TTransKind;
var
  k: TTransKind;
begin
  Result := tkNone;
  for k := Low(TTransKind) to High(TTransKind) do if SameText(N, TransKindNames[k]) then Exit(k);
end;

function TransDirFromName(const N: string): TTransDir;
var
  k: TTransDir;
begin
  Result := tdLeft;
  for k := Low(TTransDir) to High(TTransDir) do if SameText(N, TransDirNames[k]) then Exit(k);
end;

function TransSpeedFromName(const N: string): TTransSpeed;
var
  k: TTransSpeed;
begin
  Result := tsMedium;
  for k := Low(TTransSpeed) to High(TTransSpeed) do if SameText(N, TransSpeedNames[k]) then Exit(k);
end;

function Mm100ToTwips(v: Integer): Integer;
begin
  Result := Round(v * 1440 / 2540);
end;

function Mm100ToPx(v: Integer): Integer;
begin
  Result := Round(v * 96 / 2540);
end;

function Mm100ToPt(v: Integer): Double;
begin
  Result := v * 72 / 2540;
end;

function Frac(L, T, W, H: Integer): TFracRect;
begin
  Result.L := L; Result.T := T; Result.W := W; Result.H := H;
end;

function DefaultTheme: TDeckTheme;
const
  C: array[0..7] of Cardinal = ($202020, $FFFFFF, $9B3D3D, $3B5BC9, $2E8B57, $D98E04, $6B3FA0, $666666);
var
  i: Integer;
begin
  for i := 0 to 7 do Result.Colors[i] := C[i];
  Result.HeadFont := DefaultFontName;
  Result.BodyFont := DefaultFontName;
end;

function ThemeColorName(I: Integer): string;
begin
  case I of
    0: Result := 'Text';
    1: Result := 'Background';
  else Result := 'Accent ' + IntToStr(I - 1);
  end;
end;

function Rect100(X, Y, W, H: Integer): TRect100;
begin
  Result.X := X; Result.Y := Y; Result.W := W; Result.H := H;
end;

{ ===================================================================== styles }

procedure DefineSlideStyles(Doc: TRichDoc);
var
  a: TCharAttrs;

  procedure Para(const Name, Base, Role: string; Pt2: Integer; Align: TParaAlign; HasAlign: Boolean;
    Bold: Boolean; SpBefore, SpAfter: Integer);
  var
    s: TStyleDef;
  begin
    s := Default(TStyleDef);
    s.Name := Name;
    s.BasedOn := Base;
    s.NextStyle := Name;
    s.Role := Role;
    if Pt2 > 0 then
    begin
      Include(s.Char.Has, cfSize);
      s.Char.SizeHalfPt := Pt2;
    end;
    if Bold then
    begin
      Include(s.Char.Has, cfBold);
      s.Char.Flags := [ffBold];
    end;
    s.Para.Has := [pfBefore, pfAfter];
    s.Para.V.SpaceBefore := SpBefore;
    s.Para.V.SpaceAfter := SpAfter;
    if HasAlign then
    begin
      Include(s.Para.Has, pfAlign);
      s.Para.V.Align := Align;
    end;
    Doc.DefineStyle(s);
  end;

  procedure Body(Level: Integer; Pt2: Integer);
  var
    s: TStyleDef;
  begin
    s := Default(TStyleDef);
    s.Name := 'Body ' + IntToStr(Level + 1);
    s.BasedOn := 'Normal';
    s.NextStyle := s.Name;
    s.Role := 'body';
    s.OutlineLevel := 0;
    s.Char.Has := [cfSize];
    s.Char.SizeHalfPt := Pt2;
    s.Para.Has := [pfList, pfLeft, pfFirst, pfBefore, pfAfter];
    s.Para.V.ListKind := lkBullet;
    s.Para.V.ListLevel := Level;
    s.Para.V.LeftIndent := 600 + Level * 600;
    s.Para.V.FirstIndent := -450;
    s.Para.V.SpaceBefore := 240;
    s.Para.V.SpaceAfter := 0;
    Doc.DefineStyle(s);
  end;

var
  s: TStyleDef;
  i: Integer;
begin
  Doc.ResetStyles;
  a := Doc.DefaultAttrs;
  a.FontName := DefaultFontName;
  a.SizeHalfPt := 64;                   { 32 pt }
  a.Color := $202020;
  Doc.DefaultAttrs := a;

  Doc.DefineSampleStyles;               { the styles a helper program of MKWrite uses }
  { the Bible Quote of a helper, made for a slide: large and centred }
  if Doc.FindStyle('Bible Quote', i) then
  begin
    s := Doc.StyleAt(i);
    s.Char.Has := s.Char.Has + [cfSize];
    s.Char.SizeHalfPt := 72;
    s.Para.Has := s.Para.Has + [pfAlign, pfAfter];
    s.Para.V.Align := pgCenter;
    s.Para.V.SpaceAfter := 240;
    Doc.DefineStyle(s);
  end;

  Para('Title', 'Normal', 'title', 88, pgCenter, True, True, 0, 0);
  Para('Subtitle', 'Normal', 'subtitle', 56, pgCenter, True, False, 0, 0);
  for i := 0 to 4 do Body(i, 64 - i * 6);
  Para('Lyric', 'Normal', 'lyric', 80, pgCenter, True, False, 0, 120);
  Para('Caption', 'Normal', 'caption', 36, pgCenter, True, False, 0, 0);
  Para('Footer', 'Normal', 'footer', 28, pgLeft, True, False, 0, 0);
  Para('Note', 'Normal', 'note', 28, pgLeft, True, False, 0, 120);

  { a Scripture quotation: the verse, then its Reference, as the Bible Quote of MKWrite }
  s := Default(TStyleDef);
  s.Name := 'Scripture';
  s.BasedOn := 'Normal';
  s.NextStyle := 'Scripture';
  s.Role := 'scripture';
  s.Char.Has := [cfSize];
  s.Char.SizeHalfPt := 72;
  s.Para.Has := [pfAlign, pfAfter, pfLine];
  s.Para.V.Align := pgCenter;
  s.Para.V.SpaceAfter := 240;
  s.Para.V.LinePercent := 110;
  SetLength(s.Parts, 1);
  s.Parts[0].Name := 'Reference';
  s.Parts[0].CharStyle := 'Bible Reference';
  s.Parts[0].Required := True;
  Doc.DefineStyle(s);

  Doc.ClearUndo;
end;

{ ===================================================================== objects }

constructor TSlideObject.Create(AKind: TObjKind);
begin
  inherited Create;
  Kind := AKind;
  Inset := DefaultInset;
  LineWidth := 25;
  FillSlot := -1;
  LineSlot := -1;
  ColSpan := 1;
  RowSpan := 1;
  if AKind = okText then Text := TRichDoc.Create;
  if AKind = okTable then Cells := TObjectList.Create(True);
end;

function TSlideObject.CellAt(Row, Col: Integer): TSlideObject;
begin
  Result := nil;
  if (Cells = nil) or (Row < 0) or (Col < 0) or (Row >= Rows) or (Col >= Cols) then Exit;
  Result := TSlideObject(Cells[Row * Cols + Col]);
end;

function TSlideObject.FrameCount: Integer;
begin
  if Kind = okTable then Result := Cells.Count
  else if Text <> nil then Result := 1
  else Result := 0;
end;

function TSlideObject.FrameText(I: Integer): TRichDoc;
begin
  if Kind = okTable then Result := TSlideObject(Cells[I]).Text else Result := Text;
end;

destructor TSlideObject.Destroy;
begin
  Cells.Free;
  Text.Free;
  inherited Destroy;
end;

constructor TMaster.Create(const AName: string);
begin
  inherited Create;
  Name := AName;
  Background := $FFFFFF;
  BackgroundSlot := 1;
  TextColorSlot := -1;
  Decor := TObjectList.Create(True);
end;

destructor TMaster.Destroy;
begin
  Decor.Free;
  inherited Destroy;
end;

function TMaster.FindLayout(const LName: string; out Idx: Integer): Boolean;
var
  i: Integer;
begin
  for i := 0 to High(Layouts) do
    if SameText(Layouts[i].Name, LName) then
    begin
      Idx := i;
      Exit(True);
    end;
  Idx := -1;
  Result := False;
end;

function TMaster.AddLayout(const LName: string): Integer;
begin
  SetLength(Layouts, Length(Layouts) + 1);
  Result := High(Layouts);
  Layouts[Result].Name := LName;
end;

procedure TMaster.AddPlace(LayoutIdx: Integer; const PKind: string; PIndex: Integer; L, T, W, H: Integer;
  const PStyle: string; PAnchor: TVAnchor; POptional: Boolean);
var
  n: Integer;
begin
  n := Length(Layouts[LayoutIdx].Places);
  SetLength(Layouts[LayoutIdx].Places, n + 1);
  with Layouts[LayoutIdx].Places[n] do
  begin
    Kind := PKind;
    Index := PIndex;
    Geom := Frac(L, T, W, H);
    Style := PStyle;
    Anchor := PAnchor;
    Optional := POptional;
  end;
end;

constructor TSlide.Create;
begin
  inherited Create;
  Objects := TObjectList.Create(True);
  Notes := TRichDoc.Create;
  BgSlot := -1;
  TransSpeed := tsMedium;
end;

destructor TSlide.Destroy;
begin
  Notes.Free;
  Objects.Free;
  inherited Destroy;
end;

function TSlide.FindPlaceholder(const Kind: string; Index: Integer): TSlideObject;
var
  i: Integer;
  o: TSlideObject;
begin
  for i := 0 to Objects.Count - 1 do
  begin
    o := TSlideObject(Objects[i]);
    if (o.Placeholder = Kind) and (o.PhIndex = Index) then Exit(o);
  end;
  Result := nil;
end;

{ ===================================================================== the deck }

{ the date at the left, the footer in the middle and the number at the right, along the bottom }
procedure AddFooterPlaces(M: TMaster; L: Integer);
begin
  M.AddPlace(L, 'date', 0, 500, 9300, 2500, 550, 'Footer', vaMiddle, True);
  M.AddPlace(L, 'footer', 0, 3300, 9300, 3400, 550, 'Footer', vaMiddle, True);
  M.AddPlace(L, 'number', 0, 8000, 9300, 1500, 550, 'Footer', vaMiddle, True);
end;

constructor TDeck.Create;
var
  m: TMaster;
  l: Integer;
begin
  inherited Create;
  FMasters := TObjectList.Create(True);
  FSlides := TObjectList.Create(True);
  Width := Slide16x9W;
  Height := Slide16x9H;
  Styles := TRichDoc.Create;
  Theme := DefaultTheme;
  DefineSlideStyles(Styles);

  m := AddMaster('Default');
  { every position is a fraction of the slide, so it fits any size }
  l := m.AddLayout('Title Slide');
  m.AddPlace(l, 'title', 0, 800, 3000, 8400, 2400, 'Title', vaBottom);
  m.AddPlace(l, 'subtitle', 0, 1500, 5700, 7000, 1800, 'Subtitle', vaTop);
  l := m.AddLayout('Title and Body');
  m.AddPlace(l, 'title', 0, 500, 500, 9000, 1700, 'Title', vaMiddle);
  m.AddPlace(l, 'body', 0, 500, 2400, 9000, 6700, 'Body 1', vaTop);
  AddFooterPlaces(m, l);
  l := m.AddLayout('Scripture');
  m.AddPlace(l, 'body', 0, 800, 1200, 8400, 7000, 'Scripture', vaMiddle);
  m.AddPlace(l, 'footer', 0, 800, 8500, 8400, 900, 'Caption', vaMiddle);
  m.AddPlace(l, 'number', 0, 8000, 9300, 1500, 550, 'Footer', vaMiddle);
  m.AddPlace(l, 'date', 0, 500, 9300, 2500, 550, 'Footer', vaMiddle);
  l := m.AddLayout('Lyrics');
  m.AddPlace(l, 'body', 0, 500, 700, 9000, 8400, 'Lyric', vaMiddle);
  AddFooterPlaces(m, l);
  m.AddLayout('Blank');
end;

destructor TDeck.Destroy;
begin
  FSlides.Free;
  FMasters.Free;
  Styles.Free;
  inherited Destroy;
end;

function TDeck.GetMaster(i: Integer): TMaster;
begin
  Result := TMaster(FMasters[i]);
end;

function TDeck.GetSlide(i: Integer): TSlide;
begin
  Result := TSlide(FSlides[i]);
end;

function TDeck.MasterCount: Integer;
begin
  Result := FMasters.Count;
end;

function TDeck.SlideCount: Integer;
begin
  Result := FSlides.Count;
end;

function TDeck.MasterIndex(const Name: string): Integer;
var
  i: Integer;
begin
  for i := 0 to MasterCount - 1 do
    if SameText(Masters[i].Name, Name) then Exit(i);
  Result := -1;
end;

function TDeck.DuplicateMaster(const Src, NewName: string): TMaster;
var
  m: TMaster;
begin
  Result := nil;
  m := FindMaster(Src);
  if (m = nil) or (Trim(NewName) = '') or (MasterIndex(Trim(NewName)) >= 0) then Exit;
  Result := CloneMaster(m);
  Result.Name := Trim(NewName);
  AdoptMaster(Result);
end;

function TDeck.RenameMaster(const OldName, NewName: string): Boolean;
var
  m: TMaster;
  i: Integer;
begin
  Result := False;
  m := FindMaster(OldName);
  if (m = nil) or (Trim(NewName) = '') then Exit;
  if (MasterIndex(Trim(NewName)) >= 0) and not SameText(m.Name, Trim(NewName)) then Exit;
  for i := 0 to SlideCount - 1 do
    if SameText(Slides[i].Master, m.Name) then Slides[i].Master := Trim(NewName);
  m.Name := Trim(NewName);
  Result := True;
end;

procedure TDeck.RemoveMaster(const Name: string);
var
  i, k: Integer;
begin
  i := MasterIndex(Name);
  if (i < 0) or (MasterCount < 2) then Exit;
  for k := 0 to SlideCount - 1 do
    if SameText(Slides[k].Master, Name) then Exit;
  FMasters.Delete(i);
end;

function TDeck.IndexOfSlide(S: TSlide): Integer;
begin
  Result := FSlides.IndexOf(S);
end;

function TDeck.FindMaster(const Name: string): TMaster;
var
  i: Integer;
begin
  for i := 0 to FMasters.Count - 1 do
    if SameText(Masters[i].Name, Name) then Exit(Masters[i]);
  Result := nil;
end;

function TDeck.AddMaster(const Name: string): TMaster;
begin
  Result := TMaster.Create(Name);
  FMasters.Add(Result);
end;

function TDeck.NewFrameDoc: TRichDoc;
var
  ps: TPageSetup;
begin
  Result := TRichDoc.Create;
  Result.ApplyStyleSheet(Styles.StyleSheet, nil);
  Result.DefaultAttrs := Styles.DefaultAttrs;
  Result.DefaultStyle := Styles.DefaultStyle;
  ps := Result.PageSetup;
  ps.MarginLeft := 0; ps.MarginRight := 0; ps.MarginTop := 0; ps.MarginBottom := 0;
  ps.HeaderDistance := 0; ps.FooterDistance := 0;
  Result.SetPageQuiet(ps);
  Result.ClearUndo;
end;

procedure TDeck.PrepareDoc(D: TRichDoc; M: TMaster);
var
  ps: TPageSetup;
  sheet: TStyleDefArray;
  a: TCharAttrs;
  i: Integer;
begin
  if D = nil then Exit;
  sheet := Styles.StyleSheet;
  a := Styles.DefaultAttrs;
  if (M <> nil) and M.HasTextColor then
  begin
    for i := 0 to High(sheet) do
      if (sheet[i].Kind = skParagraph) and (not (cfColor in sheet[i].Char.Has) or (sheet[i].Char.ColorSlot = 1)) then
      begin
        Include(sheet[i].Char.Has, cfColor);
        sheet[i].Char.Color := M.TextColor;
        sheet[i].Char.ColorSlot := M.TextColorSlot + 1;
      end;
    a.Color := M.TextColor;
  end;
  D.ApplyStyleSheet(sheet, nil);
  D.DefaultAttrs := a;
  D.DefaultStyle := Styles.DefaultStyle;
  ps := D.PageSetup;
  ps.MarginLeft := 0; ps.MarginRight := 0; ps.MarginTop := 0; ps.MarginBottom := 0;
  ps.HeaderDistance := 0; ps.FooterDistance := 0;
  D.SetPageQuiet(ps);
  D.ClearUndo;
end;

procedure TDeck.PrepareFrame(O: TSlideObject; M: TMaster);
var
  i: Integer;
begin
  if O.Kind = okTable then
    for i := 0 to O.Cells.Count - 1 do PrepareDoc(TSlideObject(O.Cells[i]).Text, M)
  else PrepareDoc(O.Text, M);
end;

procedure TDeck.SyncSlide(S: TSlide);
var
  j: Integer;
  m: TMaster;
begin
  m := FindMaster(S.Master);
  for j := 0 to S.Objects.Count - 1 do PrepareFrame(TSlideObject(S.Objects[j]), m);
end;

function TDeck.LayoutHas(S: TSlide; const Kind: string): Boolean;
var
  p: TPlaceholderDef;
  m: TMaster;
  li, i: Integer;
begin
  Result := False;
  m := FindMaster(S.Master);
  if (m = nil) or not m.FindLayout(S.Layout, li) then Exit;
  for i := 0 to High(m.Layouts[li].Places) do
  begin
    p := m.Layouts[li].Places[i];
    if (p.Kind = Kind) and (p.Index = 0) then Exit(True);
  end;
end;

procedure TDeck.SetFooterItems(S: TSlide; Number, Date, Footer: Boolean; const FooterText: string);
const
  Kinds: array[0..2] of string = ('number', 'date', 'footer');
var
  m: TMaster;
  li, i, k: Integer;
  want: Boolean;
  o: TSlideObject;
  pd: TPlaceholderDef;
begin
  m := FindMaster(S.Master);
  if (m = nil) or not m.FindLayout(S.Layout, li) then Exit;
  for k := 0 to 2 do
  begin
    case k of
      0: want := Number;
      1: want := Date;
    else want := Footer;
    end;
    pd := Default(TPlaceholderDef);
    pd.Kind := '';
    for i := 0 to High(m.Layouts[li].Places) do
      if (m.Layouts[li].Places[i].Kind = Kinds[k]) and (m.Layouts[li].Places[i].Index = 0) then pd := m.Layouts[li].Places[i];
    if pd.Kind = '' then Continue;
    o := S.FindPlaceholder(Kinds[k], 0);
    if want and (o = nil) then
    begin
      o := MakePlaceholder(m, pd);
      S.Objects.Add(o);
    end
    else if (not want) and (o <> nil) then
    begin
      S.Objects.Remove(o);
      o := nil;
    end;
    if want and (k = 2) and (o <> nil) and (FooterText <> '') then SetText(o, FooterText, pd.Style);
  end;
  SyncSlide(S);
end;

procedure TDeck.FooterItems(S: TSlide; out Number, Date, Footer: Boolean; out FooterText: string);
var
  o: TSlideObject;
begin
  Number := S.FindPlaceholder('number', 0) <> nil;
  Date := S.FindPlaceholder('date', 0) <> nil;
  o := S.FindPlaceholder('footer', 0);
  Footer := o <> nil;
  FooterText := '';
  if (o <> nil) and (o.Text <> nil) and not o.Text.IsEmpty then FooterText := UTF8Encode(o.Text.ParaText(0));
end;

procedure TDeck.SyncStyles;
var
  i, j: Integer;
  s: TSlide;
begin
  for i := 0 to SlideCount - 1 do
  begin
    s := Slides[i];
    SyncSlide(s);
    PrepareDoc(s.Notes);
  end;
  for i := 0 to MasterCount - 1 do
    for j := 0 to Masters[i].Decor.Count - 1 do PrepareFrame(TSlideObject(Masters[i].Decor[j]), Masters[i]);
end;

procedure TDeck.SetText(O: TSlideObject; const Lines, Style: string);
begin
  if O.Text = nil then Exit;
  O.Text.SetPlainText(UTF8Decode(Lines));
  O.Text.SetParaStyle(0, O.Text.ParaCount - 1, Style);
  O.Text.ClearUndo;
end;

function IsOptionalPlace(const PD: TPlaceholderDef): Boolean;
begin
  Result := PD.Optional or (PD.Kind = 'number') or (PD.Kind = 'date');
end;

function TDeck.MakePlaceholder(M: TMaster; const PD: TPlaceholderDef): TSlideObject;
begin
  Result := TSlideObject.Create(okText);
  Result.Placeholder := PD.Kind;
  Result.PhIndex := PD.Index;
  Result.Anchor := PD.Anchor;
  Result.PlaceOptional := PD.Optional;
  Result.Autofit := True;
  Result.Name := PD.Kind;
  PrepareFrame(Result, M);
  Result.Text.SetParaStyle(0, 0, PD.Style);
  { the number and the date of a slide are fields, so they are right on every slide }
  if PD.Kind = 'number' then Result.Text.InsertField(DocPos(0, 0), fkPage, EmptyFormat)
  else if PD.Kind = 'date' then Result.Text.InsertField(DocPos(0, 0), fkDate, EmptyFormat);
  Result.Text.ClearUndo;
end;

function TDeck.AddSlide(const MasterName, LayoutName: string; Index: Integer): TSlide;
var
  m: TMaster;
  li, i: Integer;
begin
  m := FindMaster(MasterName);
  if m = nil then raise Exception.Create('No master ' + MasterName);
  if not m.FindLayout(LayoutName, li) then raise Exception.Create('No layout ' + LayoutName);
  Result := TSlide.Create;
  Result.Master := m.Name;
  Result.Layout := m.Layouts[li].Name;
  for i := 0 to High(m.Layouts[li].Places) do
    { the number and the date are not on a new slide: Insert > Header and Footer puts them there }
    if not IsOptionalPlace(m.Layouts[li].Places[i]) then
      Result.Objects.Add(MakePlaceholder(m, m.Layouts[li].Places[i]));
  Result.Notes.Free;
  Result.Notes := NewFrameDoc;
  if (Index < 0) or (Index >= FSlides.Count) then FSlides.Add(Result) else FSlides.Insert(Index, Result);
end;

procedure TDeck.AdoptSlide(S: TSlide);
begin
  FSlides.Add(S);
end;

function TDeck.CloneObject(O: TSlideObject): TSlideObject;
var
  a: TParaArray;
  i: Integer;
begin
  Result := TSlideObject.Create(O.Kind);
  Result.Name := O.Name;
  Result.Placeholder := O.Placeholder;
  Result.PhIndex := O.PhIndex;
  Result.HasGeom := O.HasGeom;
  Result.Geom := O.Geom;
  Result.Anchor := O.Anchor;
  Result.Autofit := O.Autofit;
  Result.Inset := O.Inset;
  Result.HasFill := O.HasFill;
  Result.HasLine := O.HasLine;
  Result.FillColor := O.FillColor;
  Result.FillSlot := O.FillSlot;
  Result.Grad := O.Grad;
  Result.Anims := O.Anims;
  Result.Uid := O.Uid;
  Result.CropL := O.CropL; Result.CropT := O.CropT; Result.CropR := O.CropR; Result.CropB := O.CropB;
  Result.DecorLayout := O.DecorLayout;
  Result.PlaceOptional := O.PlaceOptional;
  Result.LineSlot := O.LineSlot;
  Result.LineColor := O.LineColor;
  Result.LineWidth := O.LineWidth;
  Result.LineDash := O.LineDash;
  Result.HasAdj := O.HasAdj;
  Result.Adj[0] := O.Adj[0];
  Result.Adj[1] := O.Adj[1];
  Result.ImageData := O.ImageData;
  Result.ImageMime := O.ImageMime;
  Result.ImagePxW := O.ImagePxW;
  Result.ImagePxH := O.ImagePxH;
  Result.Alt := O.Alt;
  Result.MediaStart := O.MediaStart;
  Result.MediaEnd := O.MediaEnd;
  Result.ColSpan := O.ColSpan;
  Result.RowSpan := O.RowSpan;
  Result.Covered := O.Covered;
  Result.Rotation := O.Rotation;
  Result.Group := O.Group;
  Result.GroupUp := O.GroupUp;
  Result.FlipH := O.FlipH;
  Result.FlipV := O.FlipV;
  Result.Rows := O.Rows;
  Result.Cols := O.Cols;
  Result.ColW := Copy(O.ColW);
  Result.RowMin := Copy(O.RowMin);
  if O.Cells <> nil then
    for i := 0 to O.Cells.Count - 1 do
    begin
      Result.Cells.Add(CloneObject(TSlideObject(O.Cells[i])));
      TSlideObject(Result.Cells[i]).Owner := Result;
    end;
  if O.Text <> nil then
  begin
    Result.Text.Free;
    Result.Text := NewFrameDoc;
    SetLength(a, O.Text.ParaCount);
    for i := 0 to High(a) do a[i] := O.Text.ParaAt(i);
    Result.Text.ReplaceAll(a);
    Result.Text.ClearUndo;
  end;
end;

function TDeck.CloneSlide(S: TSlide): TSlide;
var
  i: Integer;
  a: TParaArray;
begin
  Result := TSlide.Create;
  Result.Master := S.Master;
  Result.Layout := S.Layout;
  Result.Hidden := S.Hidden;
  Result.Section := S.Section;
  Result.TransKind := S.TransKind;
  Result.TransDir := S.TransDir;
  Result.TransSpeed := S.TransSpeed;
  Result.AdvanceSecs := S.AdvanceSecs;
  Result.HasBg := S.HasBg;
  Result.Bg := S.Bg;
  Result.BgSlot := S.BgSlot;
  Result.BgGrad := S.BgGrad;
  Result.BgImage := S.BgImage;
  Result.BgImageMime := S.BgImageMime;
  Result.Tag := S.Tag;
  for i := 0 to S.Objects.Count - 1 do Result.Objects.Add(CloneObject(TSlideObject(S.Objects[i])));
  Result.Notes.Free;
  Result.Notes := NewFrameDoc;
  SetLength(a, S.Notes.ParaCount);
  for i := 0 to High(a) do a[i] := S.Notes.ParaAt(i);
  Result.Notes.ReplaceAll(a);
  Result.Notes.ClearUndo;
end;

function TDeck.CloneMaster(M: TMaster): TMaster;
var
  i, j: Integer;
begin
  Result := TMaster.Create(M.Name);
  Result.Background := M.Background;
  Result.BackgroundSlot := M.BackgroundSlot;
  Result.BgGrad := M.BgGrad;
  Result.BgImage := M.BgImage;
  Result.BgImageMime := M.BgImageMime;
  Result.HasTextColor := M.HasTextColor;
  Result.TextColor := M.TextColor;
  Result.TextColorSlot := M.TextColorSlot;
  for i := 0 to M.Decor.Count - 1 do Result.Decor.Add(CloneObject(TSlideObject(M.Decor[i])));
  SetLength(Result.Layouts, Length(M.Layouts));
  for i := 0 to High(M.Layouts) do
  begin
    Result.Layouts[i].Name := M.Layouts[i].Name;
    SetLength(Result.Layouts[i].Places, Length(M.Layouts[i].Places));
    for j := 0 to High(M.Layouts[i].Places) do Result.Layouts[i].Places[j] := M.Layouts[i].Places[j];
  end;
end;

procedure TDeck.AdoptMaster(M: TMaster);
begin
  FMasters.Add(M);
end;

function TDeck.SnapshotSlides: TObjectList;
var
  i: Integer;
  h: TRichDoc;
begin
  Result := TObjectList.Create(True);
  for i := 0 to SlideCount - 1 do Result.Add(CloneSlide(Slides[i]));
  for i := 0 to MasterCount - 1 do Result.Add(CloneMaster(Masters[i]));
  Result.Add(TThemeSnap.Create);
  TThemeSnap(Result[Result.Count - 1]).Theme := Theme;
  { the last item holds the style sheet of that moment, in a document of its own }
  h := TRichDoc.Create;
  h.ApplyStyleSheet(Styles.StyleSheet, nil);
  h.DefaultAttrs := Styles.DefaultAttrs;
  h.DefaultStyle := Styles.DefaultStyle;
  Result.Add(h);
end;

procedure TDeck.RestoreSlides(L: TObjectList);
var
  i: Integer;
  h: TRichDoc;
begin
  FSlides.Clear;
  L.OwnsObjects := False;
  if (L.Count > 0) and (L[L.Count - 1] is TRichDoc) then
  begin
    h := TRichDoc(L[L.Count - 1]);
    Styles.ApplyStyleSheet(h.StyleSheet, nil);
    Styles.DefaultAttrs := h.DefaultAttrs;
    Styles.DefaultStyle := h.DefaultStyle;
    Styles.ClearUndo;
    h.Free;
    L.Delete(L.Count - 1);
  end;
  { masters come after the slides (and before the style sheet, which is gone by now) }
  for i := 0 to L.Count - 1 do
    if L[i] is TMaster then begin FMasters.Clear; Break; end;
  for i := 0 to L.Count - 1 do
    if L[i] is TMaster then FMasters.Add(L[i])
    else if L[i] is TThemeSnap then
    begin
      Theme := TThemeSnap(L[i]).Theme;
      L[i].Free;
    end
    else FSlides.Add(L[i]);
  L.Clear;
end;

procedure TDeck.ApplyStyleSheet(const Sheet: TStyleDefArray; const Renames: TStyleRenames);
var
  i, j, k: Integer;
  m: TMaster;
begin
  Styles.ApplyStyleSheet(Sheet, Renames);
  Styles.ClearUndo;
  for i := 0 to SlideCount - 1 do
  begin
    for j := 0 to Slides[i].Objects.Count - 1 do
      for k := 0 to TSlideObject(Slides[i].Objects[j]).FrameCount - 1 do
        TSlideObject(Slides[i].Objects[j]).FrameText(k).ApplyStyleSheet(Sheet, Renames);
    Slides[i].Notes.ApplyStyleSheet(Sheet, Renames);
  end;
  for i := 0 to MasterCount - 1 do
  begin
    m := Masters[i];
    for j := 0 to m.Decor.Count - 1 do
      if TSlideObject(m.Decor[j]).Text <> nil then TSlideObject(m.Decor[j]).Text.ApplyStyleSheet(Sheet, Renames);
  end;
  SyncStyles;
end;

procedure TDeck.InsertSlideAt(Index: Integer; S: TSlide);
begin
  if (Index < 0) or (Index >= FSlides.Count) then FSlides.Add(S) else FSlides.Insert(Index, S);
end;

procedure TDeck.ClearContent;
begin
  FSlides.Clear;
  FMasters.Clear;
end;

procedure TDeck.DeleteSlide(Index: Integer);
begin
  FSlides.Delete(Index);
end;

procedure TDeck.MoveSlide(From, To_: Integer);
begin
  FSlides.Move(From, To_);
end;

function TDeck.AddText(S: TSlide; const R: TRect100; const Style: string): TSlideObject;
begin
  Result := TSlideObject.Create(okText);
  Result.HasGeom := True;
  Result.Geom := R;
  PrepareFrame(Result);
  Result.Text.SetParaStyle(0, 0, Style);
  Result.Text.ClearUndo;
  S.Objects.Add(Result);
end;

function TDeck.AddShape(S: TSlide; Kind: TObjKind; const R: TRect100): TSlideObject;
begin
  Result := TSlideObject.Create(Kind);
  Result.HasGeom := True;
  Result.Geom := R;
  Result.HasFill := True;
  Result.FillColor := Theme.Colors[2];
  Result.FillSlot := 2;
  S.Objects.Add(Result);
end;

function TDeck.AddMedia(S: TSlide; const Data: RawByteString; const Mime, AName: string; const R: TRect100): TSlideObject;
begin
  Result := TSlideObject.Create(okMedia);
  Result.HasGeom := True;
  Result.Geom := R;
  Result.ImageData := Data;
  Result.ImageMime := Mime;
  Result.Alt := AName;
  S.Objects.Add(Result);
end;

function TDeck.AddPicture(S: TSlide; const Data: RawByteString; const R: TRect100; const Alt: string): TSlideObject;
begin
  Result := TSlideObject.Create(okPicture);
  Result.HasGeom := True;
  Result.Geom := R;
  Result.ImageData := Data;
  Result.Alt := Alt;
  if (Length(Data) > 8) and (Copy(Data, 2, 3) = 'PNG') then Result.ImageMime := 'image/png'
  else Result.ImageMime := 'image/jpeg';
  S.Objects.Add(Result);
end;

function TDeck.FracToRect(const F: TFracRect): TRect100;
begin
  Result.X := Round(F.L * Width / FracOne);
  Result.Y := Round(F.T * Height / FracOne);
  Result.W := Round(F.W * Width / FracOne);
  Result.H := Round(F.H * Height / FracOne);
end;

function TDeck.PlaceOf(O: TSlideObject; S: TSlide; out P: TPlaceholderDef): Boolean;
var
  m: TMaster;
  li, i: Integer;
begin
  Result := False;
  if O.Placeholder = '' then Exit;
  m := FindMaster(S.Master);
  if (m = nil) or not m.FindLayout(S.Layout, li) then Exit;
  for i := 0 to High(m.Layouts[li].Places) do
    if (m.Layouts[li].Places[i].Kind = O.Placeholder) and (m.Layouts[li].Places[i].Index = O.PhIndex) then
    begin
      P := m.Layouts[li].Places[i];
      Exit(True);
    end;
end;

function TDeck.RectOf(S: TSlide; O: TSlideObject): TRect100;
var
  p: TPlaceholderDef;
begin
  if O.HasGeom or not PlaceOf(O, S, p) then Exit(O.Geom);
  Result := FracToRect(p.Geom);
end;

function TDeck.FrameTextWidthTw(S: TSlide; O: TSlideObject): Integer;
begin
  Result := Mm100ToTwips(Max(RectOf(S, O).W - 2 * O.Inset, 100));
end;

procedure TDeck.SetSize(NewW, NewH: Integer; ScaleContent: Boolean);
var
  i, j, k: Integer;
  sx, sy: Double;
  o: TSlideObject;
  procedure Scale(var R: TRect100);
  begin
    R.X := Round(R.X * sx); R.W := Round(R.W * sx);
    R.Y := Round(R.Y * sy); R.H := Round(R.H * sy);
  end;
begin
  sx := NewW / Width;
  sy := NewH / Height;
  if ScaleContent then
  begin
    for i := 0 to SlideCount - 1 do
      for j := 0 to Slides[i].Objects.Count - 1 do
      begin
        o := TSlideObject(Slides[i].Objects[j]);
        if o.HasGeom then Scale(o.Geom);
        if o.Kind = okTable then
        begin
          for k := 0 to High(o.ColW) do o.ColW[k] := Round(o.ColW[k] * sx);
          for k := 0 to High(o.RowMin) do o.RowMin[k] := Round(o.RowMin[k] * sy);
        end;
      end;
    for i := 0 to MasterCount - 1 do
      for k := 0 to Masters[i].Decor.Count - 1 do
      begin
        o := TSlideObject(Masters[i].Decor[k]);
        Scale(o.Geom);
      end;
  end;
  Width := NewW;
  Height := NewH;
end;

end.
