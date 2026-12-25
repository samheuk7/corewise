#!/bin/bash
# 제거: sudo /Applications/Corewise.app/Contents/Resources/uninstall.sh (소스 폴더에서는 sudo ./uninstall.sh)
# 팬과 충전(하드웨어에 저장된 충전 한도 포함)을 시스템 기본값으로 되돌립니다. 설정(/Users/Shared/Corewise)은 남겨 둡니다.
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "sudo를 붙여 실행하세요: sudo $0"; exit 1; }
# 앱의 제거 버튼에서 부를 때는 결과를 받아야 하므로 앱을 끄지 않음 (앱이 스스로 끝냄)
[ "${1:-}" = --from-app ] || pkill -x Corewise 2>/dev/null || true
for L in local.corewise.app.daemon local.corewise.daemon; do   # 뒤의 것은 1.3.1까지 쓰던 이름
  launchctl bootout "system/$L" 2>/dev/null || true
  rm -f "/Library/LaunchDaemons/$L.plist"
  # 데몬이 끝나면서 쓰는 값과 겹치지 않도록 완전히 끝날 때까지 기다림 (최대 15초)
  for _ in $(seq 15); do launchctl print "system/$L" >/dev/null 2>&1 || break; sleep 1; done
done
# 데몬은 충전 한도를 하드웨어에 남겨 두므로(Intel) 여기서 100%로 되돌림. 이 옵션을 아는 같은 버전의 데몬을 씀.
HERE="$(cd "$(dirname "$0")" && pwd)"
RESTORED=no
for D in "$HERE/corewised" "$HERE/build/corewised"; do
  if [ -x "$D" ]; then
    if "$D" --restore; then RESTORED=yes; fi
    break
  fi
done
[ "$RESTORED" = yes ] || echo "※ 충전 한도를 되돌리지 못했습니다. Corewise를 다시 설치한 뒤 충전 한도를 끄고 제거하세요." >&2
# 터보 제어 커널 확장이 올라가 있으면 내려서 터보를 원래대로
kmutil unload -b com.rugarciap.DisableTurboBoost >/dev/null 2>&1 || true
rm -f /Library/PrivilegedHelperTools/corewised
rm -rf /Applications/Corewise.app "/Library/Application Support/Corewise"
pkgutil --forget local.corewise.pkg >/dev/null 2>&1 || true   # 설치 파일(.pkg) 기록
echo "제거 완료"
