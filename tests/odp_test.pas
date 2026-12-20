program odp_test;
{$mode objfpc}{$H+}
{ ODP round trip: save a deck, load it into a new one and compare; the package is checked (mimetype first and stored);
  LibreOffice, if installed, converts the file to PDF as a check that another program reads what we wrote. }
uses SysUtils, Classes, Math, uRich, uSlide, uOdp;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin WriteLn('FAIL: ', msg); Inc(fails); end;
end;

function LoadFile(const fn: string): RawByteString;
var
  fs: TFileStream;
begin
  Result := '';
  fs := TFileStream.Create(fn, fmOpenRead);
  try
    SetLength(Result, fs.Size);
    if fs.Size > 0 then fs.ReadBuffer(Result[1], fs.Size);
  finally
    fs.Free;
  end;
end;

function Sh(const cmd: string): Boolean;
begin
  Result := ExecuteProcess('/bin/sh', ['-c', '(' + cmd + ') > ' + GetCurrentDir + '/build/test/sh.out 2>&1']) = 0;
end;

function MakeDeck(W, H: Integer): TDeck;
var
  s: TSlide;
  o: TSlideObject;
  e: TDocPos;
  f: TRunFormat;
begin
  Result := TDeck.Create;
  Result.Title := 'Sunday & "Songs" <1>';
  Result.SetSize(W, H, False);
  s := Result.AddSlide('Default', 'Title Slide');
  Result.SetText(s.FindPlaceholder('title', 0), 'Welcome', 'Title');
  Result.SetText(s.FindPlaceholder('subtitle', 0), 'Sunday morning', 'Subtitle');

  s := Result.AddSlide('Default', 'Title and Body');
  Result.SetText(s.FindPlaceholder('title', 0), 'Announcements & news', 'Title');
  o := s.FindPlaceholder('body', 0);
  Result.SetText(o, 'Potluck after the service'#10'Choir practice Thursday', 'Body 1');
  { direct formatting inside a paragraph, and a character style }
  f := EmptyFormat;
  f.Style := 'Strong';
  e := o.Text.InsertText(DocPos(1, o.Text.ParaLength(1)), ' (all welcome)', f);
  s.Notes.SetPlainText('Remember to thank the cooks.');
  s.Notes.SetParaStyle(0, 0, 'Note');
  o := Result.AddShape(s, okRect, Rect100(1000, 13500, 4000, 1000));
  o.FillColor := $3D5A8A;
  o := Result.AddText(s, Rect100(20000, 13000, 7000, 2000), 'Caption');
  o.Anchor := vaMiddle;
  Result.SetText(o, 'own frame', 'Caption');

  s := Result.AddSlide('Default', 'Scripture');
  s.Hidden := True;
  s.HasBg := True;
  s.Bg := $102040;
  o := s.FindPlaceholder('body', 0);
  o.HasGeom := True;
  o.Geom := Rect100(2000, 2000, 24000, 9000);
  Result.SetText(o, 'But seek ye first the kingdom of God.', 'Scripture');
  Result.AddShape(s, okEllipse, Rect100(500, 500, 1500, 1500)).HasLine := True;
end;

procedure Run(const Tag: string; W, H: Integer);
var
  a, b: TDeck;
  fn: string;
  warn: TStringList;
  i, j: Integer;
  sa, sb: TSlide;
  oa, ob: TSlideObject;
  ra, rb: TRect100;
begin
  a := MakeDeck(W, H);
  b := TDeck.Create;
  warn := TStringList.Create;
  try
    fn := 'build/test/deck_' + Tag + '.odp';
    SaveOdp(a, fn, warn);
    Check(FileExists(fn), Tag + ': file written');
    Check(warn.Count = 0, Tag + ': no warnings on save: ' + warn.Text);
    Check(Copy(LoadFile(fn), 1, 2) = 'PK', Tag + ': a zip');
    Check(Pos('mimetypeapplication/vnd.oasis.opendocument.presentation', LoadFile(fn)) = 31, Tag + ': mimetype first, stored');

    warn.Clear;
    LoadOdp(b, fn, warn);
    Check(warn.Count = 0, Tag + ': no warnings on load: ' + warn.Text);
    Check(b.Title = a.Title, Tag + ': title');
    Check((b.Width = a.Width) and (b.Height = a.Height), Tag + ': size ' + IntToStr(b.Width) + 'x' + IntToStr(b.Height));
    Check(b.MasterCount = a.MasterCount, Tag + ': masters');
    Check(Length(b.Masters[0].Layouts) = Length(a.Masters[0].Layouts), Tag + ': layouts');
    Check(b.SlideCount = a.SlideCount, Tag + ': slide count');
    for i := 0 to Min(a.SlideCount, b.SlideCount) - 1 do
    begin
      sa := a.Slides[i]; sb := b.Slides[i];
      Check((sa.Master = sb.Master) and (sa.Layout = sb.Layout), Tag + ': slide ' + IntToStr(i) + ' layout');
      Check(sa.Hidden = sb.Hidden, Tag + ': slide ' + IntToStr(i) + ' hidden');
      Check((sa.HasBg = sb.HasBg) and (sa.Bg = sb.Bg), Tag + ': slide ' + IntToStr(i) + ' background');
      Check(sa.Notes.PlainText = sb.Notes.PlainText, Tag + ': slide ' + IntToStr(i) + ' notes: "' + UTF8Encode(sb.Notes.PlainText) + '"');
      Check(sa.Objects.Count = sb.Objects.Count, Tag + ': slide ' + IntToStr(i) + ' objects ' + IntToStr(sb.Objects.Count));
      for j := 0 to Min(sa.Objects.Count, sb.Objects.Count) - 1 do
      begin
        oa := TSlideObject(sa.Objects[j]); ob := TSlideObject(sb.Objects[j]);
        Check(oa.Kind = ob.Kind, Tag + ': object kind');
        Check((oa.Placeholder = ob.Placeholder) and (oa.PhIndex = ob.PhIndex) and (oa.HasGeom = ob.HasGeom), Tag + ': placeholder identity');
        ra := a.RectOf(sa, oa); rb := b.RectOf(sb, ob);
        Check((Abs(ra.X - rb.X) <= 1) and (Abs(ra.Y - rb.Y) <= 1) and (Abs(ra.W - rb.W) <= 1) and (Abs(ra.H - rb.H) <= 1),
          Format('%s: slide %d object %d place (%d,%d,%d,%d) vs (%d,%d,%d,%d)', [Tag, i, j, ra.X, ra.Y, ra.W, ra.H, rb.X, rb.Y, rb.W, rb.H]));
        if oa.Kind = okText then
        begin
          Check(oa.Text.PlainText = ob.Text.PlainText, Tag + ': text "' + UTF8Encode(oa.Text.PlainText) + '" vs "' + UTF8Encode(ob.Text.PlainText) + '"');
          Check(oa.Text.ParaCount = ob.Text.ParaCount, Tag + ': paragraph count');
          if (oa.Text.ParaCount = ob.Text.ParaCount) and (oa.Text.ParaCount > 0) then
            Check(oa.Text.ParaStyleName(0) = ob.Text.ParaStyleName(0), Tag + ': paragraph style ' + oa.Text.ParaStyleName(0) + ' vs ' + ob.Text.ParaStyleName(0));
          Check(oa.Anchor = ob.Anchor, Tag + ': anchor');
        end
        else
          Check((oa.HasFill = ob.HasFill) and (oa.FillColor = ob.FillColor) and (oa.HasLine = ob.HasLine), Tag + ': shape look');
      end;
    end;
    { the style sheet came back: the Scripture style has its part, Body 1 is a list }
    Check(Length(b.Styles.StyleParts('Scripture')) = 1, Tag + ': Scripture part survives');
    Check(b.Styles.StyleAt(0).Name <> '', Tag + ': styles loaded');
    if (b.SlideCount > 1) and (b.Slides[1].FindPlaceholder('body', 0) <> nil) then
      Check(b.Slides[1].FindPlaceholder('body', 0).Text.ParaStyle(0).ListKind = lkBullet, Tag + ': Body 1 is still a bulleted list');
    { another program reads it: LibreOffice makes a PDF with a page for each slide (hidden slides are not exported by default) }
    if Sh('command -v soffice') then
    begin
      Check(Sh('cd build/test && rm -f deck_' + Tag + '.pdf && timeout 120 soffice --headless --convert-to pdf deck_' + Tag + '.odp'), Tag + ': LibreOffice converts it');
      Check(FileExists('build/test/deck_' + Tag + '.pdf'), Tag + ': LibreOffice PDF exists');
    end;
  finally
    warn.Free;
    a.Free;
    b.Free;
  end;
end;

begin
  ForceDirectories('build/test');
  Run('16x9', Slide16x9W, Slide16x9H);
  Run('4x3', Slide4x3W, Slide4x3H);
  Run('portrait', 21000, 29700);
  if fails = 0 then WriteLn('odp_test: all passed') else begin WriteLn('odp_test: ', fails, ' FAILED'); Halt(1); end;
end.
