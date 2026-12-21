unit uRotImage;
{$mode objfpc}{$H+}
{ A picture turned by an angle, as a PNG with a transparent surround (for the PDF export, which has no rotation of its own). }

interface

uses SysUtils, Classes, Math, FPImage, FPReadPNG, FPReadJPEG, FPWritePNG;

{ Data: a PNG or JPEG; W, H: the size the picture has on the slide (any unit); Deg clockwise. Gives the PNG of the box that holds the
  turned picture, whose size in the same unit is BW x BH. '' when the picture cannot be read. }
function RotatePicture(const Data: RawByteString; IsPng: Boolean; W, H: Double; Deg: Integer; out BW, BH: Double): RawByteString;

{ the picture with the given parts cut off (1/100000 of the width or height); a PNG. '' when it cannot be read. }
function CropPicture(const Data: RawByteString; IsPng: Boolean; L, T, R, B: Integer): RawByteString;

implementation

function CropPicture(const Data: RawByteString; IsPng: Boolean; L, T, R, B: Integer): RawByteString;
var
  src, dst: TFPMemoryImage;
  rd: TFPCustomImageReader;
  wr: TFPWriterPNG;
  ms: TMemoryStream;
  x0, y0, x1, y1, x, y: Integer;
begin
  Result := '';
  if Length(Data) < 8 then Exit;
  src := TFPMemoryImage.Create(0, 0);
  ms := TMemoryStream.Create;
  try
    ms.WriteBuffer(Data[1], Length(Data));
    ms.Position := 0;
    if IsPng then rd := TFPReaderPNG.Create else rd := TFPReaderJPEG.Create;
    try
      try
        src.LoadFromStream(ms, rd);
      except
        Exit;
      end;
    finally
      rd.Free;
    end;
    if (src.Width < 1) or (src.Height < 1) then Exit;
    x0 := Max(0, Min(src.Width - 1, Round(src.Width * L / 100000)));
    y0 := Max(0, Min(src.Height - 1, Round(src.Height * T / 100000)));
    x1 := Max(x0 + 1, Min(src.Width, src.Width - Round(src.Width * R / 100000)));
    y1 := Max(y0 + 1, Min(src.Height, src.Height - Round(src.Height * B / 100000)));
    dst := TFPMemoryImage.Create(x1 - x0, y1 - y0);
    try
      dst.UsePalette := False;
      for y := y0 to y1 - 1 do
        for x := x0 to x1 - 1 do dst.Colors[x - x0, y - y0] := src.Colors[x, y];
      wr := TFPWriterPNG.Create;
      try
        wr.UseAlpha := True;
        wr.WordSized := False;
        ms.Clear;
        dst.SaveToStream(ms, wr);
      finally
        wr.Free;
      end;
      SetLength(Result, ms.Size);
      if ms.Size > 0 then Move(ms.Memory^, Result[1], ms.Size);
    finally
      dst.Free;
    end;
  finally
    ms.Free;
    src.Free;
  end;
end;

function RotatePicture(const Data: RawByteString; IsPng: Boolean; W, H: Double; Deg: Integer; out BW, BH: Double): RawByteString;
var
  src, dst: TFPMemoryImage;
  rd: TFPCustomImageReader;
  wr: TFPWriterPNG;
  ms: TMemoryStream;
  a, ca, sa, k, u, v, fx, fy, wsum: Double;
  ow, oh, x, y, x0, y0, c: Integer;
  px: array[0..3] of TFPColor;
  wt: array[0..3] of Double;
  r, g, b, al: Double;

  function Px_(ix, iy: Integer): TFPColor;
  begin
    ix := Max(0, Min(src.Width - 1, ix));
    iy := Max(0, Min(src.Height - 1, iy));
    Result := src.Colors[ix, iy];
  end;

