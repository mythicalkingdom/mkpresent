unit uSlideMd;
{$mode objfpc}{$H+}
{ A deck as a Markdown outline: the quickest way to make slides, and a handout/bulletin text out of a deck.

    # Title                  a title slide (the plain text under it is its subtitle); with a list under it, a Title and Body slide
    ## Heading               a Title and Body slide (headings down to SlideLevel start slides; the default is 2)
    | a | b |               a table (the row under the first one, |---|---|, is the header rule): a slide of its own, with
                             the heading as title
    - point                  Body 1; two spaces or a tab of indent make it Body 2, 3 ... 5   (1. 2. are bullets too)
    > Matthew 6:33 KJV       a quotation: style Scripture. A last line that looks like a reference (Book 1:2) or starts
                             with a dash becomes its Reference part. Under a heading the quotation is the body of that
                             slide; on its own it gets a slide of its own with the Scripture layout.
    ---                      a slide break. Text lines alone on a slide make a Lyrics slide.
    Notes: ...               the lines after it, up to the next slide, are the speaker notes
    <!-- hidden -->          the next slide is hidden
    **bold**  *italic*       the character styles Strong and Emphasis
    [text](address)          a link (web or mail address, or #5 for slide 5)
    ![alt](picture.png)      a PNG or JPEG picture, found next to the outline file. With text on the slide it goes to the
                             right of it, otherwise it fills the body. Export writes the pictures to a folder name_files.

  MaxBodyLines > 0 splits a slide that has more paragraphs than that into several with the same title (Title + ContSuffix).
  Export writes the same form, so that a deck round-trips (what has no place in an outline is left out: pictures, shapes,
  positions). No GUI dependencies. }

interface

uses Classes, SysUtils, uSlide;

type
  TOutlineOptions = record
    SlideLevel: Integer;        { headings of this level and above (1..SlideLevel) start a slide; default 2 }
    MaxBodyLines: Integer;      { 0 = no limit }
    ContSuffix: string;         { added to the title of a continuation slide }
    MasterName: string;         { '' = the first master }
    BaseDir: string;            { where the pictures of ![alt](file) are looked for; '' = the current folder }
  end;

function DefaultOutlineOptions: TOutlineOptions;

{ add the slides of the outline Text (UTF-8) to the end of Deck }
procedure ImportOutline(Deck: TDeck; const Text: string; const Opt: TOutlineOptions; Warnings: TStrings = nil);
procedure ImportOutlineFile(Deck: TDeck; const FileName: string; const Opt: TOutlineOptions; Warnings: TStrings = nil);
function ExportOutline(Deck: TDeck; const ImageDir: string = ''): string;
procedure ExportOutlineFile(Deck: TDeck; const FileName: string);

implementation

uses Math, StrUtils, uRich, uTable, uImage;

const
  LinkStyle = 'Hyperlink';
  StrongStyle = 'Strong';
  EmphasisStyle = 'Emphasis';
  RefStyle = 'Bible Reference';

function DefaultOutlineOptions: TOutlineOptions;
begin
  Result.SlideLevel := 2;
  Result.MaxBodyLines := 0;
  Result.ContSuffix := ' (cont.)';
  Result.MasterName := '';
  Result.BaseDir := '';
end;

{ ===================================================================== inline markup }

function Run(const Txt: string; const Style: string): TRun;
begin
  Result.Text := UTF8Decode(Txt);
  Result.Fmt := EmptyFormat;
  Result.Fmt.Style := Style;
end;

{ [text](address) at S[I]: its text, address and the place of the closing bracket }
function LinkAhead(const S: string; I: Integer; out Txt, Url: string; out EndAt: Integer): Boolean;
var
  j, k: Integer;
begin
  Result := False;
  j := I + 1;
  while (j <= Length(S)) and (S[j] <> ']') do
  begin
    if S[j] = '\' then Inc(j);
    Inc(j);
  end;
  if (j >= Length(S)) or (S[j + 1] <> '(') then Exit;
  k := PosEx(')', S, j + 2);
  if k = 0 then Exit;
  Txt := StringReplace(Copy(S, I + 1, j - I - 1), '\', '', [rfReplaceAll]);
  Url := Trim(Copy(S, j + 2, k - j - 2));
  EndAt := k;
  Result := (Txt <> '') and (Url <> '');
end;

{ **bold** and *italic* (or _italic_ at word edges) become runs with the character styles Strong and Emphasis }
function ParseInline(const S: string): TRunArray;
var
  buf: string;
  bold, ital: Boolean;
  i, le: Integer;
  c, prev, nxt: Char;
  lt, lu: string;

  procedure Flush;
  var
    st: string;
  begin
    if buf = '' then Exit;
    if bold then st := StrongStyle else if ital then st := EmphasisStyle else st := '';
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := Run(buf, st);
    buf := '';
  end;

begin
  Result := nil;
  buf := '';
  bold := False;
  ital := False;
  i := 1;
  while i <= Length(S) do
  begin
    c := S[i];
    if i > 1 then prev := S[i - 1] else prev := ' ';
    if i < Length(S) then nxt := S[i + 1] else nxt := ' ';
    if (c = '[') and LinkAhead(S, i, lt, lu, le) then
    begin
      Flush;
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := Run(lt, LinkStyle);
      Result[High(Result)].Fmt.Link := lu;
      i := le + 1;
      Continue;
    end;
    if (c = '\') and (i < Length(S)) and (S[i + 1] in ['\', '*', '_', '#', '>', '-', '[', ']']) then
    begin
      buf := buf + S[i + 1];
      Inc(i, 2);
      Continue;
    end;
    if (c = '*') and (nxt = '*') then
    begin
      Flush;
      bold := not bold;
      Inc(i, 2);
      Continue;
    end;
    if (c = '*') or ((c = '_') and ((not ital and (prev = ' ') and (nxt <> ' ')) or (ital and (prev <> ' ') and not (nxt in ['a'..'z', 'A'..'Z', '0'..'9'])))) then
    begin
      Flush;
      ital := not ital;
      Inc(i);
      Continue;
    end;
    buf := buf + c;
    Inc(i);
  end;
  Flush;
end;

function PlainOf(const Runs: TRunArray): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to High(Runs) do Result := Result + UTF8Encode(Runs[i].Text);
end;

{ ===================================================================== import }

type
  TItemKind = (ikText, ikBullet, ikQuote, ikTable, ikPicture);

  TItem = record
    Kind: TItemKind;
    Level: Integer;             { bullets: 0 .. 4 }
    Text: string;               { pictures: the file name (Ref is its alt text); quotes: one paragraph, the reference not yet taken off; tables: the rows, #10 between rows and #1 between cells }
    Ref: string;                { quotes: its reference, '' = none }
    BreakAfter: Boolean;        { quotes: a blank > line follows (a new paragraph) }
  end;

  TPending = record
    Active: Boolean;
    HasHeading: Boolean;
    Heading: string;
    Level: Integer;
    Items: array of TItem;
    Notes: TStringList;
    Hidden: Boolean;
  end;

  TImporter = class
  public
    Deck: TDeck;
    Opt: TOutlineOptions;
    Warnings: TStrings;
    P: TPending;
    HideNext: Boolean;
    InNotes: Boolean;
    Master: TMaster;
    BaseDir: string;
    procedure Warn(const msg: string);
    procedure Reset;
    procedure Flush;
    procedure Line(const L: string);
    function Layout(const Name: string): string;
    function NewSlide(const LayoutName: string; Hidden: Boolean): TSlide;
    procedure Fill(S: TSlide; const Kind: string; const Paras: array of TPara);
    procedure PutNotes(S: TSlide);
    procedure Tidy(S: TSlide);
    procedure EmitTable(const Title: string; const Item: TItem; Cont: Boolean);
    procedure PlacePictures(S: TSlide; const Items: array of TItem; First, Last: Integer);
    procedure Emit(const Title: string; const Items: array of TItem; First, Last: Integer; Cont: Boolean);
  end;

procedure TImporter.Warn(const msg: string);
begin
  if (Warnings <> nil) and (Warnings.IndexOf(msg) < 0) then Warnings.Add(msg);
end;

procedure TImporter.Reset;
begin
  P.Active := False;
  P.HasHeading := False;
  P.Heading := '';
  P.Level := 0;
  P.Items := nil;
  P.Notes.Clear;
  P.Hidden := False;
  InNotes := False;
end;

function TImporter.Layout(const Name: string): string;
var
  i: Integer;
begin
  if Master.FindLayout(Name, i) then Exit(Master.Layouts[i].Name);
  Warn('The layout "' + Name + '" does not exist; "' + Master.Layouts[0].Name + '" is used instead');
  Result := Master.Layouts[0].Name;
end;

function TImporter.NewSlide(const LayoutName: string; Hidden: Boolean): TSlide;
begin
  Result := Deck.AddSlide(Master.Name, Layout(LayoutName));
  Result.Hidden := Hidden;
end;

function MakePara(const Style: string; const Runs: TRunArray): TPara;
begin
  Result := Default(TPara);
  Result.StyleName := Style;
  Result.Runs := Runs;
  if Length(Result.Runs) = 0 then
  begin
    SetLength(Result.Runs, 1);
    Result.Runs[0] := Run('', '');
  end;
end;

procedure TImporter.Fill(S: TSlide; const Kind: string; const Paras: array of TPara);
var
  o: TSlideObject;
  a: TParaArray;
  i: Integer;
begin
  o := S.FindPlaceholder(Kind, 0);
  if (o = nil) or (Length(Paras) = 0) then Exit;
  SetLength(a, Length(Paras));
  for i := 0 to High(Paras) do a[i] := Paras[i];
  o.Text.ReplaceAll(a);
  o.Text.ClearUndo;
end;

procedure TImporter.PutNotes(S: TSlide);
var
  a: TParaArray;
  i: Integer;
begin
  if P.Notes.Count = 0 then Exit;
  SetLength(a, P.Notes.Count);
  for i := 0 to P.Notes.Count - 1 do a[i] := MakePara('Note', ParseInline(P.Notes[i]));
  S.Notes.ReplaceAll(a);
  S.Notes.ClearUndo;
end;

{ placeholders that got no text are taken away (a footer, a subtitle ...), except the body of a slide }
procedure TImporter.Tidy(S: TSlide);
var
  i: Integer;
  o: TSlideObject;
begin
  for i := S.Objects.Count - 1 downto 0 do
  begin
    o := TSlideObject(S.Objects[i]);
    if (o.Placeholder <> '') and (o.Placeholder <> 'body') and (o.Text <> nil) and o.Text.IsEmpty then S.Objects.Delete(i);
  end;
end;

function LooksLikeReference(const S: string): Boolean;
var
  i, j: Integer;
  t: string;
begin
  Result := False;
  t := Trim(S);
  if (t = '') or (Length(t) > 48) then Exit;
  { a letter somewhere before digits ':' digits, and no sentence in it }
  i := Pos(':', t);
  if (i < 3) or (i >= Length(t)) then Exit;
  if not (t[i - 1] in ['0'..'9']) or not (t[i + 1] in ['0'..'9']) then Exit;
  j := 1;
  while (j < i) and not (t[j] in ['A'..'Z', 'a'..'z']) and (Ord(t[j]) < 128) do Inc(j);
  Result := (j < i);
  if Result and ((Pos('. ', t) > 0) and (Pos('. ', t) < i - 3)) then Result := False;
end;

{ the pictures of Items[First..Last] on slide S: in the body's place when there is no text, else right of the text }
procedure TImporter.PlacePictures(S: TSlide; const Items: array of TItem; First, Last: Integer);
var
  i, n, k, pw, ph, w, h, cw, ch: Integer;
  fn, mime: string;
  data: RawByteString;
  fs: TFileStream;
  body, o: TSlideObject;
  r, cell: TRect100;
  hasText: Boolean;
begin
  n := 0;
  for i := First to Last do if Items[i].Kind = ikPicture then Inc(n);
  if n = 0 then Exit;
  body := S.FindPlaceholder('body', 0);
  hasText := (body <> nil) and (body.Text <> nil) and not body.Text.IsEmpty;
  if body <> nil then r := Deck.RectOf(S, body) else r := Rect100(Deck.Width div 20, Deck.Height div 4, Deck.Width * 9 div 10, Deck.Height div 2);
  if hasText then
  begin
    { the text keeps the left 55%, the pictures share the rest }
    body.HasGeom := True;
    body.Geom := Rect100(r.X, r.Y, r.W * 55 div 100, r.H);
    r := Rect100(r.X + r.W * 58 div 100, r.Y, r.W * 42 div 100, r.H);
  end
  else if body <> nil then S.Objects.Remove(body);
  k := 0;
  for i := First to Last do
  begin
    if Items[i].Kind <> ikPicture then Continue;
    fn := Items[i].Text;
    if (fn <> '') and not FileExists(fn) and not (fn[1] in ['/', '\']) and not ((Length(fn) > 1) and (fn[2] = ':')) then
      fn := IncludeTrailingPathDelimiter(BaseDir) + fn;
    if not FileExists(fn) then begin Warn('The picture "' + Items[i].Text + '" was not found'); Continue; end;
    try
      fs := TFileStream.Create(fn, fmOpenRead or fmShareDenyNone);
      try
        SetLength(data, fs.Size);
        if fs.Size > 0 then fs.ReadBuffer(data[1], fs.Size);
      finally
        fs.Free;
      end;
    except
      Warn('The picture "' + Items[i].Text + '" could not be read');
      Continue;
    end;
    if not ImageInfo(data, mime, pw, ph) or ((mime <> 'image/png') and (mime <> 'image/jpeg')) then
    begin
      Warn('The picture "' + Items[i].Text + '" is not a PNG or JPEG file');
      Continue;
    end;
    { n pictures side by side or one above the other, the long way of the box }
    if r.W >= r.H then begin cw := r.W div n; ch := r.H; cell := Rect100(r.X + cw * k, r.Y, cw, ch); end
    else begin cw := r.W; ch := r.H div n; cell := Rect100(r.X, r.Y + ch * k, cw, ch); end;
    w := cell.W;
    h := Round(w * ph / Max(1, pw));
    if h > cell.H then begin h := cell.H; w := Round(h * pw / Max(1, ph)); end;
    o := Deck.AddPicture(S, data, Rect100(cell.X + (cell.W - w) div 2, cell.Y + (cell.H - h) div 2, w, h), Items[i].Ref);
    o.ImagePxW := pw;
    o.ImagePxH := ph;
    Inc(k);
  end;
end;

{ one slide, or several when the body is longer than MaxBodyLines }
procedure TImporter.Emit(const Title: string; const Items: array of TItem; First, Last: Integer; Cont: Boolean);
var
  s: TSlide;
  paras: TParaArray;
  i, n: Integer;
  it: TItem;
  runs: TRunArray;
  st: string;
  hasQuote, hasBullet, hasText, hasPic: Boolean;
  lay: string;
  lines, startAt, stopAt, chunk: Integer;
  ti: string;
begin
  hasQuote := False; hasBullet := False; hasText := False; hasPic := False;
  for i := First to Last do
    case Items[i].Kind of
      ikQuote: hasQuote := True;
      ikBullet: hasBullet := True;
      ikPicture: hasPic := True;
    else
      hasText := True;
    end;
  startAt := First;
  chunk := 0;
  repeat
    stopAt := Last;
    if Opt.MaxBodyLines > 0 then
    begin
      lines := 0;
      for i := startAt to Last do
      begin
        Inc(lines);
        if lines > Opt.MaxBodyLines then begin stopAt := i - 1; Break; end;
      end;
    end;
    ti := Title;
    if (chunk > 0) and (ti <> '') then ti := ti + Opt.ContSuffix;
    { which layout }
    if ti <> '' then lay := 'Title and Body'
    else if hasPic then lay := 'Title and Body'
    else if hasQuote and not hasBullet and not hasText then lay := 'Scripture'
    else if hasText and not hasBullet and not hasQuote then lay := 'Lyrics'
    else lay := 'Title and Body';
    s := NewSlide(lay, (chunk = 0) and P.Hidden);
    if ti <> '' then Fill(s, 'title', [MakePara('Title', ParseInline(ti))]);
    paras := nil;
    for i := startAt to stopAt do
    begin
      it := Items[i];
      if it.Kind = ikPicture then Continue;
      SetLength(paras, Length(paras) + 1);
      case it.Kind of
        ikBullet:
          paras[High(paras)] := MakePara('Body ' + IntToStr(it.Level + 1), ParseInline(it.Text));
        ikQuote:
          begin
            runs := ParseInline(it.Text);
            if it.Ref <> '' then
            begin
              SetLength(runs, Length(runs) + 2);
              runs[High(runs) - 1] := Run(' ', '');
              runs[High(runs)] := Run(it.Ref, RefStyle);
            end;
            paras[High(paras)] := MakePara('Scripture', runs);
          end;
      else
        if lay = 'Lyrics' then st := 'Lyric' else st := 'Normal';
        paras[High(paras)] := MakePara(st, ParseInline(it.Text));
      end;
    end;
    Fill(s, 'body', paras);
    PlacePictures(s, Items, startAt, stopAt);
    if chunk = 0 then PutNotes(s);
    Tidy(s);
    startAt := stopAt + 1;
    Inc(chunk);
  until startAt > Last;
end;

{ a table: a slide with the heading as title and the table where the body would be }
procedure TImporter.EmitTable(const Title: string; const Item: TItem; Cont: Boolean);
var
  s: TSlide;
  rows, cells: TStringList;
  body: TSlideObject;
  r: TRect100;
  t: TSlideObject;
  i, j, nc, tot: Integer;
  w: array of Integer;
  ti: string;
begin
  rows := TStringList.Create;
  cells := TStringList.Create;
  try
    rows.Text := StringReplace(Item.Text, #10, sLineBreak, [rfReplaceAll]);
    nc := 0;
    for i := 0 to rows.Count - 1 do
    begin
      cells.Delimiter := #1;
      cells.StrictDelimiter := True;
      cells.DelimitedText := rows[i];
      if cells.Count > nc then nc := cells.Count;
    end;
    if (rows.Count = 0) or (nc = 0) then Exit;
    ti := Title;
    if Cont and (ti <> '') then ti := ti + Opt.ContSuffix;
    s := NewSlide('Title and Body', (not Cont) and P.Hidden);
    if ti <> '' then Fill(s, 'title', [MakePara('Title', ParseInline(ti))]);
    body := s.FindPlaceholder('body', 0);
    if body <> nil then
    begin
      r := Deck.RectOf(s, body);
      s.Objects.Remove(body);
    end
    else r := Rect100(Deck.Width div 20, Deck.Height div 4, Deck.Width * 9 div 10, Deck.Height div 2);
    t := AddTable(Deck, s, rows.Count, nc, r);
    SetLength(w, nc);
    for i := 0 to nc - 1 do w[i] := 4;
    for i := 0 to rows.Count - 1 do
    begin
      cells.DelimitedText := rows[i];
      for j := 0 to Min(nc, cells.Count) - 1 do
      begin
        t.CellAt(i, j).Text.SetPlainText(UnicodeString(PlainOf(ParseInline(cells[j]))));
        w[j] := Max(w[j], Length(cells[j]) + 2);
      end;
    end;
    { columns in proportion to the longest text in them }
    tot := 0;
    for i := 0 to nc - 1 do Inc(tot, w[i]);
    for i := 0 to nc - 1 do t.ColW[i] := r.W * w[i] div tot;
    LayoutTable(Deck, t);
    if not Cont then PutNotes(s);
    Tidy(s);
  finally
    cells.Free;
    rows.Free;
  end;
end;

procedure TImporter.Flush;
var
  i, n: Integer;
  title: string;
  s: TSlide;
  only: TParaArray;
  allText: Boolean;
  sub: TParaArray;
  trimmed: Integer;
  hasTable, first: Boolean;
  j: Integer;
begin
  if not P.Active then Exit;
  title := P.Heading;
  n := Length(P.Items);
  if P.HasHeading and (P.Level = 1) then
  begin
    if Deck.Title = '' then Deck.Title := PlainOf(ParseInline(title));
    allText := True;
    for i := 0 to n - 1 do
      if P.Items[i].Kind <> ikText then allText := False;
    if allText and (n <= 3) then
    begin
      { a title slide: the plain lines under the heading are its subtitle }
      s := NewSlide('Title Slide', P.Hidden);
      Fill(s, 'title', [MakePara('Title', ParseInline(title))]);
      sub := nil;
      for i := 0 to n - 1 do
      begin
        SetLength(sub, Length(sub) + 1);
        sub[High(sub)] := MakePara('Subtitle', ParseInline(P.Items[i].Text));
      end;
      Fill(s, 'subtitle', sub);
      PutNotes(s);
      Tidy(s);
      Reset;
      Exit;
    end;
  end;
  if (n = 0) and not P.HasHeading then begin Reset; Exit; end;
  if n = 0 then
  begin
    { a heading with nothing under it: a slide with just the title }
    s := NewSlide('Title and Body', P.Hidden);
    Fill(s, 'title', [MakePara('Title', ParseInline(title))]);
    PutNotes(s);
    Tidy(s);
    Reset;
    Exit;
  end;
  hasTable := False;
  for i := 0 to n - 1 do
    if P.Items[i].Kind = ikTable then hasTable := True;
  if not hasTable then Emit(title, P.Items, 0, n - 1, False)
  else
  begin
    { tables get slides of their own, the other lines go before and after them as usual }
    i := 0;
    first := True;
    while i < n do
    begin
      if P.Items[i].Kind = ikTable then
      begin
        EmitTable(title, P.Items[i], not first);
        Inc(i);
      end
      else
      begin
        j := i;
        while (j + 1 < n) and (P.Items[j + 1].Kind <> ikTable) do Inc(j);
        Emit(title, P.Items, i, j, not first);
        i := j + 1;
      end;
      if first then begin first := False; P.Hidden := False; P.Notes.Clear; end;
    end;
  end;
  Reset;
end;

procedure TImporter.Line(const L: string);
var
  t, rest: string;
  lvl, i, indent: Integer;
  it: TItem;
  m: Integer;
  newSlide_: Boolean;
  cellsText, cur: string;
  isRule: Boolean;

  procedure Add(const Item: TItem);
  begin
    if (Length(P.Items) = 0) and not P.HasHeading then
    begin
      P.Hidden := HideNext;
      HideNext := False;
    end;
    P.Active := True;
    SetLength(P.Items, Length(P.Items) + 1);
    P.Items[High(P.Items)] := Item;
  end;

begin
  t := TrimRight(L);
  { notes run to the next slide }
  if InNotes then
  begin
    if not ((Copy(t, 1, 1) = '#') or (Trim(t) = '---') or (Trim(t) = '***') or (Pos('<!--', Trim(t)) = 1)) then
    begin
      if Trim(t) <> '' then P.Notes.Add(Trim(t));
      Exit;
    end;
    InNotes := False;
  end;
  if Trim(t) = '' then
  begin
    { a blank line inside a quotation ends the paragraph; elsewhere it means nothing }
    if (Length(P.Items) > 0) and (P.Items[High(P.Items)].Kind in [ikQuote, ikTable]) then P.Items[High(P.Items)].BreakAfter := True;
    Exit;
  end;
  if (Pos('<!--', Trim(t)) = 1) then
  begin
    if Pos('hidden', LowerCase(t)) > 0 then HideNext := True;
    Exit;
  end;
  if (Trim(t) = '---') or (Trim(t) = '***') or (Trim(t) = '___') then
  begin
    Flush;
    Exit;
  end;
  if (Copy(t, 1, 1) = '#') then
  begin
    lvl := 0;
    while (lvl < Length(t)) and (t[lvl + 1] = '#') do Inc(lvl);
    if (lvl <= 6) and (Copy(t, lvl + 1, 1) = ' ') then
    begin
      rest := Trim(Copy(t, lvl + 1, MaxInt));
      if lvl <= Opt.SlideLevel then
      begin
        Flush;
        P.Active := True;
        P.HasHeading := True;
        P.Heading := rest;
        P.Level := lvl;
        P.Hidden := HideNext;
        HideNext := False;
        Exit;
      end;
      it.Kind := ikText; it.Level := 0; it.Text := '**' + rest + '**'; it.Ref := ''; it.BreakAfter := False;
      Add(it);
      Exit;
    end;
  end;
  if (Copy(Trim(t), 1, 1) = '|') and (Pos('|', Copy(Trim(t), 2, MaxInt)) > 0) then
  begin
    { a table row; the rule row (|---|:--:|) only marks the header }
    rest := Trim(t);
    if rest[Length(rest)] = '|' then Delete(rest, Length(rest), 1);
    Delete(rest, 1, 1);
    cellsText := '';
    isRule := True;
    i := 1;
    cur := '';
    while i <= Length(rest) + 1 do
    begin
      if (i > Length(rest)) or ((rest[i] = '|') and not ((i > 1) and (rest[i - 1] = '\'))) then
      begin
        cur := Trim(cur);
        if cur <> '' then
          for m := 1 to Length(cur) do
            if not (cur[m] in ['-', ':']) then isRule := False;
        if cur = '' then isRule := False;
        if cellsText <> '' then cellsText := cellsText + #1;
        cellsText := cellsText + cur;
        cur := '';
      end
      else if (rest[i] = '\') and (i < Length(rest)) and (rest[i + 1] = '|') then
      begin
        cur := cur + '|';
        Inc(i);
      end
      else cur := cur + rest[i];
      Inc(i);
    end;
    if isRule then Exit;
    if (Length(P.Items) > 0) and (P.Items[High(P.Items)].Kind = ikTable) and not P.Items[High(P.Items)].BreakAfter then
      P.Items[High(P.Items)].Text := P.Items[High(P.Items)].Text + #10 + cellsText
    else
    begin
      it.Kind := ikTable; it.Level := 0; it.Text := cellsText; it.Ref := ''; it.BreakAfter := False;
      Add(it);
    end;
    Exit;
  end;
  if LowerCase(Copy(Trim(t), 1, 6)) = 'notes:' then
  begin
    rest := Trim(Copy(Trim(t), 7, MaxInt));
    P.Active := True;
    P.Notes.Clear;
    if rest <> '' then P.Notes.Add(rest);
    InNotes := True;
    Exit;
  end;
  if Copy(Trim(t), 1, 1) = '>' then
  begin
    rest := Trim(Copy(Trim(t), 2, MaxInt));
    if rest = '' then
    begin
      if (Length(P.Items) > 0) and (P.Items[High(P.Items)].Kind = ikQuote) then P.Items[High(P.Items)].BreakAfter := True;
      Exit;
    end;
    if (Length(P.Items) > 0) and (P.Items[High(P.Items)].Kind = ikQuote) and not P.Items[High(P.Items)].BreakAfter and
       (P.Items[High(P.Items)].Ref = '') then
    begin
      { more of the same paragraph; but a line that is a reference closes it }
      if (Copy(rest, 1, 2) = #$E2#$80) or (Copy(rest, 1, 2) = '--') or LooksLikeReference(rest) then
      begin
        if (Copy(rest, 1, 3) = #$E2#$80#$94) or (Copy(rest, 1, 3) = #$E2#$80#$93) then rest := Trim(Copy(rest, 4, MaxInt))
        else if Copy(rest, 1, 2) = '--' then rest := Trim(Copy(rest, 3, MaxInt));
        P.Items[High(P.Items)].Ref := rest;
        P.Items[High(P.Items)].BreakAfter := True;
      end
      else P.Items[High(P.Items)].Text := P.Items[High(P.Items)].Text + ' ' + rest;
    end
    else
    begin
      it.Kind := ikQuote; it.Level := 0; it.Text := rest; it.Ref := ''; it.BreakAfter := False;
      if (Copy(rest, 1, 3) = #$E2#$80#$94) or (Copy(rest, 1, 2) = '--') then
      begin
        { a reference alone after a finished paragraph belongs to that paragraph }
        if (Length(P.Items) > 0) and (P.Items[High(P.Items)].Kind = ikQuote) and (P.Items[High(P.Items)].Ref = '') then
        begin
          if Copy(rest, 1, 2) = '--' then rest := Trim(Copy(rest, 3, MaxInt)) else rest := Trim(Copy(rest, 4, MaxInt));
          P.Items[High(P.Items)].Ref := rest;
          Exit;
        end;
      end
      else if LooksLikeReference(rest) and (Length(P.Items) > 0) and (P.Items[High(P.Items)].Kind = ikQuote) and
              (P.Items[High(P.Items)].Ref = '') then
      begin
        P.Items[High(P.Items)].Ref := rest;
        Exit;
      end;
      Add(it);
    end;
    Exit;
  end;
  { a picture on a line of its own }
  rest := Trim(t);
  if (Copy(rest, 1, 2) = '![') and (rest[Length(rest)] = ')') then
  begin
    i := Pos('](', rest);
    if i > 2 then
    begin
      it.Kind := ikPicture; it.Level := 0; it.BreakAfter := False;
      it.Ref := Copy(rest, 3, i - 3);
      it.Text := Trim(Copy(rest, i + 2, Length(rest) - i - 2));
      Add(it);
      Exit;
    end;
  end;
  { a list item: indent, a marker, the text }
  indent := 0;
  i := 1;
  while (i <= Length(t)) and (t[i] in [' ', #9]) do
  begin
    if t[i] = #9 then Inc(indent, 2) else Inc(indent);
    Inc(i);
  end;
  rest := Copy(t, i, MaxInt);
  m := 0;
  if (Length(rest) >= 2) and (rest[1] in ['-', '*', '+']) and (rest[2] = ' ') then m := 2
  else
  begin
    lvl := 1;
    while (lvl <= Length(rest)) and (rest[lvl] in ['0'..'9']) do Inc(lvl);
    if (lvl > 1) and (lvl < Length(rest)) and (rest[lvl] in ['.', ')']) and (rest[lvl + 1] = ' ') then m := lvl + 1;
  end;
  if m > 0 then
  begin
    it.Kind := ikBullet;
    it.Level := indent div 2;
    if it.Level > 4 then it.Level := 4;
    it.Text := Trim(Copy(rest, m + 1, MaxInt));
    it.Ref := '';
    it.BreakAfter := False;
    Add(it);
    Exit;
  end;
  it.Kind := ikText; it.Level := 0; it.Text := Trim(t); it.Ref := ''; it.BreakAfter := False;
  Add(it);
end;

procedure ImportOutline(Deck: TDeck; const Text: string; const Opt: TOutlineOptions; Warnings: TStrings);
var
  imp: TImporter;
  sl: TStringList;
  i: Integer;
  s: string;
begin
  imp := TImporter.Create;
  sl := TStringList.Create;
  try
    imp.Deck := Deck;
    imp.Opt := Opt;
    imp.BaseDir := Opt.BaseDir;
    imp.Warnings := Warnings;
    if Opt.MasterName <> '' then imp.Master := Deck.FindMaster(Opt.MasterName) else imp.Master := Deck.Masters[0];
    if imp.Master = nil then raise Exception.Create('No master ' + Opt.MasterName);
    if Length(imp.Master.Layouts) = 0 then raise Exception.Create('The master has no layouts');
    imp.P.Notes := TStringList.Create;
    imp.Reset;
    s := StringReplace(Text, #13#10, #10, [rfReplaceAll]);
    s := StringReplace(s, #13, #10, [rfReplaceAll]);
    sl.Text := s;
    for i := 0 to sl.Count - 1 do imp.Line(sl[i]);
    imp.Flush;
    imp.P.Notes.Free;
  finally
    sl.Free;
    imp.Free;
  end;
end;

procedure ImportOutlineFile(Deck: TDeck; const FileName: string; const Opt: TOutlineOptions; Warnings: TStrings);
var
  sl: TStringList;
  o: TOutlineOptions;
begin
  sl := TStringList.Create;
  try
    sl.LoadFromFile(FileName);
    o := Opt;
    if o.BaseDir = '' then o.BaseDir := ExtractFilePath(ExpandFileName(FileName));
    ImportOutline(Deck, sl.Text, o, Warnings);
  finally
    sl.Free;
  end;
end;

{ ===================================================================== export }

function EscapeInline(const S: string): string;
var
  i: Integer;
begin
  Result := '';
  for i := 1 to Length(S) do
    if S[i] in ['\', '*', '[', ']'] then Result := Result + '\' + S[i] else Result := Result + S[i];
end;

{ the runs of a paragraph as inline Markdown; runs of the reference style are left out (the caller writes them) }
function InlineOf(Doc: TRichDoc; Para: Integer; SkipRef: Boolean; out Ref: string): string;
var
  j: Integer;
  r: TRun;
  t, st: string;
begin
  Result := '';
  Ref := '';
  for j := 0 to Doc.RunCount(Para) - 1 do
  begin
    r := Doc.Run(Para, j);
    t := UTF8Encode(r.Text);
    { a field has no text of its own in an outline: the number is left out, the date is today's }
    if r.Fmt.Field = fkDate then t := FormatDateTime('d mmmm yyyy', Date)
    else if r.Fmt.Field <> fkNone then t := '';
    st := r.Fmt.Style;
    if SkipRef and SameText(st, RefStyle) then begin Ref := Trim(t); Continue; end;
    if t = '' then Continue;
    t := EscapeInline(t);
    if r.Fmt.Link <> '' then
    begin
      Result := Result + '[' + t + '](' + StringReplace(r.Fmt.Link, ')', '%29', [rfReplaceAll]) + ')';
      Continue;
    end;
    if SameText(st, StrongStyle) or (cfBold in r.Fmt.Props.Has) and (ffBold in r.Fmt.Props.Flags) then t := '**' + t + '**'
    else if SameText(st, EmphasisStyle) or (cfItalic in r.Fmt.Props.Has) and (ffItalic in r.Fmt.Props.Flags) then t := '*' + t + '*';
    Result := Result + t;
  end;
  Result := Trim(Result);
end;

function FirstParaText(O: TSlideObject): string;
var
  r: string;
begin
  Result := '';
  if (O = nil) or (O.Text = nil) or O.Text.IsEmpty then Exit;
  Result := InlineOf(O.Text, 0, False, r);
end;

function ExportOutline(Deck: TDeck; const ImageDir: string): string;
var
  i, j, k: Integer;
  s: TSlide;
  o: TSlideObject;
  out_: TStringList;
  title, ref, line, st: string;
  txt: TRichDoc;
  sty: TParaStyle;
  lvl: Integer;
  wroteHead: Boolean;
  prevQuote: Boolean;
  m, nPic: Integer;
  cellTxt, fn, ext: string;
  fs: TFileStream;
begin
  nPic := 0;
  out_ := TStringList.Create;
  try
    for i := 0 to Deck.SlideCount - 1 do
    begin
      s := Deck.Slides[i];
      title := FirstParaText(s.FindPlaceholder('title', 0));
      wroteHead := title <> '';
      if i > 0 then out_.Add('');
      if (i > 0) and not wroteHead then out_.Add('---');
      if s.Hidden then out_.Add('<!-- hidden -->');
      if SameText(s.Layout, 'Title Slide') and wroteHead then
      begin
        out_.Add('# ' + title);
        o := s.FindPlaceholder('subtitle', 0);
        if (o <> nil) and not o.Text.IsEmpty then
        begin
          out_.Add('');
          for j := 0 to o.Text.ParaCount - 1 do
          begin
            line := InlineOf(o.Text, j, False, ref);
            if line <> '' then out_.Add(line);
          end;
        end;
      end
      else
      begin
        if wroteHead then out_.Add('## ' + title);
        o := s.FindPlaceholder('body', 0);
        if (o <> nil) and not o.Text.IsEmpty then
        begin
          txt := o.Text;
          if wroteHead then out_.Add('');
          prevQuote := False;
          for j := 0 to txt.ParaCount - 1 do
          begin
            st := txt.ParaStyleName(j);
            sty := txt.ParaStyle(j);
            if txt.StyleIsA(st, 'Scripture') or txt.StyleIsA(st, 'Bible Quote') then
            begin
              line := InlineOf(txt, j, True, ref);
              if prevQuote then out_.Add('>');
              out_.Add('> ' + line);
              if ref <> '' then out_.Add('> ' + ref);
              prevQuote := True;
              Continue;
            end;
            prevQuote := False;
            line := InlineOf(txt, j, False, ref);
            if sty.ListKind <> lkNone then
            begin
              lvl := sty.ListLevel;
              out_.Add(StringOfChar(' ', lvl * 2) + '- ' + line);
            end
            else if line <> '' then out_.Add(line);
          end;
        end;
        { tables }
        for j := 0 to s.Objects.Count - 1 do
        begin
          o := TSlideObject(s.Objects[j]);
          if o.Kind <> okTable then Continue;
          if out_.Count > 0 then out_.Add('');
          for k := 0 to o.Rows - 1 do
          begin
            line := '|';
            for m := 0 to o.Cols - 1 do
            begin
              cellTxt := '';
              if not o.CellAt(k, m).Covered then cellTxt := InlineOf(o.CellAt(k, m).Text, 0, False, ref);
              line := line + ' ' + StringReplace(cellTxt, '|', '\|', [rfReplaceAll]) + ' |';
            end;
            out_.Add(line);
            if k = 0 then
            begin
              line := '|';
              for m := 0 to o.Cols - 1 do line := line + '---|';
              out_.Add(line);
            end;
          end;
        end;
      end;
      { pictures }
      for j := 0 to s.Objects.Count - 1 do
      begin
        o := TSlideObject(s.Objects[j]);
        if (o.Kind <> okPicture) or (ImageDir = '') or (o.ImageData = '') then Continue;
        Inc(nPic);
        if o.ImageMime = 'image/png' then ext := '.png' else ext := '.jpg';
        ForceDirectories(ImageDir);
        fn := 'image' + IntToStr(nPic) + ext;
        fs := TFileStream.Create(IncludeTrailingPathDelimiter(ImageDir) + fn, fmCreate);
        try
          fs.WriteBuffer(o.ImageData[1], Length(o.ImageData));
        finally
          fs.Free;
        end;
        if out_.Count > 0 then out_.Add('');
        out_.Add('![' + StringReplace(StringReplace(o.Alt, '[', '', [rfReplaceAll]), ']', '', [rfReplaceAll]) + '](' +
          ExtractFileName(ExcludeTrailingPathDelimiter(ImageDir)) + '/' + fn + ')');
      end;
      if (s.Notes <> nil) and not s.Notes.IsEmpty then
      begin
        out_.Add('');
        for k := 0 to s.Notes.ParaCount - 1 do
        begin
          line := InlineOf(s.Notes, k, False, ref);
          if line = '' then Continue;
          if k = 0 then out_.Add('Notes: ' + line) else out_.Add(line);
        end;
      end;
    end;
    Result := out_.Text;
  finally
    out_.Free;
  end;
end;

procedure ExportOutlineFile(Deck: TDeck; const FileName: string);
var
  sl: TStringList;
begin
  sl := TStringList.Create;
  try
    sl.Text := ExportOutline(Deck, ChangeFileExt(FileName, '') + '_files');
    sl.SaveToFile(FileName);
  finally
    sl.Free;
  end;
end;

end.
