#!/bin/sh
# Build everything for a release on this machine and publish it on GitHub:
#   tools/release.sh -n    dry run: build the .deb and the Windows installer, publish nothing
#   tools/release.sh       the same, then tag v<VERSION>, push the tag and create the GitHub release with both files
# VERSION is the one in src/uVersion.pas. Run it from a clean main that has been pushed. Needs what `make deb` (Lazarus,
# BGRABitmap, BGRAControls), `make installer` (see installer/README.md) and the `gh` command (logged in) need.
set -e
cd "$(dirname "$0")/.."
DRY=no
[ "$1" = "-n" ] && DRY=yes
VERSION=$(sed -n "s/^ *VERSION = '\(.*\)';/\1/p" src/uVersion.pas | head -1)
[ -n "$VERSION" ] || { echo "no VERSION in src/uVersion.pas"; exit 1; }
TAG=v$VERSION
ARCH=$(dpkg --print-architecture)
DEB=build/mkpresent_${VERSION}_${ARCH}.deb
SETUP=installer/Output/mkpresent-${VERSION}-setup.exe

if [ "$DRY" = no ]; then
  command -v gh > /dev/null || { echo "the gh command is needed"; exit 1; }
  [ "$(git rev-parse --abbrev-ref HEAD)" = main ] || { echo "not on main"; exit 1; }
  [ -z "$(git status --porcelain)" ] || { echo "uncommitted changes: commit them first"; exit 1; }
  git submodule status | grep -q "^[-+]" && { echo "the mkdoc submodule is not checked out at the commit mkpresent records: git submodule update --init"; exit 1; }
  git fetch -q origin main --tags
  [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || { echo "main is not the same as origin/main: push (or pull) first"; exit 1; }
  if git rev-parse -q --verify "refs/tags/$TAG" > /dev/null; then echo "tag $TAG exists: bump VERSION in src/uVersion.pas"; exit 1; fi
fi

echo "== version $VERSION ($TAG)"
make > /dev/null
make test > /dev/null
make deb > /dev/null
make installer > /dev/null
[ -f "$DEB" ] || { echo "missing $DEB"; exit 1; }
[ -f "$SETUP" ] || { echo "missing $SETUP"; exit 1; }
ls -l "$DEB" "$SETUP"

if [ "$DRY" = yes ]; then echo "dry run: nothing published"; exit 0; fi
git tag -a "$TAG" -m "mkpresent $VERSION"
git push origin "$TAG"
gh release create "$TAG" "$DEB" "$SETUP" --title "$TAG" --generate-notes
echo "published $TAG"
# the older packages and installers are on GitHub; drop them from the local build folders
for f in build/mkpresent_*_${ARCH}.deb installer/Output/mkpresent-*-setup.exe; do
  [ -f "$f" ] && [ "$f" != "$DEB" ] && [ "$f" != "$SETUP" ] && rm -f "$f"
done
echo "removed older local packages"
