unit uMedia;
{$mode objfpc}{$H+}
{ Video and audio on slides: which files count, and the picture that stands for one (a poster) where a format needs a picture. }

interface

uses SysUtils, Classes;

{ the MIME type of a media file by its name, '' when it is not one we take }
function MediaMimeOfFile(const FileName: string): string;
function MediaExtOfMime(const Mime: string): string;
function IsMediaMime(const Mime: string): Boolean;
function IsVideoMime(const Mime: string): Boolean;
{ a PNG: dark box with a play triangle (video) or a note-like bar (audio) }
function MediaPosterPng(Audio: Boolean): RawByteString;

const
  MediaFilter = 'Video and audio|*.mp4;*.m4v;*.mov;*.webm;*.ogv;*.avi;*.mp3;*.m4a;*.wav;*.ogg;*.oga|All files|*';

implementation

uses FPImage, FPWritePNG;

const
  Known: array[0..10, 0..1] of string = (
    ('mp4', 'video/mp4'), ('m4v', 'video/mp4'), ('mov', 'video/quicktime'), ('webm', 'video/webm'), ('ogv', 'video/ogg'),
    ('avi', 'video/x-msvideo'), ('mp3', 'audio/mpeg'), ('m4a', 'audio/mp4'), ('wav', 'audio/wav'), ('ogg', 'audio/ogg'),
    ('oga', 'audio/ogg'));

function MediaMimeOfFile(const FileName: string): string;
var
  e: string;
  i: Integer;
begin
  Result := '';
  e := LowerCase(Copy(ExtractFileExt(FileName), 2, 10));
  for i := 0 to High(Known) do
    if Known[i, 0] = e then Exit(Known[i, 1]);
end;

function MediaExtOfMime(const Mime: string): string;
var
  i: Integer;
begin
  for i := 0 to High(Known) do
    if Known[i, 1] = Mime then Exit(Known[i, 0]);
  Result := 'bin';
end;

function IsMediaMime(const Mime: string): Boolean;
begin
  Result := (Copy(Mime, 1, 6) = 'video/') or (Copy(Mime, 1, 6) = 'audio/');
end;

function IsVideoMime(const Mime: string): Boolean;
begin
  Result := Copy(Mime, 1, 6) = 'video/';
end;

function MediaPosterPng(Audio: Boolean): RawByteString;
const
  W = 320;
  H = 180;
var
  img: TFPMemoryImage;
  wr: TFPWriterPNG;
  ms: TMemoryStream;
  x, y: Integer;
  dark, light: TFPColor;
  inside: Boolean;
begin
  dark := FPColor($3000, $3000, $3000);
  light := FPColor($E000, $E000, $E000);
  img := TFPMemoryImage.Create(W, H);
  wr := TFPWriterPNG.Create;
  ms := TMemoryStream.Create;
  try
    for y := 0 to H - 1 do
      for x := 0 to W - 1 do
      begin
        if Audio then
          inside := (x > 100) and (x < 220) and (y > 82) and (y < 98)
        else
          inside := (x >= 125) and (x <= 205) and (Abs(y - 90) <= (205 - x) * 45 div 80);
        if inside then img.Colors[x, y] := light else img.Colors[x, y] := dark;
      end;
    img.SaveToStream(ms, wr);
    SetLength(Result, ms.Size);
    if ms.Size > 0 then Move(ms.Memory^, Result[1], ms.Size);
  finally
    ms.Free;
    wr.Free;
    img.Free;
  end;
end;

end.
