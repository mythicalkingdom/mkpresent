unit uImageConv;
{$mode objfpc}{$H+}
{ Pictures of other kinds as PNG: GIF, BMP and TIFF are read here; SVG, EMF, WMF and WebP are handed to a converter program when one
  is installed (rsvg-convert, inkscape, ImageMagick). The first picture of an animated GIF is taken. No GUI. }

interface

uses SysUtils, Classes;

{ Data as a PNG or JPEG: those two stay as they are, other kinds are converted. Mime: 'image/png' or 'image/jpeg'.
  False when the kind is not known or cannot be converted (then Data is unchanged). }
function NormalizeImage(var Data: RawByteString; out Mime: string): Boolean;
{ 'png', 'jpeg', 'gif', 'bmp', 'tiff', 'svg', 'emf', 'wmf', 'webp' or '' }
function ImageKindOf(const Data: RawByteString): string;

implementation

uses Process, FPImage, FPReadGif, FPReadBMP, FPReadTiff, FPWritePNG;

function ImageKindOf(const Data: RawByteString): string;
var
  head: string;
begin
  Result := '';
  if Length(Data) < 12 then Exit;
  head := Copy(Data, 1, 4096);
  if Copy(Data, 2, 3) = 'PNG' then Result := 'png'
  else if (Byte(Data[1]) = $FF) and (Byte(Data[2]) = $D8) then Result := 'jpeg'
  else if Copy(Data, 1, 3) = 'GIF' then Result := 'gif'
  else if Copy(Data, 1, 2) = 'BM' then Result := 'bmp'
  else if (Copy(Data, 1, 4) = 'II*'#0) or (Copy(Data, 1, 4) = 'MM'#0'*') then Result := 'tiff'
  else if (Copy(Data, 1, 4) = 'RIFF') and (Copy(Data, 9, 4) = 'WEBP') then Result := 'webp'
  else if (Byte(Data[1]) = 1) and (Byte(Data[2]) = 0) and (Byte(Data[3]) = 0) and (Byte(Data[4]) = 0) and (Copy(Data, 41, 4) = ' EMF') then Result := 'emf'
  else if (Byte(Data[1]) = $D7) and (Byte(Data[2]) = $CD) and (Byte(Data[3]) = $C6) and (Byte(Data[4]) = $9A) then Result := 'wmf'
  else if (Pos('<svg', head) > 0) then Result := 'svg';
end;

function ToPngNative(const Data: RawByteString; Rd: TFPCustomImageReaderClass; out Png: RawByteString): Boolean;
var
  img: TFPMemoryImage;
  ms: TMemoryStream;
  r: TFPCustomImageReader;
  wr: TFPWriterPNG;
begin
  Result := False;
  img := TFPMemoryImage.Create(0, 0);
  ms := TMemoryStream.Create;
  try
    ms.WriteBuffer(Data[1], Length(Data));
    ms.Position := 0;
    r := Rd.Create;
    try
      try
        img.LoadFromStream(ms, r);
      except
        Exit;
      end;
    finally
      r.Free;
    end;
    if (img.Width < 1) or (img.Height < 1) then Exit;
    wr := TFPWriterPNG.Create;
    try
      wr.UseAlpha := True;
      wr.WordSized := False;
      ms.Clear;
      img.SaveToStream(ms, wr);
    finally
      wr.Free;
    end;
    SetLength(Png, ms.Size);
    if ms.Size > 0 then Move(ms.Memory^, Png[1], ms.Size);
    Result := Png <> '';
  finally
    ms.Free;
    img.Free;
  end;
end;

function Run(const Exe: string; const Args: array of string): Boolean;
var
  p: TProcess;
  i: Integer;
begin
  Result := False;
  if FileSearch(Exe, GetEnvironmentVariable('PATH')) = '' then
  begin
    { FileSearch needs the separator of this system; try the plain name through the process list }
    if FileSearch(Exe, StringReplace(GetEnvironmentVariable('PATH'), ':', PathSeparator, [rfReplaceAll])) = '' then Exit;
  end;
  p := TProcess.Create(nil);
  try
    p.Executable := Exe;
    for i := 0 to High(Args) do p.Parameters.Add(Args[i]);
    p.Options := [poWaitOnExit, poNoConsole, poStderrToOutPut];
    try
      p.Execute;
      Result := p.ExitStatus = 0;
    except
      Result := False;
    end;
  finally
    p.Free;
  end;
end;

function ToPngExternal(const Data: RawByteString; const Kind: string; out Png: RawByteString): Boolean;
var
  base, inp, outp: string;
  fs: TFileStream;
begin
  Result := False;
  base := IncludeTrailingPathDelimiter(GetTempDir) + 'mkp_conv_' + IntToStr(GetProcessID) + '_' + IntToStr(Random(1000000));
  inp := base + '.' + Kind;
  outp := base + '.png';
  try
    fs := TFileStream.Create(inp, fmCreate);
    try
      fs.WriteBuffer(Data[1], Length(Data));
    finally
      fs.Free;
    end;
    if (Kind = 'svg') and Run('rsvg-convert', ['-d', '192', '-p', '192', '-o', outp, inp]) then
    else if ((Kind = 'svg') or (Kind = 'emf') or (Kind = 'wmf')) and Run('inkscape', [inp, '--export-type=png', '--export-dpi=192', '--export-filename=' + outp]) then
    else if Run('magick', ['-background', 'none', '-density', '192', inp, outp]) then
    else if Run('convert', ['-background', 'none', '-density', '192', inp, outp]) then
    else Exit;
    if not FileExists(outp) then Exit;
    fs := TFileStream.Create(outp, fmOpenRead or fmShareDenyWrite);
    try
      SetLength(Png, fs.Size);
      if fs.Size > 0 then fs.ReadBuffer(Png[1], fs.Size);
    finally
      fs.Free;
    end;
    Result := Copy(Png, 2, 3) = 'PNG';
  finally
    if FileExists(inp) then DeleteFile(inp);
    if FileExists(outp) then DeleteFile(outp);
  end;
end;

function NormalizeImage(var Data: RawByteString; out Mime: string): Boolean;
var
  k: string;
  png: RawByteString;
begin
  Result := False;
  Mime := '';
  k := ImageKindOf(Data);
  if k = 'png' then begin Mime := 'image/png'; Exit(True); end;
  if k = 'jpeg' then begin Mime := 'image/jpeg'; Exit(True); end;
  if k = '' then Exit;
  png := '';
  if k = 'gif' then Result := ToPngNative(Data, TFPReaderGif, png)
  else if k = 'bmp' then Result := ToPngNative(Data, TFPReaderBMP, png)
  else if k = 'tiff' then Result := ToPngNative(Data, TFPReaderTiff, png);
  if not Result then Result := ToPngExternal(Data, k, png);
  if Result then begin Data := png; Mime := 'image/png'; end;
end;

end.
