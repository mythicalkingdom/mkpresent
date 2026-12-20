# vmshare: the folder shared with the Windows VM (clone of RDPWindows, with real PowerPoint)

Only this folder is shared with the guest, not the home directory.
- `in/`   .pptx files exported by mkpresent, for PowerPoint to open
- `out/`  what `render-pptx.ps1` (run in the guest) writes: a folder per file with Slide1.PNG ..., powerpoint.pdf, and render.log
