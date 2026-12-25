#!/bin/bash
# Builds the installer (.pkg) and disk image (.dmg) for every Mac on this machine and attaches them to a GitHub release.
# This is the only way to publish a release: pushing a tag alone publishes nothing. The files are signed with this Mac's certificate.
#   scripts/release-local.sh v1.1.0
set -euo pipefail
cd "$(dirname "$0")/.."

TAG="${1:?usage: scripts/release-local.sh vX.Y.Z}"
V="${TAG#v}"

git rev-parse -q --verify "refs/tags/$TAG" >/dev/null || { echo "태그 $TAG 가 없습니다. 먼저: git tag $TAG && git push origin $TAG"; exit 1; }
if [ "$(git rev-parse HEAD)" != "$(git rev-parse "$TAG^{commit}")" ]; then
  echo "지금 코드가 $TAG 태그와 다릅니다. 먼저: git switch --detach $TAG  (끝나면 git switch main)"; exit 1
fi
if [ -n "$(git status --porcelain)" ]; then echo "커밋하지 않은 변경이 있습니다. 커밋하거나 정리한 뒤 다시 실행하세요."; exit 1; fi

./build.sh
swift test 2>&1 | grep -E "Test run with|error:" | tail -2
lipo -info build/Corewise.app/Contents/MacOS/Corewise | grep -q arm64
lipo -info build/Corewise.app/Contents/MacOS/Corewise | grep -q x86_64
lipo -info build/corewised | grep -q arm64
lipo -info build/corewised | grep -q x86_64

scripts/package.sh "$V"

if ! gh release view "$TAG" >/dev/null 2>&1; then
  gh release create "$TAG" --title "Corewise $TAG (베타)" --prerelease \
    --notes "One installer for every Mac (Intel and Apple Silicon). Open Corewise-$V.pkg and follow the installer (app + control daemon), or open Corewise-$V.dmg and drag Corewise.app to Applications (the app then installs the daemon). On Apple Silicon, fan/charge control starts switched off (experimental)."
fi
gh release upload "$TAG" dist/*.pkg dist/*.dmg dist/SHA256SUMS.txt --clobber
# If the tag was deleted and pushed again, GitHub turns the release into an "untagged" draft: publish it on the tag again.
gh release edit "$TAG" --tag "$TAG" --draft=false --prerelease >/dev/null
echo "✓ $TAG 릴리스에 올렸습니다: $(gh release view "$TAG" --json url --jq .url)"
