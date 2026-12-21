program picture_test;
{$mode objfpc}{$H+}
{ cropped pictures (ODP, PPTX, PDF) and pictures of other kinds (GIF, BMP, TIFF, SVG) turned into PNG }
uses SysUtils, Classes, FPImage, FPWritePNG, FPWriteBMP, FPWriteTiff, uRich, uSlide, uImageConv, uImage, uOdp, uPptxOut, uPptxIn, uSlidePdf;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

function Made(W: TFPCustomImageWriter): RawByteString;
var
  img: TFPMemoryImage;
  ms: TMemoryStream;
  x, y: Integer;
begin
  img := TFPMemoryImage.Create(40, 20);
  ms := TMemoryStream.Create;
  try
    img.UsePalette := False;
    for y := 0 to 19 do
      for x := 0 to 39 do img.Colors[x, y] := FPColor(x * 1600, y * 3200, 30000, 65535);
    img.SaveToStream(ms, W);
    SetLength(Result, ms.Size);
    Move(ms.Memory^, Result[1], ms.Size);
  finally
    ms.Free;
    img.Free;
    W.Free;
  end;
end;

procedure Kind(const Name: string; const Data: RawByteString);
var
  d: RawByteString;
  mime: string;
  w, h: Integer;
begin
  d := Data;
  Check(NormalizeImage(d, mime), Name + ': converted');
  Check(mime = 'image/png', Name + ': is PNG');
  Check(ImageInfo(d, mime, w, h) and (w = 40) and (h = 20), Name + ': size kept');
end;

function Pic(D: TDeck): TSlideObject;
var
  i: Integer;
begin
  Result := nil;
  for i := 0 to D.Slides[0].Objects.Count - 1 do
    if TSlideObject(D.Slides[0].Objects[i]).Kind = okPicture then Result := TSlideObject(D.Slides[0].Objects[i]);
end;

procedure Same(D: TDeck; const What: string);
var
  o: TSlideObject;
begin
  o := Pic(D);
  Check(o <> nil, What + ': picture');
  if o = nil then Exit;
  Check((o.CropL = 10000) and (o.CropT = 5000) and (o.CropR = 20000) and (o.CropB = 0), What + Format(': crop %d %d %d %d', [o.CropL, o.CropT, o.CropR, o.CropB]));
end;

var
  d, d2: TDeck;
  s: TSlide;
  o: TSlideObject;
  w: TStringList;
  png: RawByteString;
  svg: RawByteString;
  mime: string;
  tw: TFPWriterTiff;
  gif: RawByteString;
  gw, gh: Integer;
begin
  ForceDirectories('build/test');
  gif := #$47#$49#$46#$38#$39#$61#$01#$00#$01#$00#$80#$00#$00#$00#$00#$00#$FF#$FF#$FF#$21#$F9#$04#$01#$00#$00#$00#$00#$2C#$00#$00#$00#$00#$01#$00#$01#$00#$00#$02#$02#$44#$01#$00#$3B;
  Check(NormalizeImage(gif, mime) and (mime = 'image/png') and ImageInfo(gif, mime, gw, gh) and (gw = 1) and (gh = 1), 'gif');
  Kind('bmp', Made(TFPWriterBMP.Create));
  tw := TFPWriterTiff.Create;
  Kind('tiff', Made(tw));
  svg := '<svg xmlns="http://www.w3.org/2000/svg" width="40" height="20"><rect width="40" height="20" fill="red"/></svg>';
  mime := '';
  if NormalizeImage(svg, mime) then Check(mime = 'image/png', 'svg: png')
  else WriteLn('note: no SVG converter installed, svg not checked');
  png := Made(TFPWriterPNG.Create);
  d := TDeck.Create;
  w := TStringList.Create;
  try
    s := d.AddSlide('Default', 'Title and Body');
    o := d.AddPicture(s, png, Rect100(2000, 5000, 8000, 4000), 'cropped');
    o.CropL := 10000; o.CropT := 5000; o.CropR := 20000; o.CropB := 0;
    SaveOdp(d, 'build/test/crop.odp');
    d2 := TDeck.Create;
    try
      LoadOdp(d2, 'build/test/crop.odp', w);
      Same(d2, 'odp');
    finally
      d2.Free;
    end;
    SavePptx(d, 'build/test/crop.pptx', w);
    d2 := TDeck.Create;
    try
      LoadPptx(d2, 'build/test/crop.pptx', w);
      Same(d2, 'pptx');
    finally
      d2.Free;
    end;
    ExportDeckPdf(d, 'build/test/crop.pdf');
    Check(FileExists('build/test/crop.pdf'), 'pdf');
  finally
    w.Free;
    d.Free;
  end;
  if fails = 0 then WriteLn('picture_test: all passed') else begin WriteLn('picture_test: ', fails, ' FAILED'); Halt(1); end;
end.
