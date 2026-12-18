#!/bin/bash
# sudo ./install.sh — 데몬 설치 + 앱을 /Applications에 복사
set -euo pipefail
cd "$(dirname "$0")"
[ "$(id -u)" = 0 ] || { echo "sudo ./install.sh 로 실행하세요"; exit 1; }
[ -x build/corewised ] || { echo "먼저 ./build.sh 실행"; exit 1; }
launchctl bootout system/local.corewise.daemon 2>/dev/null || true
# 이전 이름(FanPilot) 설치본 정리 — 설정은 새 위치로 이전
if [ -e /Library/LaunchDaemons/local.fanpilot.daemon.plist ] || [ -d /Applications/FanPilot.app ]; then
  pkill -x FanPilot 2>/dev/null || true
  launchctl bootout system/local.fanpilot.daemon 2>/dev/null || true
  rm -f /Library/LaunchDaemons/local.fanpilot.daemon.plist /Library/PrivilegedHelperTools/fanpilotd
  rm -rf /Applications/FanPilot.app "/Library/Application Support/FanPilot"
  echo "이전 FanPilot 설치본을 제거했습니다."
fi
# 설정 폴더: root 소유, admin 그룹만 쓰기 (데몬이 root로 읽으므로 아무나 쓸 수 있으면 안 됨)
CFG_DIR=/Users/Shared/Corewise
CFG=$CFG_DIR/config.json
if [ -L "$CFG_DIR" ] || { [ -e "$CFG_DIR" ] && [ ! -d "$CFG_DIR" ]; }; then
  echo "$CFG_DIR 가 폴더가 아닙니다(링크 등). 확인 후 지우고 다시 실행하세요."; exit 1
fi
install -d -m 775 -o root -g admin "$CFG_DIR"
chown root:admin "$CFG_DIR" && chmod 775 "$CFG_DIR"   # 이전 버전(777)으로 만든 폴더도 권한을 좁힘
# 링크이거나 하드 링크가 걸린 설정 파일은 믿지 않고 지움 (기본값으로 다시 만들어짐)
if [ -L "$CFG" ] || { [ -e "$CFG" ] && { [ ! -f "$CFG" ] || [ "$(stat -f %l "$CFG")" != 1 ]; }; }; then
  rm -rf "$CFG"
fi
if [ -f /Users/Shared/FanPilot/config.json ] && [ ! -L /Users/Shared/FanPilot/config.json ] && [ ! -e "$CFG" ]; then
  cp /Users/Shared/FanPilot/config.json "$CFG"
fi
if [ -f "$CFG" ]; then chgrp admin "$CFG" && chmod 664 "$CFG"; fi
# 터보 부스트 제어용 커널 확장 (Intel 전용): Turbo Boost Switcher의 kext를 복사
# 2.12 이후 버전은 앱 밖의 /Applications/tbswitcher_resources에 kext를 둠
KEXT_DIR="/Library/Application Support/Corewise"
kmutil unload -b local.corewise.turbo >/dev/null 2>&1 || true   # 시험용 전용 kext 흔적 정리
rm -rf "$KEXT_DIR/CoreWiseTurbo.kext"
KEXT_SRC=""
for c in "/Applications/tbswitcher_resources/DisableTurboBoost.64bits.kext" \
         "/Applications/Turbo Boost Switcher.app/Contents/Resources/DisableTurboBoost.64bits.kext"; do
  if [ -d "$c" ] && [ ! -L "$c" ]; then KEXT_SRC="$c"; break; fi
done
if [ "$(uname -m)" = x86_64 ]; then
  if [ -n "$KEXT_SRC" ]; then
    install -d -m 755 -o root -g wheel "$KEXT_DIR"
    rm -rf "$KEXT_DIR/DisableTurboBoost.64bits.kext"
    cp -R "$KEXT_SRC" "$KEXT_DIR/"
    chown -R root:wheel "$KEXT_DIR/DisableTurboBoost.64bits.kext"
    chmod -R go-w "$KEXT_DIR/DisableTurboBoost.64bits.kext"
    echo "터보 제어용 커널 확장을 설치했습니다."
  elif [ -d "$KEXT_DIR/DisableTurboBoost.64bits.kext" ]; then
    echo "터보 제어용 커널 확장은 이미 설치돼 있습니다."
  else
    echo "※ 터보 제어용 kext를 찾지 못했습니다. Turbo Boost Switcher를 설치하고 한 번 실행해 터보를 꺼 본 뒤 이 스크립트를 다시 실행하세요."
  fi
fi
install -d -m 755 /Library/PrivilegedHelperTools
install -m 755 -o root -g wheel build/corewised /Library/PrivilegedHelperTools/corewised
install -m 644 -o root -g wheel Resources/local.corewise.daemon.plist /Library/LaunchDaemons/local.corewise.daemon.plist
launchctl bootstrap system /Library/LaunchDaemons/local.corewise.daemon.plist
pkill -x Corewise 2>/dev/null || true
rm -rf /Applications/Corewise.app && cp -R build/Corewise.app /Applications/
echo "설치 완료. 로그: /Library/Logs/corewised.log"
echo "※ Macs Fan Control 등 다른 팬 제어 앱은 종료하세요 (충돌)."
