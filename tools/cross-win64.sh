#!/bin/sh
# Cross-compile mkpresent.exe (64 bit Windows) on Linux.
#   tools/cross-win64.sh            -> build/mkpresent.exe
#   tools/cross-win64.sh installer  that, and installer/Output/mkpresent-<version>-setup.exe (Inno Setup under wine)
# Uses tools/lazbuild-win64.sh: the fpcupdeluxe cross compiler, mingw-w64 binutils, the Lazarus sources and the BGRA
# packages (~/lazarus-packages); the Windows units are cached once in ~/.local/share/fpc-win64 and shared with other
# projects (mkbible). The GUI is not built for arm64 Linux; the non-GUI units and tests are plain FPC.
set -e
cd "$(dirname "$0")/.."
mkdir -p build/gui-units
LOG=$(mktemp)
tools/lazbuild-win64.sh gui/mkpresent.lpi > "$LOG" 2>&1 || { grep -i "error\|fatal" "$LOG" | tail; echo "build failed, full log: $LOG"; exit 1; }
rm -f "$LOG"
x86_64-w64-mingw32-strip --strip-unneeded build/mkpresent.exe
echo "build/mkpresent.exe  ($(du -h build/mkpresent.exe | cut -f1))"
if [ "$1" = installer ]; then
  VERSION=$(sed -n "s/^ *VERSION = '\(.*\)';/\1/p" src/uVersion.pas | head -1)
  ISCC=$(ls -d "$HOME"/.wine/drive_c/Program\ Files/Inno\ Setup*/ISCC.exe 2>/dev/null | tail -1)
  [ -n "$ISCC" ] || { echo "Inno Setup not found under wine ($HOME/.wine)"; exit 1; }
  (cd installer && wine "$ISCC" /DMyVersion="$VERSION" mkpresent.iss 2>&1 | tail -3)
  echo "installer/Output/mkpresent-$VERSION-setup.exe"
fi
