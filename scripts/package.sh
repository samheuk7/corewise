#!/bin/bash
# Makes one installer and one disk image that work on every supported Mac (Intel and Apple Silicon):
# the app is a Universal binary, and macOS runs the right half by itself.
#   .pkg — double-click installer (app + control daemon), then opens the app
#   .dmg — drag Corewise.app into Applications; the app installs the daemon itself (menu bar window › 설치)
# On an Apple Silicon Mac the installer tells the user that fan/charge control is experimental and off.
# Used by CI and scripts/release-local.sh.
#   scripts/package.sh 1.1.0    → dist/Corewise-1.1.0.pkg, dist/Corewise-1.1.0.dmg
set -euo pipefail
cd "$(dirname "$0")/.."
V="${1:?usage: scripts/package.sh <version>}"
ID="local.corewise"

lipo -info build/Corewise.app/Contents/MacOS/Corewise | grep -q arm64
lipo -info build/Corewise.app/Contents/MacOS/Corewise | grep -q x86_64
lipo -info build/Corewise.app/Contents/Resources/corewised | grep -q arm64
lipo -info build/Corewise.app/Contents/Resources/corewised | grep -q x86_64

# Programs are signed with the same identity as the build (ad-hoc "-" when there is none, e.g. on CI).
# Taken from the built app as a SHA-1, because two certificates can share the same name.
source scripts/signing.sh
IDENT="$(signed_identity build/Corewise.app)"
# The installer itself can only be signed with a "Developer ID Installer" certificate (paid account).
PKG_IDENT="$( (security find-identity -v 2>/dev/null || true) | awk -F'"' '/Developer ID Installer:/ { print $2; exit }')"

rm -rf dist
W="dist/work"
ROOT="$W/root"
APP="$ROOT/Applications/Corewise.app"
mkdir -p "$ROOT/Applications" "$W/scripts"
ditto build/Corewise.app "$APP"
# Uninstaller inside the app: sudo /Applications/Corewise.app/Contents/Resources/uninstall.sh
cp uninstall.sh "$APP/Contents/Resources/uninstall.sh"
chmod 755 "$APP/Contents/Resources/uninstall.sh"
codesign --force --preserve-metadata=identifier,entitlements,requirements,flags,runtime --sign "$IDENT" "$APP" >/dev/null 2>&1   # a file was added: sign again
codesign --verify --deep "$APP"

# ---- .pkg ----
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
/bin/bash "$R/install-daemon.sh" "$R/corewised" "$R/local.corewise.app.daemon.plist" || exit 1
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

cat > "$W/distribution.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
    <title>Corewise $V</title>
    <options customize="never" require-scripts="true" hostArchitectures="x86_64,arm64"/>
    <allowed-os-versions><os-version min="15.0"/></allowed-os-versions>
    <installation-check script="checkMac()"/>
    <script><![CDATA[
function checkMac() {
    // Apple Silicon: install, but say up front that fan/charge control starts switched off.
    if (system.sysctl('hw.optional.arm64') == 1) {
        my.result.type = 'Warning';
        my.result.title = 'Apple Silicon Mac에서는 팬·충전 제어가 꺼진 채로 시작합니다';
        my.result.message = '온도·팬·배터리는 그대로 보이지만, 팬과 충전 제어는 아직 실험 단계라 macOS 자동 제어에 맡겨 둡니다. 계속 설치하려면 [계속]을 누르세요.';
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
PKG="dist/Corewise-$V.pkg"
if [ -n "$PKG_IDENT" ]; then
  productbuild --distribution "$W/distribution.xml" --package-path "$W" --sign "$PKG_IDENT" "$PKG" >/dev/null
else
  productbuild --distribution "$W/distribution.xml" --package-path "$W" "$PKG" >/dev/null
fi
echo "✓ $PKG ($(du -h "$PKG" | awk '{print $1}'))"

# ---- .dmg ----
DMG_DIR="$W/dmg"
mkdir -p "$DMG_DIR"
ditto "$APP" "$DMG_DIR/Corewise.app"
ln -s /Applications "$DMG_DIR/Applications"
cat > "$DMG_DIR/설치 방법.txt" <<TXT
Corewise $V (Intel Mac · Apple Silicon Mac 모두 사용)

1. Corewise.app 을 옆의 Applications(응용 프로그램) 폴더로 끌어다 놓습니다.
2. 응용 프로그램 폴더에서 Corewise 를 엽니다.
   "확인되지 않은 개발자" 경고가 뜨면 시스템 설정 > 개인정보 보호 및 보안 > 그래도 열기.
3. 메뉴바 창에 "팬·충전 제어 데몬이 설치돼 있지 않습니다"가 보이면 [설치]를 누르고 Mac 관리자 암호를 입력합니다.

Apple Silicon Mac에서는 팬·충전 제어가 아직 실험 단계라 꺼진 채로 시작합니다(온도·팬·배터리 보기는 됨).
설치 파일(Corewise-$V.pkg)을 쓰면 2~3단계가 한 번에 끝납니다.
제거: 터미널에서 sudo /Applications/Corewise.app/Contents/Resources/uninstall.sh
TXT
DMG="dist/Corewise-$V.dmg"
hdiutil create -quiet -volname "Corewise $V" -srcfolder "$DMG_DIR" -fs HFS+ -format UDZO -ov "$DMG"
[ "$IDENT" != "-" ] && codesign --force --sign "$IDENT" "$DMG" >/dev/null 2>&1 || true
hdiutil verify -quiet "$DMG"
echo "✓ $DMG ($(du -h "$DMG" | awk '{print $1}'))"

rm -rf "$W"
(cd dist && shasum -a 256 *.pkg *.dmg > SHA256SUMS.txt && cat SHA256SUMS.txt)
