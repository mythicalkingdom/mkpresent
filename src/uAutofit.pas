unit uAutofit;
{$mode objfpc}{$H+}
{ "Shrink text on overflow": a text frame whose text is taller than the frame gets a scale below 1 that makes it fit.
  The text itself is not changed: the layout measures every font at Scale times its size (TScaledMeasurer), and whoever
  draws the lines draws the fonts at the same scale (ScaledAttrs). The editor, the PDF and (later) the PPTX export use
  the same search, so they agree. The spacing between paragraphs is not scaled. }

interface

uses SysUtils, Math, uRich, uLayout;

const
  MinFitScale = 0.3;

type
  TScaledMeasurer = class(TTextMeasurer)
  private
    FInner: TTextMeasurer;
    FScale: Double;
  public
    constructor Create(AInner: TTextMeasurer; AScale: Double);
    function Width(const a: TCharAttrs; const s: UnicodeString): Integer; override;
    procedure Metrics(const a: TCharAttrs; out Asc, Desc: Integer); override;
    property Scale: Double read FScale;
  end;

function ScaleHalfPt(HalfPt: Integer; Scale: Double): Integer;
function ScaledAttrs(const a: TCharAttrs; Scale: Double): TCharAttrs;
{ the largest scale (at most 1) at which Doc, laid out as one strip at its page width, is no taller than AvailH pixels;
  MinFitScale when even that is too tall }
function FitScale(Doc: TRichDoc; Base: TTextMeasurer; AvailH: Integer): Double;

implementation

constructor TScaledMeasurer.Create(AInner: TTextMeasurer; AScale: Double);
begin
  inherited Create;
  FInner := AInner;
  FScale := AScale;
end;

function ScaleHalfPt(HalfPt: Integer; Scale: Double): Integer;
begin
  if Scale >= 0.9999 then Exit(HalfPt);
  Result := Max(2, Round(HalfPt * Scale));
end;

function ScaledAttrs(const a: TCharAttrs; Scale: Double): TCharAttrs;
begin
  Result := a;
  Result.SizeHalfPt := ScaleHalfPt(a.SizeHalfPt, Scale);
end;

function TScaledMeasurer.Width(const a: TCharAttrs; const s: UnicodeString): Integer;
begin
  Result := FInner.Width(ScaledAttrs(a, FScale), s);
end;

procedure TScaledMeasurer.Metrics(const a: TCharAttrs; out Asc, Desc: Integer);
begin
  FInner.Metrics(ScaledAttrs(a, FScale), Asc, Desc);
end;

function Fits(Doc: TRichDoc; Base: TTextMeasurer; AvailH: Integer; Scale: Double): Boolean;
var
  m: TScaledMeasurer;
  lay: TLayout;
begin
  m := TScaledMeasurer.Create(Base, Scale);
  lay := TLayout.Create(Doc, m);
  try
    lay.Flat := True;
    lay.SpaceScale := Scale;
    lay.Run;
    Result := lay.PageH <= AvailH;
  finally
    lay.Free;
    m.Free;
  end;
end;

function FitScale(Doc: TRichDoc; Base: TTextMeasurer; AvailH: Integer): Double;
var
  lo, hi, mid: Double;
  i: Integer;
begin
  if Fits(Doc, Base, AvailH, 1.0) then Exit(1.0);
  lo := MinFitScale;
  if not Fits(Doc, Base, AvailH, lo) then Exit(lo);
  hi := 1.0;
  for i := 1 to 7 do
  begin
    mid := (lo + hi) / 2;
    if Fits(Doc, Base, AvailH, mid) then lo := mid else hi := mid;
  end;
  Result := Floor(lo * 100) / 100;
  if Result < MinFitScale then Result := MinFitScale;
end;

end.
