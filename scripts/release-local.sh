#!/bin/bash
# Builds the release zip on this Mac and attaches it to a GitHub release — the same zip the CI
# "Package release zip" step makes, for when Actions can't run (for example the monthly minutes ran out).
#   scripts/release-local.sh v1.1.0
set -euo pipefail
cd "$(dirname "$0")/.."

TAG="${1:?usage: scripts/release-local.sh vX.Y.Z}"
V="${TAG#v}"
NAME="Corewise-$V"
STAGE="dist/$NAME"

git rev-parse -q --verify "refs/tags/$TAG" >/dev/null || { echo "태그 $TAG 가 없어요. 먼저: git tag $TAG && git push origin $TAG"; exit 1; }
if [ "$(git rev-parse HEAD)" != "$(git rev-parse "$TAG^{commit}")" ]; then
  echo "지금 코드가 $TAG 태그와 달라요. 먼저: git switch --detach $TAG  (끝나면 git switch main)"; exit 1
fi
if [ -n "$(git status --porcelain)" ]; then echo "커밋하지 않은 변경이 있어요. 커밋하거나 정리한 뒤 다시 실행하세요."; exit 1; fi

./build.sh
swift test 2>&1 | grep -E "Test run with|error:" | tail -2
lipo -info build/Corewise.app/Contents/MacOS/Corewise | grep -q arm64
lipo -info build/Corewise.app/Contents/MacOS/Corewise | grep -q x86_64
lipo -info build/corewised | grep -q arm64
lipo -info build/corewised | grep -q x86_64

rm -rf dist
mkdir -p "$STAGE/build" "$STAGE/Resources"
ditto build/Corewise.app "$STAGE/build/Corewise.app"
cp build/corewised "$STAGE/build/"
cp Resources/local.corewise.daemon.plist Resources/install-daemon.sh "$STAGE/Resources/"
cp install.sh uninstall.sh README.md LICENSE "$STAGE/"
ZIP="dist/$NAME-macos-universal.zip"
ditto -c -k --keepParent "$STAGE" "$ZIP"
(cd dist && shasum -a 256 "$NAME-macos-universal.zip" > SHA256SUMS.txt && cat SHA256SUMS.txt)

# The zip must install from its own folder.
CHECK="$(mktemp -d)"
ditto -x -k "$ZIP" "$CHECK"
( cd "$CHECK/$NAME"
  test -x install.sh && test -x build/corewised && test -x build/Corewise.app/Contents/MacOS/Corewise
  test -f Resources/local.corewise.daemon.plist && test -x Resources/install-daemon.sh
  codesign --verify build/Corewise.app )
rm -rf "$CHECK"

if ! gh release view "$TAG" >/dev/null 2>&1; then
  gh release create "$TAG" --title "Corewise $TAG (베타)" --prerelease \
    --notes "Universal (Apple Silicon + Intel) build. Unzip, then run \`sudo ./install.sh\` in the folder. Apple Silicon fan/charge control is off by default (experimental)."
fi
gh release upload "$TAG" "$ZIP" dist/SHA256SUMS.txt --clobber
echo "✓ $TAG 릴리스에 올렸어요: $(gh release view "$TAG" --json url --jq .url)"
