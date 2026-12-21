unit uSlidePdf;
{$mode objfpc}{$H+}
{ PDF export of a deck: one page per slide, the page as big as the slide. Text frames are laid out with uLayout (as a
  flat strip as wide as the frame), measured with the real TrueType fonts they are written with, the same way
  MKWrite's uPdf does it for pages.

  TECH DEBT: the font lookup, the measurer and the line drawing below are adapted copies of the private parts of
  mkwrite's uPdf. They are to be replaced by the shared unit when the common source folder exists (docs/DESIGN.md). }

interface

uses SysUtils, Classes, uPdf, uRich, uLayout, uSlide, uFontMeasure, uMedia, uShapes, uRotate, uRotImage, uGradient, FPReadPNG;

type
  ESlidePdfError = EFontError;

  TSlidePdfOptions = record
    IncludeHidden: Boolean;      { hidden slides are skipped unless this is set }
  end;

procedure ExportDeckPdf(Deck: TDeck; const FileName: string); overload;
procedure ExportDeckPdf(Deck: TDeck; const FileName: string; const Opt: TSlidePdfOptions); overload;

implementation

uses Math, fppdf, fpttf, FPImage, FPReadJPEG, uAutofit;

const
  PxToPt = 0.75;          { layout pixels are 1/96 inch, PDF points are 1/72 inch }

type
  TSlideWriter = class
  private
    FPdf: TPDFDocument;
    FFonts: TPdfFonts;
    FMeas: TPdfMeasurer;
    FRot: Integer;                    { the text box being drawn is turned by this much (degrees clockwise) about (FCx, FCy), in pixels }
    FCx, FCy: Double;
    FScale: Double;              { autofit of the frame being drawn }
    FPage: TPDFPage;
    FImgCache: TStringList;           { object -> PDF picture number }
    FPageOf: array of Integer;        { slide number in the deck -> page of the file, -1 = not in the file }
    FPageH: Double;                   { height of the slide page in points }
    procedure Turn(X, Y: Double; out PX, PY: Single);
    procedure TurnRect(X0, Y0, X1, Y1: Double; Fill, Stroke: Boolean; LW: Double);
    function PdfImage(O: TSlideObject): Integer;
    function FontIndex(const a: TCharAttrs): Integer;
    procedure Lines(const Arr: TLineArray; ox, oy: Integer);
    procedure Frame(O: TSlideObject; const R: TRect100; Deck: TDeck);
    procedure Shape(O: TSlideObject; const R: TRect100);
    procedure GradFill(const G: TGradient; Kind: TObjKind; const R: TRect100; A1: Integer = NoAdj; A2: Integer = NoAdj);
    procedure DrawData(const Data: RawByteString; const Mime: string; const R: TRect100);
    function RotatedPdfImage(O: TSlideObject; const R: TRect100; out BW, BH: Double): Integer;
    procedure Pic(O: TSlideObject; const R: TRect100);
    procedure Obj(Deck: TDeck; S: TSlide; O: TSlideObject);
  public
    constructor Create(APdf: TPDFDocument; AFonts: TPdfFonts);
    destructor Destroy; override;
    procedure Slide(Deck: TDeck; S: TSlide);
    procedure SetPages(const PageOf: array of Integer; PageH: Double);
  end;

procedure TSlideWriter.SetPages(const PageOf: array of Integer; PageH: Double);
var
  i: Integer;
begin
  SetLength(FPageOf, Length(PageOf));
  for i := 0 to High(PageOf) do FPageOf[i] := PageOf[i];
  FPageH := PageH;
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
  data: RawByteString;
  isPng: Boolean;
  ms: TMemoryStream;
  key: string;
  k: Integer;
begin
  key := IntToStr(PtrUInt(O)) + 'c' + IntToStr(O.CropL + O.CropT * 7 + O.CropR * 13 + O.CropB * 31);
  k := FImgCache.IndexOf(key);
  if k >= 0 then Exit(PtrInt(FImgCache.Objects[k]));
  Result := -1;
  if O.ImageData <> '' then
  begin
    ms := TMemoryStream.Create;
    try
      data := O.ImageData;
      isPng := O.ImageMime = 'image/png';
      if (O.CropL or O.CropT or O.CropR or O.CropB) <> 0 then
      begin
        data := CropPicture(data, isPng, O.CropL, O.CropT, O.CropR, O.CropB);
        isPng := True;
      end;
      if data = '' then Exit;
      ms.WriteBuffer(data[1], Length(data));
      ms.Position := 0;
      try
        if isPng then Result := FPdf.Images.AddFromStream(ms, TFPReaderPNG, False)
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

{ a point of the text (pixels) as a point of the page (points), turned with its text box }
procedure TSlideWriter.Turn(X, Y: Double; out PX, PY: Single);
var
  rx, ry: Double;
begin
  if FRot <> 0 then RotatePoint(FCx, FCy, FRot, X, Y, rx, ry) else begin rx := X; ry := Y; end;
  PX := rx * PxToPt;
  PY := ry * PxToPt;
end;

{ a rectangle given by its corners (pixels), as a path: filled or stroked, turned like the text }
procedure TSlideWriter.TurnRect(X0, Y0, X1, Y1: Double; Fill, Stroke: Boolean; LW: Double);
var
  p: array[0..3] of TPDFCoord;
begin
  Turn(X0, Y0, p[0].X, p[0].Y);
  Turn(X1, Y0, p[1].X, p[1].Y);
  Turn(X1, Y1, p[2].X, p[2].Y);
  Turn(X0, Y1, p[3].X, p[3].Y);
  FPage.ResetPath;
  FPage.MoveTo(p[0].X, p[0].Y);
  FPage.DrawPolyLine([p[0], p[1], p[2], p[3]], LW);
  FPage.ClosePath;
  if Fill and Stroke then FPage.FillStrokePath else if Fill then FPage.FillStrokePath else FPage.StrokePath;
end;

procedure TSlideWriter.Lines(const Arr: TLineArray; ox, oy: Integer);
var
  n2: Integer;
  i, n: Integer;
  s: TSeg;
  tx, ty, tx2, ty2: Single;
begin
  for i := 0 to High(Arr) do
  begin
    if Arr[i].Shade <> 0 then
    begin
      FPage.SetColor(Arr[i].Shade and $FFFFFF, False);
      FPage.SetColor(Arr[i].Shade and $FFFFFF, True);
      if FRot <> 0 then
        TurnRect(ox + Arr[i].BdL, oy + Arr[i].Y, ox + Arr[i].BdR, oy + Arr[i].Y + Arr[i].H, True, False, 0)
      else
        FPage.DrawRect((ox + Arr[i].BdL) * PxToPt, (oy + Arr[i].Y + Arr[i].H) * PxToPt, (Arr[i].BdR - Arr[i].BdL) * PxToPt,
          Arr[i].H * PxToPt, 0, True, False);
    end;
    if Arr[i].Marker <> '' then
    begin
      FPage.SetFont(FontIndex(Arr[i].MarkerAttrs), PdfPoints(ScaledAttrs(Arr[i].MarkerAttrs, FScale)));
      FPage.SetColor(Arr[i].MarkerAttrs.Color and $FFFFFF, False);
      Turn(ox + Arr[i].MarkerX, oy + Arr[i].Y + Arr[i].Asc, tx, ty);
      FPage.WriteText(tx, ty, UTF8Encode(Arr[i].Marker), -FRot);
    end;
    for n := 0 to High(Arr[i].Segs) do
    begin
      s := Arr[i].Segs[n];
      if s.Image <> 0 then Continue;       { pictures sit on the slide as objects, not in the text }
      if s.IsTab and (s.Leader <> '') then
      begin
        FPage.SetFont(FontIndex(s.Attrs), PdfPoints(ScaledAttrs(s.Attrs, FScale)));
        FPage.SetColor(s.Attrs.Color and $FFFFFF, False);
        Turn(ox + Arr[i].X0 + s.X + s.LeaderX, oy + Arr[i].Y + Arr[i].Asc, tx, ty);
        FPage.WriteText(tx, ty, UTF8Encode(s.Leader), -FRot, False, False);
        Continue;
      end;
      if (s.Text = '') or s.IsTab then Continue;
      if (s.Attrs.Highlight <> 0) and (s.W > 0) then
      begin
        FPage.SetColor(s.Attrs.Highlight and $FFFFFF, True);
        Turn(ox + Arr[i].X0 + s.X, oy + Arr[i].Y + Arr[i].H / 2, tx, ty);
        Turn(ox + Arr[i].X0 + s.X + s.W, oy + Arr[i].Y + Arr[i].H / 2, tx2, ty2);
        FPage.DrawLine(tx, ty, tx2, ty2, Arr[i].H * PxToPt);
      end;
      FPage.SetFont(FontIndex(s.Attrs), PdfPoints(ScaledAttrs(s.Attrs, FScale)));
      FPage.SetColor(s.Attrs.Color and $FFFFFF, False);
      Turn(ox + Arr[i].X0 + s.X, oy + Arr[i].Y + Arr[i].Asc - s.Attrs.Rise, tx, ty);
      FPage.WriteText(tx, ty, UTF8Encode(s.Text), -FRot, ffUnderline in s.Attrs.Flags, ffStrike in s.Attrs.Flags);
      { a clickable area over the text of a link: web and mail addresses, and a jump to a slide (#N) }
      if (s.Link <> '') and (s.W > 0) and (FRot = 0) then
      begin
        if s.Link[1] = '#' then
        begin
          n2 := StrToIntDef(Copy(s.Link, 2, MaxInt), 0) - 1;
          if (n2 >= 0) and (n2 <= High(FPageOf)) and (FPageOf[n2] >= 0) then
            FPage.AddExternalLink((ox + Arr[i].X0 + s.X) * PxToPt, (oy + Arr[i].Y + Arr[i].H) * PxToPt, s.W * PxToPt, Arr[i].H * PxToPt,
              GotoPlaceholder(IntToStr(FPageOf[n2]) + ':' + IntToStr(Round(FPageH))), False);
        end
        else
          FPage.AddExternalLink((ox + Arr[i].X0 + s.X) * PxToPt, (oy + Arr[i].Y + Arr[i].H) * PxToPt, s.W * PxToPt, Arr[i].H * PxToPt, s.Link, False);
      end;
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

{ the gradient fill of an object as a picture laid over its box, inside its shape; the picture number or -1 }
procedure TSlideWriter.GradFill(const G: TGradient; Kind: TObjKind; const R: TRect100; A1: Integer; A2: Integer);
var
  pw, ph, k: Integer;
  png: RawByteString;
  ms: TMemoryStream;
begin
  pw := Max(2, Min(900, Round(Mm100ToPt(R.W) * 1.5)));
  ph := Max(2, Min(900, Round(Mm100ToPt(R.H) * 1.5)));
  png := GradientPng(G, pw, ph, Kind, A1, A2);
  if png = '' then Exit;
  ms := TMemoryStream.Create;
  try
    ms.WriteBuffer(png[1], Length(png));
    ms.Position := 0;
    try
      k := FPdf.Images.AddFromStream(ms, TFPReaderPNG, False);
    except
      Exit;
    end;
  finally
    ms.Free;
  end;
  FPage.DrawImage(Mm100ToPt(R.X), Mm100ToPt(R.Y + R.H), Mm100ToPt(R.W), Mm100ToPt(R.H), k);
end;

{ a picture from its bytes (the background of a slide) over the box R }
procedure TSlideWriter.DrawData(const Data: RawByteString; const Mime: string; const R: TRect100);
var
  ms: TMemoryStream;
  k: Integer;
begin
  ms := TMemoryStream.Create;
  try
    ms.WriteBuffer(Data[1], Length(Data));
    ms.Position := 0;
    try
      if Mime = 'image/png' then k := FPdf.Images.AddFromStream(ms, TFPReaderPNG, False)
      else k := FPdf.Images.AddFromStream(ms, TFPReaderJPEG, False);
    except
      Exit;
    end;
  finally
    ms.Free;
  end;
  FPage.DrawImage(Mm100ToPt(R.X), Mm100ToPt(R.Y + R.H), Mm100ToPt(R.W), Mm100ToPt(R.H), k);
end;

procedure TSlideWriter.Shape(O: TSlideObject; const R: TRect100);
var
  gfill: Boolean;
  fc: Cardinal;
  x, y, w, h, lw, ang, hl, sx, sy, ex, ey: Single;
  p: array[0..2] of TPDFCoord;
  pc: array of TPDFCoord;
  poly: TPoly;
  k: Integer;
  tx, ty: Double;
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
  if O.HasLine and (O.LineDash <> ldSolid) then
    case O.LineDash of
      ldDot: FPage.SetPenStyle(ppsDot, lw);
      ldDashDot: FPage.SetPenStyle(ppsDashDot, lw);
    else FPage.SetPenStyle(ppsDash, lw);
    end;
  if O.Kind in [okLine, okArrow] then
  begin
    if not O.HasLine then Exit;
    if O.FlipH then begin sx := x + w; ex := x; end else begin sx := x; ex := x + w; end;
    if O.FlipV then begin sy := y + h; ey := y; end else begin sy := y; ey := y + h; end;
    FPage.SetColor(O.LineColor and $FFFFFF, True);
    if O.Kind = okLine then FPage.DrawLine(sx, sy, ex, ey, lw)
    else
    begin
      ang := ArcTan2(ey - sy, ex - sx);
      hl := Max(lw * 5, 12.0);
      FPage.DrawLine(sx, sy, ex - Cos(ang) * hl * 0.8, ey - Sin(ang) * hl * 0.8, lw);
      FPage.SetColor(O.LineColor and $FFFFFF, False);
      Pt(0, ex, ey);
      Pt(1, ex - Cos(ang) * hl + Sin(ang) * hl * 0.45, ey - Sin(ang) * hl - Cos(ang) * hl * 0.45);
      Pt(2, ex - Cos(ang) * hl - Sin(ang) * hl * 0.45, ey - Sin(ang) * hl + Cos(ang) * hl * 0.45);
      Tri(True, True);
    end;
    Exit;
  end;
  gfill := False;
  fc := O.FillColor;
  if O.HasFill and O.Grad.Active then
  begin
    if O.Rotation = 0 then begin GradFill(O.Grad, O.Kind, R, AdjOf(O, 0), AdjOf(O, 1)); gfill := True; end
    else fc := GradientAverage(O.Grad);
  end;
  if (O.HasFill and not gfill) then FPage.SetColor(fc and $FFFFFF, False);
  if O.HasLine then FPage.SetColor(O.LineColor and $FFFFFF, True)
  else if (O.HasFill and not gfill) then FPage.SetColor(fc and $FFFFFF, True);
  if not ((O.HasFill and not gfill) or O.HasLine) then Exit;
  if (O.Rotation <> 0) and Rotatable(O) then
  begin
    { a turned shape: its outline as corners, turned around the middle }
    poly := ShapeOutline(O.Kind, w, h, AdjOf(O, 0), AdjOf(O, 1));
    SetLength(pc, Length(poly));
    for k := 0 to High(poly) do
    begin
      RotatePoint(w / 2, h / 2, O.Rotation, poly[k].X, poly[k].Y, tx, ty);
      pc[k].X := x + tx;
      pc[k].Y := y + ty;
    end;
    FPage.ResetPath;
    FPage.MoveTo(pc[0].X, pc[0].Y);
    FPage.DrawPolyLine(pc, lw);
    FPage.ClosePath;
    if (O.HasFill and not gfill) then FPage.FillStrokePath else FPage.StrokePath;
    Exit;
  end;
  case O.Kind of
    okRect: FPage.DrawRect(x, y + h, w, h, lw, (O.HasFill and not gfill), O.HasLine);
    okRoundRect: FPage.DrawRoundedRect(x, y + h, w, h, ShapeRadius(w, h, AdjOf(O, 0)), lw, (O.HasFill and not gfill), O.HasLine);
    okTriangle, okDiamond, okRightArrow, okStar, okCross, okLeftArrow, okUpArrow, okDownArrow, okLeftRightArrow, okPentagon, okHexagon, okOctagon, okChevron, okHomePlate, okParallelogram, okTrapezoid, okRightTriangle, okStar4, okStar6, okCallout:
      begin
        poly := ShapePoly(O.Kind, w, h, AdjOf(O, 0), AdjOf(O, 1));
        SetLength(pc, Length(poly));
        for k := 0 to High(poly) do begin pc[k].X := x + poly[k].X; pc[k].Y := y + poly[k].Y; end;
        FPage.ResetPath;
        FPage.MoveTo(pc[0].X, pc[0].Y);
        FPage.DrawPolyLine(pc, lw);
        FPage.ClosePath;
        if (O.HasFill and not gfill) and O.HasLine then FPage.FillStrokePath else if (O.HasFill and not gfill) then FPage.FillStrokePath else FPage.StrokePath;
      end;
  else
    FPage.DrawEllipse(x, y + h, w, h, lw, (O.HasFill and not gfill), O.HasLine);
  end;
end;

{ the turned picture as a PDF picture of its own (the box that holds it is BW x BH) }
function TSlideWriter.RotatedPdfImage(O: TSlideObject; const R: TRect100; out BW, BH: Double): Integer;
var
  key: string;
  k: Integer;
  png, data: RawByteString;
  isPng: Boolean;
  ms: TMemoryStream;
begin
  key := 'r' + IntToStr(PtrUInt(O)) + 'c' + IntToStr(O.CropL + O.CropT * 7 + O.CropR * 13 + O.CropB * 31) + '/' + IntToStr(O.Rotation) + '/' + IntToStr(R.W) + 'x' + IntToStr(R.H);
  BW := R.W; BH := R.H;
  data := O.ImageData;
  isPng := O.ImageMime = 'image/png';
  if (O.CropL or O.CropT or O.CropR or O.CropB) <> 0 then
  begin
    data := CropPicture(data, isPng, O.CropL, O.CropT, O.CropR, O.CropB);
    isPng := True;
  end;
  png := RotatePicture(data, isPng, R.W, R.H, O.Rotation, BW, BH);
  k := FImgCache.IndexOf(key);
  if k >= 0 then Exit(PtrInt(FImgCache.Objects[k]));
  Result := -1;
  if png <> '' then
  begin
    ms := TMemoryStream.Create;
    try
      ms.WriteBuffer(png[1], Length(png));
      ms.Position := 0;
      try
        Result := FPdf.Images.AddFromStream(ms, TFPReaderPNG, False);
      except
        Result := -1;
      end;
    finally
      ms.Free;
    end;
  end;
  FImgCache.AddObject(key, TObject(PtrInt(Result)));
end;

procedure TSlideWriter.Pic(O: TSlideObject; const R: TRect100);
var
  k: Integer;
  bw, bh: Double;
begin
  if O.Rotation <> 0 then
  begin
    k := RotatedPdfImage(O, R, bw, bh);
    if k >= 0 then
      FPage.DrawImage(Mm100ToPt(Round(R.X + R.W / 2 - bw / 2)), Mm100ToPt(Round(R.Y + R.H / 2 + bh / 2)), Mm100ToPt(Round(bw)), Mm100ToPt(Round(bh)), k);
    Exit;
  end;
  k := PdfImage(O);
  if k >= 0 then
    FPage.DrawImage(Mm100ToPt(R.X), Mm100ToPt(R.Y + R.H), Mm100ToPt(R.W), Mm100ToPt(R.H), k);
end;

procedure TSlideWriter.Obj(Deck: TDeck; S: TSlide; O: TSlideObject);
var
  r: TRect100;
  cell: TSlideObject;
  i: Integer;
  cx, cy, rd: Single;
  tp: array[0..2] of TPDFCoord;
begin
  if S <> nil then r := Deck.RectOf(S, O) else r := O.Geom;
  case O.Kind of
    okText:
      begin
        FRot := O.Rotation;
        FCx := Mm100ToPx(r.X) + Mm100ToPx(r.W) / 2;
        FCy := Mm100ToPx(r.Y) + Mm100ToPx(r.H) / 2;
        try
          if O.HasFill and O.Grad.Active and (FRot = 0) then GradFill(O.Grad, okRect, r)
          else if O.HasFill then
          begin
            FPage.SetColor(O.FillColor and $FFFFFF, False);
            FPage.SetColor(O.FillColor and $FFFFFF, True);       { the path is filled and stroked: a fill alone is stroked in its own colour }
            if FRot <> 0 then TurnRect(Mm100ToPx(r.X), Mm100ToPx(r.Y), Mm100ToPx(r.X + r.W), Mm100ToPx(r.Y + r.H), True, False, 0)
            else FPage.DrawRect(Mm100ToPt(r.X), Mm100ToPt(r.Y + r.H), Mm100ToPt(r.W), Mm100ToPt(r.H), 0, True, False);
          end;
          if O.HasLine then
          begin
            FPage.SetColor(O.LineColor and $FFFFFF, True);
            if FRot <> 0 then TurnRect(Mm100ToPx(r.X), Mm100ToPx(r.Y), Mm100ToPx(r.X + r.W), Mm100ToPx(r.Y + r.H), False, True, Mm100ToPt(O.LineWidth))
            else FPage.DrawRect(Mm100ToPt(r.X), Mm100ToPt(r.Y + r.H), Mm100ToPt(r.W), Mm100ToPt(r.H), Mm100ToPt(O.LineWidth), False, True);
          end;
          Frame(O, r, Deck);
        finally
          FRot := 0;
        end;
      end;
    okPicture: Pic(O, r);
    okMedia:
      begin
        FPage.SetColor($303030, False);
        FPage.DrawRect(Mm100ToPt(r.X), Mm100ToPt(r.Y + r.H), Mm100ToPt(r.W), Mm100ToPt(r.H), 0, True, False);
        FPage.SetColor($E0E0E0, False);
        FPage.SetColor($E0E0E0, True);
        cx := Mm100ToPt(r.X + r.W div 2);
        cy := Mm100ToPt(r.Y + r.H div 2);
        rd := Mm100ToPt(Min(r.W, r.H)) * 0.22;
        if IsVideoMime(O.ImageMime) then
        begin
          tp[0].X := cx - rd * 0.7; tp[0].Y := cy - rd;
          tp[1].X := cx + rd * 0.9; tp[1].Y := cy;
          tp[2].X := cx - rd * 0.7; tp[2].Y := cy + rd;
          FPage.ResetPath;
          FPage.MoveTo(tp[0].X, tp[0].Y);
          FPage.DrawPolyLine([tp[0], tp[1], tp[2]], 0.5);
          FPage.ClosePath;
          FPage.FillStrokePath;
        end
        else FPage.DrawRect(cx - rd, cy + rd * 0.2, rd * 2, rd * 0.4, 0.5, True, True);
      end;
    okTable:
      for i := 0 to O.Cells.Count - 1 do
      begin
        cell := TSlideObject(O.Cells[i]);
        if cell.Covered then Continue;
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
    okRect, okEllipse, okRoundRect, okTriangle, okLine, okArrow, okDiamond, okRightArrow, okStar, okCross, okLeftArrow, okUpArrow, okDownArrow, okLeftRightArrow, okPentagon, okHexagon, okOctagon, okChevron, okHomePlate, okParallelogram, okTrapezoid, okRightTriangle, okStar4, okStar6, okCallout:
      begin
        Shape(O, r);
        if O.HasLine and (O.LineDash <> ldSolid) then FPage.SetPenStyle(ppsSolid, 1);
      end;
  end;
end;

procedure TSlideWriter.Slide(Deck: TDeck; S: TSlide);
var
  pp: TPDFPaper;
  m: TMaster;
  i: Integer;
  bg: Cardinal;
  BgData: RawByteString;
  bgm: string;
  bgg: TGradient;
  full: TRect100;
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
  BgData := '';
  if S.HasBg then begin BgData := S.BgImage; bgm := S.BgImageMime; bgg := S.BgGrad; end
  else if m <> nil then begin BgData := m.BgImage; bgm := m.BgImageMime; bgg := m.BgGrad; end
  else bgg := NoGradient;
  full.X := 0; full.Y := 0; full.W := Deck.Width; full.H := Deck.Height;
  if BgData <> '' then DrawData(BgData, bgm, full)
  else if bgg.Active then GradFill(bgg, okRect, full);

  if m <> nil then
    for i := 0 to m.Decor.Count - 1 do
      if (TSlideObject(m.Decor[i]).DecorLayout = '') or (TSlideObject(m.Decor[i]).DecorLayout = S.Layout) then
        Obj(Deck, nil, TSlideObject(m.Decor[i]));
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
  i, n: Integer;
  pageOf: array of Integer;
  fs: TFileStream;
  ms: TMemoryStream;
begin
  Pdf := TPDFDocument.Create(nil);
  Fonts := TPdfFonts.Create;
  W := TSlideWriter.Create(Pdf, Fonts);
  try
    Pdf.Options := [poPageOriginAtTop, poCompressText, poCompressFonts, poSubsetFont, poUseImageTransparency, poCompressImages];
    Pdf.Infos.Producer := 'mkpresent';
    Pdf.Infos.Title := Deck.Title;
    Pdf.Infos.CreationDate := Now;
    Pdf.StartDocument;
    Pdf.Sections.AddSection;
    SetLength(pageOf, Deck.SlideCount);
    n := 0;
    for i := 0 to Deck.SlideCount - 1 do
      if (not Deck.Slides[i].Hidden) or Opt.IncludeHidden then begin pageOf[i] := n; Inc(n); end
      else pageOf[i] := -1;
    W.SetPages(pageOf, Mm100ToPt(Deck.Height));
    for i := 0 to Deck.SlideCount - 1 do
      if (not Deck.Slides[i].Hidden) or Opt.IncludeHidden then W.Slide(Deck, Deck.Slides[i]);
    ms := TMemoryStream.Create;
    try
      Pdf.SaveToStream(ms);
      PatchGotos(ms);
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
