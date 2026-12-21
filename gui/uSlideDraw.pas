unit uSlideDraw;
{$mode objfpc}{$H+}
{ Draws a slide into a BGRABitmap: background, the objects of the master, then the objects of the slide. The same routine
  draws the editor's canvas, the thumbnails of the sorter and (later) the presenter. Text is laid out with the same fonts
  and measurer as the PDF export (uFontMeasure), so the lines break where they will in the file.

  Scale is how many pixels one unit (1/100 mm) is. Text layout is done in 1/96 inch (the layout's pixels) and drawn
  scaled by Scale * 26.4583. }

interface

uses Classes, SysUtils, Math, Types, Graphics, BGRABitmap, BGRABitmapTypes, uRich, uLayout, uSlide, uFontMeasure, uAutofit, uMedia, uShapes, uRotate, uGradient, uAnim;

type
  { the layout of one text frame, for drawing it and for the caret of the editor }
  TFrameLayout = record
    Lay: TLayout;                { owned by the caller: FreeFrameLayout }
    Rect: TRect100;              { the frame on the slide }
    Scale: Double;               { the text is drawn at this fraction of its size (autofit); 1 = as it is }
    Meas: TTextMeasurer;         { what it was laid out with; owned }
    OriginX, OriginY: Integer;   { where the first line starts, layout pixels from the slide's top left corner }
  end;

procedure DrawSlide(B: TBGRABitmap; Deck: TDeck; S: TSlide; OX, OY: Integer; Scale: Double; SkipText: TSlideObject = nil);

type
  { the slide show asks, for each object, whether it is drawn yet and how many of its paragraphs (Lo..Hi) }
  TAnimGate = function(O: TSlideObject; out Lo, Hi: Integer): Boolean of object;

  { how far an object has moved along motion paths, as fractions of the slide size }
  TAnimOffset = function(O: TSlideObject; out Fx, Fy: Double): Boolean of object;

var
  AnimGate: TAnimGate = nil;
  AnimOffset: TAnimOffset = nil;

{ one object as it is when the words or letters UnitLo..UnitHi-1 (counted from 0 in the paragraphs Lo..Hi) are there; Mode 1 words, 2 letters }
procedure DrawObjectUnits(B: TBGRABitmap; Deck: TDeck; S: TSlide; O: TSlideObject; OX, OY: Integer; Scale: Double; Lo, Hi, Mode, UnitLo, UnitHi: Integer);

{ the objects ZFrom..ZTo (places in the slide's list) of a slide; the background and the master's shapes only when Background }
procedure DrawSlideRange(B: TBGRABitmap; Deck: TDeck; S: TSlide; OX, OY: Integer; Scale: Double; ZFrom, ZTo: Integer; Background: Boolean);
{ one object (paragraphs Lo..Hi of its text) alone on a bitmap }
procedure DrawObjectAlone(B: TBGRABitmap; Deck: TDeck; S: TSlide; O: TSlideObject; OX, OY: Integer; Scale: Double; Lo, Hi: Integer);
function ObjectPixelBox(Deck: TDeck; S: TSlide; O: TSlideObject; OX, OY: Integer; Scale: Double): TRect;
{ the layer (an object drawn alone) laid over Dst as the effect has it at progress P (0..1); Slide: the slide's area in pixels }
procedure ComposeEffect(Dst, Layer: TBGRABitmap; Effect: TAnimEffect; Dir: Integer; P: Double; const Box, Slide: TRect);
{ an emphasis effect (spin, grow and shrink) at progress P (0..1): the object as it is at that moment }
procedure ComposeEmphasis(Dst, Layer: TBGRABitmap; Effect: TAnimEffect; P: Double; const Box: TRect);
{ lay a frame's text out; the caller frees it }
function LayoutFrame(Deck: TDeck; S: TSlide; O: TSlideObject): TFrameLayout;
procedure FreeFrameLayout(var F: TFrameLayout);
{ the address of the link under a point of the slide (1/100 mm) in a text frame, or '' }
function LinkAtSlidePoint(Deck: TDeck; S: TSlide; O: TSlideObject; SX, SY: Integer): string;
procedure DrawFrameLines(B: TBGRABitmap; const F: TFrameLayout; OX, OY: Integer; Scale: Double);
function LayoutPxToUnits(Px: Integer): Integer;        { 1/96 inch to 1/100 mm }
function UnitsToLayoutPx(U: Integer): Integer;
procedure ClearPictureCache;

implementation

var
  DrawParaLo: Integer = 0;          { only the paragraphs DrawParaLo..DrawParaHi of a text frame are drawn (the show's text builds) }
  DrawParaHi: Integer = MaxInt;
  DrawUnitMode: Integer = 0;        { 1 words, 2 letters: only those from DrawUnitLo to DrawUnitHi - 1 are drawn }
  DrawUnitLo: Integer = 0;
  DrawUnitHi: Integer = MaxInt;
  Measure: TPdfMeasurer = nil;
  FontSet: TPdfFonts = nil;
  SkipCell: TSlideObject = nil;     { the cell being edited: the editor draws its text }
  Pics: TStringList = nil;          { 'pointer:length' -> TBGRABitmap }

function LayoutPxToUnits(Px: Integer): Integer;
begin
  Result := Round(Px * 2540 / 96);
end;

function UnitsToLayoutPx(U: Integer): Integer;
begin
  Result := Round(U * 96 / 2540);
end;

function Measurer: TPdfMeasurer;
begin
  if Measure = nil then
  begin
    FontSet := TPdfFonts.Create;
    Measure := TPdfMeasurer.Create(FontSet);
  end;
  Result := Measure;
end;

procedure ClearPictureCache;
var
  i: Integer;
begin
  if Pics = nil then Exit;
  for i := 0 to Pics.Count - 1 do Pics.Objects[i].Free;
  Pics.Clear;
end;

function PictureOf(O: TSlideObject): TBGRABitmap;
var
  k: string;
  i: Integer;
  ms: TMemoryStream;
begin
  if Pics = nil then begin Pics := TStringList.Create; Pics.Sorted := False; end;
  k := IntToStr(PtrUInt(O)) + ':' + IntToStr(Length(O.ImageData));
  i := Pics.IndexOf(k);
  if i >= 0 then Exit(TBGRABitmap(Pics.Objects[i]));
  Result := nil;
  if O.ImageData = '' then Exit;
  ms := TMemoryStream.Create;
  try
    ms.WriteBuffer(O.ImageData[1], Length(O.ImageData));
    ms.Position := 0;
    try
      Result := TBGRABitmap.Create(ms);
    except
      Result := nil;
    end;
  finally
    ms.Free;
  end;
  Pics.AddObject(k, Result);
end;

function PictureOfData(const Data: RawByteString): TBGRABitmap;
var
  k: string;
  i, n, h: Integer;
  ms: TMemoryStream;
begin
  if Pics = nil then begin Pics := TStringList.Create; Pics.Sorted := False; end;
  h := 0;
  n := Length(Data);
  i := 1;
  while i <= n do
  begin
    h := (h * 31 + Byte(Data[i])) and $7FFFFFF;
    Inc(i, Max(1, n div 4096));
  end;
  k := 'D' + IntToStr(n) + ':' + IntToStr(h);
  i := Pics.IndexOf(k);
  if i >= 0 then Exit(TBGRABitmap(Pics.Objects[i]));
  Result := nil;
  if n = 0 then Exit;
  ms := TMemoryStream.Create;
  try
    ms.WriteBuffer(Data[1], n);
    ms.Position := 0;
    try
      Result := TBGRABitmap.Create(ms);
    except
      Result := nil;
    end;
  finally
    ms.Free;
  end;
  Pics.AddObject(k, Result);
end;

{ the gradient laid over the box (x1, y1)-(x2, y2), inside the shape of Kind }
procedure PaintGradient(B: TBGRABitmap; x1, y1, x2, y2: Integer; Kind: TObjKind; const G: TGradient; A1: Integer = NoAdj; A2: Integer = NoAdj);
var
  px: TCardinalArray;
  tmp: TBGRABitmap;
  w, h, x, y: Integer;
  p: PBGRAPixel;
  c: Cardinal;
begin
  w := x2 - x1;
  h := y2 - y1;
  if (w < 1) or (h < 1) then Exit;
  px := GradientPixels(G, w, h, Kind, A1, A2);
  if px = nil then Exit;
  tmp := TBGRABitmap.Create(w, h, BGRAPixelTransparent);
  try
    for y := 0 to h - 1 do
    begin
      p := tmp.ScanLine[y];
      for x := 0 to w - 1 do
      begin
        c := px[y * w + x];
        p^ := BGRA((c shr 16) and $FF, (c shr 8) and $FF, c and $FF, (c shr 24) and $FF);
        Inc(p);
      end;
    end;
    tmp.InvalidateBitmap;
    B.PutImage(x1, y1, tmp, dmDrawWithTransparency);
  finally
    tmp.Free;
  end;
end;

{ the background of a slide area: colour, gradient or picture }
procedure PaintBackground(B: TBGRABitmap; x1, y1, x2, y2: Integer; Color: Cardinal; const G: TGradient; const Image: RawByteString);
var
  pic, sc: TBGRABitmap;
begin
  B.FillRect(x1, y1, x2, y2, BGRA((Color shr 16) and $FF, (Color shr 8) and $FF, Color and $FF), dmSet);
  if Image <> '' then
  begin
    pic := PictureOfData(Image);
    if pic <> nil then
    begin
      sc := pic.Resample(Max(1, x2 - x1), Max(1, y2 - y1), rmFineResample) as TBGRABitmap;
      try
        B.PutImage(x1, y1, sc, dmSet);
      finally
        sc.Free;
      end;
    end;
  end
  else if G.Active then PaintGradient(B, x1, y1, x2, y2, okRect, G);
end;

function Pix(c: Cardinal): TBGRAPixel;
begin
  Result := BGRA((c shr 16) and $FF, (c shr 8) and $FF, c and $FF);
end;

procedure FillObj(B: TBGRABitmap; O: TSlideObject; x1, y1, x2, y2: Integer);
begin
  if O.Grad.Active then PaintGradient(B, x1, y1, x2, y2, okRect, O.Grad)
  else B.FillRect(x1, y1, x2, y2, Pix(O.FillColor), dmDrawWithTransparency);
end;

function LayoutFrame(Deck: TDeck; S: TSlide; O: TSlideObject): TFrameLayout;
var
  ps: TPageSetup;
  r: TRect100;
  inset, availH, spare, dy: Integer;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.Lay := nil;
  Result.Scale := 1.0;
  if (O.Text = nil) then Exit;
  if S <> nil then r := Deck.RectOf(S, O) else r := O.Geom;
  Result.Rect := r;
  ps := O.Text.PageSetup;
  ps.Width := Mm100ToTwips(Max(r.W - 2 * O.Inset, 100));
  O.Text.SetPageQuiet(ps);
  inset := UnitsToLayoutPx(O.Inset);
  availH := UnitsToLayoutPx(r.H) - 2 * inset;
  if O.Autofit then Result.Scale := FitScale(O.Text, Measurer, availH);
  Result.Meas := TScaledMeasurer.Create(Measurer, Result.Scale);
  Result.Lay := TLayout.Create(O.Text, Result.Meas);
  Result.Lay.Flat := True;
  Result.Lay.SpaceScale := Result.Scale;
  if S <> nil then Result.Lay.PageNo := Deck.IndexOfSlide(S) + 1 else Result.Lay.PageNo := Deck.IndexOfSlide(FieldSlide) + 1;
  Result.Lay.PageTotal := Deck.SlideCount;
  Result.Lay.Run;
  spare := availH - Result.Lay.PageH;
  case O.Anchor of
    vaMiddle: dy := Max(spare div 2, 0);
    vaBottom: dy := Max(spare, 0);
  else
    dy := 0;
  end;
  Result.OriginX := UnitsToLayoutPx(r.X) + inset;
  Result.OriginY := UnitsToLayoutPx(r.Y) + inset + dy;
end;

function LinkAtSlidePoint(Deck: TDeck; S: TSlide; O: TSlideObject; SX, SY: Integer): string;
var
  f: TFrameLayout;
  lx, ly, li, off: Integer;
  L: TLine;
begin
  Result := '';
  if (O.Text = nil) or O.Text.IsEmpty then Exit;
  f := LayoutFrame(Deck, S, O);
  try
    if (f.Lay = nil) or (Length(f.Lay.Lines) = 0) then Exit;
    lx := Round(SX * 96 / 2540) - f.OriginX;
    ly := Round(SY * 96 / 2540) - f.OriginY;
    li := f.Lay.LineAtY(0, ly);
    if li < 0 then Exit;
    L := f.Lay.Lines[li];
    if (ly < L.Y) or (ly > L.Y + L.H) then Exit;
    off := f.Lay.OffsetAtX(L, lx - L.X0);
    { the link at the place, as far as it lies on a character of the line }
    Result := O.Text.LinkAt(DocPos(L.Para, Min(off + 1, O.Text.ParaLength(L.Para))));
  finally
    FreeFrameLayout(f);
  end;
end;

procedure FreeFrameLayout(var F: TFrameLayout);
begin
  FreeAndNil(F.Lay);
  FreeAndNil(F.Meas);
end;

procedure SetFont(B: TBGRABitmap; const a: TCharAttrs; f: Double);
var
  st: TFontStyles;
begin
  B.FontQuality := fqFineAntialiasing;
  B.FontName := a.FontName;
  B.FontHeight := Max(1, Round(a.SizeHalfPt / 2 * 96 / 72 * f));
  st := [];
  if ffBold in a.Flags then Include(st, fsBold);
  if ffItalic in a.Flags then Include(st, fsItalic);
  if ffUnderline in a.Flags then Include(st, fsUnderline);
  if ffStrike in a.Flags then Include(st, fsStrikeOut);
  B.FontStyle := st;
end;

procedure DrawFrameLines(B: TBGRABitmap; const F: TFrameLayout; OX, OY: Integer; Scale: Double);
var
  f96: Double;
  i, n, asc, dsc, x, y: Integer;
  L: TLine;
  s: TSeg;
  ma, sa: TCharAttrs;
  col: TBGRAPixel;
  m: TPdfMeasurer;
  ucnt, ua, ub, uk, upara, ucur: Integer;
  uinw: Boolean;
  ut: UnicodeString;
  uchar: Boolean;
begin
  if F.Lay = nil then Exit;
  ucnt := 0;
  uinw := False;
  upara := -1;
  m := Measurer;
  f96 := Scale * 2540 / 96;                 { screen pixels per layout pixel }
  for i := 0 to High(F.Lay.Lines) do
  begin
    L := F.Lay.Lines[i];
    if (L.Para < DrawParaLo) or (L.Para > DrawParaHi) then Continue;
    if L.Para <> upara then begin upara := L.Para; uinw := False; end;
    if L.Shade <> 0 then
      B.FillRect(OX + Round((F.OriginX + L.BdL) * f96), OY + Round((F.OriginY + L.Y) * f96),
        OX + Round((F.OriginX + L.BdR) * f96), OY + Round((F.OriginY + L.Y + L.H) * f96), Pix(L.Shade), dmSet);
    if (L.Marker <> '') and ((DrawUnitMode = 0) or ((DrawUnitLo = 0) and (DrawUnitHi > 0))) then
    begin
      ma := ScaledAttrs(L.MarkerAttrs, F.Scale);
      SetFont(B, ma, f96);
      m.Metrics(ma, asc, dsc);
      B.TextOut(OX + Round((F.OriginX + L.MarkerX) * f96), OY + Round((F.OriginY + L.Y + L.Asc - asc) * f96),
        UTF8Encode(L.Marker), Pix(L.MarkerAttrs.Color));
    end;
    for n := 0 to High(L.Segs) do
    begin
      s := L.Segs[n];
      if (s.Text = '') or s.IsTab or (s.Image <> 0) then Continue;
      x := OX + Round((F.OriginX + L.X0 + s.X) * f96);
      ut := s.Text;
      ua := 1;
      ub := Length(ut);
      if DrawUnitMode <> 0 then
      begin
        { which characters of this piece are in the words or letters that are shown }
        ua := 0;
        ub := -1;
        for uk := 1 to Length(ut) do
        begin
          uchar := not ((ut[uk] = ' ') or (ut[uk] = #9));
          if not uchar then begin uinw := False; Continue; end;
          if (DrawUnitMode = 2) or not uinw then begin ucur := ucnt; Inc(ucnt); end else ucur := ucnt - 1;
          uinw := True;
          if (ucur >= DrawUnitLo) and (ucur < DrawUnitHi) then
          begin
            if ua = 0 then ua := uk;
            ub := uk;
          end;
        end;
        if ua = 0 then Continue;
      end;
      sa := ScaledAttrs(s.Attrs, F.Scale);
      m.Metrics(sa, asc, dsc);
      y := OY + Round((F.OriginY + L.Y + L.Asc - asc - s.Attrs.Rise) * f96);
      if s.Attrs.Highlight <> 0 then
        B.FillRect(x, OY + Round((F.OriginY + L.Y) * f96), x + Round(s.W * f96), OY + Round((F.OriginY + L.Y + L.H) * f96),
          Pix(s.Attrs.Highlight), dmSet);
      SetFont(B, sa, f96);
      col := Pix(s.Attrs.Color);
      if (ua > 1) or (ub < Length(ut)) then
      begin
        if ua > 1 then x := x + B.TextSize(UTF8Encode(Copy(ut, 1, ua - 1))).cx;
        B.TextOut(x, y, UTF8Encode(Copy(ut, ua, ub - ua + 1)), col);
      end
      else B.TextOut(x, y, UTF8Encode(ut), col);
    end;
  end;
end;

type
  TPtsF = array of TPointF;

{ a line along corners in pieces: the pattern is in line widths, starting at the first corner }
procedure DashStroke(B: TBGRABitmap; const P: TPtsF; Closed: Boolean; Col: TBGRAPixel; LW: Integer; Dash: TLineDash);
var
  pat: TDashPattern;
  i, n, pi_: Integer;
  segLen, pos, left, step, x1, y1, x2, y2, dx, dy: Double;
  on_: Boolean;
begin
  pat := DashPattern(Dash);
  n := Length(P);
  if (Length(pat) = 0) or (n < 2) then Exit;
  pi_ := 0;
  on_ := True;
  left := Max(1.0, pat[0] * LW);
  for i := 0 to IfThen(Closed, n - 1, n - 2) do
  begin
    x1 := P[i].X; y1 := P[i].Y;
    x2 := P[(i + 1) mod n].X; y2 := P[(i + 1) mod n].Y;
    segLen := Sqrt(Sqr(x2 - x1) + Sqr(y2 - y1));
    if segLen <= 0 then Continue;
    dx := (x2 - x1) / segLen;
    dy := (y2 - y1) / segLen;
    pos := 0;
    while pos < segLen do
    begin
      step := Min(left, segLen - pos);
      if on_ then B.DrawLineAntialias(x1 + dx * pos, y1 + dy * pos, x1 + dx * (pos + step), y1 + dy * (pos + step), Col, LW);
      pos := pos + step;
      left := left - step;
      if left <= 0.0001 then
      begin
        pi_ := (pi_ + 1) mod Length(pat);
        on_ := not on_;
        left := Max(1.0, pat[pi_] * LW);
      end;
    end;
  end;
end;

{ the outline of a shape as corners (curves cut into short pieces) in pixels }
function ShapeOutlinePx(O: TSlideObject; X1, Y1, X2, Y2: Integer): TPtsF;
var
  k, m, q: Integer;
  poly: TPoly;
  cx, cy, rx, ry, rad, a, ox, oy: Double;
begin
  Result := nil;
  case O.Kind of
    okRect: begin
      SetLength(Result, 4);
      Result[0] := PointF(X1, Y1); Result[1] := PointF(X2, Y1); Result[2] := PointF(X2, Y2); Result[3] := PointF(X1, Y2);
    end;
    okEllipse:
      begin
        m := 120;
        SetLength(Result, m);
        cx := (X1 + X2) / 2; cy := (Y1 + Y2) / 2; rx := (X2 - X1) / 2; ry := (Y2 - Y1) / 2;
        for k := 0 to m - 1 do Result[k] := PointF(cx + rx * Cos(2 * Pi * k / m), cy + ry * Sin(2 * Pi * k / m));
      end;
    okRoundRect:
      begin
        rad := ShapeRadius(X2 - X1, Y2 - Y1, AdjOf(O, 0));
        SetLength(Result, 4 * 11);
        for q := 0 to 3 do
        begin
          case q of
            0: begin ox := X2 - rad; oy := Y1 + rad; end;
            1: begin ox := X2 - rad; oy := Y2 - rad; end;
            2: begin ox := X1 + rad; oy := Y2 - rad; end;
          else begin ox := X1 + rad; oy := Y1 + rad; end;
          end;
          for k := 0 to 10 do
          begin
            a := (q * 90 - 90 + k * 9) * Pi / 180;
            Result[q * 11 + k] := PointF(ox + rad * Cos(a), oy + rad * Sin(a));
          end;
        end;
      end;
  else
    begin
      poly := ShapePoly(O.Kind, X2 - X1, Y2 - Y1, AdjOf(O, 0), AdjOf(O, 1));
      SetLength(Result, Length(poly));
      for k := 0 to High(poly) do Result[k] := PointF(X1 + poly[k].X, Y1 + poly[k].Y);
    end;
  end;
end;

procedure DrawObj(B: TBGRABitmap; Deck: TDeck; S: TSlide; O: TSlideObject; OX, OY: Integer; Scale: Double; SkipText: Boolean);
var
  r: TRect100;
  x1, y1, x2, y2, lw: Integer;
  fl: TFrameLayout;
  pic, sc, part: TBGRABitmap;
  rad, ang, hl: Double;
  pts: array of TPointF;
  poly: TPoly;
  k, rot: Integer;
  tmp: TBGRABitmap;
  cell: TSlideObject;
  i: Integer;
  lx1, ly1, lx2, ly2: Integer;
  outl, ln2: TPtsF;
begin
  if S <> nil then r := Deck.RectOf(S, O) else r := O.Geom;
  if (O.Rotation <> 0) and Rotatable(O) then
  begin
    { drawn upright on a transparent bitmap, which is turned onto the slide }
    k := Max(2, Round(O.LineWidth * Scale) + 2);
    tmp := TBGRABitmap.Create(Max(1, Round(r.W * Scale)) + 2 * k, Max(1, Round(r.H * Scale)) + 2 * k, BGRAPixelTransparent);
    try
      rot := O.Rotation;
      O.Rotation := 0;
      try
        DrawObj(tmp, Deck, S, O, k - Round(r.X * Scale), k - Round(r.Y * Scale), Scale, SkipText);
      finally
        O.Rotation := rot;
      end;
      B.PutImageAngle(OX + (r.X + r.W / 2) * Scale, OY + (r.Y + r.H / 2) * Scale, tmp, rot, tmp.Width / 2, tmp.Height / 2);
    finally
      tmp.Free;
    end;
    Exit;
  end;
  x1 := OX + Round(r.X * Scale);
  y1 := OY + Round(r.Y * Scale);
  x2 := OX + Round((r.X + r.W) * Scale);
  y2 := OY + Round((r.Y + r.H) * Scale);
  case O.Kind of
    okMedia:
      begin
        B.FillRect(x1, y1, x2, y2, BGRA($30, $30, $30), dmSet);
        SetLength(pts, 3);
        if IsVideoMime(O.ImageMime) then
        begin
          rad := Min(x2 - x1, y2 - y1) * 0.22;
          pts[0] := PointF((x1 + x2) / 2 - rad * 0.7, (y1 + y2) / 2 - rad);
          pts[1] := PointF((x1 + x2) / 2 + rad * 0.9, (y1 + y2) / 2);
          pts[2] := PointF((x1 + x2) / 2 - rad * 0.7, (y1 + y2) / 2 + rad);
          B.FillPolyAntialias(pts, BGRA($E0, $E0, $E0));
        end
        else
        begin
          rad := Min(x2 - x1, y2 - y1) * 0.1;
          B.FillRoundRectAntialias((x1 + x2) / 2 - rad * 2.5, (y1 + y2) / 2 - rad * 0.4, (x1 + x2) / 2 + rad * 2.5, (y1 + y2) / 2 + rad * 0.4, rad * 0.3, rad * 0.3, BGRA($E0, $E0, $E0));
        end;
        B.FontName := 'DejaVu Sans';
        B.FontHeight := Max(8, Round(Min(x2 - x1, y2 - y1) * 0.07));
        B.FontStyle := [];
        if O.Alt <> '' then B.TextOut(x1 + 6, y2 - B.FontHeight - 8, O.Alt, BGRA($C0, $C0, $C0));
      end;
    okTable:
      for i := 0 to O.Cells.Count - 1 do
      begin
        cell := TSlideObject(O.Cells[i]);
        if cell.Covered then Continue;
        x1 := OX + Round(cell.Geom.X * Scale);
        y1 := OY + Round(cell.Geom.Y * Scale);
        x2 := OX + Round((cell.Geom.X + cell.Geom.W) * Scale);
        y2 := OY + Round((cell.Geom.Y + cell.Geom.H) * Scale);
        if cell.HasFill then B.FillRect(x1, y1, x2, y2, Pix(cell.FillColor), dmDrawWithTransparency);
        DrawObj(B, Deck, S, cell, OX, OY, Scale, cell = SkipCell);
        if cell.HasLine then B.RectangleAntialias(x1, y1, x2, y2, Pix(cell.LineColor), Max(1, Round(cell.LineWidth * Scale)));
      end;
    okText:
      begin
        { a frame's own fill and outline (cells of a table draw theirs themselves) }
        if O.Owner = nil then
        begin
          if O.HasFill then FillObj(B, O, x1, y1, x2, y2);
          if O.HasLine then B.RectangleAntialias(x1, y1, x2, y2, Pix(O.LineColor), Max(1, Round(O.LineWidth * Scale)));
        end;
        if (not SkipText) and (O.Text <> nil) and not O.Text.IsEmpty then
        begin
          fl := LayoutFrame(Deck, S, O);
          try
            DrawFrameLines(B, fl, OX, OY, Scale);
          finally
            FreeFrameLayout(fl);
          end;
        end;
      end;
    okPicture:
      begin
        pic := PictureOf(O);
        if pic <> nil then
        begin
          if (O.CropL or O.CropT or O.CropR or O.CropB) <> 0 then
          begin
            part := pic.GetPart(Rect(Round(pic.Width * O.CropL / 100000), Round(pic.Height * O.CropT / 100000),
              Max(Round(pic.Width * O.CropL / 100000) + 1, pic.Width - Round(pic.Width * O.CropR / 100000)),
              Max(Round(pic.Height * O.CropT / 100000) + 1, pic.Height - Round(pic.Height * O.CropB / 100000)))) as TBGRABitmap;
            sc := part.Resample(Max(1, x2 - x1), Max(1, y2 - y1), rmFineResample) as TBGRABitmap;
            part.Free;
          end
          else sc := pic.Resample(Max(1, x2 - x1), Max(1, y2 - y1), rmFineResample) as TBGRABitmap;
          try
            B.PutImage(x1, y1, sc, dmDrawWithTransparency);
          finally
            sc.Free;
          end;
        end;
      end;
    okRect, okEllipse, okRoundRect, okTriangle, okLine, okArrow, okDiamond, okRightArrow, okStar, okCross, okLeftArrow, okUpArrow, okDownArrow, okLeftRightArrow, okPentagon, okHexagon, okOctagon, okChevron, okHomePlate, okParallelogram, okTrapezoid, okRightTriangle, okStar4, okStar6, okCallout:
      begin
        lw := Max(1, Round(O.LineWidth * Scale));
        if (O.LineDash <> ldSolid) and (O.Kind in [okRect, okEllipse, okRoundRect, okTriangle, okDiamond, okRightArrow, okStar, okCross, okLeftArrow, okUpArrow, okDownArrow, okLeftRightArrow, okPentagon, okHexagon, okOctagon, okChevron, okHomePlate, okParallelogram, okTrapezoid, okRightTriangle, okStar4, okStar6, okCallout]) then
        begin
          { fill as usual, the outline in pieces }
          case O.Kind of
            okRect: if O.HasFill then FillObj(B, O, x1, y1, x2, y2);
            okEllipse:
              if O.HasFill and O.Grad.Active then PaintGradient(B, x1, y1, x2, y2, okEllipse, O.Grad)
              else if O.HasFill then B.FillEllipseAntialias((x1 + x2) / 2, (y1 + y2) / 2, (x2 - x1) / 2, (y2 - y1) / 2, Pix(O.FillColor));
            okRoundRect:
              begin
                rad := ShapeRadius(x2 - x1, y2 - y1, AdjOf(O, 0));
                if O.HasFill and O.Grad.Active then PaintGradient(B, x1, y1, x2, y2, okRoundRect, O.Grad, AdjOf(O, 0), AdjOf(O, 1))
                else if O.HasFill then B.FillRoundRectAntialias(x1, y1, x2, y2, rad, rad, Pix(O.FillColor));
              end;
          else
            begin
              poly := ShapePoly(O.Kind, x2 - x1, y2 - y1, AdjOf(O, 0), AdjOf(O, 1));
              SetLength(pts, Length(poly));
              for k := 0 to High(poly) do pts[k] := PointF(x1 + poly[k].X, y1 + poly[k].Y);
              if O.HasFill and O.Grad.Active then PaintGradient(B, x1, y1, x2, y2, O.Kind, O.Grad, AdjOf(O, 0), AdjOf(O, 1))
              else if O.HasFill then B.FillPolyAntialias(pts, Pix(O.FillColor));
            end;
          end;
          if O.HasLine then
          begin
            outl := ShapeOutlinePx(O, x1, y1, x2, y2);
            DashStroke(B, outl, True, Pix(O.LineColor), lw, O.LineDash);
          end;
          Exit;
        end;
        case O.Kind of
          okRect:
            begin
              if O.HasFill then FillObj(B, O, x1, y1, x2, y2);
              if O.HasLine then B.RectangleAntialias(x1, y1, x2, y2, Pix(O.LineColor), lw);
            end;
          okEllipse:
            begin
              if O.HasFill and O.Grad.Active then PaintGradient(B, x1, y1, x2, y2, okEllipse, O.Grad)
              else if O.HasFill then B.FillEllipseAntialias((x1 + x2) / 2, (y1 + y2) / 2, (x2 - x1) / 2, (y2 - y1) / 2, Pix(O.FillColor));
              if O.HasLine then B.EllipseAntialias((x1 + x2) / 2, (y1 + y2) / 2, (x2 - x1) / 2, (y2 - y1) / 2, Pix(O.LineColor), lw);
            end;
          okRoundRect:
            begin
              rad := ShapeRadius(x2 - x1, y2 - y1, AdjOf(O, 0));
              if O.HasFill and O.Grad.Active then PaintGradient(B, x1, y1, x2, y2, okRoundRect, O.Grad, AdjOf(O, 0), AdjOf(O, 1))
              else if O.HasFill then B.FillRoundRectAntialias(x1, y1, x2, y2, rad, rad, Pix(O.FillColor));
              if O.HasLine then B.RoundRectAntialias(x1, y1, x2, y2, rad, rad, Pix(O.LineColor), lw);
            end;
          okTriangle, okDiamond, okRightArrow, okStar, okCross, okLeftArrow, okUpArrow, okDownArrow, okLeftRightArrow, okPentagon, okHexagon, okOctagon, okChevron, okHomePlate, okParallelogram, okTrapezoid, okRightTriangle, okStar4, okStar6, okCallout:
            begin
              poly := ShapePoly(O.Kind, x2 - x1, y2 - y1, AdjOf(O, 0), AdjOf(O, 1));
              SetLength(pts, Length(poly));
              for k := 0 to High(poly) do pts[k] := PointF(x1 + poly[k].X, y1 + poly[k].Y);
              if O.HasFill and O.Grad.Active then PaintGradient(B, x1, y1, x2, y2, O.Kind, O.Grad, AdjOf(O, 0), AdjOf(O, 1))
              else if O.HasFill then B.FillPolyAntialias(pts, Pix(O.FillColor));
              if O.HasLine then B.DrawPolygonAntialias(pts, Pix(O.LineColor), lw);
            end;
          okLine, okArrow:
            if O.HasLine then
            begin
              if O.FlipH then begin lx1 := x2; lx2 := x1; end else begin lx1 := x1; lx2 := x2; end;
              if O.FlipV then begin ly1 := y2; ly2 := y1; end else begin ly1 := y1; ly2 := y2; end;
              if O.Kind = okArrow then
              begin
                { stop the shaft at the base of the head }
                ang := ArcTan2(ly2 - ly1, lx2 - lx1);
                hl := Max(lw * 5, 10.0);
                B.DrawLineAntialias(lx1, ly1, lx2 - Cos(ang) * hl * 0.8, ly2 - Sin(ang) * hl * 0.8, Pix(O.LineColor), lw);
                SetLength(pts, 3);
                pts[0] := PointF(lx2, ly2);
                pts[1] := PointF(lx2 - Cos(ang) * hl + Sin(ang) * hl * 0.45, ly2 - Sin(ang) * hl - Cos(ang) * hl * 0.45);
                pts[2] := PointF(lx2 - Cos(ang) * hl - Sin(ang) * hl * 0.45, ly2 - Sin(ang) * hl + Cos(ang) * hl * 0.45);
                B.FillPolyAntialias(pts, Pix(O.LineColor));
              end
              else if O.LineDash <> ldSolid then begin SetLength(ln2, 2); ln2[0] := PointF(lx1, ly1); ln2[1] := PointF(lx2, ly2); DashStroke(B, ln2, False, Pix(O.LineColor), lw, O.LineDash); end
              else B.DrawLineAntialias(lx1, ly1, lx2, ly2, Pix(O.LineColor), lw);
            end;
        end;
      end;
  end;
end;

procedure DrawSlideRange(B: TBGRABitmap; Deck: TDeck; S: TSlide; OX, OY: Integer; Scale: Double; ZFrom, ZTo: Integer; Background: Boolean);
var
  m: TMaster;
  bg: Cardinal;
  i, lo, hi, dx, dy: Integer;
  fx, fy: Double;
  o: TSlideObject;
begin
  FieldSlide := S;
  SkipCell := nil;
  m := Deck.FindMaster(S.Master);
  if Background then
  begin
    if S.HasBg then bg := S.Bg
    else if m <> nil then bg := m.Background
    else bg := $FFFFFF;
    if S.HasBg then PaintBackground(B, OX, OY, OX + Round(Deck.Width * Scale), OY + Round(Deck.Height * Scale), bg, S.BgGrad, S.BgImage)
    else if m <> nil then PaintBackground(B, OX, OY, OX + Round(Deck.Width * Scale), OY + Round(Deck.Height * Scale), bg, m.BgGrad, m.BgImage)
    else PaintBackground(B, OX, OY, OX + Round(Deck.Width * Scale), OY + Round(Deck.Height * Scale), bg, NoGradient, '');
    if m <> nil then
      for i := 0 to m.Decor.Count - 1 do
        if (TSlideObject(m.Decor[i]).DecorLayout = '') or (TSlideObject(m.Decor[i]).DecorLayout = S.Layout) then
          DrawObj(B, Deck, nil, TSlideObject(m.Decor[i]), OX, OY, Scale, False);
  end;
  for i := Max(0, ZFrom) to Min(S.Objects.Count - 1, ZTo) do
  begin
    o := TSlideObject(S.Objects[i]);
    lo := 0;
    hi := MaxInt;
    if Assigned(AnimGate) and not AnimGate(o, lo, hi) then Continue;
    DrawParaLo := lo;
    DrawParaHi := hi;
    dx := 0;
    dy := 0;
    if Assigned(AnimOffset) and AnimOffset(o, fx, fy) then
    begin
      dx := Round(fx * Deck.Width * Scale);
      dy := Round(fy * Deck.Height * Scale);
    end;
    try
      DrawObj(B, Deck, S, o, OX + dx, OY + dy, Scale, False);
    finally
      DrawParaLo := 0;
      DrawParaHi := MaxInt;
    end;
  end;
end;

procedure DrawSlide(B: TBGRABitmap; Deck: TDeck; S: TSlide; OX, OY: Integer; Scale: Double; SkipText: TSlideObject);
var
  m: TMaster;
  bg: Cardinal;
  i, lo, hi: Integer;
  o: TSlideObject;
begin
  if SkipText = nil then
  begin
    DrawSlideRange(B, Deck, S, OX, OY, Scale, 0, MaxInt, True);
    Exit;
  end;
  FieldSlide := S;
  SkipCell := SkipText;
  m := Deck.FindMaster(S.Master);
  if S.HasBg then bg := S.Bg
  else if m <> nil then bg := m.Background
  else bg := $FFFFFF;
  if S.HasBg then PaintBackground(B, OX, OY, OX + Round(Deck.Width * Scale), OY + Round(Deck.Height * Scale), bg, S.BgGrad, S.BgImage)
  else if m <> nil then PaintBackground(B, OX, OY, OX + Round(Deck.Width * Scale), OY + Round(Deck.Height * Scale), bg, m.BgGrad, m.BgImage)
  else PaintBackground(B, OX, OY, OX + Round(Deck.Width * Scale), OY + Round(Deck.Height * Scale), bg, NoGradient, '');
  if m <> nil then
    for i := 0 to m.Decor.Count - 1 do
      if (TSlideObject(m.Decor[i]).DecorLayout = '') or (TSlideObject(m.Decor[i]).DecorLayout = S.Layout) then
        DrawObj(B, Deck, nil, TSlideObject(m.Decor[i]), OX, OY, Scale, False);
  lo := 0; hi := 0;
  for i := 0 to S.Objects.Count - 1 do
  begin
    o := TSlideObject(S.Objects[i]);
    DrawObj(B, Deck, S, o, OX, OY, Scale, o = SkipText);
  end;
end;

procedure DrawObjectUnits(B: TBGRABitmap; Deck: TDeck; S: TSlide; O: TSlideObject; OX, OY: Integer; Scale: Double; Lo, Hi, Mode, UnitLo, UnitHi: Integer);
var
  fx, fy: Double;
begin
  FieldSlide := S;
  SkipCell := nil;
  DrawParaLo := Lo;
  DrawParaHi := Hi;
  DrawUnitMode := Mode;
  DrawUnitLo := UnitLo;
  DrawUnitHi := UnitHi;
  if Assigned(AnimOffset) and AnimOffset(O, fx, fy) then
  begin
    OX := OX + Round(fx * Deck.Width * Scale);
    OY := OY + Round(fy * Deck.Height * Scale);
  end;
  try
    DrawObj(B, Deck, S, O, OX, OY, Scale, False);
  finally
    DrawParaLo := 0;
    DrawParaHi := MaxInt;
    DrawUnitMode := 0;
    DrawUnitLo := 0;
    DrawUnitHi := MaxInt;
  end;
end;

procedure DrawObjectAlone(B: TBGRABitmap; Deck: TDeck; S: TSlide; O: TSlideObject; OX, OY: Integer; Scale: Double; Lo, Hi: Integer);
begin
  DrawObjectUnits(B, Deck, S, O, OX, OY, Scale, Lo, Hi, 0, 0, MaxInt);
end;

function ObjectPixelBox(Deck: TDeck; S: TSlide; O: TSlideObject; OX, OY: Integer; Scale: Double): TRect;
var
  r: TRect100;
begin
  r := Deck.RectOf(S, O);
  if (O.Rotation <> 0) and Rotatable(O) then r := RotatedBounds(r, O.Rotation);
  Result := Rect(OX + Round(r.X * Scale), OY + Round(r.Y * Scale), OX + Round((r.X + r.W) * Scale), OY + Round((r.Y + r.H) * Scale));
end;

procedure ComposeEffect(Dst, Layer: TBGRABitmap; Effect: TAnimEffect; Dir: Integer; P: Double; const Box, Slide: TRect);
var
  dx, dy, w, h, nw, nh: Integer;
  src, dest: TRect;
  part, sc: TBGRABitmap;
begin
  P := Max(0, Min(1, P));
  if P <= 0 then Exit;
  w := Box.Right - Box.Left;
  h := Box.Bottom - Box.Top;
  if (P >= 1) or (Effect = aeAppear) or (w < 1) or (h < 1) then
  begin
    Dst.PutImage(0, 0, Layer, dmDrawWithTransparency);
    Exit;
  end;
  case Effect of
    aeFade: Dst.PutImage(0, 0, Layer, dmDrawWithTransparency, Round(P * 255));
    aeWipe:
      begin
        src := Box;
        case Dir and 3 of
          0: src.Right := Box.Left + Round(w * P);
          1: src.Bottom := Box.Top + Round(h * P);
          2: src.Left := Box.Right - Round(w * P);
        else src.Top := Box.Bottom - Round(h * P);
        end;
        if (src.Right > src.Left) and (src.Bottom > src.Top) then
          Dst.PutImagePart(src.Left, src.Top, Layer, src, dmDrawWithTransparency);
      end;
    aeFly:
      begin
        dx := 0; dy := 0;
        case Dir and 3 of
          0: dx := -Round((Box.Right - Slide.Left) * (1 - P));
          1: dy := -Round((Box.Bottom - Slide.Top) * (1 - P));
          2: dx := Round((Slide.Right - Box.Left) * (1 - P));
        else dy := Round((Slide.Bottom - Box.Top) * (1 - P));
        end;
        { the object moved, kept inside the slide }
        src := Box;
        OffsetRect(src, dx, dy);
        dest := src;
        IntersectRect(dest, dest, Slide);
        if IsRectEmpty(dest) then Exit;
        src := dest;
        OffsetRect(src, -dx, -dy);
        Dst.PutImagePart(dest.Left, dest.Top, Layer, src, dmDrawWithTransparency);
      end;
    aeZoom:
      begin
        nw := Max(1, Round(w * P));
        nh := Max(1, Round(h * P));
        part := Layer.GetPart(Box) as TBGRABitmap;
        try
          sc := part.Resample(nw, nh, rmSimpleStretch) as TBGRABitmap;
          try
            Dst.PutImage(Box.Left + (w - nw) div 2, Box.Top + (h - nh) div 2, sc, dmDrawWithTransparency);
          finally
            sc.Free;
          end;
        finally
          part.Free;
        end;
      end;
  end;
end;

procedure ComposeEmphasis(Dst, Layer: TBGRABitmap; Effect: TAnimEffect; P: Double; const Box: TRect);
var
  part, sc: TBGRABitmap;
  w, h, nw, nh: Integer;
  f: Double;
begin
  w := Box.Right - Box.Left;
  h := Box.Bottom - Box.Top;
  if (w < 1) or (h < 1) then Exit;
  P := Max(0, Min(1, P));
  if (P <= 0) or (P >= 1) or not (Effect in [aeSpin, aeGrow]) then
  begin
    Dst.PutImage(0, 0, Layer, dmDrawWithTransparency);
    Exit;
  end;
  part := Layer.GetPart(Box) as TBGRABitmap;
  try
    if Effect = aeSpin then
      Dst.PutImageAngle((Box.Left + Box.Right) / 2, (Box.Top + Box.Bottom) / 2, part, P * 360, w / 2, h / 2, 255, True)
    else
    begin
      f := 1 + 0.3 * Sin(Pi * P);
      nw := Max(1, Round(w * f));
      nh := Max(1, Round(h * f));
      sc := part.Resample(nw, nh, rmSimpleStretch) as TBGRABitmap;
      try
        Dst.PutImage(Box.Left + (w - nw) div 2, Box.Top + (h - nh) div 2, sc, dmDrawWithTransparency);
      finally
        sc.Free;
      end;
    end;
  finally
    part.Free;
  end;
end;

finalization
  ClearPictureCache;
  Pics.Free;
  Measure.Free;
  FontSet.Free;
end.
