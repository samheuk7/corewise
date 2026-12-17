import SwiftUI

// MARK: - 디스플레이

struct DisplaysPage: View {
    @ObservedObject var dm = DisplayManager.shared

    var body: some View {
        Card(title: "밝기 동기화") {
            Toggle("외부 모니터 밝기를 내장 디스플레이에 맞춤", isOn: $dm.syncEnabled)
            if let b = dm.builtinBrightness {
                Row(label: "내장 디스플레이 밝기", value: Fmt.pct(b))
            } else {
                Text("내장 디스플레이 밝기를 읽을 수 없습니다(덮개를 닫았거나 내장 화면이 없음). 아래에서 수동으로 조절하세요.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Text("외부 모니터 보정")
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
                Label(d.ddc ? "DDC/CI 하드웨어 밝기 제어" : "DDC 미지원 — 소프트웨어 감광(색상 조정) 사용",
                      systemImage: d.ddc ? "checkmark.circle" : "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(d.ddc ? .green : .orange)
            }
        }
        if !dm.displays.contains(where: { !$0.builtin }) {
            Card(title: "외부 모니터 없음") {
                Text("외부 모니터를 연결하면 여기에 표시됩니다. 대부분의 모니터는 OSD 설정에서 DDC/CI를 켜야 밝기 제어가 됩니다.")
                    .foregroundStyle(.secondary)
            }
        }
        Button("모니터 다시 검색") { dm.reload() }
    }
}

// MARK: - 터보 부스트

struct TurboCard: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Card(title: "터보 부스트") {
            Picker("", selection: $model.config.turbo) {
                ForEach(TurboMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if let t = model.daemon?.turbo, model.daemonAlive {
                Row(label: "전원 연결 시", value: t.lowPowerAC.map { $0 ? "터보 제한" : "터보 사용" } ?? "-")
                if model.battery.present {
                    Row(label: "배터리 사용 시", value: t.lowPowerBattery.map { $0 ? "터보 제한" : "터보 사용" } ?? "-")
                }
            } else {
                Text("터보 제어는 제어 데몬이 실행 중일 때만 동작합니다.").font(.caption).foregroundStyle(.orange)
            }
            Text("macOS 저전력 모드로 CPU 최대 클럭을 제한합니다. 끄면 발열·팬 소음·전력 소모가 크게 줄고, 켜면 빌드·렌더링 속도가 빨라집니다. 시스템 설정 > 배터리의 저전력 모드와 같은 설정입니다.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - 메뉴바 숨기기

struct HiderCard: View {
    @ObservedObject var hider = MenuBarHider.shared

    var body: some View {
        Card(title: "메뉴바 아이콘 숨기기") {
            Toggle("숨기기 사용", isOn: $hider.enabled)
            Toggle("마우스를 | 막대에 올리면 펼치고, 벗어나면 다시 숨기기", isOn: $hider.hoverReveal)
                .disabled(!hider.enabled)
            Text("켜면 메뉴바에 | 막대와 구분선이 생깁니다. ⌘ 키를 누른 채 숨길 아이콘을 구분선 왼쪽으로 끌어 놓으세요. | 막대에 마우스를 올리거나 클릭하면 펼쳐지고(‖), 벗어나면 다시 숨겨집니다.")
                .font(.caption).foregroundStyle(.secondary)
            Picker("펼친 뒤 자동으로 접기", selection: $hider.autoCollapse) {
                Text("안 함").tag(0.0)
                Text("5초").tag(5.0)
                Text("10초").tag(10.0)
                Text("30초").tag(30.0)
                Text("1분").tag(60.0)
            }
            .disabled(!hider.enabled)
        }
    }
}