begin
  Result := '';
  BW := W; BH := H;
  if (Length(Data) < 8) or (W <= 0) or (H <= 0) then Exit;
  src := TFPMemoryImage.Create(0, 0);
  ms := TMemoryStream.Create;
  try
    ms.WriteBuffer(Data[1], Length(Data));
    ms.Position := 0;
    if IsPng then rd := TFPReaderPNG.Create else rd := TFPReaderJPEG.Create;
    try
      try
        src.LoadFromStream(ms, rd);
      except
        Exit;
      end;
    finally
      rd.Free;
    end;
    if (src.Width < 1) or (src.Height < 1) then Exit;
    a := Deg * Pi / 180;
    ca := Cos(a);
    sa := Sin(a);
    BW := W * Abs(ca) + H * Abs(sa);
    BH := W * Abs(sa) + H * Abs(ca);
    { pixels per unit: that of the picture, but not more than about 2000 px on a side }
    k := Min(src.Width / W, src.Height / H);
    k := Min(k, 2000 / Max(BW, BH));
    if k <= 0 then Exit;
    ow := Max(1, Round(BW * k));
    oh := Max(1, Round(BH * k));
    dst := TFPMemoryImage.Create(ow, oh);
    try
      dst.UsePalette := False;
      for y := 0 to oh - 1 do
        for x := 0 to ow - 1 do
        begin
          { the point of the box, taken back into the picture's own axes }
          u := (x + 0.5) / k - BW / 2;
          v := (y + 0.5) / k - BH / 2;
          fx := (u * ca + v * sa + W / 2) / W * src.Width - 0.5;
          fy := (-u * sa + v * ca + H / 2) / H * src.Height - 0.5;
          if (fx < -1) or (fy < -1) or (fx > src.Width) or (fy > src.Height) then
          begin
            dst.Colors[x, y] := FPColor(0, 0, 0, 0);
            Continue;
          end;
          x0 := Floor(fx);
          y0 := Floor(fy);
          px[0] := Px_(x0, y0); px[1] := Px_(x0 + 1, y0); px[2] := Px_(x0, y0 + 1); px[3] := Px_(x0 + 1, y0 + 1);
          wt[0] := (1 - (fx - x0)) * (1 - (fy - y0));
          wt[1] := (fx - x0) * (1 - (fy - y0));
          wt[2] := (1 - (fx - x0)) * (fy - y0);
          wt[3] := (fx - x0) * (fy - y0);
          r := 0; g := 0; b := 0; al := 0; wsum := 0;
          for c := 0 to 3 do
          begin
            { colours count by their opacity, so a clear edge does not darken the picture }
            r := r + px[c].red * px[c].alpha / 65535 * wt[c];
            g := g + px[c].green * px[c].alpha / 65535 * wt[c];
            b := b + px[c].blue * px[c].alpha / 65535 * wt[c];
            al := al + px[c].alpha * wt[c];
            wsum := wsum + wt[c];
          end;
          { a point outside the picture fades with the distance }
          if (fx < 0) or (fy < 0) or (fx > src.Width - 1) or (fy > src.Height - 1) then
            al := al * Max(0, 1 - Max(Max(-fx, fx - (src.Width - 1)), Max(-fy, fy - (src.Height - 1))));
          if al < 1 then dst.Colors[x, y] := FPColor(0, 0, 0, 0)
          else
            dst.Colors[x, y] := FPColor(Min(65535, Round(r / (al / 65535))), Min(65535, Round(g / (al / 65535))),
              Min(65535, Round(b / (al / 65535))), Min(65535, Round(al)));
        end;
      wr := TFPWriterPNG.Create;
      try
        wr.UseAlpha := True;
        wr.WordSized := False;
        ms.Clear;
        dst.SaveToStream(ms, wr);
      finally
        wr.Free;
      end;
      SetLength(Result, ms.Size);
      if ms.Size > 0 then Move(ms.Memory^, Result[1], ms.Size);
    finally
      dst.Free;
    end;
  finally
    ms.Free;
    src.Free;
  end;
end;

end.
