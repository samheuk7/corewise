#!/bin/bash
# sudo ./install.sh — 데몬 설치 + 앱을 /Applications에 복사
set -euo pipefail
cd "$(dirname "$0")"
[ "$(id -u)" = 0 ] || { echo "sudo ./install.sh 로 실행하세요"; exit 1; }
[ -x build/corewised ] || { echo "먼저 ./build.sh 실행"; exit 1; }
pkill -x Corewise 2>/dev/null || true
rm -rf /Applications/Corewise.app && cp -R build/Corewise.app /Applications/
chmod -R u+rwX,go+rX,go-w /Applications/Corewise.app   # root 소유가 되므로 다른 사용자도 읽을 수 있어야 함
# 앱을 먼저 복사해야 macOS가 데몬을 Corewise 소속으로 등록함
bash Resources/install-daemon.sh build/corewised Resources/local.corewise.app.daemon.plist
echo "설치 완료. 로그: /Library/Logs/corewised.log"
echo "※ Macs Fan Control 등 다른 팬 제어 앱은 종료하세요 (충돌)."
