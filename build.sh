#!/bin/bash
# Corewise 빌드: build/Corewise.app + build/corewised
set -euo pipefail
cd "$(dirname "$0")"
DEV=/Applications/Xcode.app/Contents/Developer
TC=$DEV/Toolchains/XcodeDefault.xctoolchain/usr/bin
SDK=$DEV/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk
ARCHS=(arm64 x86_64)
OUT=build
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
  $TC/swiftc "${SW[@]}" -parse-as-library Sources/Shared/*.swift Sources/App/*.swift $OUT/obj/smc-$A.o $OUT/obj/ddc-$A.o \
    -framework IOKit -framework CoreGraphics -framework AppKit -framework SwiftUI -framework ServiceManagement -o $OUT/obj/Corewise-$A
done
$TC/lipo -create $OUT/obj/corewised-* -output $OUT/corewised
$TC/lipo -create $OUT/obj/Corewise-* -output $APP/Contents/MacOS/Corewise
cp Resources/Info.plist $APP/Contents/Info.plist
cp Resources/AppIcon.icns $APP/Contents/Resources/AppIcon.icns
# 앱이 관리자 암호 창으로 데몬을 직접 설치할 수 있게 데몬과 설치 스크립트를 함께 넣음 (서명 순서: 데몬 → 앱)
codesign --force --sign - $OUT/corewised >/dev/null 2>&1 || true
cp $OUT/corewised $APP/Contents/Resources/corewised
cp Resources/local.corewise.daemon.plist Resources/install-daemon.sh $APP/Contents/Resources/
codesign --force --sign - $APP >/dev/null 2>&1 || true
echo "빌드 완료 (Universal: arm64 + x86_64): $APP, $OUT/corewised"
