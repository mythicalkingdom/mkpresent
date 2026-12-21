# MKPresent: design

A presentation program in Free Pascal / Lazarus, for **church and teaching slides first**. It is the sibling of
MKWrite: the same ideas, the same helpers, the same look, so that learning one helps with the other.

## Decisions (settled)

| Topic | Decision |
|---|---|
| Emphasis | Church and teaching: Scripture, songs, outlines, announcements. Business features (charts, SmartArt, rich animation) only if needed later. |
| Native format | **ODP** (OpenDocument Presentation), loaded and saved with full fidelity. |
| Export | **PPTX is the important one** (make it here, hand it to people who use PowerPoint). Also PDF (slides, handouts, notes), PNG per slide, HTML. |
| Import | Markdown/outline (early), PPTX only after the native format works. |
| Slide size | 16:9 to start. Size is a property of the document, never a constant (see "Not locked to 16:9"). |
| UI | One document per tab (as MKWrite); a slide-sorter strip at the side of each. |
| Helpers | The same programs and the same protocol as MKWrite; one helper runs in both. |
| Styles | The same user-defined paragraph/character styles, with parts, as MKWrite. |

## Sharing code with MKWrite

The text engine is the most expensive part to write, and MKWrite already has it. A text frame on a slide is a
`TRichDoc` that has a fixed width and no pages.

Units to share, unchanged: `uRich` (text model, styles, parts), `uImage`, `uHelper`, `uLayout`, `uMarkdown`,
`uSpell*`, `uRecovery`, `uTheme`/`uFlat` (look).
Units written for MKPresent: `uSlide` (scene model), `uOdp`, `uPptxOut`, `uPdf` (a slide variant), `uSlideDraw`
and the GUI.

How to share: **one common source folder on the unit path of both projects**, not two copies that drift apart. This
means moving the shared units out of `~/mkwrite/src`, which touches MKWrite, so it is a step to do deliberately and
with MKWrite's tests passing before and after. Until then MKPresent can point its unit path at `~/mkwrite/src`.
Two requirements on the shared units: no `uses` of anything in `gui/`, and the existing `make test` suites keep
passing in MKWrite.

## Model

```
TDeck            title, slide size (width x height, in 1/100 mm), theme, styles (shared with TRichDoc), masters
 ├─ TMaster[]    name, background, objects (logo, number, footer), placeholders, per-level text style
 │   └─ TLayout[]  name, placeholders (kind, geometry): Title, Title+Body, Two Body, Scripture, Lyrics, Blank
 └─ TSlide[]     layout ref, objects, notes (TRichDoc), transition, hidden flag
      └─ TObject  kind (text, picture, shape, line, group), x y w h rotation, z, object style,
                  content (TRichDoc for text), placeholder ref (or none), source (helper record)
```

- Units are 1/100 mm (what ODP uses); nothing is stored in pixels.
- A **placeholder** object inherits geometry and text style from its layout, and the layout's from the master. An
  override of one property is stored on the slide object; "Reset to layout" removes it. (Same rule as MKWrite's
  styles: change it in one place and everything that did not override it follows.)
- **Text styles are the document's styles**, exactly MKWrite's: paragraph and character styles, user-defined, with
  parts, with Update Style from Selection. A deck starts with Title, Subtitle, Body 1-5, Scripture (with a
  Reference part, as Bible Quote), Lyric, Caption, Footer, Note. Style names that MKWrite helpers already use
  (Bible Quote, Bible Reference...) are added if missing so helpers work unchanged.
- **Theme**: a palette (named colours) and two fonts. Styles may refer to `Accent 2` instead of a fixed colour,
  so a new theme recolours the deck.
- **Object styles** (fill, line, shadow, margins, vertical anchor) are named and shared, as in Impress.
- **Save as Startup Defaults** stores styles, theme, size and master for every new deck, as in MKWrite.

### Not locked to 16:9

- Slide width/height live in `TDeck` and the master; layouts store geometry as **fractions of the slide**
  or as anchors (left/right/centre + margin), so switching size (4:3, 16:10, A4 handout, vertical signage) reflows
  the layouts instead of leaving objects off the page.
- No code may use 1920, 1080 or 16/9. Rendering scales a deck-size rectangle to the view, and PDF/PPTX write the
  deck's size. A test saves and renders a 4:3 and a portrait deck from the first week.
- Changing size on an existing deck shows a choice: scale content or keep it and re-fit the placeholders.

## Formats

### ODP (native)
Reuse the ODT work: zip and manifest, `styles.xml`, automatic styles, `mkw:` extension namespace for what ODP
cannot hold (helper `source` and `data`, parts, theme colour names). ODP has masters ("master pages"), layouts,
presentation styles and graphic styles, so nothing needs a private structure. Other programs, including Impress,
must open the file and ignore the extras. Round-trip test: load, save, load, compare the model.

### PPTX export (priority)
What it writes, in order of importance:

1. Slide size, theme colours and fonts, masters and layouts, so the recipient can still use "Layout" and
   "Reset" in PowerPoint and change the look globally.
2. Text frames in placeholders with **real PowerPoint paragraph styles/levels** where a style maps to one
   (Title, Body 1-5), and direct formatting otherwise. A named MKPresent style that has no counterpart is
   written as direct formatting with the name kept in a `mkw` custom attribute.
3. Pictures, simple shapes, lines, backgrounds, speaker notes, hidden slides, simple transitions.
4. Fonts: PowerPoint will substitute a font it does not have. The export writes the font name and, with an option,
   warns when the font is not one commonly on Windows/Mac.

