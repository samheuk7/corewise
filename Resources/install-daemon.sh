#!/bin/bash
# 제어 데몬(corewised) 설치 — root로 실행.
#   install-daemon.sh <corewised 경로> <local.corewise.app.daemon.plist 경로>
# sudo ./install.sh 와 앱의 '데몬 설치' 버튼(관리자 암호 창)이 같은 이 스크립트를 씁니다.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
[ "$(id -u)" = 0 ] || { echo "root로 실행해야 합니다"; exit 1; }
DAEMON_BIN=${1:?corewised 경로가 필요합니다}
PLIST=${2:?launchd plist 경로가 필요합니다}
[ -f "$DAEMON_BIN" ] && [ ! -L "$DAEMON_BIN" ] || { echo "제어 데몬 파일이 없습니다: $DAEMON_BIN"; exit 1; }
[ -f "$PLIST" ] && [ ! -L "$PLIST" ] || { echo "plist 파일이 없습니다: $PLIST"; exit 1; }
# 등록 이름. 1.3.1까지는 local.corewise.daemon이었다. macOS는 처음 등록할 때의 개발자 이름을 계속 보여 주고
# 나중에 앱과 연결해도 바꾸지 않으므로, 로그인 항목에 Corewise로 나오도록 새 이름으로 등록한다.
LABEL=local.corewise.app.daemon
OLD_LABEL=local.corewise.daemon
# 팬을 두 데몬이 동시에 제어하지 않도록, 이전 데몬이 끝난 것을 확인한 뒤에 진행
for L in "$OLD_LABEL" "$LABEL"; do
  launchctl bootout "system/$L" 2>/dev/null || true
  TRIES=0
  while launchctl print "system/$L" >/dev/null 2>&1; do
    TRIES=$((TRIES + 1))
    if [ "$TRIES" -ge 15 ]; then echo "이전 제어 데몬이 종료되지 않았습니다: $L" >&2; exit 1; fi
    sleep 1
  done
done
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
    echo "※ 터보 제어용 커널 확장을 찾지 못했습니다. Turbo Boost Switcher를 설치하고 한 번 실행해 터보를 꺼 본 뒤 Corewise 메뉴바 창에서 제어 데몬을 다시 설치하세요."
  fi
fi
install -d -m 755 /Library/PrivilegedHelperTools
install -m 755 -o root -g wheel "$DAEMON_BIN" /Library/PrivilegedHelperTools/corewised
install -m 644 -o root -g wheel "$PLIST" "/Library/LaunchDaemons/$LABEL.plist"
rm -f "/Library/LaunchDaemons/$OLD_LABEL.plist"
# macOS가 데몬을 앱과 연결할 수 있게, 데몬을 등록하기 전에 앱을 알려 둠
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
if [ -d /Applications/Corewise.app ]; then "$LSREGISTER" -f /Applications/Corewise.app >/dev/null 2>&1 || true; fi
# 이전 데몬이 팬을 되돌리고 끝나기 전에는 등록이 실패할 수 있어 최대 10초 동안 다시 시도
TRIES=0
until ERR="$(launchctl bootstrap system "/Library/LaunchDaemons/$LABEL.plist" 2>&1)"; do
  TRIES=$((TRIES + 1))
  if [ "$TRIES" -ge 10 ]; then echo "제어 데몬을 시작하지 못했습니다: $ERR" >&2; exit 1; fi
  sleep 1
done
echo "제어 데몬 설치 완료. 로그: /Library/Logs/corewised.log"
