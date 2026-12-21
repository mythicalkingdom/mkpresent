program slideclip_test;
{$mode objfpc}{$H+}
{ cut, copy and paste of slides }
uses SysUtils, Classes, uRich, uSlide, uSlideEdit;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

var
  d, d2: TDeck;
  ed, ed2: TDeckEditor;
  o: TSlideObject;
begin
  d := TDeck.Create;
  ed := TDeckEditor.Create(d);
  ed.AddSlide('Title Slide');
  ed.AddSlide('Title and Body');
  ed.AddSlide('Title and Body');
  o := d.AddShape(d.Slides[1], okEllipse, Rect100(1000, 1000, 2000, 2000));
  d.Slides[1].Section := 'Part';
  Check(d.SlideCount = 3, 'three slides');
  ed.SlideIndex := 1;
  Check(not ed.HasSlideClip, 'nothing copied yet');
  ed.CopySlide;
  Check(ed.HasSlideClip, 'copied');
  Check(d.SlideCount = 3, 'copy leaves the slides');
  ed.SlideIndex := 2;
  ed.PasteSlide;
  Check(d.SlideCount = 4, 'pasted: four slides');
  Check(ed.SlideIndex = 3, 'the pasted slide is current');
  Check(d.Slides[3].Objects.Count = d.Slides[1].Objects.Count, 'the pasted slide has the objects');
  Check(d.Slides[3].Section = '', 'a pasted slide starts no section');
  Check(d.Slides[3] <> d.Slides[1], 'a copy, not the same slide');
  ed.SlideIndex := 0;
  ed.CutSlide;
  Check(d.SlideCount = 3, 'cut removes the slide');
  ed.PasteSlide;
  Check(d.SlideCount = 4, 'pasted again');
  Check(d.Slides[1].Layout = 'Title Slide', 'the cut slide came back as the layout it had, after the current');
  ed.Undo;
  Check(d.SlideCount = 3, 'undo of paste');
  { into another deck }
  d2 := TDeck.Create;
  ed2 := TDeckEditor.Create(d2);
  ed2.AddSlide('Title Slide');
  ed2.PasteSlide;
  Check(d2.SlideCount = 2, 'pasted into another deck');
  Check(d2.FindMaster(d2.Slides[1].Master) <> nil, 'it has a master of that deck');
  { the only slide is not cut away }
  ed2.DeleteSlide;
  ed2.CutSlide;
  Check(d2.SlideCount = 1, 'the last slide stays');
  ed2.Free; d2.Free; ed.Free; d.Free;
  if fails = 0 then WriteLn('slideclip_test: all passed') else begin WriteLn('slideclip_test: ', fails, ' FAILED'); Halt(1); end;
end.
