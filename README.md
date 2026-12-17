# Corewise

<p align="center"><img src="Resources/AppIcon-1024.png" width="160" alt="Corewise 아이콘"></p>

> **[💖 개발자 후원 (GitHub Sponsors)](https://github.com/sponsors/samheuk7)** · **[☕ Buy Me a Coffee](https://buymeacoffee.com/sanbeom)**

모든 Mac(Intel · T2 · Apple Silicon)용 성능·사용량 통합 메뉴바 앱. Universal 바이너리(arm64 + x86_64), macOS 14 이상.

## 개발 배경
기존의 터보 부스트 제어 앱과 팬 제어 앱, 그리고 macOS 메뉴바 시스템 모니터 [Stats](https://github.com/exelban/stats)의 아이디어를 참고해 직접 개발했습니다. 다른 앱의 소스 코드는 가져오지 않았습니다.
Mac의 성능과 발열을 더 편하게 관리하고 싶은 분들께 도움이 되면 좋겠습니다. 불편한 점이나 개선 아이디어가 있으면 [Issues](https://github.com/samheuk7/corewise/issues)로 알려 주세요.

## 기능
- **모니터링** — CPU(코어별·상위 프로세스), 메모리(압력·스왑), GPU, 디스크(여유·읽기/쓰기), 네트워크, 배터리, 전체 온도 센서. 메뉴바 표시 항목 선택 가능
- **팬 제어** — 스마트/작업/조용히/고성능/최대/고정 모드, 부하·부스트 앱 감지 선제 냉각
- **터보 부스트** — 켜기 / 끄기 / 배터리에서만 끄기 (macOS 저전력 모드로 CPU 최대 클럭 제한)
- **배터리** — 과충전 방지(충전 상한 50~100%), 재충전 구간, 고온 시 충전 일시정지, 상한까지 방전, 1회 완충
- **디스플레이** — 외부 모니터 밝기를 내장 화면에 동기화(DDC/CI, 미지원 모니터는 소프트웨어 감광), 수동 조절
- **메뉴바 아이콘 숨기기** — 구분선 왼쪽 아이콘 접기/펼치기, 자동 접기
- **정리** — 캐시·로그·개발 도구 캐시·오래된 설치 파일 정리, 앱 + 관련 파일 제거, 삭제된 앱 잔여 파일 찾기 (모두 휴지통으로 이동)

## 구성
- `Corewise.app` — 메뉴바 팝업 + 대시보드 창. 모니터링·정리·디스플레이는 일반 권한으로 동작합니다.
- `corewised` — root LaunchDaemon. `/Users/Shared/Corewise/config.json`을 읽어 팬·충전·터보를 제어하고,
  상태를 `/Library/Application Support/Corewise/status.json`에 기록. 종료·제거 시 팬과 충전을 시스템 기본값으로 되돌립니다.

## 자동 대응
- 모델/칩 자동 인식 (`hw.model`, CPU 이름)
- SMC 키 전수 조사로 센서 자동 탐지: Intel `TC*`/`TG*`, Apple Silicon `Tp*`/`Te*`/`Tg*` 등
- 팬 개수·최소/최대 RPM을 기기에서 읽음. 팬이 없는 Mac은 모니터링만 제공
- Apple Silicon은 `Ftst` 잠금 해제 후 `F*Md`로 수동 제어, Intel T2는 `F*Md`, 구형 Intel은 `FS!`
- 커브 보정: Apple Silicon은 +8°C, 긴급 냉각 기준 Intel 97°C / Apple Silicon 105°C

## 모드
| 모드 | 동작 |
|---|---|
| 시스템 자동 | Apple 기본 제어 |
| 조용히 | 78°C까지 최소 RPM |
| 스마트 (기본) | 한가할 땐 조용히, CPU 부하 30%↑ 작업 커브, 60%↑ 선제 냉각, 부스트 앱 실행 시 고성능 |
| 작업 | 스로틀링 전에 미리 냉각 + 부하 기반 최소 출력 |
| 고성능 / 최대 / 고정 | 빌드·렌더링·게임용 |

팬 소음이 출렁이지 않도록 온도는 오를 땐 빠르게, 내릴 땐 천천히 반영하고, RPM은 초당 25%까지 올리고 4%씩 내립니다.

## 빌드 / 설치
```bash
./build.sh
sudo ./install.sh
```
팬 상태 확인: `build/corewised --probe`  ·  전체 SMC 키 덤프: `build/corewised --dump`
제거: `sudo ./uninstall.sh`

> Macs Fan Control 등 다른 팬 제어 앱과 동시에 쓰면 서로 덮어씁니다. 하나만 쓰세요.

## 개발자 · 후원 및 라이선스

- **개발자**: 김태범 (TaeBeom Kim)
- **문의 및 기능 요청**: [GitHub Issues](https://github.com/samheuk7/corewise/issues)
- **후원하기**: [💖 GitHub Sponsors (samheuk7)](https://github.com/sponsors/samheuk7) · [☕ Buy Me a Coffee (sanbeom)](https://buymeacoffee.com/sanbeom) — 다양한 Mac 기종 대응과 지속적인 기능 개선에 큰 힘이 됩니다. *(앱 내 **설정 → 개발자 후원 및 응원** 카드와 메뉴바 창의 **후원** 버튼에서도 바로 이동할 수 있습니다.)*
- **라이선스**: [LICENSE](LICENSE) — 개발자 사전 허가 후 사용·수정·공유 가능 (All Rights Reserved — Prior Permission Required)
