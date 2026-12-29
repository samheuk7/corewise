# Corewise

<p align="center"><img src="Resources/AppIcon-1024.png" width="160" alt="Corewise 아이콘"></p>

[![GitHub Sponsors](https://img.shields.io/badge/GitHub%20Sponsors-후원하기-ea4aaa?logo=githubsponsors)](https://github.com/sponsors/samheuk7)
[![Buy Me a Coffee](https://img.shields.io/badge/Buy%20Me%20a%20Coffee-커피%20한%20잔%20후원-ffdd00?logo=buymeacoffee&logoColor=000)](https://buymeacoffee.com/sanbeom)

모든 Mac(Intel · T2 · Apple Silicon)용 성능·사용량 통합 메뉴바 앱. Universal 바이너리(arm64 + x86_64), macOS 15 이상.

Windows 11용 베타도 있습니다. 기능과 설치 방법은 [Windows](#windows-베타)에 있습니다.

<details>
<summary><b>English</b></summary>

Corewise is a menu bar app for Intel and Apple Silicon Macs (macOS 15 or later): system monitoring (CPU, memory, GPU, disk, network, battery, every temperature sensor), fan control with smart curves or your own curve, a battery charge limit, Intel Turbo Boost on/off, external display brightness sync, a keep-awake switch with a timer, menu bar icon hiding, cleanup tools (caches, large files, duplicates, similar photos, app removal), a security settings check, Homebrew app updates and an optional internet outage log that shows which part of the connection failed (off by default; carrier report text is Korean only, for Korean ISPs). Fan, charge and turbo control run in a small root daemon (`corewised`), which always hands the fans back to macOS when it stops. On Intel Macs the charge limit is stored in hardware, so it also holds during sleep and while the Mac is off.

- **Status:** beta. Checked on a MacBookPro16,4 (Intel). On Apple Silicon, fan and charge control is experimental and off by default (monitoring works).
- **Install:** download `Corewise-<version>.pkg` from [Releases](https://github.com/samheuk7/corewise/releases) (one file for every Mac) and follow the installer. It installs the app and the daemon. The app isn't notarized yet: if macOS blocks it, open **System Settings > Privacy & Security** and click **Open Anyway**.
- **Language:** Korean and English. The app follows your Mac's language; Macs set to any other language get English. Text from the installer and uninstall script is Korean.
- **First run:** nothing is controlled until you choose features in the welcome window.
- **Updates:** once a day the app reads the release list on GitHub and tells you about a new version once after you start or restart your Mac. It never installs anything by itself; turn it off in Settings.
- **Remove:** Dashboard > Settings > Uninstall Corewise, or `sudo /Applications/Corewise.app/Contents/Resources/uninstall.sh`
- **Windows:** a Windows 11 (64-bit) beta is in `Corewise-<version>-windows-x64.zip`: unzip it and run `Corewise.exe`. Monitoring, internet outage log and cleanup tools; no fan or charge control; Korean only.
- **Notes:** only the Corewise app itself can change fan, charge and turbo settings: the daemon checks its code signature. Don't run another fan control app at the same time. Corewise uses undocumented SMC keys and comes with no warranty (MIT License).
- **Issues:** reports in English are welcome at [Issues](https://github.com/samheuk7/corewise/issues). Please include the output of `sudo /Library/PrivilegedHelperTools/corewised --probe`.

</details>

## 개발 배경
기존의 터보 부스트 제어 앱과 팬 제어 앱, 그리고 macOS 메뉴바 시스템 모니터 [Stats](https://github.com/exelban/stats), Mac 정리 앱 [PureMac](https://github.com/momenbasel/PureMac)의 아이디어를 참고해 직접 개발했습니다. 다른 앱의 소스 코드는 가져오지 않았습니다.
Mac의 성능과 발열을 더 편하게 관리하고 싶은 분들께 도움이 되면 좋겠습니다. 불편한 점이나 개선 아이디어가 있으면 [Issues](https://github.com/samheuk7/corewise/issues)로 알려 주세요.

## 기능
- **모니터링** — CPU(코어별·상위 프로세스), 메모리(압력·스왑), GPU, 디스크(여유·읽기/쓰기), 네트워크, 배터리, 전체 온도 센서. 최근 2분 또는 1시간 그래프. 메뉴바 표시 항목 선택 가능(처음에는 CPU·온도·팬만 표시). 메뉴바 아이콘이 가려졌을 때 앱을 다시 열면 대시보드가 나옵니다.
- **인터넷 감시** — 10초마다 연결을 확인해 끊긴 시각과 구간(와이파이·유선, 공유기, 모뎀·회선, DNS)을 기록하고 알림. 알림 없이 짧은 끊김과 평소보다 느린 구간, 시간별 응답 시간도 함께 기록합니다. SK브로드밴드·KT·LG U+ 신고 문구와 월간 보고서, CSV 저장. 기본으로 꺼져 있으며 대시보드 **인터넷**에서 켭니다. 켜면 공유기와 DNS 서버, 외부 주소 3곳(1.1.1.1, 8.8.8.8, 9.9.9.9)이 응답하는지만 확인하고, 기록은 이 Mac의 `~/Library/Application Support/Corewise`에만 저장합니다. 통신사 공식 속도 측정을 대신하지 않습니다. 새로 넣은 기능이라 실제 회선 장애에서는 아직 확인하지 못했습니다.
- **팬 제어** — 시스템 자동/조용히/스마트/작업/고성능/내 커브/최대/고정 속도 모드, 부하·부스트 앱 감지 선제 냉각
- **터보 부스트 (Intel Mac)** — 켜기 / 끄기 / 건드리지 않음. 저전력 모드 대신 CPU 터보 비트를 직접 제어하므로 디스플레이 밝기가 바뀌지 않습니다. [Turbo Boost Switcher](https://github.com/rugarciap/Turbo-Boost-Switcher) 설치가 필요하고, 전환에 몇 초 걸립니다. Apple Silicon에는 터보 부스트가 없어 이 기능을 표시하지 않습니다.
- **배터리** — 과충전 방지(충전 한도 50~100%, 메뉴바에서 바로 조절), 재충전 구간, 고온 시 충전 일시정지, 한도까지 방전, 1회 완충. 고온 일시정지와 방전은 깨어 있는 동안에만 동작하고, 잠들 때는 충전 한도만 남깁니다. Intel Mac에서는 한도를 하드웨어에 저장해 잠자기나 종료 중에도 지킵니다.
- **디스플레이** — 외부 모니터 밝기를 내장 디스플레이에 동기화(DDC/CI, 미지원 모니터는 소프트웨어 감광), 수동 조절
- **잠자기 방지** — 30분, 1·2·5시간 또는 직접 끌 때까지 Mac이 잠들지 않게 합니다. 정한 시간이 지나면 저절로 꺼지고, 화면은 꺼지게 두고 Mac만 깨워 둘 수도 있습니다. 배터리로 쓸 때 20% 이하가 되면 끕니다(설정에서 변경). **덮개를 닫아도 깨워 두기**(기본 꺼짐)를 켜면 전원이나 외부 모니터 없이 덮개를 닫아도 잠들지 않습니다. 이 옵션만 제어 데몬이 맡고, 덮개를 닫은 채 과열되거나 배터리가 20% 이하가 되면, 또는 앱이 꺼지면 풀려서 잠듭니다. 과열과 배터리 부족으로 풀리는 동작은 실제 Mac에서 아직 확인하지 못했으니, 가방에 넣을 때는 반드시 끄세요.
- **메뉴바 아이콘 숨기기** — 구분선 왼쪽 아이콘 접기/펼치기, 자동 접기
- **단축키·기능 설명** — 대시보드에서 단축키와 각 기능의 설명을 보고 해당 화면으로 이동
- **정리** — 캐시·로그·개발 도구 캐시(npm, uv, Gradle, Cargo 등)·오래된 설치 파일 정리, 앱 + 관련 파일 제거, 삭제된 앱 잔여 파일 찾기. 모두 휴지통으로 이동하며, 휴지통 비우기는 확인을 거쳐 따로 실행합니다. 메일에서 연 첨부 파일은 직접 고친 사본일 수 있고, Python 가상 환경이 든 캐시 폴더(Poetry 등)는 지우면 다시 설치해야 하므로 미리 선택하지 않습니다. 지우지 않을 폴더를 **제외 목록**에 넣을 수 있습니다.
- **예약 정리** — 정한 간격마다 캐시·로그를 확인해 알림을 보내거나 휴지통으로 옮깁니다. 기본으로 꺼져 있고, 켜도 처음에는 알림만 보냅니다. 실행 중인 앱의 캐시는 건너뛰고 휴지통은 비우지 않습니다.
- **저장 공간 분석** — 폴더별 용량을 큰 순서로 표시, 100MB가 넘는 파일 찾기
- **중복 파일 · 비슷한 사진** — 내용이 완전히 같은 파일과 비슷해 보이는 사진 찾기. 미리 선택해 두지 않으며, 묶음마다 하나는 반드시 남깁니다.
- **보안 점검** — FileVault, 방화벽, Gatekeeper, 시스템 무결성 보호(SIP)가 켜져 있는지 확인. 설정을 바꾸거나 악성 코드를 검사하지는 않습니다.
- **앱 업데이트** — Homebrew로 설치한 앱의 새 버전 확인과 업데이트. 버튼을 누를 때만 인터넷에 연결합니다.
- **새 버전 알림** — 하루에 한 번 GitHub의 Corewise 배포 목록을 읽고, 새 버전이 있으면 Mac을 켜거나 재부팅한 뒤 한 번만 알립니다. 자동으로 내려받거나 설치하지 않으며, 첫 실행 안내나 대시보드 **설정**에서 끌 수 있습니다. 첫 실행 안내에서 **모두 건너뛰기**를 누르면 꺼집니다.

- **화면 언어** — 한국어와 영어. Mac의 언어를 따르고, 다른 언어를 쓰는 Mac에서는 영어로 나옵니다. **시스템 설정 > 일반 > 언어 및 지역 > 응용 프로그램**에서 Corewise만 따로 바꿀 수 있습니다. 통신사 신고 문구와 보고서는 한국어로만 만듭니다.

## 구성
- `Corewise.app` — 메뉴바 팝업 + 대시보드 창. 모니터링·정리·디스플레이는 일반 권한으로 동작합니다.
- `corewised` — root LaunchDaemon. `/Library/Application Support/Corewise/config.json`을 읽어 팬·충전·터보를 제어하고,
  상태를 같은 폴더의 `status.json`에 기록. 종료될 때 팬은 macOS 자동 제어로 되돌리고,
  Intel의 충전 한도는 Mac을 끈 동안에도 지켜지도록 하드웨어에 남겨 둡니다. 제거하면 충전 한도까지 모두 시스템 기본값으로 돌아갑니다.
  설정 파일은 root만 쓸 수 있고, 데몬은 코드 서명이 확인된 Corewise 앱의 요청만 받아 설정을 바꿉니다.
- `windows/` — Windows판. Mac판과 코드를 나누어 쓰지 않는 별도 앱이며, 버전 번호와 배포는 함께 맞춥니다.

## 자동 대응
- 모델/칩 자동 인식 (`hw.model`, CPU 이름)
- SMC 키 전수 조사로 센서 자동 탐지: Intel `TC*`/`TG*`, Apple Silicon `Tp*`/`Te*`/`Tg*` 등
- 팬 개수·최소/최대 RPM을 기기에서 읽음. 팬이 없는 Mac은 모니터링만 제공
- Apple Silicon은 `Ftst` 잠금 해제 후 `F*Md`로 수동 제어, Intel T2는 `F*Md`, 구형 Intel은 `FS!`
- 커브 보정: Apple Silicon은 +8°C, 긴급 냉각 기준 Intel 97°C / Apple Silicon 105°C

## 모드
| 모드 | 동작 |
|---|---|
| 시스템 자동 | macOS 자동 제어 |
| 조용히 | 78°C까지 최소 RPM |
| 스마트 | 한가할 땐 조용히, CPU 부하 30%↑ 작업 커브, 60%↑ 선제 냉각, 부스트 앱이 일하는 중(부하 15%↑)이면 고성능 |
| 작업 | 스로틀링 전에 미리 냉각 + 부하 기반 최소 출력 |
| 내 커브 | 50·60·70·80·90°C에서 팬 출력을 직접 지정. 긴급 냉각은 그대로 동작 |
| 고성능 / 최대 / 고정 속도 | 빌드·렌더링·게임용 |

팬 소음이 출렁이지 않도록 온도는 오를 땐 빠르게, 내릴 땐 천천히 반영하고, RPM은 초당 25%까지 올리고 4%씩 내립니다. 부하에 따라 바뀐 커브는 부하가 기준보다 10%p 넘게 낮은 상태가 15초 이어져야 되돌립니다(부스트는 5%p).

처음 설치하면 첫 실행 안내에서 고르기 전까지 팬·충전·터보를 제어하지 않습니다. 이전 버전에서 업데이트하면 쓰던 설정을 그대로 이어서 씁니다.

## 설치

### GitHub Releases에서 받기
지금은 **베타**입니다. 팬·충전을 직접 제어하는 앱이라 실제로 확인한 기종은 많지 않습니다(MacBookPro16,4 Intel에서 확인). 다른 기종에서 써 보셨다면 결과를 [Issues > 기종 확인 · 버그 신고](https://github.com/samheuk7/corewise/issues/new/choose)로 알려 주세요.

1. [Releases](https://github.com/samheuk7/corewise/releases)에서 `Corewise-버전.pkg`를 받습니다. Intel Mac과 Apple Silicon Mac 모두 같은 파일이며, 설치기가 Mac 종류를 알아서 맞춥니다. (Apple Silicon에서는 설치기가 "팬·충전 제어가 꺼진 채로 시작합니다"라고 미리 알려 줍니다.)
2. 받은 `.pkg`를 열고 안내대로 진행한 뒤 Mac 관리자 암호를 입력하면, 앱이 `응용 프로그램` 폴더에 설치되고 팬·충전 제어 데몬도 함께 설치된 뒤 Corewise가 열립니다. 터미널을 쓰지 않아도 됩니다.
3. 설치 파일을 열 때 "확인되지 않은 개발자" 경고가 뜰 수 있습니다. Apple 공증을 받지 않은 설치 파일이라서 그렇습니다.
   **시스템 설정 > 개인정보 보호 및 보안**으로 가서 아래쪽의 **그래도 열기**를 누르면 됩니다.
4. 새 버전도 같은 방법으로 설치하면 앱과 데몬이 함께 바뀝니다.

`Corewise-버전.dmg`로 설치해도 됩니다(역시 모든 Mac 공용): 열어서 `Corewise.app`을 `Applications`로 끌어다 놓고 연 뒤, 메뉴바 창에 "팬·충전 제어 데몬이 설치돼 있지 않습니다"가 보이면 **설치**를 누르고 관리자 암호를 입력하세요. 앱을 처음 열 때 경고가 뜨면 위 3번과 같이 **그래도 열기**를 누르면 됩니다.

제거: 대시보드 **설정 > Corewise 제거**를 누르거나, 터미널에서 `sudo /Applications/Corewise.app/Contents/Resources/uninstall.sh`를 실행합니다(팬과 충전은 macOS 기본값으로 돌아갑니다). 앱만 휴지통에 버리면 데몬이 남지만, 10분 뒤 팬·충전·터보 제어를 멈추고 macOS에 돌려줍니다.

### Windows (베타)
Windows 11(64비트)에서 쓸 수 있습니다.

1. [Releases](https://github.com/samheuk7/corewise/releases)에서 `Corewise-버전-windows-x64.zip`을 받아 압축을 풀고 `Corewise.exe`를 실행합니다.
2. 아직 서명하지 않은 앱이라 파란 경고 창이 나올 수 있습니다. **추가 정보**를 누른 뒤 **실행**을 누릅니다.

모니터링, 인터넷 감시, 정리, 보안 점검, 앱 업데이트를 쓸 수 있습니다. 팬 제어와 충전 한도는 없고, 화면은 한국어로만 나옵니다. CPU 온도를 보려면 [PawnIO](https://pawnio.eu) 드라이버를 따로 설치해야 합니다.

### 소스에서 빌드
Xcode가 설치된 Mac에서:
```bash
./build.sh
sudo ./install.sh
```

### 테스트
팬 커브·긴급 냉각, 충전 한도·재충전 구간·고온 일시정지, 팬 RPM 변화 속도, 설정 파일 읽기, 중복 파일 판별과 정리 제외 규칙은 단위 테스트로 검사합니다.
SMC나 root 권한 없이 실행됩니다.
```bash
swift test
```
화면 문구를 추가하거나 바꾸면 `scripts/check-localization.py`로 빠진 영어 번역을 확인합니다. 원문은 `L("한국어")`로 쓰고, 번역은 `Resources/en.lproj/Localizable.strings`에 넣습니다.
버전마다 바뀐 점은 `CHANGELOG.md`에 적습니다. 배포 스크립트가 해당 버전의 내용을 GitHub 릴리스 설명에 넣습니다.
`Package.swift`는 테스트 전용입니다. 앱과 데몬 빌드는 계속 `build.sh`가 담당합니다.
push와 pull request마다 GitHub Actions가 빌드와 테스트를 실행합니다.

### 확인 · 제거
팬 상태 확인: `build/corewised --probe`  ·  전체 SMC 키 덤프: `build/corewised --dump`
제거: `sudo ./uninstall.sh`

> Macs Fan Control 등 다른 팬 제어 앱과 동시에 쓰면 서로 덮어씁니다. 하나만 쓰세요.

## 주의 및 면책
- 팬·충전 제어는 Apple이 공개하지 않은 SMC 키(`Ftst`, `F*Md`, `F*Tg`, `CHTE`, `CHIE` 등)를 씁니다. 기종이나 macOS 업데이트에 따라 동작이 달라지거나 멈출 수 있습니다.
- **시스템 자동**을 뺀 모든 팬 모드에서 CPU·GPU 온도가 긴급 기준(Intel 97°C / Apple Silicon 105°C)에 닿으면 팬을 최대로 돌리고, 기준보다 7°C 낮아지면 풉니다. 팬에 쓰기가 계속 실패하면 macOS 자동 제어로 돌려줍니다. 시스템 자동에서는 macOS가 직접 냉각합니다.
- 충전 한도를 하드웨어에 저장하지 못하는 Mac에서는 한도에 닿기 전에 잠들거나 종료하면 그동안 한도를 넘겨 충전될 수 있습니다.
- **Apple Silicon 팬·충전 제어는 아직 실험 단계라 기본으로 꺼져 있습니다.** 실제 Apple Silicon Mac에서 시험하지 않은 SMC 쓰기이기 때문입니다. 꺼져 있을 때는 온도·팬·배터리를 보여 주기만 하고, 팬과 충전은 macOS 자동 제어가 맡습니다. 직접 시험하려면 `sudo touch "/Library/Application Support/Corewise/apple-silicon-writes"`로 켜고, 끄려면 그 파일을 지우세요.
- 이 소프트웨어는 MIT 라이선스에 따라 "있는 그대로" 제공되며 어떤 보증도 하지 않습니다. 사용으로 생긴 과열, 배터리, 하드웨어 문제나 데이터 손실에 대해 개발자는 책임지지 않으니 본인 판단으로 사용하세요.
- Apple, Mac, macOS는 Apple Inc.의 상표이며, Corewise는 Apple과 관계없는 개인 프로젝트입니다.

## 개발자 · 라이선스

- **개발자**: 김태범 (TaeBeom Kim)
- **문의 및 기능 요청**: [GitHub Issues](https://github.com/samheuk7/corewise/issues)
- **라이선스**: [MIT License](LICENSE) — 저작권 표시와 라이선스 문구를 남기면 누구나 자유롭게 사용·수정·배포할 수 있습니다.

## 후원하기 (Support)

Corewise가 도움이 되셨다면 아래 링크를 통해 개발을 응원해 주세요. 앱 내 **설정 > 개발자 후원 및 응원** 카드와 메뉴바 창의 **후원** 버튼에서도 바로 이동할 수 있습니다.

후원금은 Apple Developer Program 연간 멤버십($99/년)과 Windows 11 앱의 실제 환경 테스트·오류 재현을 위한 Windows 테스트 PC 마련, 지속적인 기능 개선에 사용합니다.

- [GitHub Sponsors](https://github.com/sponsors/samheuk7)
- [Buy Me a Coffee](https://buymeacoffee.com/sanbeom)
