#!/bin/bash
# sudo ./uninstall.sh — 데몬 제거(종료 시 팬은 시스템 자동으로 복구됨)
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "sudo ./uninstall.sh 로 실행하세요"; exit 1; }
launchctl bootout system/local.corewise.daemon 2>/dev/null || true
# 터보 제어 커널 확장이 올라가 있으면 내려서 터보를 원래대로
kmutil unload -b com.rugarciap.DisableTurboBoost >/dev/null 2>&1 || true
rm -f /Library/LaunchDaemons/local.corewise.daemon.plist /Library/PrivilegedHelperTools/corewised
rm -rf /Applications/Corewise.app "/Library/Application Support/Corewise"
echo "제거 완료"
