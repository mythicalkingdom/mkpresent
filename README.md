# mkpresent

A presentation program in Free Pascal / Lazarus, sibling of [mkwrite](https://github.com/mythicalkingdom/mkwrite), for church
and teaching slides first. Native format OpenDocument presentation (.odp). Masters and layouts with a colour theme, the same
user-defined styles and helper programs as mkwrite (insert a Bible passage or a song as slides), Markdown outline import and
export, PDF and PowerPoint (.pptx) export and import, slide show with presenter view and transitions, tables, shapes,
video and sound. See `docs/DESIGN.md`.

Version 0.0.2: an early release.

## Build

    git submodule update --init     # mkdoc (document layer) and mkgui (flat GUI units)
    make gui                        # build/mkpresent; needs Lazarus, BGRABitmap and BGRAControls (GTK 2 on Linux)
    make test                       # headless tests: model, ODP round trip, PDF export, outline
    make deb                        # Debian package
    make installer                  # Windows installer (cross-compiled, Inno Setup under wine), see installer/README.md

`MKDOC=../mkdoc MKGUI=../mkgui` use sibling checkouts instead of the submodules.

## Licence

GNU General Public License version 3, see `LICENSE`.
