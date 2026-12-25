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
  SW=( -sdk $SDK -target $T -O -swift-version 5 -I Sources/CSMC -module-cache-path $OUT/mc-$A )
  $TC/swiftc "${SW[@]}" Sources/Shared/*.swift Sources/Daemon/main.swift $OUT/obj/smc-$A.o \
    -framework IOKit -o $OUT/obj/corewised-$A
  $TC/swiftc "${SW[@]}" -parse-as-library Sources/Shared/*.swift Sources/Internet/*.swift Sources/Cleanup/*.swift Sources/App/*.swift $OUT/obj/smc-$A.o $OUT/obj/ddc-$A.o \
    -framework IOKit -framework CoreGraphics -framework AppKit -framework SwiftUI -framework ServiceManagement -o $OUT/obj/Corewise-$A
done
$TC/lipo -create $OUT/obj/corewised-* -output $OUT/corewised
$TC/lipo -create $OUT/obj/Corewise-* -output $APP/Contents/MacOS/Corewise
cp Resources/Info.plist $APP/Contents/Info.plist
cp Resources/AppIcon.icns $APP/Contents/Resources/AppIcon.icns
cp Resources/carriers.json $APP/Contents/Resources/carriers.json
# 앱이 관리자 암호 창으로 데몬을 직접 설치할 수 있게 데몬과 설치 스크립트를 함께 넣음 (서명 순서: 데몬 → 앱)
# 서명 인증서: 키체인의 Developer ID / Apple Development 인증서가 있으면 그걸로 서명한다.
# 임시 서명(ad-hoc)은 빌드마다 서명이 바뀌어 macOS가 폴더·알림 등 권한을 다시 묻는다.
# SIGN_IDENTITY=- 로 임시 서명을 강제할 수 있다. (CI에는 인증서가 없어 임시 서명)
SIGN_IDENTITY="${SIGN_IDENTITY:-}"
if [ -z "$SIGN_IDENTITY" ]; then
  for CANDIDATE in "Developer ID Application:" "Apple Development:"; do
    SIGN_IDENTITY="$( (security find-identity -v -p codesigning 2>/dev/null || true) | awk -F'"' -v pat="$CANDIDATE" '$2 ~ pat && !found { print $2; found = 1 }' || true)"
    if [ -n "$SIGN_IDENTITY" ]; then break; fi
  done
fi
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
codesign --force --sign "$SIGN_IDENTITY" $OUT/corewised >/dev/null 2>&1 || true
cp $OUT/corewised $APP/Contents/Resources/corewised
cp Resources/local.corewise.daemon.plist Resources/install-daemon.sh $APP/Contents/Resources/
codesign --force --sign "$SIGN_IDENTITY" $APP >/dev/null 2>&1 || true
[ "$SIGN_IDENTITY" = "-" ] && echo "서명: 임시(ad-hoc)" || echo "서명: $SIGN_IDENTITY"
echo "빌드 완료 (Universal: arm64 + x86_64): $APP, $OUT/corewised"
