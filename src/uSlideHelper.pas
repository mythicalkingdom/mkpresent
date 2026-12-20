unit uSlideHelper;
{$mode objfpc}{$H+}
{ What a helper's answer becomes in a deck: slides. A helper that answers with "paragraphs" (as for MKWrite) gets them
  split across slides as the user chose; a helper that answers with "slides" decides the breaks itself. Every paragraph
  keeps the Source the helper gave it (who made it, with which action and data), so "Edit Helper Text" can find all the
  slides of one insertion again and rebuild them. No GUI. }

interface

uses SysUtils, Classes, uRich, uSlide, uHelper;

type
  TSplitMode = (smOneSlide, smPerParagraph, smPerCount);

  TSplitOptions = record
    Mode: TSplitMode;
    Count: Integer;           { smPerCount: paragraphs on a slide }
    Layout: string;           { the layout of the slides made from "paragraphs" }
  end;

function DefaultSplitOptions: TSplitOptions;
{ new slides before Index (at the end when Index is past the last one); returns the first one's index and how many }
function InsertHelperSlides(Deck: TDeck; Index: Integer; const Res: THelperResult; const Opt: TSplitOptions; out Count: Integer): Boolean;
{ the slides around slide Index that carry the same helper source: the passage a helper inserted; False when slide Index has none }
function SourceSlideRange(Deck: TDeck; Index: Integer; out First, Last: Integer; out Source: string): Boolean;
{ the paragraphs of text frames as a list, for a layout name that exists in the master of the slide being made }
function FindLayoutName(Deck: TDeck; const Master, Wanted: string): string;

implementation

function DefaultSplitOptions: TSplitOptions;
begin
  Result.Mode := smPerParagraph;
  Result.Count := 2;
  Result.Layout := 'Scripture';
end;

function FindLayoutName(Deck: TDeck; const Master, Wanted: string): string;
var
  m: TMaster;
  i: Integer;
begin
  Result := 'Title and Body';
  m := Deck.FindMaster(Master);
  if m = nil then Exit;
  if m.FindLayout(Wanted, i) then Result := m.Layouts[i].Name
  else if m.FindLayout('Title and Body', i) then Result := m.Layouts[i].Name
  else if Length(m.Layouts) > 0 then Result := m.Layouts[0].Name;
end;

procedure PutParas(Deck: TDeck; O: TSlideObject; const Paras: TParaArray);
begin
  if (O = nil) or (O.Text = nil) or (Length(Paras) = 0) then Exit;
  O.Text.ReplaceAll(Paras);
  Deck.PrepareFrame(O);
end;

function FirstText(S: TSlide; const Kind: string): TSlideObject;
begin
  Result := S.FindPlaceholder(Kind, 0);
  if (Result = nil) and (Kind = 'body') then Result := S.FindPlaceholder('subtitle', 0);
end;

function InsertHelperSlides(Deck: TDeck; Index: Integer; const Res: THelperResult; const Opt: TSplitOptions; out Count: Integer): Boolean;
var
  mname, ln: string;
  s: TSlide;
  at, i, j, k, per: Integer;
  chunk: TParaArray;
  o: TSlideObject;
  m: TMaster;
begin
  Count := 0;
  Result := False;
  if Deck.MasterCount = 0 then Exit;
  mname := Deck.Masters[0].Name;
  if (Deck.SlideCount > 0) and (Index > 0) and (Index <= Deck.SlideCount) then mname := Deck.Slides[Index - 1].Master;
  m := Deck.FindMaster(mname);
  if m = nil then m := Deck.Masters[0];
  at := Index;
  if (at < 0) or (at > Deck.SlideCount) then at := Deck.SlideCount;
  Deck.SyncStyles;

  if Length(Res.Slides) > 0 then
  begin
    for i := 0 to High(Res.Slides) do
    begin
      ln := FindLayoutName(Deck, m.Name, Res.Slides[i].Layout);
      s := Deck.AddSlide(m.Name, ln, at + Count);
      for j := 0 to High(Res.Slides[i].Places) do
        PutParas(Deck, FirstText(s, Res.Slides[i].Places[j].Kind), Res.Slides[i].Places[j].Paras);
      if Length(Res.Slides[i].Notes) > 0 then
      begin
        s.Notes.ReplaceAll(Res.Slides[i].Notes);
        Deck.PrepareDoc(s.Notes);
      end;
      Inc(Count);
    end;
    Deck.SyncStyles;
    Exit(True);
  end;

  if Length(Res.Paras) = 0 then Exit;
  ln := FindLayoutName(Deck, m.Name, Opt.Layout);
  case Opt.Mode of
    smOneSlide: per := Length(Res.Paras);
    smPerParagraph: per := 1;
  else
    per := Opt.Count;
    if per < 1 then per := 1;
  end;
  i := 0;
  while i < Length(Res.Paras) do
  begin
    k := Length(Res.Paras) - i;
    if k > per then k := per;
    SetLength(chunk, k);
    for j := 0 to k - 1 do chunk[j] := Res.Paras[i + j];
    s := Deck.AddSlide(m.Name, ln, at + Count);
    o := FirstText(s, 'body');
    if o = nil then o := Deck.AddText(s, Rect100(Deck.Width div 10, Deck.Height div 5, Deck.Width * 8 div 10, Deck.Height * 6 div 10), 'Normal');
    PutParas(Deck, o, chunk);
    Inc(Count);
    Inc(i, k);
  end;
  Deck.SyncStyles;
  Result := True;
end;

function SourceOfSlide(S: TSlide): string;
var
  j, p: Integer;
  o: TSlideObject;
begin
  Result := '';
  for j := 0 to S.Objects.Count - 1 do
  begin
    o := TSlideObject(S.Objects[j]);
    if o.Text = nil then Continue;
    for p := 0 to o.Text.ParaCount - 1 do
      if o.Text.ParaSource(p) <> '' then Exit(o.Text.ParaSource(p));
  end;
end;

function SourceSlideRange(Deck: TDeck; Index: Integer; out First, Last: Integer; out Source: string): Boolean;
begin
  First := Index;
  Last := Index;
  Source := '';
  Result := False;
  if (Index < 0) or (Index >= Deck.SlideCount) then Exit;
  Source := SourceOfSlide(Deck.Slides[Index]);
  if Source = '' then Exit;
  while (First > 0) and (SourceOfSlide(Deck.Slides[First - 1]) = Source) do Dec(First);
  while (Last < Deck.SlideCount - 1) and (SourceOfSlide(Deck.Slides[Last + 1]) = Source) do Inc(Last);
  Result := True;
end;

end.
