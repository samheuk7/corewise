# 바뀐 점

## 1.6.2

- **Windows판 영어 UI 지원**: Windows 시스템 언어가 한국어가 아니면 트레이·대시보드·모든 페이지와 안내 문구가 영어로 표시됩니다.
- **잠자기 방지 상태 안내 보강**: "화면도 켜 두기"가 꺼져 있을 때 상태 문구에 `(화면은 평소처럼 꺼짐)` 안내를 함께 표시합니다.

### English
- **Windows English UI support**: Corewise for Windows now automatically switches to English across the tray, dashboard, pages, and notices when the OS UI language is not Korean.
- **Keep Awake status clarity**: When "Keep display on" is off, the status line now clarifies `(display still sleeps)`.

## 1.6.1

- 제어 데몬 소켓(`/Library/Application Support/Corewise/control.sock`)의 권한을 `root:admin (0660)`으로 제한해 관리자 계정의 서명된 Corewise 앱만 팬·충전·터보 설정을 바꿀 수 있도록 보안을 강화했습니다.
- 앱 아이콘의 불필요한 메타데이터를 제거했습니다.

### English
- Restricted the control daemon socket to `root:admin (0660)` so only the signed Corewise app running in an administrator account can change fan, charge and turbo settings.
- Removed unnecessary metadata from app icon assets.

## 1.6.0

### Windows (베타)
- **Windows 11용 Corewise**가 처음 나왔습니다. CPU, 메모리, GPU, 저장소, 네트워크, 배터리 표시와 인터넷 감시(기본 꺼짐), 불필요한 파일 정리, 중복 파일, 비슷한 사진, 앱 제거, 보안 점검, 앱 업데이트를 쓸 수 있습니다.
- 온도와 팬 속도는 읽기만 합니다. 팬 제어와 충전 한도는 아직 없습니다. GPU, 배터리, 온도 값은 실제 PC에서 충분히 확인하지 못했습니다.

### 앱
- 메뉴바 창의 상태 문구를 카드로 옮겼습니다. CPU 카드에 터보 상태, 팬 카드에 팬 모드, 배터리 카드에 충전 한도와 배터리 성능(최대 용량, 충전 사이클)이 보입니다. 제어하지 못했거나 고온으로 충전을 멈췄을 때는 따로 알립니다.
- 1.5.3의 배터리 표시 변경도 들어 있습니다. 충전 중일 때만 배터리 모양 안에 번개가 보입니다.
- 메뉴바에서 100%나 100° 이상일 때 숫자가 작아지던 문제를 고쳤습니다.
- 메뉴바의 CPU, RAM, GPU 아이콘과 글자를 온도 등 다른 항목과 같은 크기로 맞췄습니다.
- **잠자기 방지**를 추가했습니다. 메뉴바 창에서 켜면 정한 시간(30분, 1·2·5시간 또는 직접 끌 때까지) 동안 Mac이 잠들지 않습니다. 화면은 꺼지게 두고 Mac만 깨워 둘 수도 있습니다.
- 잠자기 방지에 **덮개를 닫아도 깨워 두기**(기본 꺼짐)가 있습니다. 덮개를 닫은 채 과열되거나 배터리가 20% 이하가 되면 저절로 풀려 잠듭니다. 제어 데몬을 업데이트해야 쓸 수 있습니다. 과열과 배터리 부족으로 저절로 풀리는 동작은 실제 Mac에서 아직 확인하지 못했으니, 가방에 넣을 때는 끄세요.
- 팬·충전·터보 설정을 이제 Corewise 앱만 바꿀 수 있습니다. 전에는 같은 계정의 다른 프로그램도 설정 파일을 고칠 수 있었습니다. 쓰던 설정은 그대로 옮겨집니다. 관리자가 아닌 계정에서도 앱으로 설정을 바꿀 수 있게 됩니다.

