#!/bin/bash
# 제거: sudo /Applications/Corewise.app/Contents/Resources/uninstall.sh (소스 폴더에서는 sudo ./uninstall.sh)
# 데몬이 종료되면서 팬과 충전은 시스템 기본값으로 돌아갑니다. 설정(/Users/Shared/Corewise)은 남겨 둡니다.
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "sudo를 붙여 실행하세요: sudo $0"; exit 1; }
pkill -x Corewise 2>/dev/null || true
for L in local.corewise.app.daemon local.corewise.daemon; do   # 뒤의 것은 1.3.1까지 쓰던 이름
  launchctl bootout "system/$L" 2>/dev/null || true
  rm -f "/Library/LaunchDaemons/$L.plist"
done
# 터보 제어 커널 확장이 올라가 있으면 내려서 터보를 원래대로
kmutil unload -b com.rugarciap.DisableTurboBoost >/dev/null 2>&1 || true
rm -f /Library/PrivilegedHelperTools/corewised
rm -rf /Applications/Corewise.app "/Library/Application Support/Corewise"
pkgutil --forget local.corewise.pkg >/dev/null 2>&1 || true   # 설치 파일(.pkg) 기록
echo "제거 완료"
