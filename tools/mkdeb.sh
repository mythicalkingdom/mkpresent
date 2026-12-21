#!/bin/sh
# Build a Debian package of the GUI program:  tools/mkdeb.sh  (or make deb)
#   build/mkpresent_<version>_<arch>.deb   Run make first (it needs Lazarus, BGRABitmap and BGRAControls).
set -e
cd "$(dirname "$0")/.."
[ -x build/mkpresent ] || { echo "build first: make"; exit 1; }
VERSION=$(sed -n "s/^ *VERSION = '\(.*\)';/\1/p" src/uVersion.pas | head -1)
ARCH=$(dpkg --print-architecture)
STAGE=build/deb-stage
OUT=build/mkpresent_${VERSION}_${ARCH}.deb
[ -d "$STAGE" ] && rm -r "$STAGE"
make install DESTDIR="$STAGE" PREFIX=/usr > /dev/null
# no debug symbols
strip --strip-unneeded "$STAGE/usr/bin/mkpresent"
cat > "$STAGE/usr/share/doc/mkpresent/copyright" <<EOT
Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/
Upstream-Name: mkpresent
Source: https://github.com/mythicalkingdom/mkpresent

Files: *
Copyright: 2026 The mkpresent authors
License: GPL-3
 This program is free software: you can redistribute it and/or modify it under the terms of the GNU General
 Public License version 3 as published by the Free Software Foundation.
 .
 On Debian systems the full text of the GNU General Public License version 3 is in
 /usr/share/common-licenses/GPL-3.
EOT
rm -f "$STAGE/usr/share/doc/mkpresent/LICENSE"
MAINT="${DEBFULLNAME:-mkpresent} <${DEBEMAIL:-noreply@users.noreply.github.com}>"
cat > "$STAGE/usr/share/doc/mkpresent/changelog" <<EOT
mkpresent ($VERSION) unstable; urgency=low

  * Release $VERSION.

 -- $MAINT  $(date -R)
EOT
gzip -9n "$STAGE/usr/share/doc/mkpresent/changelog"
SIZE=$(du -sk "$STAGE" | cut -f1)
mkdir -p "$STAGE/DEBIAN"
cat > "$STAGE/DEBIAN/control" <<EOT
Package: mkpresent
Version: $VERSION
Section: graphics
Priority: optional
Architecture: $ARCH
Depends: libc6, libgtk2.0-0t64 | libgtk2.0-0
Suggests: fonts-crosextra-carlito, fonts-crosextra-caladea, fonts-liberation, fonts-noto-core, fonts-dejavu-core
Installed-Size: $SIZE
Maintainer: $MAINT
Homepage: https://github.com/mythicalkingdom/mkpresent
Description: Presentation program for church and teaching slides
 mkpresent is a presentation program that loads and saves OpenDocument
 presentations (.odp). Slides use masters and layouts with a colour theme and
 the same user-defined styles as mkwrite. It imports and exports Markdown
 outlines, exports PDF, and can use the same helper programs as mkwrite to
 insert Bible passages or songs as slides.
EOT
find "$STAGE" -type d -exec chmod 755 {} +
find "$STAGE/usr/share" -type f -exec chmod 644 {} +
fakeroot dpkg-deb --build --root-owner-group "$STAGE" "$OUT" > /dev/null
rm -r "$STAGE"
echo "$OUT"
dpkg-deb --info "$OUT" | grep -E "Package|Version|Architecture|Depends|Installed"
