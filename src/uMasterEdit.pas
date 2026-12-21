unit uMasterEdit;
{$mode objfpc}{$H+}
{ Editing a master and its layouts, with the same editor as for slides. The master is copied into a scratch deck:
  slide 0 shows what every slide of the master has behind it (the decor and the background); each of the other slides is
  one layout, with a frame for each placeholder at the place the layout gives. Moving and resizing frames, changing their
  style, adding and removing them is done as on any slide. Commit writes the result back into the master of the real
  deck (and renames or replaces the layouts of the slides that use them). No GUI. }

interface

uses SysUtils, Classes, Contnrs, uRich, uSlide;

const
  EditMasterName = 'edit';         { master of slide 0: no decor, so the decor can be edited as objects }
  WorkMasterName = 'work';         { master of the layout slides: has the decor }

type
  TMasterSession = class
  private
    FReal: TDeck;
    FMaster: TMaster;
    FRealName: string;
    FScratch: TDeck;
    FOrig: TStringList;            { the names the layouts have in the real master; a slide's Tag is 1 + its place here, 0 for a new one }
    function MakeLayoutSlide(const LName: string; const Places: TPlaceholderArray): TSlide;
    function EditM: TMaster;
    function WorkM: TMaster;
  public
    constructor Create(ADeck: TDeck; AMasterIndex: Integer);
    destructor Destroy; override;
    property Scratch: TDeck read FScratch;
    property MasterName: string read FRealName;
    function LayoutCount: Integer;
    function LayoutName(I: Integer): string;
    function SlideOfLayout(I: Integer): Integer;       { index of its slide in Scratch }
    function LayoutOfSlide(S: Integer): Integer;       { -1 for slide 0 }
    procedure SyncDecor;                                { after the decor (slide 0) was edited }
    function Background: Cardinal;
    function BackgroundSlot: Integer;
    { the text colour of the master (On = False: the styles' own) }
    function TextColorOn: Boolean;
    function TextColor: Cardinal;
    function TextColorSlot: Integer;
    procedure SetTextColor(On: Boolean; C: Cardinal; Slot: Integer);
    { a dark master: the background is the theme's Text colour and the text its Background colour; or back }
    function IsDark: Boolean;
    procedure SetDark(Dark: Boolean);
    procedure SetBackground(C: Cardinal; Slot: Integer);
    function AddLayout(const LName: string; CopyOf: Integer): Integer;     { returns its layout number }
    procedure RenameLayout(I: Integer; const NewName: string);
    procedure DeleteLayout(I: Integer);
    function UniqueName(const Base: string): string;
    function AddPlaceholder(LayoutIdx: Integer; const Kind: string): TSlideObject;
    procedure Commit;
  end;

{ the text of a new placeholder frame: a prompt, or for the number and the date a field }
procedure FillPrompt(Deck: TDeck; O: TSlideObject; const Kind, Style: string);
function PromptFor(const Kind: string): string;
function DefaultStyleFor(const Kind: string): string;
function DefaultFracFor(const Kind: string): TFracRect;

implementation

procedure FillPrompt(Deck: TDeck; O: TSlideObject; const Kind, Style: string);
begin
  if (Kind = 'number') or (Kind = 'date') then
  begin
    Deck.SetText(O, '', Style);
    if Kind = 'number' then O.Text.InsertField(DocPos(0, 0), fkPage, EmptyFormat)
    else O.Text.InsertField(DocPos(0, 0), fkDate, EmptyFormat);
    O.Text.ClearUndo;
  end
  else Deck.SetText(O, PromptFor(Kind), Style);
end;

function PromptFor(const Kind: string): string;
begin
  if Kind = 'title' then Result := 'Click to edit the title'
  else if Kind = 'subtitle' then Result := 'Click to edit the subtitle'
  else if Kind = 'body' then Result := 'Text level 1'#10'Text level 2'#10'Text level 3'
  else if Kind = 'footer' then Result := 'Footer'
  else if Kind = 'number' then Result := '#'
  else Result := Kind;
end;

function DefaultStyleFor(const Kind: string): string;
begin
  if Kind = 'title' then Result := 'Title'
  else if Kind = 'subtitle' then Result := 'Subtitle'
  else if Kind = 'body' then Result := 'Body 1'
  else if (Kind = 'footer') or (Kind = 'number') or (Kind = 'date') then Result := 'Footer'
  else Result := 'Normal';
end;

function DefaultFracFor(const Kind: string): TFracRect;
begin
  if Kind = 'title' then Result := Frac(500, 500, 9000, 1700)
  else if Kind = 'subtitle' then Result := Frac(1500, 5700, 7000, 1800)
  else if Kind = 'body' then Result := Frac(500, 2400, 9000, 7000)
  else if Kind = 'footer' then Result := Frac(500, 9200, 6000, 600)
  else if Kind = 'number' then Result := Frac(8000, 9200, 1500, 600)
  else if Kind = 'date' then Result := Frac(3000, 9200, 3000, 600)
  else Result := Frac(2500, 2500, 5000, 5000);
end;

constructor TMasterSession.Create(ADeck: TDeck; AMasterIndex: Integer);
var
  i: Integer;
  e, w: TMaster;
  s0: TSlide;
begin
  inherited Create;
  FReal := ADeck;
  FMaster := ADeck.Masters[AMasterIndex];
  FRealName := FMaster.Name;
  FOrig := TStringList.Create;
  FScratch := TDeck.Create;
  FScratch.ClearContent;
  FScratch.Width := ADeck.Width;
  FScratch.Height := ADeck.Height;
  FScratch.Theme := ADeck.Theme;
  FScratch.Styles.ApplyStyleSheet(ADeck.Styles.StyleSheet, nil);
  FScratch.Styles.DefaultAttrs := ADeck.Styles.DefaultAttrs;
  FScratch.Styles.DefaultStyle := ADeck.Styles.DefaultStyle;
  FScratch.Styles.ClearUndo;
  e := FScratch.AddMaster(EditMasterName);
  w := FScratch.AddMaster(WorkMasterName);
  e.Background := FMaster.Background;
  w.Background := FMaster.Background;
  e.BackgroundSlot := FMaster.BackgroundSlot;
  w.BackgroundSlot := FMaster.BackgroundSlot;
  e.BgGrad := FMaster.BgGrad; w.BgGrad := FMaster.BgGrad;
  e.BgImage := FMaster.BgImage; w.BgImage := FMaster.BgImage;
  e.BgImageMime := FMaster.BgImageMime; w.BgImageMime := FMaster.BgImageMime;
  e.HasTextColor := FMaster.HasTextColor;
  e.TextColor := FMaster.TextColor;
  e.TextColorSlot := FMaster.TextColorSlot;
  w.HasTextColor := FMaster.HasTextColor;
  w.TextColor := FMaster.TextColor;
  w.TextColorSlot := FMaster.TextColorSlot;
  { slide 0: the decor as objects }
  s0 := TSlide.Create;
  s0.Master := EditMasterName;
  s0.Layout := '';
  for i := 0 to FMaster.Decor.Count - 1 do s0.Objects.Add(FScratch.CloneObject(TSlideObject(FMaster.Decor[i])));
  FScratch.AdoptSlide(s0);
  for i := 0 to High(FMaster.Layouts) do
  begin
    s0 := MakeLayoutSlide(FMaster.Layouts[i].Name, FMaster.Layouts[i].Places);
    s0.Tag := i + 1;
    FScratch.AdoptSlide(s0);
    FOrig.Add(FMaster.Layouts[i].Name);
  end;
  SyncDecor;
  FScratch.SyncStyles;
end;

destructor TMasterSession.Destroy;
begin
  FScratch.Free;
  FOrig.Free;
  inherited Destroy;
end;

function TMasterSession.EditM: TMaster;
begin
  Result := FScratch.FindMaster(EditMasterName);
end;

function TMasterSession.WorkM: TMaster;
begin
  Result := FScratch.FindMaster(WorkMasterName);
end;

function TMasterSession.MakeLayoutSlide(const LName: string; const Places: TPlaceholderArray): TSlide;
var
  i: Integer;
  o: TSlideObject;
  pd: TPlaceholderDef;
begin
  Result := TSlide.Create;
  Result.Master := WorkMasterName;
  Result.Layout := LName;
  for i := 0 to High(Places) do
  begin
    pd := Places[i];
    o := TSlideObject.Create(okText);
    o.Placeholder := pd.Kind;
    o.PhIndex := pd.Index;
    o.Name := pd.Kind;
    o.Anchor := pd.Anchor;
    o.PlaceOptional := pd.Optional;
    o.Autofit := True;
    o.HasGeom := True;
    o.Geom := FScratch.FracToRect(pd.Geom);
    FScratch.PrepareFrame(o);
    FillPrompt(FScratch, o, pd.Kind, pd.Style);
    Result.Objects.Add(o);
  end;
end;

function TMasterSession.LayoutCount: Integer;
begin
  Result := FScratch.SlideCount - 1;
end;

function TMasterSession.LayoutName(I: Integer): string;
begin
  Result := FScratch.Slides[I + 1].Layout;
end;

function TMasterSession.SlideOfLayout(I: Integer): Integer;
begin
  Result := I + 1;
end;

function TMasterSession.LayoutOfSlide(S: Integer): Integer;
begin
  Result := S - 1;
end;

procedure TMasterSession.SyncDecor;
var
  i: Integer;
  w: TMaster;
begin
  w := WorkM;
  w.Decor.Clear;
  for i := 0 to FScratch.Slides[0].Objects.Count - 1 do
    w.Decor.Add(FScratch.CloneObject(TSlideObject(FScratch.Slides[0].Objects[i])));
end;

function TMasterSession.Background: Cardinal;
begin
  Result := EditM.Background;
end;

function TMasterSession.TextColorOn: Boolean;
begin
  Result := EditM.HasTextColor;
end;

function TMasterSession.TextColor: Cardinal;
begin
  Result := EditM.TextColor;
end;

function TMasterSession.TextColorSlot: Integer;
begin
  Result := EditM.TextColorSlot;
end;

procedure TMasterSession.SetTextColor(On: Boolean; C: Cardinal; Slot: Integer);
begin
  if On and (Slot >= 0) then C := FScratch.Theme.Colors[Slot];
  EditM.HasTextColor := On;
  EditM.TextColor := C;
  EditM.TextColorSlot := Slot;
  WorkM.HasTextColor := On;
  WorkM.TextColor := C;
  WorkM.TextColorSlot := Slot;
  FScratch.SyncStyles;
end;

function TMasterSession.IsDark: Boolean;
begin
  Result := (EditM.BackgroundSlot = 0) and EditM.HasTextColor and (EditM.TextColorSlot = 1);
end;

procedure TMasterSession.SetDark(Dark: Boolean);
begin
  if Dark then
  begin
    SetBackground(FScratch.Theme.Colors[0], 0);
    SetTextColor(True, FScratch.Theme.Colors[1], 1);
  end
  else
  begin
    SetBackground(FScratch.Theme.Colors[1], 1);
    SetTextColor(False, 0, -1);
  end;
end;

function TMasterSession.BackgroundSlot: Integer;
begin
  Result := EditM.BackgroundSlot;
end;

procedure TMasterSession.SetBackground(C: Cardinal; Slot: Integer);
begin
  if Slot >= 0 then C := FScratch.Theme.Colors[Slot];
  EditM.Background := C;
  WorkM.Background := C;
  EditM.BackgroundSlot := Slot;
  WorkM.BackgroundSlot := Slot;
  EditM.BgGrad.Active := False; WorkM.BgGrad.Active := False;      { a colour chosen replaces a gradient or picture }
  EditM.BgImage := ''; WorkM.BgImage := '';
end;

function TMasterSession.UniqueName(const Base: string): string;
var
  n, i: Integer;
  ok: Boolean;
begin
  Result := Base;
  n := 1;
  repeat
    ok := True;
    for i := 0 to LayoutCount - 1 do
      if SameText(LayoutName(i), Result) then begin ok := False; Break; end;
    if not ok then begin Inc(n); Result := Base + ' ' + IntToStr(n); end;
  until ok;
end;

function TMasterSession.AddLayout(const LName: string; CopyOf: Integer): Integer;
var
  s, src: TSlide;
begin
  src := nil;
  if (CopyOf >= 0) and (CopyOf < LayoutCount) then src := FScratch.Slides[CopyOf + 1];
  if src <> nil then
  begin
    s := FScratch.CloneSlide(src);
    s.Layout := UniqueName(LName);
    s.Tag := 0;
  end
  else
  begin
    s := MakeLayoutSlide(UniqueName(LName), nil);     { a new layout starts with a title (added below) }
  end;
  s.Master := WorkMasterName;
  FScratch.AdoptSlide(s);
  Result := LayoutCount - 1;
  if src = nil then AddPlaceholder(Result, 'title');
end;

procedure TMasterSession.RenameLayout(I: Integer; const NewName: string);
begin
  if (I < 0) or (I >= LayoutCount) or (Trim(NewName) = '') then Exit;
  FScratch.Slides[I + 1].Layout := Trim(NewName);
end;

procedure TMasterSession.DeleteLayout(I: Integer);
begin
  if (I < 0) or (I >= LayoutCount) or (LayoutCount <= 1) then Exit;
  FScratch.DeleteSlide(I + 1);
end;

function TMasterSession.AddPlaceholder(LayoutIdx: Integer; const Kind: string): TSlideObject;
var
  s: TSlide;
  idx, k: Integer;
begin
  s := FScratch.Slides[LayoutIdx + 1];
  idx := 0;
  while s.FindPlaceholder(Kind, idx) <> nil do Inc(idx);
  Result := TSlideObject.Create(okText);
  Result.Placeholder := Kind;
  Result.PhIndex := idx;
  Result.PlaceOptional := (Kind = 'footer') or (Kind = 'number') or (Kind = 'date');
  Result.Name := Kind;
  Result.Autofit := True;
  Result.HasGeom := True;
  Result.Geom := FScratch.FracToRect(DefaultFracFor(Kind));
  if idx > 0 then
  begin
    k := idx * 400;
    Result.Geom.X := Result.Geom.X + k;
    Result.Geom.Y := Result.Geom.Y + k;
  end;
  FScratch.PrepareFrame(Result);
  FillPrompt(FScratch, Result, Kind, DefaultStyleFor(Kind));
  s.Objects.Add(Result);
  FScratch.SyncSlide(s);
end;

procedure TMasterSession.Commit;
var
  i, j, k: Integer;
  s: TSlide;
  o: TSlideObject;
  r: TRect100;
  pd: TPlaceholderDef;
  li: Integer;
  newNames: TStringList;
  rs: TSlide;
  found: Boolean;
begin
  FMaster.Background := EditM.Background;
  FMaster.BackgroundSlot := EditM.BackgroundSlot;
  FMaster.BgGrad := EditM.BgGrad;
  FMaster.BgImage := EditM.BgImage;
  FMaster.BgImageMime := EditM.BgImageMime;
  FMaster.HasTextColor := EditM.HasTextColor;
  FMaster.TextColor := EditM.TextColor;
  FMaster.TextColorSlot := EditM.TextColorSlot;
  FMaster.Decor.Clear;
  for i := 0 to FScratch.Slides[0].Objects.Count - 1 do
    FMaster.Decor.Add(FReal.CloneObject(TSlideObject(FScratch.Slides[0].Objects[i])));
  SetLength(FMaster.Layouts, 0);
  newNames := TStringList.Create;
  try
    for i := 0 to LayoutCount - 1 do
    begin
      s := FScratch.Slides[i + 1];
      li := FMaster.AddLayout(s.Layout);
      newNames.Add(s.Layout);
      for j := 0 to s.Objects.Count - 1 do
      begin
        o := TSlideObject(s.Objects[j]);
        if o.Placeholder = '' then Continue;
        r := FScratch.RectOf(s, o);
        pd.Kind := o.Placeholder;
        pd.Index := o.PhIndex;
        pd.Geom := Frac(Round(r.X * FracOne / FScratch.Width), Round(r.Y * FracOne / FScratch.Height),
          Round(r.W * FracOne / FScratch.Width), Round(r.H * FracOne / FScratch.Height));
        if (o.Text <> nil) and (o.Text.ParaCount > 0) then pd.Style := o.Text.ParaStyleName(0) else pd.Style := 'Normal';
        pd.Anchor := o.Anchor;
        FMaster.AddPlace(li, pd.Kind, pd.Index, pd.Geom.L, pd.Geom.T, pd.Geom.W, pd.Geom.H, pd.Style, pd.Anchor, o.PlaceOptional);
      end;
    end;
    { the slides that use a layout that was renamed follow it; those whose layout is gone take the first one }
    for k := 0 to FReal.SlideCount - 1 do
    begin
      rs := FReal.Slides[k];
      if rs.Master <> FRealName then Continue;
      found := False;
      for i := 0 to LayoutCount - 1 do
      begin
        li := FScratch.Slides[i + 1].Tag;
        if (li > 0) and (li <= FOrig.Count) and SameText(FOrig[li - 1], rs.Layout) then
        begin
          rs.Layout := newNames[i];
          found := True;
          Break;
        end;
      end;
      if not found and (newNames.Count > 0) then rs.Layout := newNames[0];
    end;
    { from now on the names are the real ones }
    FOrig.Clear;
    for i := 0 to LayoutCount - 1 do
    begin
      FOrig.Add(newNames[i]);
      FScratch.Slides[i + 1].Tag := i + 1;
    end;
  finally
    newNames.Free;
  end;
end;

end.
