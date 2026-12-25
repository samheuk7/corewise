#!/bin/bash
# Corewise 빌드: build/Corewise.app + build/corewised
set -euo pipefail
cd "$(dirname "$0")"
DEV=/Applications/Xcode.app/Contents/Developer
TC=$DEV/Toolchains/XcodeDefault.xctoolchain/usr/bin
SDK=$DEV/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk
ARCHS=(arm64 x86_64)
OUT=build
# The Swift module cache remembers the folder path it was built from. The same folder reached with
# different letter case (~/Developer/corewise vs Corewise) makes clang see each module twice and the
# compiler crashes (signal 11), so start a fresh cache when the path changes.
mkdir -p $OUT
if [ "$(cat $OUT/.mc-path 2>/dev/null)" != "$PWD" ]; then rm -rf $OUT/mc-*; echo "$PWD" > $OUT/.mc-path; fi
mkdir -p $OUT/obj
export TMPDIR=${TMPDIR:-/tmp}

APP=$OUT/Corewise.app
rm -rf $APP; mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
for A in "${ARCHS[@]}"; do
  T=$A-apple-macos15.0
  $TC/clang -c -O2 -isysroot $SDK -target $T Sources/CSMC/smc.c -o $OUT/obj/smc-$A.o
  $TC/clang -c -O2 -isysroot $SDK -target $T Sources/CSMC/ddc.c -o $OUT/obj/ddc-$A.o
  SW=( -sdk $SDK -target $T -O -swift-version 5 -I Sources/CSMC -module-cache-path $OUT/mc-$A -Xlinker -dead_strip )
  $TC/swiftc "${SW[@]}" Sources/Shared/*.swift Sources/Daemon/main.swift $OUT/obj/smc-$A.o \
    -framework IOKit -o $OUT/obj/corewised-$A
  $TC/swiftc "${SW[@]}" -parse-as-library Sources/Shared/*.swift Sources/Internet/*.swift Sources/Cleanup/*.swift Sources/App/*.swift $OUT/obj/smc-$A.o $OUT/obj/ddc-$A.o \
    -framework IOKit -framework CoreGraphics -framework AppKit -framework SwiftUI -framework ServiceManagement -o $OUT/obj/Corewise-$A
done
# obj 폴더에 다른 파일이 남아 있어도 섞이지 않게, 와일드카드 대신 arch 목록으로 바이너리만 골라 합친다.
$TC/lipo -create "${ARCHS[@]/#/$OUT/obj/corewised-}" -output $OUT/corewised
$TC/lipo -create "${ARCHS[@]/#/$OUT/obj/Corewise-}" -output $APP/Contents/MacOS/Corewise
# 역설계 난이도 높이기: 배포 바이너리에서 로컬 기호를 제거한다(서명 전에 해야 함).
# 기호가 남은 원본은 크래시 해석용으로 build/symbols/<버전>에 보관한다(배포 안 함).
SYM=$OUT/symbols/$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
mkdir -p $SYM
cp $OUT/corewised $SYM/corewised.unstripped
cp $APP/Contents/MacOS/Corewise $SYM/Corewise.unstripped
$TC/strip -x $OUT/corewised
$TC/strip -x $APP/Contents/MacOS/Corewise
cp Resources/Info.plist $APP/Contents/Info.plist
cp Resources/AppIcon.icns $APP/Contents/Resources/AppIcon.icns
cp Resources/carriers.json $APP/Contents/Resources/carriers.json
cp LICENSE $APP/Contents/Resources/LICENSE
cp -R Resources/ko.lproj Resources/en.lproj $APP/Contents/Resources/
# 앱이 관리자 암호 창으로 데몬을 직접 설치할 수 있게 데몬과 설치 스크립트를 함께 넣음 (서명 순서: 데몬 → 앱)
# 서명 인증서: 키체인의 Developer ID / Apple Development 인증서가 있으면 그걸로 서명한다.
# 임시 서명(ad-hoc)은 빌드마다 서명이 바뀌어 macOS가 폴더·알림 등 권한을 다시 묻는다.
# SIGN_IDENTITY=- 로 임시 서명을 강제할 수 있다. (CI에는 인증서가 없어 임시 서명)
# 인증서가 여러 개면 가장 최근에 발급된 것을 쓴다. 특정 인증서를 쓰려면 SIGN_IDENTITY에 SHA-1을 넣는다.
source scripts/signing.sh
SIGN_IDENTITY="${SIGN_IDENTITY:-$(signing_identity)}"
codesign --force --sign "$SIGN_IDENTITY" $OUT/corewised >/dev/null 2>&1 || true
cp $OUT/corewised $APP/Contents/Resources/corewised
cp Resources/local.corewise.app.daemon.plist Resources/install-daemon.sh uninstall.sh $APP/Contents/Resources/
# 소스 파일의 권한이 600이어도 앱 안에서는 누구나 읽을 수 있어야 함.
# sudo로 설치하면 소유자가 root가 되어, 600인 Info.plist를 앱이 읽지 못하고 실행 직후 종료된다.
chmod -R u+rwX,go+rX,go-w $APP
chmod 755 $APP/Contents/Resources/uninstall.sh
codesign --force --sign "$SIGN_IDENTITY" $APP >/dev/null 2>&1 || true
echo "서명: $(signed_summary $APP)"
echo "빌드 완료 (Universal: arm64 + x86_64): $APP, $OUT/corewised"
