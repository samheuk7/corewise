import AppKit
import SwiftUI

// MARK: - 보안 점검

@MainActor
final class SecurityState: ObservableObject {
    static let shared = SecurityState()
    @Published private(set) var states: [SecurityCheck: SecurityCheck.State] = [:]
    @Published private(set) var checking = false

    func check() async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        await withTaskGroup(of: (SecurityCheck, SecurityCheck.State).self) { group in
            for item in SecurityCheck.allCases { group.addTask { (item, await item.read()) } }
            for await (item, state) in group { states[item] = state }
        }
    }
}

struct SecurityPage: View {
    @StateObject private var s = SecurityState.shared

    var body: some View {
        Card(title: L("macOS 보안 기능")) {
            Text(L("macOS에 들어 있는 보안 기능이 켜져 있는지 확인합니다. 설정을 바꾸지 않으며, 악성 코드 검사 기능은 아닙니다."))
                .font(.callout).foregroundStyle(.secondary)
            ForEach(SecurityCheck.allCases) { item in
                HStack(alignment: .top) {
                    icon(s.states[item]).frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(T(item.title)).font(.headline)
                        Text(s.states[item].map { T(item.detail($0)) } ?? L("확인하는 중")).font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(label(s.states[item])).foregroundStyle(.secondary)
                    if let address = item.settingsURL, let url = URL(string: address) {
                        Button(L("설정 열기")) { NSWorkspace.shared.open(url) }
                    }
                }
                .padding(.vertical, 4)
            }
            HStack {
                Button(L("다시 확인")) { Task { await s.check() } }.disabled(s.checking)
                if s.checking { ProgressView().controlSize(.small) }
            }
        }
        .task { await s.check() }
    }

    private func label(_ state: SecurityCheck.State?) -> String {
        switch state {
        case .on: return L("켜짐")
        case .off: return L("꺼짐")
        case .unknown: return L("확인 못 함")
        case nil: return ""
        }
    }

    private func icon(_ state: SecurityCheck.State?) -> some View {
        switch state {
        case .on: return Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.green)
        case .off: return Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.orange)
        case .unknown, nil: return Image(systemName: "questionmark.circle").foregroundStyle(Color.secondary)
        }
    }
}

// MARK: - 앱 업데이트

@MainActor
final class UpdatesState: ObservableObject {
    static let shared = UpdatesState()
    @Published private(set) var updates: [AppUpdate]?
    @Published private(set) var busy: String?
    @Published private(set) var error: String?
    @Published private(set) var result: String?
    @Published var selected: Set<String> = []

    var chosen: [String] { (updates ?? []).filter { selected.contains($0.name) && !$0.pinned }.map(\.name) }

    func check() async {
        await perform(L("새 버전 확인 중…")) { brew in
            self.updates = try await BrewUpdates.check(brew: brew)
            self.selected = []
        }
    }

    func upgrade() async {
        let names = chosen
        await perform(L("업데이트 중… 앱 크기에 따라 몇 분 걸릴 수 있습니다.")) { brew in
            // 일부만 업데이트되고 실패할 수도 있으므로 성공 여부와 관계없이 목록을 다시 읽는다.
            var failure: Error?
            do { try await BrewUpdates.upgrade(names, brew: brew) } catch { failure = error }
            let after = try await BrewUpdates.check(brew: brew)
            self.updates = after
            self.selected = []
            let left = Set(after.map(\.name)).intersection(names).count
            self.result = L("앱 \(names.count - left)개를 업데이트했습니다.") + (left > 0 ? L(" \(left)개는 아직 예전 버전입니다.") : "")
            if let failure { throw failure }
        }
    }

    private func perform(_ text: String, _ work: @MainActor (String) async throws -> Void) async {
        guard busy == nil else { return }
        error = nil; result = nil
        guard let brew = BrewUpdates.brewPath() else {
            error = T(BrewUpdates.Failure.notInstalled.message)
            return
        }
        busy = text
        defer { busy = nil }
        do { try await work(brew) } catch {
            self.error = (error as? BrewUpdates.Failure).map { T($0.message) } ?? error.localizedDescription
        }
    }
}

struct UpdatesPage: View {
    @StateObject private var s = UpdatesState.shared
    @State private var confirm = false

    var body: some View {
        Card(title: L("Homebrew로 설치한 앱")) {
            Text(L("Homebrew로 설치한 앱의 새 버전을 확인합니다. 버튼을 누를 때만 인터넷에 연결합니다. 스스로 업데이트하는 앱은 Homebrew가 목록에서 뺄 수 있습니다."))
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Button(L("업데이트 확인")) { Task { await s.check() } }.disabled(s.busy != nil)
                if let busy = s.busy { ProgressView().controlSize(.small); Text(busy).foregroundStyle(.secondary) }
                Spacer()
                if s.updates?.isEmpty == false {
                    Button(L("선택한 앱 업데이트…")) { confirm = true }
                        .buttonStyle(.borderedProminent).disabled(s.chosen.isEmpty || s.busy != nil)
                }
            }
            if let result = s.result { Text(result).font(.callout) }
            if let error = s.error { Text(error).font(.callout).foregroundStyle(.orange).textSelection(.enabled) }
            if let updates = s.updates {
                if updates.isEmpty { Text(L("모두 최신 버전입니다.")).foregroundStyle(.secondary) }
                ForEach(updates) { app in
                    HStack {
                        Toggle("", isOn: Binding(get: { s.selected.contains(app.name) },
                                                 set: { if $0 { s.selected.insert(app.name) } else { s.selected.remove(app.name) } }))
                            .labelsHidden().accessibilityLabel(app.name).disabled(app.pinned || s.busy != nil)
                        Text(app.name)
                        if app.pinned { Text(L("버전 고정됨")).font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        Text("\(app.installed) → \(app.latest)").monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.callout)
                }
            }
        }
        .confirmationDialog(L("앱 \(s.chosen.count)개를 업데이트할까요?"), isPresented: $confirm) {
            Button(L("업데이트")) { Task { await s.upgrade() } }
        } message: {
            Text(L("업데이트할 앱에서 작업 중인 내용을 저장하고 종료해 주세요. 관리자 암호가 필요한 앱은 실패할 수 있으며, 그때는 터미널에서 brew upgrade --cask로 업데이트해 주세요."))
        }
        Card(title: L("App Store에서 설치한 앱")) {
            Button(L("App Store 업데이트 열기")) {
                if let url = URL(string: "macappstore://showUpdatesPage") { NSWorkspace.shared.open(url) }
            }
        }
    }
}