Anything that cannot be written (e.g. a helper's live object) is written as a picture of it and listed in an
**export report** shown after saving. Verification: open the result in LibreOffice (headless convert to PDF and
compare with our own PDF), and, when available, `python-pptx` as a schema sanity check in the tests. We have no
PowerPoint here, so a sample file should be opened by a real PowerPoint user before each release.

### Markdown / outline (import, and export)
```
# Title                    -> a slide with the Title layout (or a Section slide if it has no text under it)
## Slide heading           -> a Title+Body slide; `#` and `##` depth is configurable
- point                    -> Body 1;  nested lists -> Body 2-5
> Matthew 6:33 KJV         -> Scripture style (reference after the last line becomes the Reference part)
---                        -> explicit slide break; a very long body is split by the "max lines per slide" setting
Notes: ...                 -> speaker notes for the slide
```
This is the quickest way to make a deck, and it pairs well with helpers (a helper can return Markdown for a whole
sermon outline). It goes both ways: a deck exports as an outline, which is useful for a handout or a bulletin.

### Other
PDF (slides; handouts with 2-6 per page; notes pages) through the same drawing routine as the screen; PNG per slide;
HTML. Later: PPTX import (text, masters, layouts, pictures, notes; the rest reported as lost).

## Helpers

Protocol version 1, **unchanged**, so every existing helper (MKBible Helper...) works in both programs without
a rebuild. Configured the same way (`~/.config/mkpresent/helpers.txt`, same format; a setting to also read
MKWrite's file would let users keep one list).

What MKPresent does with a reply:

- `paragraphs` go into the selected text frame at the caret, or into a new frame in the layout's body placeholder if
  no frame is selected. The caret case is the same code path as MKWrite.
- A long passage can be **split across slides** (option on the insert: "one slide per paragraph / per N lines /
  keep together"), each slide being a normal slide with the same helper `source`, so Edit Helper Text rebuilds all
  the slides of that insertion. This is the one behaviour a slide program needs that a word processor does not.

Optional, additive fields (a helper that ignores them still works, so the version stays 1; MKWrite ignores them):

- Request: `"program": "mkpresent"`, `"slide": {"layouts": [...], "index": 3}`, `"slideSize": {"w":..,"h":..}`.
- Reply: `"slides": [ { "layout": "Scripture", "placeholders": { "title": [paragraphs], "body": [paragraphs] },
  "notes": [paragraphs] } ]` for helpers that want to decide the slide breaks themselves (a song helper that knows verse
  and chorus). A helper wishing to work in both programs returns `paragraphs`; one that wants slides adds `slides`.
  MKPresent prefers `slides` when present and falls back to `paragraphs`.

Stored in the deck exactly as in MKWrite: `mkw:source` with helper, action, data on each inserted object.

## UI

Tab per deck (reuse `uTabs`). Inside a tab:

```
+----------------------------------------------------------+
| menu / toolbar (style, font, size, colour, align, insert)|
+--------+-------------------------------------+-----------+
| sorter |                                     | Notes     |
| strip  |         slide canvas (BGRA)         | / Styles  |
| (thumb |   selection handles, snap guides    | / Layout  |
| nails) |                                     | (optional)|
+--------+-------------------------------------+-----------+
```

- Sorter strip: thumbnails rendered by the same draw routine; drag to reorder; insert, duplicate, hide, delete;
  multi-select; section dividers (useful for a service order).
- Canvas: select, move, resize, rotate, nudge with arrows, snap to guides and to the layout's placeholders, align and
  distribute, group, z-order. Double-click a text frame to edit it; the text editing is `uRichView`'s code
  adapted to a frame.
- Look: the flat style of MKWrite, so the program is recognisable.
- Presenter: full-screen on the chosen monitor, presenter view (next slide, notes, clock) on the other; keys as in
  PowerPoint/Impress (space, arrows, B for black, W for white, number + Enter).

## Phases

1. **Model, ODP round-trip, PDF export**, headless, with tests (`make test`). Includes 4:3 and portrait test decks.
2. **Markdown import/export**, since it gives a way to create decks while the editor does not exist yet.
3. **Editor**: tabs, sorter strip, canvas, text frame editing, styles dialog (from MKWrite).
4. **Masters, layouts, theme editor; helper protocol and the slide-splitting insert.**
5. **PPTX export.**
6. **Presenter mode, transitions.**
7. Shapes, tables, media; **PPTX import**; whatever business features turn out to be needed.

## Risks

- **Text fitting must be identical in editor, PDF and PPTX.** The PowerPoint reader lays out text with its own
  metrics, so a frame that fits here may wrap differently there. Mitigations: PPTX text frames get a little slack,
  fit options are exported (`normAutofit` with font scale) where possible, and the export report warns about frames
  that are within a small margin of overflowing.
- **PPTX is only checkable here via LibreOffice and a schema.** See above.
- **Shared units couple the two programs.** A change to `uRich` has to keep both test suites green; this is the price
  of "learn one, know the other", and the tests are what make it safe.
- **Canvas editing is the biggest UI job** and is deliberately after the model and formats are proven.

## Shared code: a common subproject (decision)

MKRTL holds the OS layer (files, sockets, processes) and its rule is "uses only MKRTL units". The text engine
(`uRich`, `uLayout`, `uImage`, `uHelper`, `uMarkdown`, spelling, recovery, the ODT and PDF writers) is a different
kind of thing: a **document layer** that sits above MKRTL. It should be its own sibling project (working name
`mkdoc`) with the same rules as MKRTL: only add, no GUI units, every unit has a test, consumers move their checkout
forward when they are ready, `check-consumers` is run first. Both MKWrite and MKPresent would build against it.

Phase 1 showed what the extraction has to include, and so when to do it:

- `uOdt` is one 550-line procedure with nested helpers, so MKPresent cannot reuse its paragraph and style writing
  directly; it goes through `SaveOdt`/`LoadOdt` (see "How ODP is written"). Splitting out `WriteParas`, `WriteStyles`
  and their readers would remove that detour.
- `uPdf` keeps the font lookup, the measurer and the line drawing private; `uSlidePdf` has adapted copies
  (marked TECH DEBT in the unit). They belong in a shared unit.
- `TLayout` takes its width from the root document's page setup, so a frame cannot share styles with the deck through
  `CreateStory` and still have its own width. MKPresent copies the style sheet into each frame instead
  (`TDeck.SyncStyles`). A `Width` override on `TLayout` would let frames be real stories.

**Done (2026-12-20):** `~/mkdoc` exists with uImage, uRich, uLayout, uHelper, uMarkdown, uOdt, uPdf, uToc, uCount, uHtml,
uHtmlIn, uRtf, uRtfOut, uDocx, uDocxOut, uClip, uSmart, uRecovery and their 16 test programs (`make test`); mkwrite
and mkpresent build against it (a git submodule at `mkdoc/` in each, `MKDOC` in the Makefile; `../mkdoc/src` in `gui/mkwrite.lpi`) and
`mkdoc/tools/check-consumers.sh` tests both. Left in mkwrite: uGoogle, uVersion, uSpell, uSpellPack (the pack URL and
dictionary folders are the program's) and the GUI. The files of the moved units are copies in mkdoc and deleted from
mkwrite's tree; git history of those files is still in mkwrite (see the README of mkdoc for the leftovers).

## How ODP is written (phase 1, built)

All text frames and the notes of a deck are put into one carrier `TRichDoc` (with the deck's styles), each behind a
marker paragraph `@@MKPn@@`. MKWrite's `SaveOdt` writes it; the result is cut apart at the markers and the pieces go
into `draw:text-box` elements. `LoadOdp` does the reverse with `LoadOdt`. A master page of ODP is a master and a layout
in one, so each layout is written as a master page, with `mkp:master` / `mkp:layout` (namespace `urn:mkpresent:1`) saying
which. Layout positions are also saved as exact fractions (`mkp:fl/ft/fw/fh`) so a size change reflows them.

Checked: round trip of text, styles, parts, placeholders, overridden positions, shapes, notes, hidden slides and
background colours at 16:9, 4:3 and portrait; LibreOffice converts the files.

### Known gap: Impress ignores named paragraph styles
Opened in LibreOffice Impress the slides have the right structure and positions, but the text loses its style: Impress
has no paragraph-style family and honours only formatting written directly on the paragraph, so a Title is small and
left-aligned there. MKPresent itself restores the styles exactly. To fix: write each text paragraph's **resolved**
formatting as an automatic style with the named style as its parent, marked `mkp:flat`, and have `LoadOdp` map such a
style back to its parent (plus whatever differs from it, which is the direct formatting). The same resolving code is
needed anyway for PPTX export, so build it once, for both, when PPTX export is started.

## Not yet done in phase 1
- Text on a master page (decor is shapes and pictures only), theme colours, autofit of text, rotation, transitions.
- Handout and notes pages in PDF; links in slide text.
- Inline pictures and tables inside a text frame are not drawn.

## Phase 2 (built): Markdown outline

`uSlideMd`: `ImportOutline` / `ExportOutline` (+ `...File`). Syntax is in the header of the unit: `#` title slide (plain lines
under it are the subtitle), `##` Title and Body slide (`SlideLevel` sets how deep headings start slides), `-` and `1.` items with
two-space nesting to Body 1-5, `>` Scripture (a last line that looks like a reference, or starts with a dash, becomes the
Reference part), `---` slide break (plain lines alone are a Lyrics slide), `Notes:`, `<!-- hidden -->`, `**bold**` and `*italic*`
as the Strong and Emphasis styles. `MaxBodyLines` splits long slides ("Title (cont.)"). Export writes the same form and the
round trip is tested (export, import, export gives the same text). Numbered lists import as bullets for now. Not in an outline:
pictures, shapes, positions, per-run colours.


