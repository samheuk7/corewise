#!/bin/bash
# Makes the installers from the Universal build in build/, for Intel Macs and for Apple Silicon:
#   .pkg — double-click installer (app + control daemon)
#   .dmg — disk image to drag Corewise.app into Applications; the app then installs the daemon itself
#          (menu bar window › 설치, admin password)
# Double-click → admin password → the app goes to /Applications and the control daemon is installed
# (no Terminal). Each installer refuses to run on the other kind of Mac. Used by CI and scripts/release-local.sh.
#   scripts/package.sh 1.1.0    → dist/Corewise-1.1.0-macos-{x86_64,arm64}.{pkg,dmg}
set -euo pipefail
cd "$(dirname "$0")/.."
V="${1:?usage: scripts/package.sh <version>}"
ID="local.corewise"

# Programs are signed with the same identity as the build (ad-hoc "-" when there is none, e.g. on CI).
IDENT="$(codesign -dvv build/Corewise.app 2>&1 | sed -n 's/^Authority=//p' | head -1)"
[ -z "$IDENT" ] && IDENT="-"
# The installer itself can only be signed with a "Developer ID Installer" certificate (paid account).
PKG_IDENT="$( (security find-identity -v 2>/dev/null || true) | awk -F'"' '/Developer ID Installer:/ { print $2; exit }')"

rm -rf dist
mkdir -p dist
for ARCH in x86_64 arm64; do
  W="dist/work-$ARCH"
  ROOT="$W/root"
  APP="$ROOT/Applications/Corewise.app"
  mkdir -p "$ROOT/Applications" "$W/scripts"
  ditto build/Corewise.app "$APP"
  # Uninstaller inside the app: sudo /Applications/Corewise.app/Contents/Resources/uninstall.sh
  cp uninstall.sh "$APP/Contents/Resources/uninstall.sh"
  chmod 755 "$APP/Contents/Resources/uninstall.sh"

  # Keep only this architecture in every program inside.
  while IFS= read -r f; do
    if lipo -info "$f" 2>/dev/null | grep -q "Architectures in the fat file"; then
      lipo "$f" -thin "$ARCH" -output "$f.thin" && mv "$f.thin" "$f"
    fi
  done < <(find "$APP" -type f -perm -u+x)
  # Thinning breaks signatures: the daemon copy first, then the app.
  codesign --force --sign "$IDENT" "$APP/Contents/Resources/corewised" >/dev/null 2>&1
  codesign --force --sign "$IDENT" "$APP" >/dev/null 2>&1
  lipo -info "$APP/Contents/MacOS/Corewise" | grep -q "architecture: $ARCH"
  lipo -info "$APP/Contents/Resources/corewised" | grep -q "architecture: $ARCH"
  codesign --verify --deep "$APP"

  cat > "$W/scripts/preinstall" <<'SH'
#!/bin/bash
pkill -x Corewise 2>/dev/null || true
exit 0
SH
  cat > "$W/scripts/postinstall" <<'SH'
#!/bin/bash
# Runs as root after the app is copied: install the control daemon from the app, then open the app.
set -u
APP="${3%/}/Applications/Corewise.app"
R="$APP/Contents/Resources"
/bin/bash "$R/install-daemon.sh" "$R/corewised" "$R/local.corewise.daemon.plist" || exit 1
USER_NAME="$(stat -f %Su /dev/console)"
if [ -n "$USER_NAME" ] && [ "$USER_NAME" != root ]; then
  sudo -u "$USER_NAME" /usr/bin/open "$APP" >/dev/null 2>&1 || true
