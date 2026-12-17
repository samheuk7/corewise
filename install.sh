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
install -d -m 777 /Users/Shared/Corewise
if [ -f /Users/Shared/FanPilot/config.json ] && [ ! -f /Users/Shared/Corewise/config.json ]; then
  cp /Users/Shared/FanPilot/config.json /Users/Shared/Corewise/config.json && chmod 666 /Users/Shared/Corewise/config.json
fi
install -d -m 755 /Library/PrivilegedHelperTools
install -m 755 -o root -g wheel build/corewised /Library/PrivilegedHelperTools/corewised
install -m 644 -o root -g wheel Resources/local.corewise.daemon.plist /Library/LaunchDaemons/local.corewise.daemon.plist
launchctl bootstrap system /Library/LaunchDaemons/local.corewise.daemon.plist
pkill -x Corewise 2>/dev/null || true
rm -rf /Applications/Corewise.app && cp -R build/Corewise.app /Applications/
echo "설치 완료. 로그: /Library/Logs/corewised.log"
echo "※ Macs Fan Control 등 다른 팬 제어 앱은 종료하세요 (충돌)."
