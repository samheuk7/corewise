import SwiftUI

// MARK: - 디스플레이

struct DisplaysPage: View {
    @ObservedObject var dm = DisplayManager.shared

    var body: some View {
        Card(title: L("밝기 동기화")) {
            Toggle(L("외부 모니터 밝기를 내장 디스플레이에 맞춤"), isOn: $dm.syncEnabled)
            if let b = dm.builtinBrightness {
                Row(label: L("내장 디스플레이 밝기"), value: Fmt.pct(b))
            } else {
                Text(L("내장 디스플레이 밝기를 읽을 수 없습니다(덮개를 닫았거나 내장 디스플레이가 없음). 아래에서 수동으로 조절하세요."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Text(L("외부 모니터 보정"))
                Slider(value: $dm.syncOffset, in: -0.5...0.5, step: 0.05)
                Text(String(format: "%+.0f%%", dm.syncOffset * 100)).monospacedDigit().frame(width: 50)
            }
            .disabled(!dm.syncEnabled)
        }
        ForEach(dm.displays.filter { !$0.builtin }) { d in
            Card(title: d.name) {
                HStack {
                    Image(systemName: "sun.max")
                    Slider(value: Binding(get: { d.brightness }, set: { dm.set(d.id, $0) }), in: 0...1)
                        .disabled(dm.syncEnabled && dm.builtinBrightness != nil)
                    Text(Fmt.pct(d.brightness)).monospacedDigit().frame(width: 44)
                }
                Label(d.ddc ? L("DDC/CI 하드웨어 밝기 제어") : L("DDC 미지원 — 소프트웨어 감광(색상 조정) 사용"),
                      systemImage: d.ddc ? "checkmark.circle" : "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(d.ddc ? .green : .orange)
            }
        }
        if !dm.displays.contains(where: { !$0.builtin }) {
            Card(title: L("외부 모니터 없음")) {
                Text(L("외부 모니터를 연결하면 여기에 표시됩니다. 대부분의 모니터는 OSD 설정에서 DDC/CI를 켜야 밝기 제어가 됩니다."))
                    .foregroundStyle(.secondary)
            }
        }
        Button(L("모니터 다시 검색")) { dm.reload() }
    }
}

// MARK: - 터보 부스트

struct TurboCard: View {
    @ObservedObject var model: AppModel

    /// 선택한 모드와 데몬이 보고한 실제 상태가 다르면 '전환 중'
    func turboPending(_ t: TurboStatus) -> Bool {
        guard t.message == nil, let limited = t.limited, let want = model.config.turbo.wantsTurboOff else { return false }
        return want != limited
    }

    var body: some View {
        Card(title: L("터보 부스트")) {
            Picker("", selection: $model.config.turbo) {
                ForEach(TurboMode.allCases) { Text(T($0.title)).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(model.daemon?.turbo?.available == false)
            if let t = model.daemon?.turbo, model.daemonAlive {
                if t.available == true {
                    Row(label: L("현재 상태"), value: turboPending(t) ? L("전환 중…") : (t.limited.map { $0 ? L("터보 꺼짐") : L("터보 사용") } ?? (model.config.turbo == .system ? L("자동 (건드리지 않음)") : L("준비 중…"))))
                }
                if let m = t.message { Text(T(m)).font(.caption).foregroundStyle(.orange) }
            } else {
                Text(L("터보 제어는 제어 데몬이 실행 중일 때만 동작합니다.")).font(.caption).foregroundStyle(.orange)
            }
            Text(L("Intel Mac 전용. CPU의 터보 부스트 비트를 직접 끕니다(저전력 모드·디스플레이 밝기는 건드리지 않음). 전환에 몇 초 걸립니다. 끄면 발열·팬 소음·전력 소모가 줄고, 켜면 빌드·렌더링이 빨라집니다. Turbo Boost Switcher의 커널 확장을 사용합니다."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - 메뉴바 숨기기

struct HiderCard: View {
    @ObservedObject var hider = MenuBarHider.shared
    @State private var spacing = MenuBarHider.Spacing(rawValue: UserDefaults.standard.string(forKey: "hider.spacing") ?? "") ?? .standard
    @State private var spacingNote = false

    var body: some View {
        Card(title: L("메뉴바 아이콘 관리")) {
            Toggle(L("메뉴바 아이콘 숨기기 사용"), isOn: $hider.enabled)
            Text(L("켜면 Corewise 왼쪽에 | 막대가 생깁니다. 펼친 상태에서 ⌘ 키를 누른 채 아이콘을 끌어 구역을 정하세요."))
                .font(.caption).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 4) {
                Label(L("| 막대 오른쪽: 항상 보임"), systemImage: "eye")
                Label(L("실선 왼쪽: 숨김 — 펼치면 보임"), systemImage: "eye.slash")
                if hider.alwaysHiddenEnabled {
                    Label(hider.revealAlwaysOnExpand ? L("점선 왼쪽: 항상 숨김 — 펼칠 때 함께 보임") : L("점선 왼쪽: 항상 숨김 — ⌥클릭(또는 우클릭)할 때만 보임"),
                          systemImage: "lock")
                }
            }
            .font(.caption)

            Group {
                Toggle(L("항상 숨김 구역 사용"), isOn: $hider.alwaysHiddenEnabled)
                Toggle(L("펼칠 때 항상 숨김 아이콘도 함께 보이기"), isOn: $hider.revealAlwaysOnExpand)
                    .disabled(!hider.alwaysHiddenEnabled)
                Divider()
                Text(L("펼치는 방법")).font(.subheadline.weight(.semibold))
                Toggle(L("| 막대나 아이콘 옆 빈 공간에 마우스 올리기"), isOn: $hider.showOnHover)
                Toggle(L("아이콘 옆 빈 공간 클릭"), isOn: $hider.showOnClick)
                Toggle(L("메뉴바 위에서 스크롤 (위로 펼치기, 아래로 숨기기)"), isOn: $hider.showOnScroll)
                Toggle(L("단축키 ⌃⌥⌘H"), isOn: $hider.hotkeyEnabled)
                Divider()
                Picker(L("다시 숨기기"), selection: $hider.rehide) {
                    ForEach(MenuBarHider.Rehide.allCases) { Text($0.title).tag($0) }
                }
                if hider.rehide == .timed {
                    Picker(L("시간"), selection: $hider.autoCollapse) {
                        Text(L("5초")).tag(5.0); Text(L("10초")).tag(10.0); Text(L("30초")).tag(30.0); Text(L("1분")).tag(60.0)
                    }
                }
                Text(L("'마우스가 벗어나면'은 마우스를 올려 펼쳤을 때만 적용되고, 클릭·단축키·스크롤로 펼치면 다시 누를 때까지 유지됩니다. 메뉴가 열려 있는 동안에는 숨기지 않습니다.")).font(.caption).foregroundStyle(.secondary)
                Divider()
                HStack {
                    Picker(L("아이콘 간격"), selection: $spacing) {
                        ForEach(MenuBarHider.Spacing.allCases) { Text($0.title).tag($0) }
                    }
                    .frame(maxWidth: 260)
                    Button(L("적용")) { MenuBarHider.applySpacing(spacing); spacingNote = true }
                }
                if spacingNote {
                    Text(L("간격은 macOS 전체 설정이라 로그아웃 후 다시 로그인하면 모든 앱에 적용됩니다."))
                        .font(.caption).foregroundStyle(.orange)
                }
            }
            .disabled(!hider.enabled)
        }
    }
}
