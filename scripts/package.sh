#!/bin/bash
# Makes the release zips from the Universal build in build/: one for Intel Macs, one for Apple Silicon.
# Each zip holds only its own architecture (smaller, and Apple Silicon users can tell it's the
# experimental build). Used by CI and by scripts/release-local.sh.
#   scripts/package.sh 1.1.0    → dist/Corewise-1.1.0-macos-x86_64.zip, dist/Corewise-1.1.0-macos-arm64.zip
set -euo pipefail
cd "$(dirname "$0")/.."
V="${1:?usage: scripts/package.sh <version>}"

# Sign the thinned copies with the same identity as the build (ad-hoc "-" when there is none, e.g. on CI).
IDENT="$(codesign -dvv build/Corewise.app 2>&1 | sed -n 's/^Authority=//p' | head -1)"
[ -z "$IDENT" ] && IDENT="-"

rm -rf dist
mkdir -p dist
for ARCH in x86_64 arm64; do
  NAME="Corewise-$V"
  STAGE="dist/stage-$ARCH/$NAME"
  mkdir -p "$STAGE/build" "$STAGE/Resources"
  ditto build/Corewise.app "$STAGE/build/Corewise.app"
  cp build/corewised "$STAGE/build/"
  cp Resources/local.corewise.daemon.plist Resources/install-daemon.sh "$STAGE/Resources/"
  cp install.sh uninstall.sh README.md LICENSE "$STAGE/"

  # Keep only this architecture in every program inside.
  while IFS= read -r f; do
    if lipo -info "$f" 2>/dev/null | grep -q "Architectures in the fat file"; then
      lipo "$f" -thin "$ARCH" -output "$f.thin" && mv "$f.thin" "$f"
    fi
  done < <(find "$STAGE/build" -type f -perm -u+x)

  # Thinning breaks the signatures: daemon first, then the app (which carries a copy of the daemon).
  codesign --force --sign "$IDENT" "$STAGE/build/corewised" >/dev/null 2>&1
  codesign --force --sign "$IDENT" "$STAGE/build/Corewise.app/Contents/Resources/corewised" >/dev/null 2>&1 || true
  codesign --force --sign "$IDENT" "$STAGE/build/Corewise.app" >/dev/null 2>&1

  # Checks: right architecture only, signature valid, installs from its own folder.
  lipo -info "$STAGE/build/corewised" | grep -q "architecture: $ARCH"
  lipo -info "$STAGE/build/Corewise.app/Contents/MacOS/Corewise" | grep -q "architecture: $ARCH"
  codesign --verify --deep "$STAGE/build/Corewise.app"
  test -x "$STAGE/install.sh" && test -x "$STAGE/Resources/install-daemon.sh"

  ZIP="$NAME-macos-$ARCH.zip"
  ditto -c -k --keepParent "$STAGE" "dist/$ZIP"
  echo "✓ dist/$ZIP ($(du -h "dist/$ZIP" | awk '{print $1}'))"
done
rm -rf dist/stage-*
(cd dist && shasum -a 256 *.zip > SHA256SUMS.txt && cat SHA256SUMS.txt)
