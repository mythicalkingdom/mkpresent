unit uTransFx;
{$mode objfpc}{$H+}
{ The pictures of a slide transition: ComposeTransition puts into Dest what the audience sees at progress T (0 = the old
  slide A, 1 = the new slide B). All three bitmaps have the same size. Dir is the side B comes from. }

interface

uses Classes, SysUtils, Math, BGRABitmap, BGRABitmapTypes, uSlide;

procedure ComposeTransition(Dest, A, B: TBGRABitmap; Kind: TTransKind; Dir: TTransDir; T: Double);

implementation

procedure ComposeTransition(Dest, A, B: TBGRABitmap; Kind: TTransKind; Dir: TTransDir; T: Double);
var
  w, h, bx, by, bs, ox, oy: Integer;
  hsh: Cardinal;
  r: TRect;
begin
  if T < 0 then T := 0;
  if T > 1 then T := 1;
  w := Dest.Width;
  h := Dest.Height;
  case Kind of
    tkFade:
      begin
        Dest.PutImage(0, 0, A, dmSet);
        Dest.PutImage(0, 0, B, dmDrawWithTransparency, Round(255 * T));
      end;
    tkDissolve:
      begin
        Dest.PutImage(0, 0, A, dmSet);
        bs := Max(8, w div 60);
        by := 0;
        while by < h do
        begin
          bx := 0;
          while bx < w do
          begin
            hsh := Cardinal((bx div bs) * 73856093) xor Cardinal((by div bs) * 19349663);
            hsh := (hsh xor (hsh shr 13)) * 1274126177;
            if ((hsh shr 8) and $FFFF) / 65535 < T then
              Dest.PutImagePart(bx, by, B, Rect(bx, by, Min(bx + bs, w), Min(by + bs, h)), dmSet);
            Inc(bx, bs);
          end;
          Inc(by, bs);
        end;
      end;
    tkPush, tkCover:
      begin
        ox := 0; oy := 0;                      { where B is }
        case Dir of
          tdLeft: ox := -Round(w * (1 - T));
          tdRight: ox := Round(w * (1 - T));
          tdTop: oy := -Round(h * (1 - T));
        else oy := Round(h * (1 - T));
        end;
        if Kind = tkPush then Dest.PutImage(ox - Sign(ox) * w, oy - Sign(oy) * h, A, dmSet)
        else Dest.PutImage(0, 0, A, dmSet);
        Dest.PutImage(ox, oy, B, dmSet);
      end;
    tkWipe:
      begin
        Dest.PutImage(0, 0, A, dmSet);
        case Dir of
          tdLeft: r := Rect(0, 0, Round(w * T), h);
          tdRight: r := Rect(w - Round(w * T), 0, w, h);
          tdTop: r := Rect(0, 0, w, Round(h * T));
        else r := Rect(0, h - Round(h * T), w, h);
        end;
        if (r.Right > r.Left) and (r.Bottom > r.Top) then Dest.PutImagePart(r.Left, r.Top, B, r, dmSet);
      end;
  else
    Dest.PutImage(0, 0, B, dmSet);
  end;
end;

end.