fi
exit 0
SH
  chmod 755 "$W/scripts/preinstall" "$W/scripts/postinstall"

  # Always install to /Applications (don't "relocate" onto another copy of the app elsewhere).
  pkgbuild --analyze --root "$ROOT" "$W/components.plist" >/dev/null
  plutil -replace 0.BundleIsRelocatable -bool NO "$W/components.plist"
  pkgbuild --root "$ROOT" --component-plist "$W/components.plist" --scripts "$W/scripts" \
    --identifier "$ID.pkg" --version "$V" --install-location / "$W/Corewise-component.pkg" >/dev/null

  if [ "$ARCH" = x86_64 ]; then
    WRONG="system.sysctl('hw.optional.arm64') == 1"
    TITLE="Intel Mac용 설치 파일이에요"
    MSG="이 Mac은 Apple Silicon이에요. Corewise-$V-macos-arm64.pkg 를 받아 주세요."
  else
    WRONG="system.sysctl('hw.optional.arm64') != 1"
    TITLE="Apple Silicon용 설치 파일이에요"
    MSG="이 Mac은 Intel이에요. Corewise-$V-macos-x86_64.pkg 를 받아 주세요."
  fi
  cat > "$W/distribution.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
    <title>Corewise $V</title>
    <options customize="never" require-scripts="true" hostArchitectures="$ARCH"/>
    <allowed-os-versions><os-version min="15.0"/></allowed-os-versions>
    <installation-check script="rightMac()"/>
    <script><![CDATA[
function rightMac() {
    if ($WRONG) {
        my.result.type = 'Fatal';
        my.result.title = '$TITLE';
        my.result.message = '$MSG';
        return false;
    }
    return true;
}
    ]]></script>
    <choices-outline><line choice="corewise"/></choices-outline>
    <choice id="corewise" visible="false" title="Corewise"><pkg-ref id="$ID.pkg"/></choice>
    <pkg-ref id="$ID.pkg" version="$V" onConclusion="none">Corewise-component.pkg</pkg-ref>
</installer-gui-script>
XML
  OUT="dist/Corewise-$V-macos-$ARCH.pkg"
  if [ -n "$PKG_IDENT" ]; then
    productbuild --distribution "$W/distribution.xml" --package-path "$W" --sign "$PKG_IDENT" "$OUT" >/dev/null
  else
    productbuild --distribution "$W/distribution.xml" --package-path "$W" "$OUT" >/dev/null
  fi
  echo "✓ $OUT ($(du -h "$OUT" | awk '{print $1}'))"

  # Disk image: the same app, a link to Applications, and a short how-to.
  DMG_DIR="$W/dmg"
  mkdir -p "$DMG_DIR"
  ditto "$APP" "$DMG_DIR/Corewise.app"
  ln -s /Applications "$DMG_DIR/Applications"
  cat > "$DMG_DIR/설치 방법.txt" <<TXT
Corewise $V ($( [ "$ARCH" = x86_64 ] && echo "Intel Mac용" || echo "Apple Silicon용 · 팬·충전 제어는 기본으로 꺼진 실험판" ))

1. Corewise.app 을 옆의 Applications(응용 프로그램) 폴더로 끌어다 놓습니다.
2. 응용 프로그램 폴더에서 Corewise 를 엽니다.
   "확인되지 않은 개발자" 경고가 뜨면 시스템 설정 › 개인정보 보호 및 보안 › 그래도 열기.
3. 메뉴바 창에 "팬·충전 제어 데몬이 설치돼 있지 않습니다"가 보이면 [설치]를 누르고 Mac 관리자 암호를 입력합니다.

설치 파일(.pkg)을 쓰면 2~3단계가 한 번에 끝납니다.
제거: 터미널에서 sudo /Applications/Corewise.app/Contents/Resources/uninstall.sh
TXT
  DMG="dist/Corewise-$V-macos-$ARCH.dmg"
  hdiutil create -quiet -volname "Corewise $V" -srcfolder "$DMG_DIR" -fs HFS+ -format UDZO -ov "$DMG"
  [ "$IDENT" != "-" ] && codesign --force --sign "$IDENT" "$DMG" >/dev/null 2>&1 || true
  hdiutil verify -quiet "$DMG"
  echo "✓ $DMG ($(du -h "$DMG" | awk '{print $1}'))"
done
rm -rf dist/work-*
(cd dist && shasum -a 256 *.pkg *.dmg > SHA256SUMS.txt && cat SHA256SUMS.txt)