### English
- Status text in the menu bar window moved into the tiles: Turbo on the CPU tile, the fan mode on the fan tile, and the charge limit and battery health (maximum capacity and charge cycles) on the battery tile. A notice appears only when control fails or charging is paused because of heat.
- Includes the battery change from 1.5.3: a bolt appears inside the battery only while charging.
- Menu bar values no longer shrink at 100% or at 100° and above.
- CPU, RAM and GPU icons and labels in the menu bar are now the same size as the other items.
- New Keep Awake switch in the menu bar window: your Mac stays awake for 30 minutes, 1, 2 or 5 hours, or until you turn it off. You can let the display sleep while the Mac stays awake.
- Keep Awake can also keep your Mac awake with the lid closed (off by default). It stops by itself if the Mac overheats or the battery drops to 20%. Requires updating the control daemon. The automatic stop on overheating or low battery hasn't been confirmed on a real Mac yet, so turn it off before putting the Mac in a bag.
- Only the Corewise app can change fan, charge and turbo settings now. Before, other programs in your account could edit the settings file. Your settings are carried over. Standard (non-administrator) accounts can now change them in the app too.
- First beta for Windows 11: system monitoring, an optional internet outage log, cleanup tools, a security check and app updates. Temperatures and fan speeds are read-only, there is no fan or charge control, and the Windows app is in Korean only.

## 1.5.3

### 앱
- 메뉴바 창의 팬·터보·배터리 상태 줄에 배터리 성능(최대 용량, 충전 사이클, 상태)이 늘 보입니다.
- 배터리 표시를 단순하게 바꿨습니다. 충전 중일 때만 배터리 모양 안에 번개가 보이고, 플러그 그림은 없앴습니다. 충전이 멈췄는지는 메뉴바 창의 배터리 카드에서 볼 수 있습니다.

### English
- The status line in the menu bar window always shows battery health: maximum capacity, charge cycles and condition.
- Simpler battery icon: a bolt appears inside the battery only while charging, and the plug icon is gone. The battery tile in the menu bar window still tells you when charging is paused.

## 1.5.2

### 앱
- 전원을 연결해도 메뉴바와 배터리 카드에 배터리 모양이 그대로 보입니다. 충전 중이면 번개, 충전이 멈췄으면 플러그가 % 옆에 함께 나옵니다.
- 메뉴바 창에서 배터리 카드를 펼치면 **배터리 성능** 표도 보입니다. 펼쳐 둔 상태는 다음에 열 때도 유지됩니다.

### English
- The battery shape stays visible in the menu bar and on the battery tile while power is connected. A bolt (charging) or a plug (not charging) appears next to the percentage.
- Expanding the battery tile in the menu bar window also shows the Battery Performance table, and the tile stays expanded the next time you open the window.

## 1.5.1

### 앱
- 따로 떨어져 있던 메뉴바의 배터리를 Corewise 항목 하나로 합쳤습니다. 메뉴바 창에서 배터리 카드를 누르면 자세한 상태가 펼쳐집니다.
- 메뉴바 창의 충전 한도 옆에서 **100% 충전**을 눌러 한 번만 100%까지 충전할 수 있습니다.
- 대시보드의 배터리 화면에 **배터리 성능** 표를 추가했습니다. 완충 용량, 최대 용량, 충전 사이클을 설계 기준과 비교해 볼 수 있습니다.

### English
- The separate battery item is part of the single Corewise menu bar item again. Click the battery tile in the menu bar window to see its details.
- Charge to 100% once with the new button next to the charge limit in the menu bar window.
- The Battery page in the dashboard has a Battery Performance table that compares full capacity, maximum capacity and charge cycles with the design values.

## 1.5.0

### 앱
- 메뉴바 창에서 팬 모드 여덟 개를 모두 버튼으로 보여 줍니다. **고정 속도**를 고르면 바로 아래에서 속도를 조절할 수 있습니다.
- macOS 26 이상에서 Apple의 새 디자인(Liquid Glass)으로 보입니다.
- 설정, 배터리, 인터넷, 디스플레이 화면을 시스템 설정과 같은 스위치 목록으로 바꾸고, `⌘,`로 설정을 엽니다.
- CPU, 메모리, GPU, 저장소·네트워크 그래프에 시간과 값 눈금을 넣었습니다.
- 앱 제거의 앱 목록을 키보드로 고를 수 있고, 작은 경고 글자와 고른 버튼이 더 잘 보입니다.
- 대시보드의 팬·온도 화면에서 모드 버튼을 네 개씩 두 줄로 맞추고, 설명 글자를 키웠습니다.
- 메뉴바의 숫자가 아이콘 바로 옆에 붙습니다. 자주 바뀌는 값은 폭을 고정해, 값이 바뀌어도 메뉴바가 움직이지 않습니다.
- 메뉴바 창의 모델 이름에서 쉼표 뒤 숫자를 뺐습니다.
- 배터리 아이콘과 카드에서 충전 중(번개), 전원 연결·충전 멈춤(플러그), 배터리 사용 중을 구별할 수 있습니다.
- 메뉴바의 배터리를 누르면 상태와 충전 한도를 보여 주는 배터리 창이 열립니다.
- 새 버전이 있으면 Mac을 켜거나 재부팅한 뒤 한 번만 알립니다. 메뉴바 창에 계속 보이던 안내는 없앴습니다.
- 대시보드에 **단축키·기능** 화면을 추가했습니다. 단축키와 각 기능의 설명을 보고 해당 화면으로 바로 갈 수 있습니다.