## Phase 3: the editor (first cut)

Built: `src/uSlideEdit.pas` (GUI-free editing model, tested by `tests/edit_test.pas`: hit tests, move/resize with snapping to
the slide and to other objects, z-order, slide operations, whole-deck undo by snapshot), `src/uFontMeasure.pas` (fonts and
measurer shared by the editor and the PDF export, so the screen breaks lines where the PDF does), and `gui/`:
`uSlideDraw` (one routine draws slide, thumbnail and later presenter), `uSlideCanvas` (select, move, resize, nudge, text
editing in a frame with caret/selection/Ctrl+B/I/U/Tab for sub-points), `uSorter` (thumbnails, drag to reorder),
`uPresentMain` (tabs, menus, file/PDF/outline commands). `uFlat`, `uTabs`, `uTheme` are the shared flat widgets of the
project mkgui (git submodule `mkgui`, used by MKWrite too).

Also built: the Styles dialog (shared from mkgui; the style sheet is part of undo), a second toolbar row (paragraph style,
font, size, B/I/U, text colour, alignment; applies to the selection, or to all the text of a selected frame), a notes pane
under the slide, and cut/copy/paste of objects (a copy keeps its text and can go to another slide or deck).

Multi-select: shift+click, a rubber band on empty space, Ctrl+A; move, resize (every object keeps its place in the whole),
nudge, delete, copy/paste, order, align (Arrange menu) and distribute work on the whole selection; text formatting still
needs a single frame.

Not yet: grouping (objects that stay together), rotation, autofit (text that does not fit overflows), sections,
helpers menu, character style combo, paste of pictures from the clipboard.


## Phase 4 (done)

**Helpers (built).** Helpers menu as in MKWrite (same `helpers.txt` format, in mkpresent's config directory, Helper
Programs... dialog now in mkgui). `uSlideHelper` turns an answer into slides: paragraphs are spread as chosen in the Insert
as Slides dialog (one slide / one per paragraph / N per slide, with a layout), a reply with `slides` decides its own. In a
text frame being edited the paragraphs go into the frame at the caret. Edit Helper Text finds the slides of the passage by
their helper source (kept in the ODP) and makes them again. mkdoc `uHelper` has the additive `program`/`slide` request
fields and the `slides` reply (docs/HELPERS.md in mkwrite).

**Masters and layouts (built).** Master > Edit Master and Layouts opens the master view: the tab's deck and editor are
swapped for a scratch deck (`uMasterEdit`, `TMasterSession`) in which slide 1 is the master itself (background and the
shapes that every slide has, edited as ordinary objects) and each other slide is one layout, with a frame for each
placeholder at its place. So moving, resizing, styling, shapes, align and undo all work as on a slide. Layout commands:
new layout (copy of this one), rename, delete, background colour, add title/subtitle/body/footer/number placeholder.
Apply writes the frames back as fractions of the slide, renames or replaces layouts of the real slides (a slide whose layout
was deleted takes the first), and is one undo step in the real deck (undo snapshots now include the masters). Save, export
and close apply the master view first. A layout's `TSlide.Tag` links it to the original layout.

