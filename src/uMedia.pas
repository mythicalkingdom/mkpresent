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
{ times of a video or sound: seconds, or minutes:seconds, with a decimal part ('90', '1:30', '1:30.5'); '' = 0 }
function ParseMediaTime(const S: string; out Ms: Integer): Boolean;
function FormatMediaTime(Ms: Integer): string;
{ a PNG: dark box with a play triangle (video) or a note-like bar (audio) }
function MediaPosterPng(Audio: Boolean): RawByteString;

const
  MediaFilter = 'Video and audio|*.mp4;*.m4v;*.mov;*.webm;*.ogv;*.avi;*.mp3;*.m4a;*.wav;*.ogg;*.oga|All files|*';

implementation

uses FPImage, FPWritePNG;

function ParseMediaTime(const S: string; out Ms: Integer): Boolean;
var
  t, a, b: string;
  p: Integer;
  m, sec: Double;
  fs: TFormatSettings;
begin
  Result := False;
  Ms := 0;
  t := Trim(S);
  if t = '' then Exit(True);
  fs := DefaultFormatSettings;
  fs.DecimalSeparator := '.';
  p := Pos(':', t);
  if p > 0 then
  begin
    a := Copy(t, 1, p - 1);
    b := Copy(t, p + 1, MaxInt);
    if Pos(':', b) > 0 then Exit;
    if not TryStrToFloat(a, m, fs) then Exit;
    if not TryStrToFloat(b, sec, fs) then Exit;
    if (m < 0) or (sec < 0) or (sec >= 60) or (Frac(m) <> 0) then Exit;
    m := m * 60 + sec;
  end
  else if not TryStrToFloat(t, m, fs) then Exit;
  if (m < 0) or (m > 86400) then Exit;
  Ms := Round(m * 1000);
  Result := True;
end;

function FormatMediaTime(Ms: Integer): string;
var
  s: Double;
begin
  if Ms <= 0 then Exit('');
  s := (Ms mod 60000) / 1000;
  Result := IntToStr(Ms div 60000) + ':';
  if s < 10 then Result := Result + '0';
  Result := Result + StringReplace(FormatFloat('0.###', s, DefaultFormatSettings), ',', '.', []);
end;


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