### English
- The menu bar window shows all eight fan modes as buttons. Choosing Fixed Speed shows a speed slider right below them.
- On macOS 26 and later, Corewise uses Apple's new design (Liquid Glass).
- Settings, Battery, Internet and Displays use switch lists like System Settings, and `⌘,` opens Settings.
- The CPU, memory, GPU, storage and network graphs have time and value scales.
- The app list in Uninstall Apps works with the keyboard. Small warnings and selected buttons are easier to see.
- The fan page in the dashboard lines up mode buttons in two rows of four and uses larger text.
- Menu bar values sit right next to their icons. Values that change often keep a fixed width, so the menu bar stays in place.
- The model name in the menu bar window no longer shows the number after the comma.
- The battery icon and tile tell charging (bolt), plugged in but not charging (plug) and on battery apart.
- Clicking the battery in the menu bar opens a battery window with its status and charge limit.
- When a new version is available, Corewise tells you once after you start or restart your Mac. The notice no longer stays in the menu bar window.
- A new Shortcuts & Features page in the dashboard explains every shortcut and feature and takes you to each page.

## 1.4.2

### 팬 · 배터리
- 배터리가 뜨거워 충전을 멈춘 상태로 잠들면 식은 뒤에도 충전되지 않던 문제를 고쳤습니다. 잠든 동안에는 정해 둔 충전 한도만 지키고, 깨어나면 온도를 다시 확인합니다.
- 한도까지 방전하는 중에 잠들면 방전을 멈춥니다.
- 팬에 쓰기가 계속 실패하면 macOS 자동 제어로 돌려주고 1분마다 다시 시도합니다.
- 긴급 냉각은 기준보다 7°C 낮아진 뒤에 풀어, 팬 소리가 오르내리지 않게 했습니다.
- 제어 데몬의 로그가 1MB를 넘으면 이전 내용을 `corewised.log.old`로 옮기고 새로 시작합니다.

### 앱
- 캐시 정리와 예약 정리에서 Python 가상 환경이 든 폴더(Poetry 등)를 미리 선택하지 않습니다.
- 메뉴바 창에서 내 커브, 최대, 고정 속도도 고를 수 있고, 지금 쓰는 모드를 표시합니다.
- 인터넷 감시가 짧은 끊김과 평소보다 느린 구간, 시간별 응답 시간을 기록합니다.
- 첫 실행 안내에서 **모두 건너뛰기**를 누르면 새 버전 확인도 켜지 않습니다.
- 여러 계정에서 함께 쓸 때 다른 계정이 바꾼 팬·충전 설정을 덮어쓰지 않습니다.
- VoiceOver가 정리 목록의 체크 상자 이름을 읽습니다.

### English
- Charging no longer stays paused when the Mac goes to sleep with a warm battery; discharging to the limit stops during sleep.
- If writing to the fans keeps failing, control goes back to macOS and Corewise retries every minute. Emergency cooling ends only after the temperature drops 7°C below the threshold.
- Cleanup no longer preselects cache folders that contain Python virtual environments.
- The menu bar window can select My Curve, Max and Fixed Speed. The internet monitor also logs short drops, slow periods and hourly response times.
- "Skip All" also turns off the daily version check. Settings changed from another account on the same Mac are kept. VoiceOver reads the names of cleanup checkboxes.
