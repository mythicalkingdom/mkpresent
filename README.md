# mkpresent

A presentation program in Free Pascal, sibling of [mkwrite](../mkwrite), for church and teaching slides first.
Native format ODP; PPTX export is the priority interchange format. See `docs/DESIGN.md`.

Status: phases 1 and 2 (headless): deck model, ODP load/save, PDF export, Markdown outline import/export (`src/uSlideMd.pas`,
syntax in its header). No editor yet.

    make test     # model, ODP round trip (+ LibreOffice check), PDF export (+ poppler check), outline round trip

Builds against [mkdoc](https://github.com/mythicalkingdom/mkdoc), a git submodule (`git submodule update --init`; `MKDOC=../mkdoc` for a sibling checkout), which holds the rich text model, layout and file formats shared with mkwrite.