**Theme (built).** `TDeck.Theme`: eight named colours (Text, Background, Accent 1-6) and a heading and body font, in
Format > Theme.... Styles and objects keep plain colours and font names (so mkdoc and MKWrite are untouched); changing the
theme (`uDeckTheme.ApplyTheme`) carries over everything that had an old theme colour or font: style colours and fonts,
default text, shape fills and lines, backgrounds, master decor; titles and subtitles follow the heading font. Text has the same: `TCharProps.ColorSlot` in
mkdoc (0 = own colour, 1..8 = theme slot + 1; `Color` stays equal to the slot's colour, so every renderer is unchanged);
`TRichDoc.ApplyThemeColors` recolours styles and runs, `ApplyTheme` calls it for the deck styles, every frame, notes and
master text; formatting with a colour of its own (`PropsColor`) takes the slot away; ODT/ODP store `mkw:color-slot`; other
formats get the plain colour. The toolbar's text colour palette (mkgui `TFlatPalette.SetThemeColors`) has a row of the
theme colours. The default text colour and the fonts of the old theme are still carried over by value, and the Styles
dialog does not offer theme colours yet. Shapes, backgrounds and master decor have a proper field: `FillSlot`,
`LineSlot` (objects), `BgSlot` (slides), `BackgroundSlot` (masters): -1 = the colour is its own, 0..7 = a colour of the
theme. The colour value is kept equal to the slot's colour (so drawing and export read one field), `ApplyTheme` refreshes it,
and a colour picked by hand never follows. Format > Shape Fill... / Shape Outline... and Master > Background Colour...
choose a theme colour, a custom colour or none (`uColorDlg`); new shapes use Accent 2 and the Text colour. ODP: `mkp:fillslot`,
`mkp:lineslot` on the graphic style, `mkp:bgslot` on the drawing-page style. Stored as `mkp:theme` on `office:presentation`; part of the undo snapshots. PPTX export will write it as
the theme part.

**Text on master pages (built).** Text frames in the master view (Insert > Text Box on slide 1, the master) are decor like
shapes: drawn under every slide of the master, saved in the ODP as frames of the master pages (their text goes through the
same carrier document as the slides' text; the automatic styles of that text and the graphic styles are also written to
`styles.xml`) and read back. LibreOffice shows them on every slide. Not yet: slide number and date fields.

**Fields (built).** mkdoc has page-number and page-count fields (`fkPage`, `fkPages`) and now a date field (`fkDate`, shown as
d mmmm yyyy; ODT `text:date`, DOCX DATE). In a deck the layout is given the number of the slide being drawn
(`uSlide.FieldSlide`, so a number in the text of the master is right on every slide) and the number of slides. Placeholders
of kind `number` and `date` in a layout create slides with the field in them (Master > Add Slide Number / Date
Placeholder); Insert > Slide Number / Date puts a field at the caret of a frame.

**Several masters (built).** The deck can have more than one master; the layout list, the New Slide layouts and the master
view follow the master of the slide being edited. Master > Master of This Slide... (one slide or all), New Master (Copy of
This One)..., Rename Master..., Delete Master (its slides move to another one). Changing master keeps the text of the
placeholders (layout of the same name, else the first). One undo step each.

**Theme colours in the Styles dialog (built).** The colour button opens the palette with the theme row when the program sets
`StyleThemeOn` / `StyleThemeColors` (mkgui `uStyleDlg`); a style given a theme colour keeps its slot.

**Text colour of a master (built).** `TMaster.HasTextColor / TextColor / TextColorSlot` (a theme slot or its own colour). When
a frame is prepared (`TDeck.PrepareDoc(D, Master)`, in `SyncStyles` / `SyncSlide`), the frame's copy of the deck style sheet
is changed for that master: paragraph styles that have no colour of their own, or whose colour is the theme's Text colour,
get the master's colour, as does the default text colour. Styles coloured on purpose, character styles and colours given
to text directly are left alone. The deck's own sheet is not touched, so the Styles dialog still edits one sheet for the
whole deck. Master > Text Colour... (theme colour, custom, or none) and Master > Dark Master (the background becomes the
theme's Text colour and the text its Background colour; the check mark undoes it). Stored as `mkp:textcolor` / `mkp:textslot`
on the master page style; follows theme changes; undo covers it.

**Header and footer (built).** A layout place can be `Optional` (not on a new slide; the number and the date always are): the
default layouts have a date, a footer and a number along the bottom, the Scripture layout's footer is still automatic (the
reference). Insert > Header and Footer... shows or hides the number, the date and a footer text for this slide or all of
them, for those the layout has a place for (`TDeck.SetFooterItems`; a footer text left empty keeps the old one); changing
layout keeps the number and the date. Stored as `mkp:optional` on the master page frame. Fields in the Markdown outline:
the number is left out, the date written as today's.

**Phase 4 is complete.**

## Phase 5: PPTX export (built, `src/uPptxOut.pas`, File > Export PowerPoint...)
`SavePptx(Deck, FileName, Report)`. One slide master per master (own theme part, the deck theme: eight colours and two fonts),
its layouts as slide layouts, slides whose placeholders carry `<p:ph type idx>` and, when they follow their layout, no
position (so Reset works). Header/footer places are `dt`/`ftr`/`sldNum`; the number and the date are `a:fld` fields. A dark
master (Background = theme Text, text = theme Background) writes the swapped `clrMap`. Notes become notes slides with a notes
master. Hidden slides `show="0"`. Pictures are stored once. Shapes and text in theme colours use `schemeClr` (dk1/lt1/accent1-6
direct, so they do not flip with a dark master's colour map); fonts equal to the theme fonts are `+mj-lt`/`+mn-lt`.

Text is written with **resolved formatting**: every paragraph has explicit indents, alignment, spacing and bullet, every run
explicit size, font, colour, bold, italic, underline, strike, highlight, so PowerPoint (and Impress, which ignores our style
names) shows what MKPresent shows. Three adjustments make PowerPoint land where our layout does (found by comparing real
PowerPoint renders with our PDF, `tools/pptx-render.sh`):
- a list item's `marL`/`indent` are those of our layout (the marker position depends on the level), not the style's numbers;
- the line spacing percentage is multiplied by (our ascent+descent)/(1.2 x size), because PowerPoint's single line is 1.2 x the
  font size and our measurer's is smaller;
- a frame that shrinks its text gets `normAutofit fontScale` from the same search as the editor and the PDF, and its space
  before/after is scaled with it (PowerPoint does not scale spacing with `fontScale`).

Not exported (listed in the report shown after saving): links in text, a picture inside text, the slide count field (written as
text). Paragraph borders and shading are dropped silently. Checks: `tests/pptx_test.pas` (every part well-formed, every
relationship target present, content types, ids, what is in each part), python-pptx and LibreOffice open the result, and real
PowerPoint renders it (`tools/md2pptx` makes a file from a Markdown outline or ODP for such checks).

Lesson: PowerPoint says only "corrupted" for a bad file. Layout ids written as signed 32 bit numbers (>= 2^31) came out negative;
bisect by swapping parts into a file python-pptx wrote.

Open: the line height of our measurer (Liberation Sans 1.03 x size) is below the font's real line height (about 1.15 x), which
makes the editor and PDF a little tighter than other programs; a shared-layout change for mkdoc, not done here.

## Phase 6: slide show, presenter view, transitions (built)
- **Model:** `TSlide.TransKind` (none, fade, dissolve, push, wipe, cover), `TransDir` (the side the new slide comes from),
  `TransSpeed` (slow 1.2 s, medium 0.7 s, fast 0.35 s), `AdvanceSecs` (0 = wait for the audience). A slide's transition is the one
  it arrives with. ODP: `mkp:trans`, `mkp:transdir`, `presentation:transition-speed` and the standard automatic advance
  (`presentation:transition-type="automatic"`, `presentation:duration`) on the drawing-page style; Impress ignores the effects.
  PPTX: `<p:transition spd advTm>` with fade/dissolve/push/wipe/cover (dir = the way it moves; not yet checked in PowerPoint).
- **Editor:** Slide > Transition... (this slide or all), `TDeckEditor.SetTransition`, undoable.
- **Show:** Slide Show menu (F5 from the beginning, Shift+F5 from the current slide, Presenter View check). `gui/uShow.pas`: a
  borderless window on the audience monitor (the non-main one when there are two), slides drawn by `DrawSlide` into a bitmap
  of the screen size, letterboxed; `gui/uTransFx.pas` blends the old and new bitmap. Keys: space, Enter, arrows, Page keys,
  click (right click back), Home/End, B/W blank, number + Enter, Esc. Hidden slides are skipped, auto-advance runs from a timer,
  an end screen follows the last slide.
- **Presenter view:** this slide, the next one, the notes, the clock and elapsed time, on the main monitor; with one monitor it is a
  window above the show. The keys work in either window.
Not done: animations of objects within a slide, going back with a reverse transition, rehearsed timings, a laser pointer,
transition duration in seconds (PowerPoint's p14:dur), sound.

## Phase 7a: PowerPoint import (built)
`src/uPptxIn.pas`, `LoadPptx(Deck, File, Report)`; File > Open takes .pptx too and opens an unsaved deck (Save As makes the .odp),
with a message listing what was not brought over. Read: slide size, theme colours and fonts, every master (background, shapes
as decor, layouts and their places), slides (placeholders, text boxes, rectangles, ellipses, PNG/JPEG pictures, backgrounds,
hidden, transitions, notes, page/date fields). Text is resolved through the chain PowerPoint uses (shape list style, layout, master
place, master text styles, presentation defaults) and kept as direct formatting on our styles by kind (Title, Body 1-5...).
Not read (reported): tables, charts, diagrams, connectors, scaled groups, other picture types, shapes other than rectangles and
ellipses, layout-only shapes, picture/gradient backgrounds, animations. `tools/pptx2odp in.pptx out.odp|out.pdf` checks it.
Checked with our own export (test round trip) and two real decks (a 36-slide PowerPoint file and a python-pptx deck).

## Phase 7b: more shapes (built)
Object kinds `okRoundRect`, `okTriangle`, `okLine`, `okArrow` beside rectangle and ellipse (`ShapeKinds`); Insert menu items for each.
A line runs from the top left to the bottom right of its box (no flipping yet); an arrow has its head at the end; lines are picked
within 2.5 mm. ODP: `draw:custom-shape` (round-rectangle, isosceles-triangle, plus `mkp:shape`) and `draw:line` (`mkp:arrow`); PPTX:
`roundRect`, `triangle`, `<p:cxnSp>` with `prst="line"` and `tailEnd`; PPTX import reads them back (flipped lines are drawn unflipped and reported).
Still to do in phase 7: tables, media, line flipping/rotation, more preset shapes.

## Phase 7c: tables (built)
`okTable` (`src/uTable.pas`): a grid of cells; every cell is a text frame (`TSlideObject` okText with `Owner` = the table, own
fill, border, anchor and inset) whose place on the slide `LayoutTable` keeps up to date from the column widths (`ColW`, together
`Geom.W`) and the text height of each row (`RowMin` is the least). The table's height follows its text; resizing the table
scales columns and row minimums. Because a cell is an ordinary text frame, the canvas edits it unchanged (caret, selection, styles,
undo): the editor's edit object is the cell; Tab/Shift+Tab move between cells (Tab in the last cell adds a row); a click in another
cell of the table switches cells. Table menu: row above/below, column left/right, delete row/column. Insert > Table... asks for
rows and columns. The first row is a header (first accent fill, white bold text).
Formats: ODP `table:table` inside `draw:frame` with table-column/row/cell styles (`mkp:fillslot/lineslot` keep theme slots);
PPTX `p:graphicFrame` + `a:tbl` (cell fill, four borders, margins, anchor; checked in real PowerPoint: the wrap matches);
PPTX import reads grids, text, fills and borders (a table style's look is approximated: header row = first accent; merged
cells come in as separate cells).
Not done: merged cells, resizing single columns/rows by dragging, per-cell formatting UI (cell fill/border), Markdown tables,
text formatting of several cells at once.

## Phase 7d: video and sound, line flipping (built)
`okMedia` (`src/uMedia.pas`): the file (mp4, mov, webm, ogv, avi, mp3, m4a, wav, ogg) is kept in the deck (`ImageData`,
`ImageMime`, name in `Alt`) and shown as a dark box with a play symbol. Insert > Video or Sound...; in the show a click on it plays
the file with the first of mpv, vlc, ffplay, xdg-open found (no player built in; the show goes on when the click is elsewhere).
ODP: `draw:plugin` + the file in the package; PPTX: a picture with `a:videoFile`/`a:audioFile` and the p14 media extension
(poster PNG made here), read back too. Opens in real PowerPoint without repair; python-pptx sees a movie.
Lines and arrows can be flipped (`FlipH`/`FlipV`, Arrange > Flip Line...); ODP x1/y1/x2/y2, PPTX `flipH/flipV` read and written.
Not done: playing inside the show window, trimming, a poster taken from the video, rotation.

Import fixes (after phase 7d): placeholders take a fill and outline from their layout or master when they have none; text frames with a fill or outline of their own are drawn with them in the editor, the show and the PDF.

Clipboard: Paste takes a picture from the system clipboard (image/png or image/jpeg as it is, else a bitmap re-encoded as PNG) and makes a picture object. Objects copied in one deck paste into another (the object clipboard is shared by the tabs).

## Phase 7e: merged table cells and sections

**Merged cells.** A merged block is the cell at its top left with `ColSpan`/`RowSpan`; the other cells of the block stay in the grid as `Covered` (no look, not drawn, not clickable, skipped by Tab) so the grid always has Rows x Cols cells. `LayoutTable` sizes the merged cell over the columns and rows it covers (a cell spanning rows asks the last row it covers for what is missing). Table menu: Merge with Cell Right / Below (a block that cuts through another merged cell grows to hold it whole) and Split Cell. Inserting or deleting a row or column splits the merged cells it crosses first. ODP: `table:number-columns-spanned` / `rows-spanned` and `table:covered-table-cell`; PPTX: `gridSpan`/`rowSpan` and `hMerge`/`vMerge` (both ways; real PowerPoint shows an exported merged header correctly). There is no multi-cell selection yet, so a block is built a step at a time.

**Sections.** `TSlide.Section` names a section that starts at that slide and runs to the next named one. The sorter draws a band with the name above the first slide of a section; Slide menu: Add Section Here, Rename Section, Remove Section (double click on the band renames). Moving a slide leaves the section headers where they are; deleting the first slide of a section hands the name to the next slide; a duplicate never starts a section. ODP: `mkp:section` on the page; PPTX: the PowerPoint 2010 `p14:sectionLst` extension (slides before the first named section go into "Default Section"). PowerPoint opens such a file without repair; whether it lists the section names was not looked at.

## Phase 7f: hyperlinks in slide text

The text model (mkdoc `TRichDoc.SetLink`, run `Fmt.Link`, character style Hyperlink) already carried links, and ODP already saved them. Added: Format > Link... (Ctrl+K; same dialog as MKWrite, copied to `gui/uLinkDlg.pas`: text and address, Remove link), a click on a link in the slide show opens web and mail addresses (`LinkAtSlidePoint` lays the frame out and finds the character under the click), PPTX export (`a:hlinkClick` with an external relationship; links in masters/layouts are not exported) and import. Open: the dialog should move to mkgui when MKWrite next changes; links to a slide (`#3`) are not followed in the show or exported; PDF has no link annotations.

## Phase 7g: formatting several frames at once

With several text frames selected (and none being edited) the format commands (bold/italic/underline, size, font, colour, paragraph style, alignment) go to all of them, as one undo step. The toolbar shows the state of the first selected text frame. `TSlideCanvas.Targets` lists the frames a format goes to; `TDeckEditor.SelObject(k)` gives the k-th selected object. Shapes in the selection are skipped for text formats.

## Phase 7h: more shapes

Diamond, Block Arrow, Star and Cross join the triangle as polygon shapes (`src/uShapes.pas`: the corners for a box, and the names in ODP, `draw:type` and PowerPoint presets `diamond`, `rightArrow`, `star5`, `plus`). The sizes follow PowerPoint's defaults (arrow head and shaft half the short side, cross arms half the short side), checked against a real PowerPoint render; LibreOffice draws its own block arrow a little differently. Insert menu has the four new items.

## Phase 7i: rotation

`TSlideObject.Rotation` (degrees clockwise, 0..359) turns shapes and pictures around the middle of their box; `Geom` stays the unturned box. Lines and arrows have their ends, text frames, tables and media are not turned. `uRotate.pas` has the helpers. On the canvas a single selected shape or picture shows a round handle above its box: drag it to turn (Shift: steps of 15°). The outline and the eight size handles are drawn on the turned box; resizing is done in the object's own axes with the opposite side held in place (`ResizeTurned`); a click is taken back into those axes for hit tests. Arrange: Rotate Right/Left 90°, Reset Rotation (several objects at once). Drawing: the object is drawn upright on a transparent bitmap that `PutImageAngle` turns. PDF: shapes are turned as outlines (`ShapeOutline`), pictures are turned as pixels by `uRotImage` (a PNG with transparency). PPTX: `a:xfrm rot` (checked against real PowerPoint). ODP: `draw:transform="rotate (-angle) translate (...)"`, where the translation is the place of the box's corner after it was turned about itself (checked against LibreOffice). Not turned: text boxes (a rotated text would need a turned layout), tables; a turned object in a group of selected ones is moved and resized with the group's unturned box.

## Phase 7j: groups

A group is a number (`TSlideObject.Group`, 0 = none, unique on its slide) shared by objects that lie next to each other in the z-order; there are no nested groups. Selecting one member selects them all (click, Shift+click, rubber band), so move, resize, delete, copy and the formats act on the group as one; double click still edits the text of one frame. Arrange > Group (Ctrl+G) brings the selected objects together at the place of the topmost of them; Ungroup (Ctrl+Shift+G). Placeholders are not grouped (PowerPoint does not allow it). A pasted group gets a number of its own. ODP: `mkp:group` on the objects (LibreOffice shows them ungrouped); PPTX: a real `p:grpSp` around each run of members, with the group's space equal to the slide's, so the members keep their places; import turns a `p:grpSp` into a group (a group in a group becomes one). PowerPoint opens an exported group without complaint. Not done: turning a group (only single objects turn), nested groups, resizing a group's text with the shape.

## Phase 7k: links to a slide

A link whose address is `#N` jumps to slide N (1-based, deck order) in the show; a hidden target goes to the next shown slide. The link dialog already takes `#3`. PPTX: `a:hlinkClick action="ppaction://hlinksldjump"` with a relationship to the slide part, on export and import. ODP keeps `#N` as the href. PowerPoint opens the exported file; the jump itself was not clicked in a running show.

## Phase 7l: Markdown tables

Outline import: lines starting with `|` are table rows (`\|` is a bar in a cell; the `|---|:--:|` rule row is dropped and alignment is not kept; the first row is the header). A table gets a slide of its own (title = the heading, table where the body placeholder was, columns in proportion to their longest text); other lines under the same heading get slides before or after it, the notes and the hidden mark stay with the first. Cell text is plain (inline marks are dropped). Export writes each table after the body text as `| a | b |` plus a `|---|---|` rule under the first row; merged-away cells are empty.

## Phase 7m: links in the PDF

Link text in a slide PDF is a clickable area: web and mail addresses open the address, `#N` jumps to the page of slide N (the page is looked up among the exported slides, so a hidden target slide has no link). The jump uses mkdoc's `GotoPlaceholder` and `PatchGotos` (now exported from uPdf), which turn a placeholder address into a `/GoTo` action once the file is written. Links on text in tables and on shapes' own text are covered the same way (everything goes through `Lines`).

## Phase 7n: PPTX transitions checked in PowerPoint

`vmshare/render-pptx.ps1` now also logs each slide's transition as PowerPoint reads it (EntryEffect, speed, advance time). A deck with every kind and direction was exported: fade, dissolve, push, wipe and cover in all four directions, fast speed, advance times 1-3 s. PowerPoint reads all of them as the intended effect (fade smoothly, dissolve, push/wipe/cover with the direction of movement matching "from the left" = moving right) and keeps speed and advance-after times. Nothing to change in the exporter.

## Phase 7o: rotating text boxes

A text box that is not a placeholder turns like a shape (`Rotatable`): handle, Arrange > Rotate, drag, Shift snaps 15°. ODP: `draw:transform` on the frame (placeholders ignore a rotation read from a file); PPTX: `a:xfrm rot`; GUI: drawn upright on a transparent bitmap and turned, like a shape. While its text is edited the box is shown upright (the caret and mouse positions stay simple) and is turned again when editing ends. PDF: the text is written with the turn about the box centre (`Turn`, `TurnRect` in uSlidePdf), also the fill, outline, paragraph shading, highlights and bullets; link areas are left out of a turned box. Checked against LibreOffice (ODP) and PowerPoint (PPTX): same position and angle. Groups, tables and placeholders do not turn. In the slide show the click is turned back onto the upright box, so a link in a turned box is clickable where it is drawn (checked in a running show; this also checked the `#N` jump).

## Phase 7p: video inside the show window

A click on a video in the show plays it over the place of the video, inside the show: mpv (`--wid`) or vlc (`--drawable-xid` / `--drawable-hwnd`) draws into a frameless window (`MediaForm`) placed over the video's box on the audience screen (a panel would share the window of the whole show on GTK 2, so the player filled the screen). Keys pressed in that window go to the show; leaving the slide, a key, or the end of the video stops the player and removes the temporary file. A sound plays without a window; a second click on it stops it. Without mpv or vlc, ffplay or the system's player opens its own window as before. Checked with vlc and with mpv 0.40 on X11 (mpv: the video fills only its box, stops at the end time by itself, the window and temporary file go away, a sound plays with `--no-video` and a second click stops it); Windows and macOS not tried. A click on a playing video cannot stop it: the player's own window gets the mouse.

## Phase 7q: start and end of a video or sound

`MediaStart` / `MediaEnd` (milliseconds, End 0 = to the end) on a media object. Arrange > Video and Sound Times... (dialog `gui/uMediaDlg.pas`; times as `90`, `1:30` or `1:30.5`; an end that is not after the start is refused); `TDeckEditor.SetMediaTimes` with undo. ODP: `mkp:start` / `mkp:end` on the frame; PPTX: `p14:trim st end` inside `p14:media`, both ways. The show passes them to the player (`--start/--end` for mpv, `--start-time/--stop-time` for vlc, `-ss/-t` for ffplay). Checked: vlc started with the right arguments and stopped by itself at the end time; PowerPoint opens the exported file. Not checked: that PowerPoint plays the trimmed range (the test file holds no real video).

## Phase 7r: groups in groups, groups that turn

**Nesting.** An object keeps its innermost group in `Group` and the groups around that one in `GroupUp` ('7,9', nearest first), so everything stays on the object (copy, undo, paste need no table). `GroupChain`, `TopGroup`, `GroupAppend`, `GroupDropOuter` in uSlide. A click selects the outermost group; Group works on any mix of single objects and whole groups; Ungroup takes off the outermost level only. Paste gives every group of the copy a new number. ODP: `mkp:group` plus `mkp:gup`. PPTX: nested `p:grpSp` both ways (`GroupRangeXml` writes the levels; before, an imported group in a group was made one).

**Turning.** Several selected objects that can all turn (shapes, pictures, text boxes: a group or a multiple selection) turn as one about the middle of their box: Arrange > Rotate 90° moves each member's centre round that point and adds the angle to its own rotation, and a handle above the box turns by drag (`BeginTurn` once, then `TurnBy(angle)` from the start each time, Shift snaps 15°). The group has no angle of its own: it is the members that carry it, so ODP, PPTX and PDF needed nothing new. The box of a selection holds the turned members (`SelRect`). While a member in the selection is turned the box has no resize handles (only move and turn); a group with a line, table or video in it cannot turn.

**Sorter.** The slide strip scrolls to the current slide again when it gets its real height (it was scrolled while still small, so the first slide started part way out of view).

## Phase 7s: character-style combo box

The second toolbar has a combo box of the character styles of the deck (Emphasis, Strong, Hyperlink, Bible Reference, the dictionary styles ... the same user-defined styles as MKWrite) next to the paragraph-style box, with "(no character style)" first. Choosing one sets it on the selected words (`SetCharStyle`), or on the whole text of the selected frames when no text is being edited; a caret alone changes nothing. The box shows the style at the caret. Checked: Strong, Emphasis and "(no character style)" on a selection.

## Phase 7t: backgrounds, layout shapes, gradient fills (PPTX import gaps)

Three gaps that made downloaded PowerPoint templates look bare are closed.

**Gradient fills.** `TSlideObject.Grad` (`TGradient`: up to 8 stops with position 0..100000, colour, theme slot; linear with an angle, or radial from the middle) with `HasFill`; `FillColor` keeps the first colour. A colour chosen later replaces the gradient. `uGradient.pas`: colour at a point, pixels and PNG of a box filled with the gradient (only inside the shape). Drawing (`PaintGradient`), PDF (the gradient as a PNG laid over the box; a turned shape gets the middle colour), PPTX both ways (`a:gradFill`, `a:lin ang`, `a:path`; checked in PowerPoint: linear and radial), ODP: the middle colour as the normal fill (so LibreOffice shows something) plus `mkp:grad` that holds the real gradient. Theme changes carry stops that are theme colours.

**Backgrounds.** Master and slide have `BgGrad` and `BgImage` (PNG/JPEG stretched over the slide) besides the colour. PPTX: `p:bgPr` with `a:gradFill` or `a:blipFill`, both ways; a slide without a background of its own takes the one of its layout (our model has backgrounds on master and slide only). ODP: `mkp:grad` and `mkp:bgimage` on the drawing-page style. Choosing a colour for a master replaces the gradient or picture. Patterns and bgRef theme fills are still read as the theme background (warning).

**Layout shapes.** Shapes of a layout that are not placeholders (logos, bars, frames) are now read into the master's decor with `DecorLayout` = the layout name; they are drawn only on slides of that layout (screen, PDF) and written to the layout part (PPTX) or to that layout's master page with `mkp:dl="1"` (ODP; ODP keeps one master page per layout). Decor with no layout belongs to all.

Also found and fixed on the way: pictures with transparency (rotated pictures, gradient shapes) had a white box in the PDF; the PDF now writes soft masks (`poUseImageTransparency`) and compresses images. Test: `tests/gradient_test.pas`.

## Phase 7u: cropped pictures and more picture formats

**Crop.** `TSlideObject.CropL/T/R/B` (1/100000 of the picture's width/height cut away on a side); the picture is stretched to its box after the cut, so the box is the visible part. Arrange > Crop Picture... (`gui/uCropDlg.pas`, per cent per side; `TDeckEditor.SetCrop` with undo). Screen: `GetPart` before resampling. PDF: the picture is cut to a PNG first (`CropPicture` in uRotImage), also before turning. PPTX: `a:srcRect` both ways (checked in PowerPoint). ODP: `mkp:crop` (exact) and `fo:clip` in the graphic style for LibreOffice (cut in the picture's own size at 96 dpi; LibreOffice shows the same part; it is not read back). Dragging a crop with the mouse is not done.

**More formats.** `uImageConv.NormalizeImage` turns GIF (first frame), BMP and TIFF into PNG with fcl-image, and SVG, EMF, WMF, WebP through rsvg-convert, Inkscape or ImageMagick when one is installed (nothing is needed for PNG and JPEG, which stay as they are). Used by PPTX import (pictures and picture backgrounds; a warning says what was converted or left out), ODP import, and Insert > Picture (the file dialog offers them all). The model still holds only PNG or JPEG. Tests: `tests/picture_test.pas` (the SVG case is skipped with a note when no converter is installed).

## Phase 7v: animations (entrance effects, text builds)

**Model.** `TSlideObject.Anim` (`TAnim`): effect (appear, fade, fly in, wipe, zoom), direction (from left/top/right/bottom), start (on click, with previous, after previous), duration, delay, `Order` (place in the slide's animation; objects are taken in this order, ties by z-order) and `ByPara` (a text comes paragraph by paragraph, each on its own click). Because it lives on the object, copy, paste and undo carry it. `uAnim.pas` (no GUI) turns a slide into a timeline: `BuildTimeline` gives items (object, paragraph or -1, effect, group, start time, duration); group 0 starts by itself when the slide appears, each click starts the next group. Objects in a group (`Group <> 0`) cannot be animated (Arrange > Animation says so).

**Editor.** Arrange > Animation... (`gui/uAnimDlg.pas`): effect, direction, start, duration, delay, text all at once / by paragraph, order. Several selected objects get the same effect and follow each other. A small number badge shows the place of each animated object (editor only; not in PDF/PNG, which show the final state).

**Show.** `uShow`: a click, Space, Right or Enter plays the next group; a click while it plays completes it; Left undoes a step (or goes back a slide, showing it complete). Each group is drawn from cached pieces: the static content in segments between the animating objects (so z-order is right) and each animating object alone on a layer that `ComposeEffect` lays on (fade = opacity, wipe = growing part, fly = moves in from the edge of the slide, zoom = scales from the middle). `uSlideDraw.AnimGate` tells the drawing which objects and paragraphs are visible yet. Auto-advance still moves to the next slide.

**PPTX.** `p:timing` with one `p:par` per click, per step, per effect, `presetID` 1 appear, 10 fade, 2 fly in, 22 wipe, 53 zoom (`presetClass="entr"`), text builds as `p:txEl/p:pRg` plus `bldP build="p"`. Checked in PowerPoint (render script logs `TimeLine.MainSequence`: type, trigger, duration, delay, direction, paragraph all as intended). Import reads the main sequence; other presets become a fade, only one effect per object is kept, motion paths, emphasis effects other than spin and grow/shrink, and effects of groups are dropped, each with a warning. **ODP**: our own `mkp:anim` attribute (LibreOffice ignores it). Test: `tests/anim_test.pas`.

**7w Exit and emphasis effects.** An object has up to three effects, `Anims[acEntrance/acEmphasis/acExit]`, each one entry of the slide's order (`AnimEntries`). Exit = the entrance effects reversed (Disappear, Fade, Fly Out, Wipe, Zoom); emphasis = Spin (360°) and Grow/Shrink (130 % and back). PPTX: `presetClass` exit/emph (preset 8 spin with `p:animRot`, 6 grow with `p:animScale autoRev`), each effect of a shape gets its own `grpId`/`bldP`; XML shapes taken from what PowerPoint itself writes, and PowerPoint reads the result. ODP: `mkp:anim` holds one `class,effect,...` part per class, separated by `;`. The dialog has a Kind box holding a copy of the fields for each class. In the show, an object with an entrance is hidden until it, an exit hides it again; emphasis is only while it runs.

**7x Motion paths, triggers, builds by word and letter.** Fourth kind `acPath` with effects Line (direction + size in per cent of the slide), Circle and Custom (a path from a file: `M/L/C ... E`, fractions of the slide size, relative to the object; flattened and followed at constant speed, the object stays at the end). PPTX `p:animMotion` (presetClass path); import turns a straight axis line into Line, any other path into Custom. A **trigger** (`TAnim.Trigger` = `TSlideObject.Uid` of the object to click; the editor gives an object a Uid when it is chosen) takes the effect out of the slide's order: PPTX `interactiveSeq` per trigger object, ODP `mkp:uid` and a trigger field of `mkp:anim`. In the show a click on a trigger object (found in `TShow.TriggerAt`, before links and media) plays its effects once; Prev finishes them. **Words/letters** (`Split` 1/2, `SplitPct` = per cent of the duration between units) for entrance and exit of text: PPTX `p:iterate type="wd|lt"` with `tmPct`, checked in PowerPoint (`TextUnitEffect`); in the show the text is drawn again for each picture with the units that are there (`DrawObjectUnits`), hard reveal whatever the effect. Checked: PowerPoint reads paths, trigger and text units; show on screen. Test: `tests/anim_test.pas`.

**Preview.** Arrange > Preview Animation and Slide Show > Preview Animation of This Slide run the show on the current slide only (`RunSlideShow(..., OnlySlide)`), ending after the last step or on Esc; it is a full-screen show of that one slide, not a small window.

**Groups.** A whole group (selected as one: all its objects, nothing else) can be animated: the effect is kept on the group's first object with `TAnim.Grp` = the group number, and acts on every object that has that number in its group chain (`GroupMemberIdx`, `ObjInGroup`); a part of a group still cannot. PPTX: the effect targets the `p:grpSp` id (`FGrpIds`), import maps a group shape id to its first object and group number (`FShapeGrp`); ODP: a last field of `mkp:anim`. In the show the layer holds all members and the effect works on their joint box; no text builds for a group. Checked in PowerPoint (target 'Group 1', wipe from the top) and on screen.

**Presenter view.** The small picture of the current slide is the audience's picture (kept in `AudCopy` each time the audience screen is drawn, cut to the slide and made small), so it shows the animation as it plays; below it, in amber, "Next click N: effects (objects)" (up to three, then "+n") or "next slide", and how many objects are still to be clicked for triggers (`NextClickText`).

Not done: arc/curve path presets and editing a path on the slide, triggers that replay, ODP animations in LibreOffice.

**7y Dashed outlines.** `TSlideObject.LineDash` (solid, dash, dot, dash-dot, long dash; patterns in line widths from `DashPattern`) for shape and line outlines. Menu Shape > Outline Style... (thickness in points and pattern, `TDeckEditor.SetLineStyle`). On screen `DashStroke` walks the outline as corners (`ShapeOutlinePx`, curves cut into pieces); PDF uses the pen styles of fcl-pdf; PPTX `a:prstDash` (dash, sysDot, dashDot, lgDash; import also reads sysDash, dot, dashDot variants); ODP `draw:stroke="dash"` with `draw:stroke-dash="mkp-dash-N"` and the four definitions written in `office:styles`. Table cell borders stay solid. Also fixed: the PDF ellipse was drawn shifted (the library takes the corner). Checked in PowerPoint and PDF. Test: `tests/dash_test.pas`.

**7z Rehearse timings.** Slide Show > Rehearse Timings runs the show from the first slide with automatic advance off (`TShow.Rehearse`; `ArmAdvance` sets no deadline). `RehearseLeave` stores the time spent on a slide when the show leaves it or ends (the last visit counts, in `RehMs` by place in `Vis`). At the end, if at least one slide was seen, a Yes/No question offers the times, rounded to whole seconds, at least 1, as each slide's `AdvanceSecs`; the deck is marked changed. Slides that were not reached keep their old time. `RunShow` is the common code of `RunSlideShow` and `RehearseTimings`.

**7aa More shapes.** Fifteen more shapes made of corners, all in `uShapes` (the corners, the ODP name `mkp:shape`, PowerPoint's preset name, LibreOffice's `draw:type`, the label): left, up, down and left-right arrows, regular pentagon, hexagon, octagon, chevron, pentagon arrow (`homePlate`), parallelogram, trapezoid, right triangle, 4- and 6-point stars, and a rectangular callout (`wedgeRectCallout`, PowerPoint's default pointer; the tip lies outside the box). The corners follow PowerPoint's preset formulas with their default adjustments, so the shapes look the same in both; a rendering in PowerPoint matched. Insert > More Shapes... opens a grid of all of them (`uShapeDlg`); the five old ones stay in the menu. No adjust handles yet: a pointer or arrow head can't be changed. Dashed outlines, gradients, rotation and the animations work on them like on the old ones. Test: `tests/shapes_test.pas`.

**7ab Adjust handles.** A shape can be changed through yellow diamond handles on the selected shape, as in PowerPoint: the corner size of a rounded rectangle, the apex of a triangle, shaft thickness and head length of the block arrows, the slant of a parallelogram or trapezoid, the corner cut of hexagon and octagon, the head of chevron and pentagon arrow, the depth of the 4- and 6-point stars, the arms of the cross, and the tip of the callout (one handle for both values). `TSlideObject.HasAdj` and `Adj[0..1]` hold PowerPoint's `adj1`/`adj2` in 1/100000 (default when not set; `uShapes` has the defaults, ranges, handle positions and the value for a point: `ShapeAdjHandle`, `ShapeAdjFromPoint`, `ShapePoly(..., A1, A2)`, `ShapeRadius`). Drawing on screen, PDF and the gradient fill use the values; a turned shape has its handles turned (`TDeckEditor.AdjHandleAt`, `SetAdjAt`; canvas `FAdjDrag`, one undo step per drag). PPTX: `<a:gd name="adj" fmla="val N"/>` (names `adj` for one value, `adj1`/`adj2` for two) read and written; PowerPoint calls the file corrupt if a hexagon or 6-point star has `adj` without its second guide (`vf` / `hf`, 115470), so these are written together. ODP: `mkp:adj="a b"` on the custom shape. The 5-point star, diamond, pentagon and right triangle have no handles. Checked in PowerPoint (a deck of adjusted shapes matched) and by dragging in the app, with undo. Test: `tests/shapes_test.pas` (round trips, handle and value agree).

**7ac Slide menu in the sorter.** A right click on a thumbnail makes that slide the current one and opens a flat list (`TFlatList`, `TMainForm.SorterContext`) with New Slide, Duplicate, Delete, Hide / Show, Move Up, Move Down, Add Section Here..., Transition... and Play From This Slide; each item runs the same command as the Slide menu (`TSlideSorter.OnContext`). Not in it: cut, copy and paste of slides (there are none yet).

**7ad Cut, copy, paste of slides.** `TDeckEditor.CopySlide`, `CutSlide` (the last slide of a deck is only copied) and `PasteSlide` (after the current slide, a copy of the clipboard slide, no section start; into another deck it takes the first master or layout if its own is missing). The clipboard slide is kept inside the program (`SlideClip`), so it can go to another tab, not to other programs. Menu Slide > Cut Slide, Copy Slide, Paste Slide and the right-click menu in the sorter; Ctrl+X, C and V do the same while the sorter has the focus (it takes the focus when clicked), otherwise they work on objects and text as before. Fixed on the way: `cmLayoutBase` was 100 while the command list has grown past 100, so every command after the 100th (Edit > Cut, Copy, Paste from the menu, the align buttons, the colour and justification buttons) was taken for a layout and did nothing; it is 300 now. Test: `tests/slideclip_test.pas`.

**7ae Dragging slides in the sorter.** Dragging a thumbnail already moved it; it is now clearer and works in long decks. The slide under the pointer is shown see-through, a line shows the gap it would go into (the gap is chosen by the middle of the slides, so a slide can go before the first or after the last; no line where it would stay), the strip scrolls by itself near its top or bottom edge, also with the pointer still (a timer, `DragTick`), and Esc cancels. The move is one undo step (`MoveSlideTo`); sections keep their places in the row.

**7af Laser pointer.** In a slide show the key L turns the pointer into a red dot with a soft glow (`TShow.LaserOn`, `LaserDraw`). It follows the mouse over the slide, in the audience window and in the current-slide picture of the presenter view (so the presenter sees where the dot is); the position is kept as a fraction of the slide (`LaserX/Y`) so both views agree. While it is on, clicks do not go on (the mouse is for pointing; keys still work) and the presenter view shows a red hint. L again turns it off. The system pointer stays hidden in the audience window.

**7ag Links and pictures in the Markdown outline.** `[text](address)` is a link (run with `Link` and the Hyperlink style; `#5` = slide 5); `\[` and `\]` stay text. `![alt](file.png)` on a line of its own is a PNG or JPEG picture (`TOutlineOptions.BaseDir`, by default the folder of the outline file, is where files are looked for; a missing or other kind of file is reported as a warning and skipped). On a slide with text the text is narrowed to 55% and the pictures share the right side; on its own the picture fills the place of the body (several pictures side by side). Export writes links as `[text](address)` and, when the deck has pictures, saves them as `name_files/imageN.png|jpg` next to the `.md` file and refers to them from the end of the slide's body. Test `tests/outline_media_test.pas`.

