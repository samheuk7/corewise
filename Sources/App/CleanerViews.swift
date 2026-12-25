import SwiftUI

@MainActor
final class CleanerState: ObservableObject {
    static let shared = CleanerState()
    @Published var categories: [CleanCategory] = []
    @Published var scanning = false
    @Published var expanded: Set<String> = []
    @Published var result: String?
    @Published var failures: [TrashFailure] = []
    @Published var cleaning = false
    @Published var trashFailed = false

    var selectedURLs: [URL] { categories.flatMap { $0.items.filter(\.selected).map(\.url) } }
    var selectedSize: Int64 { categories.reduce(0) { $0 + $1.selectedSize } }

    func scan() {
        scanning = true; result = nil; failures = []; trashFailed = false
        Task.detached(priority: .userInitiated) {
            let c = Cleaner.scanJunk()
            await MainActor.run { self.categories = c; self.scanning = false }
        }
    }

    func toggleAll(_ cat: String, _ on: Bool) {
        guard let i = categories.firstIndex(where: { $0.id == cat }) else { return }
        for j in categories[i].items.indices { categories[i].items[j].selected = on }
    }

    /// 제외 목록에 넣고 지금 보이는 결과에서도 바로 뺀다.
    func exclude(_ url: URL) {
        ExclusionStore.shared.add(url.path)
        let list = ExclusionStore.shared.list
        for i in categories.indices { categories[i].items.removeAll { list.blocksRemoval(of: $0.url.path) } }
        categories.removeAll { $0.items.isEmpty }
    }

    func clean() async {
        guard !cleaning else { return }
        cleaning = true
        defer { cleaning = false }
        let items = categories.flatMap { $0.items.filter(\.selected) }
        let r = await Cleaner.moveToTrash(items.map(\.url), askFinder: true)
        let failedURLs = Set(r.failed.map(\.url))
        let size = items.filter { !failedURLs.contains($0.url) }.reduce(0) { $0 + $1.size }
        scan()   // result와 failures를 지우므로 결과 문구보다 먼저 부른다
        result = L("\(r.moved)개 항목(약 \(Fmt.size(Double(size))))을 휴지통으로 옮겼습니다.")
            + (r.failed.isEmpty ? "" : L(" \(r.failed.count)개는 옮기지 못했습니다."))
            + (r.moved > 0 ? L(" 휴지통을 비워야 공간이 확보됩니다.") : "")
        failures = r.failed
    }

    func emptyTrash() async {
        guard !cleaning else { return }
        cleaning = true
        defer { cleaning = false }
        failures = []
        let r = await Cleaner.emptyTrash()
        switch r.failure {
        case nil: result = r.count == 0 ? L("휴지통이 이미 비어 있습니다.") : L("휴지통을 비웠습니다. (항목 \(r.count)개)")
        case .finderAutomation: result = L("휴지통을 비우지 못했습니다. 개인정보 보호 및 보안 > 자동화에서 Corewise 아래의 Finder를 켜 주세요.")
        case .cancelled: result = L("휴지통을 비우지 않았습니다.")
        case .other(let text): result = L("휴지통을 비우지 못했습니다. \(text)")
        default: result = L("휴지통을 비우지 못했습니다.")
        }
        trashFailed = r.failure != nil
    }
}

struct CleanerPage: View {
    @StateObject private var s = CleanerState.shared
    @State private var confirm = false
    @State private var confirmEmpty = false

    var body: some View {
        Card(title: L("불필요한 파일")) {
            Text(L("캐시·로그·개발 도구 임시 파일처럼 지워도 앱이 다시 만들어 쓰는 파일을 찾아 미리 선택합니다. 메일 첨부와 설치 파일은 다시 만들어지지 않을 수 있어 선택하지 않고 보여 주기만 합니다. 선택한 항목은 휴지통으로 이동하므로 되돌릴 수 있습니다."))
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Button(s.categories.isEmpty ? L("스캔") : L("다시 스캔")) { s.scan() }.disabled(s.scanning || s.cleaning)
                if s.scanning { ProgressView().controlSize(.small); Text(L("스캔 중…")).foregroundStyle(.secondary) }
                if s.cleaning { ProgressView().controlSize(.small); Text(L("정리하는 중…")).foregroundStyle(.secondary) }
                Spacer()
                Button(L("휴지통 비우기…")) { confirmEmpty = true }.disabled(s.scanning || s.cleaning)
                    .confirmationDialog(L("휴지통을 비울까요?"), isPresented: $confirmEmpty) {
                        Button(L("휴지통 비우기"), role: .destructive) { Task { await s.emptyTrash() } }
                    } message: { Text(L("휴지통에 있는 모든 항목이 영구히 삭제됩니다. Corewise가 옮기지 않은 항목도 함께 지워지며 되돌릴 수 없습니다.")) }
                if !s.categories.isEmpty {
                    Text(L("선택 \(Fmt.size(Double(s.selectedSize)))")).monospacedDigit()
                    Button(L("휴지통으로 이동")) { confirm = true }
                        .buttonStyle(.borderedProminent).disabled(s.selectedURLs.isEmpty || s.scanning || s.cleaning)
                }
            }
            if let r = s.result {
                let ok = s.failures.isEmpty && !s.trashFailed
                Label(r, systemImage: ok ? "checkmark.circle" : "exclamationmark.triangle")
                    .foregroundStyle(ok ? .green : .orange).font(.callout)
            }
        }
        // ForEach에 붙이면 분류마다 확인 창이 하나씩 생겨 서로 충돌하므로 카드 하나에만 붙인다.
        .confirmationDialog(L("선택한 \(s.selectedURLs.count)개 항목(\(Fmt.size(Double(s.selectedSize))))을 휴지통으로 옮길까요?"),
                            isPresented: $confirm) {
            Button(L("휴지통으로 이동"), role: .destructive) { Task { await s.clean() } }
        } message: { Text(L("실행 중인 앱은 캐시를 다시 만들 수 있습니다. 휴지통에서 되돌릴 수 있습니다.")) }
        if !s.failures.isEmpty { TrashFailureCard(failures: s.failures, hint: L("그런 다음 다시 스캔해 정리하세요.")) }
        ForEach($s.categories) { $cat in
            Card(title: "") {
                HStack {
                    Image(systemName: cat.icon).frame(width: 22)
                    VStack(alignment: .leading) {
                        Text(cat.title).font(.headline)
                        Text(cat.detail).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(Fmt.size(Double(cat.selectedSize)) + " / " + Fmt.size(Double(cat.size))).monospacedDigit().font(.callout)
                    Toggle("", isOn: Binding(get: { cat.items.allSatisfy(\.selected) }, set: { s.toggleAll(cat.id, $0) }))
                        .labelsHidden()
                    Button { if s.expanded.contains(cat.id) { s.expanded.remove(cat.id) } else { s.expanded.insert(cat.id) } } label: {
                        Image(systemName: s.expanded.contains(cat.id) ? "chevron.up" : "chevron.down")
                    }
                    .buttonStyle(.borderless)
                }
                if s.expanded.contains(cat.id) {
                    ForEach($cat.items) { $item in ItemRow(item: $item, exclude: { s.exclude(item.url) }) }
                }
            }
        }
        ScheduleCard()
        ExclusionCard()
    }
}

struct ItemRow: View {
    @Binding var item: CleanItem
    var exclude: (() -> Void)? = nil
    var body: some View {
        HStack {
            Toggle("", isOn: $item.selected).labelsHidden()
            Text(item.name).lineLimit(1).truncationMode(.middle)
            Button { NSWorkspace.shared.activateFileViewerSelecting([item.url]) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless).help(item.url.path)
                .accessibilityLabel(L("Finder에서 보기"))
            if let exclude {
                Button(action: exclude) { Image(systemName: "hand.raised") }
                    .buttonStyle(.borderless).help(L("앞으로 정리하지 않기 (제외 목록에 추가)"))
                    .accessibilityLabel(L("제외 목록에 추가"))
            }
            Spacer()
            Text(Fmt.size(Double(item.size))).monospacedDigit().foregroundStyle(.secondary)
        }
        .font(.callout)
    }
}

// MARK: - 앱 제거

@MainActor
final class UninstallerState: ObservableObject {
    static let shared = UninstallerState()
    @Published var apps: [Cleaner.AppEntry] = []
    @Published var selected: Cleaner.AppEntry?
    @Published var appSize: Int64 = 0
    @Published var leftovers: [CleanItem] = []
    @Published var orphans: [CleanItem] = []
    @Published var background: [BackgroundItem] = []
    @Published var appBackground: [BackgroundItem] = []
    @Published var loading = false
    @Published var search = ""
    @Published var result: String?
    @Published var failures: [TrashFailure] = []
    @Published var working = false

    func loadApps() {
        Task.detached {
            let a = Cleaner.installedApps()
            let b = Cleaner.backgroundItems(installed: a)
            await MainActor.run { self.apps = a; self.background = b }
        }
    }

    func select(_ a: Cleaner.AppEntry) {
        selected = a; leftovers = []; appBackground = []; appSize = 0; loading = true; result = nil; failures = []
        let all = background, installed = apps
        Task.detached {
            let l = Cleaner.leftovers(for: a, installed: installed) + Cleaner.systemLeftovers(for: a, installed: installed), size = FileSize.of(a.url)
            let bg = Cleaner.hasOtherCopy(a, installed: installed) ? [] : Cleaner.backgroundItems(for: a, all: all)
            await MainActor.run {
                guard self.selected == a else { return }
                self.leftovers = l; self.appBackground = bg; self.appSize = size; self.loading = false
            }
        }
    }

    func scanOrphans() {
        loading = true; result = nil
        let installed = apps
        Task.detached {
            let o = Cleaner.orphans(installed: installed)
            await MainActor.run { self.orphans = o; self.loading = false }
        }
    }

    func uninstall() async {
        guard let a = selected, !working else { return }
        working = true
        defer { working = false }
        failures = []
        let files = leftovers.filter(\.selected).map(\.url)
        let items = appBackground.filter(\.selected)
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: a.bundleID) { app.terminate() }
        // 종료될 때까지 최대 5초 기다린다. 저장하지 않은 문서를 묻느라 남아 있으면 앱도 데이터도 건드리지 않는다.
        for _ in 0..<25 {
            try? await Task.sleep(nanoseconds: 200_000_000)
            if NSRunningApplication.runningApplications(withBundleIdentifier: a.bundleID).isEmpty { break }
        }
        guard NSRunningApplication.runningApplications(withBundleIdentifier: a.bundleID).isEmpty else {
            result = L("\(a.name)이(가) 아직 실행 중이라 아무것도 옮기지 않았습니다. 앱에서 작업을 저장하고 종료한 뒤 다시 삭제해 주세요.")
            failures = [TrashFailure(url: a.url, error: NSError(domain: "Corewise", code: 1, userInfo: [NSLocalizedDescriptionKey: L("앱이 실행 중입니다.")]))]
            return
        }
        // 앱 본체를 옮기지 못하면 설정과 데이터도 그대로 둔다. (앱은 남고 데이터만 지워지는 일을 막음)
        let body = await Cleaner.moveToTrash([a.url], askFinder: true)
        guard body.failed.isEmpty else {
            result = L("\(a.name): 앱을 휴지통으로 옮기지 못해 관련 파일도 그대로 두었습니다.")
            failures = body.failed
            return
        }
        let bg = await Cleaner.removeBackground(items)
        let r = await Cleaner.moveToTrash(files, askFinder: true)
        result = L("\(a.name): 앱과 관련 항목 \(r.moved + bg.moved)개를 휴지통으로 옮겼습니다.")
            + (r.failed.isEmpty ? "" : L(" 관련 파일 \(r.failed.count)개는 옮기지 못했습니다."))
            + (bg.failed > 0 ? L(" 백그라운드 항목 \(bg.failed)개 실패") + (bg.error.map { "(\($0))" } ?? "") + "." : "")
        failures = r.failed
        selected = nil; leftovers = []; appBackground = []
        loadApps()
    }

    /// 권한을 허용한 뒤 남은 항목만 다시 옮긴다.
    func retryFailures() async {
        guard !working else { return }
        working = true
        defer { working = false }
        let r = await Cleaner.moveToTrash(failures.map(\.url), askFinder: true)
        result = L("남은 항목 \(r.moved)개를 휴지통으로 옮겼습니다.") + (r.failed.isEmpty ? "" : L(" \(r.failed.count)개는 옮기지 못했습니다."))
        failures = r.failed
    }

    func removeBackground() async {
        let r = await Cleaner.removeBackground(background.filter(\.selected))
        result = L("백그라운드 항목 \(r.moved)개를 중지하고 휴지통으로 옮겼습니다.")
            + (r.failed > 0 ? L(" \(r.failed)개 실패") + (r.error.map { "(\($0))" } ?? "") + "." : "")
        loadApps()
    }

    func removeOrphans() async {
        guard !working else { return }
        working = true
        defer { working = false }
        let urls = orphans.filter(\.selected).map(\.url)
        let r = await Cleaner.moveToTrash(urls, askFinder: true)
        scanOrphans()   // result를 지우므로 결과 문구보다 먼저 부른다
        result = L("잔여 파일 \(r.moved)개를 휴지통으로 옮겼습니다.") + (r.failed.isEmpty ? "" : L(" \(r.failed.count)개는 옮기지 못했습니다."))
        failures = r.failed
    }
}

struct UninstallerPage: View {
    @StateObject private var s = UninstallerState.shared
    @State private var confirmApp = false
    @State private var confirmOrphans = false
    @State private var confirmBackground = false

    var filtered: [Cleaner.AppEntry] {
        s.search.isEmpty ? s.apps : s.apps.filter { $0.name.localizedCaseInsensitiveContains(s.search) || $0.bundleID.contains(s.search) }
    }

    var body: some View {
        if let r = s.result {
            Label(r, systemImage: s.failures.isEmpty ? "checkmark.circle" : "exclamationmark.triangle")
                .foregroundStyle(s.failures.isEmpty ? .green : .orange)
        }
        if !s.failures.isEmpty {
            // 앱 본체를 옮기지 못했으면 선택이 남아 있으므로 삭제 버튼으로 처음부터 다시 한다.
            TrashFailureCard(failures: s.failures,
                             hint: L("앱은 이미 지웠고 관련 파일만 남았다면 아래 '삭제된 앱의 잔여 파일'에서 찾아 지울 수 있습니다."),
                             retry: s.selected == nil ? { Task { await s.retryFailures() } } : nil,
                             working: s.working)
        }
        HStack(alignment: .top, spacing: 14) {
            Card(title: L("설치된 앱 (\(s.apps.count))")) {
                TextField(L("검색"), text: $s.search).textFieldStyle(.roundedBorder)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(filtered) { a in
                            Button { s.select(a) } label: {
                                HStack {
                                    Image(nsImage: a.icon).resizable().frame(width: 20, height: 20)
                                    Text(a.name).lineLimit(1)
                                    Spacer()
                                }
                                .padding(4)
                                .background(RoundedRectangle(cornerRadius: 6).fill(s.selected == a ? Color.accentColor.opacity(0.2) : .clear))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(height: 360)
            }
            .frame(width: 280)

            Card(title: s.selected?.name ?? L("앱을 선택하세요")) {
                if let a = s.selected {
                    HStack {
                        Image(nsImage: a.icon).resizable().frame(width: 40, height: 40)
                        VStack(alignment: .leading) {
                            Text(a.bundleID).font(.caption.monospaced()).foregroundStyle(.secondary)
                            Text(a.url.path).font(.caption).foregroundStyle(.tertiary).lineLimit(1)
                        }
                    }
                    if s.loading { ProgressView().controlSize(.small) }
                    if Cleaner.hasOtherCopy(a, installed: s.apps) {
                        Label(L("같은 앱이 다른 위치에도 설치되어 있어, 함께 쓰는 설정과 데이터는 지우지 않습니다."), systemImage: "info.circle")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    Row(label: L("앱 크기"), value: Fmt.size(Double(s.appSize)))
                    Row(label: L("관련 파일"), value: L("\(s.leftovers.count)개 · \(Fmt.size(Double(s.leftovers.filter(\.selected).reduce(0) { $0 + $1.size })))"))
                    ForEach($s.leftovers) { $item in ItemRow(item: $item) }
                    if !s.appBackground.isEmpty {
                        Text(L("백그라운드 항목 (중지 후 제거)")).font(.caption.weight(.semibold)).padding(.top, 4)
                        ForEach($s.appBackground) { $b in BackgroundRow(item: $b) }
                    }
                    Button(L("앱과 관련 파일 삭제…")) { confirmApp = true }
                        .buttonStyle(.borderedProminent).tint(.red).disabled(s.loading || s.working)
                } else {
                    Text(L("앱을 선택하면 설정·캐시·컨테이너 등 함께 지울 관련 파일을 찾아 보여줍니다. Apple 기본 앱과 Corewise는 목록에서 제외됩니다."))
                        .foregroundStyle(.secondary)
                }
            }
        }
        Card(title: L("백그라운드 항목 (\(s.background.count))")) {
            Text(L("로그인 시 자동 실행되거나 백그라운드에서 도는 에이전트·데몬·권한 헬퍼입니다. 앱을 지워도 남는 경우가 많아, 실행 파일이나 소유 앱이 사라진 항목은 잔여로 표시하고 기본 선택합니다. 제거하면 즉시 중지하고 휴지통으로 옮깁니다(시스템 항목은 관리자 암호 필요)."))
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button(L("다시 찾기")) { s.loadApps() }
                Spacer()
                Text(L("잔여 \(s.background.filter(\.orphan).count)개")).foregroundStyle(.secondary).font(.callout)
                Button(L("선택 항목 중지·제거…")) { confirmBackground = true }.disabled(!s.background.contains(where: \.selected))
            }
            ForEach($s.background) { $b in BackgroundRow(item: $b) }
        }
        Card(title: L("삭제된 앱의 잔여 파일")) {
            Text(L("이미 지운 앱이 남긴 설정·캐시입니다. 이름만으로 판별하므로 기본 선택 해제 상태이며, 확인 후 선택하세요."))
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button(L("잔여 파일 찾기")) { s.scanOrphans() }.disabled(s.loading || s.apps.isEmpty)
                Spacer()
                if !s.orphans.isEmpty {
                    Button(L("선택 항목 휴지통으로…")) { confirmOrphans = true }.disabled(!s.orphans.contains(where: \.selected))
                }
            }
            ForEach($s.orphans) { $item in ItemRow(item: $item) }
        }
        .onAppear { if s.apps.isEmpty { s.loadApps() } }
        .sheet(isPresented: $confirmApp) {
            ReviewSheet(title: L("\(s.selected?.name ?? L("앱")) 삭제 확인"),
                        message: L("아래 항목을 확인한 뒤 삭제하세요. 앱이 실행 중이면 먼저 종료하고, 백그라운드 항목은 중지한 뒤 휴지통으로 옮깁니다. 관리자 소유 항목은 Finder가 관리자 암호를 물을 수 있습니다."),
                        rows: (s.selected.map { [ReviewRow(name: $0.name + ".app", detail: L("앱 본체 · ") + Fmt.size(Double(s.appSize)), path: $0.url.path)] } ?? [])
                            + s.leftovers.filter(\.selected).map { ReviewRow(name: $0.name, detail: L("관련 파일 · ") + Fmt.size(Double($0.size)), path: $0.url.path) }
                            + s.appBackground.filter(\.selected).map { ReviewRow(name: $0.label, detail: T($0.kind.rawValue) + ($0.needsAdmin ? L(" · 관리자 암호 필요") : ""), path: $0.url.path) },
                        action: L("삭제")) { Task { await s.uninstall() } }
        }
        .sheet(isPresented: $confirmBackground) {
            ReviewSheet(title: L("백그라운드 항목 제거 확인"),
                        message: L("선택한 항목을 중지하고 휴지통으로 옮깁니다. 해당 앱의 자동 업데이트·동기화 같은 기능이 멈출 수 있습니다."),
                        rows: s.background.filter(\.selected).map { ReviewRow(name: $0.label, detail: "\(T($0.kind.rawValue)) · \($0.status)", path: $0.url.path, warn: !$0.orphan) },
                        action: L("중지 후 제거")) { Task { await s.removeBackground() } }
        }
        .sheet(isPresented: $confirmOrphans) {
            ReviewSheet(title: L("잔여 파일 삭제 확인"),
                        message: L("이름으로만 판별한 항목입니다. 사용 중인 앱의 파일이 아닌지 확인하세요."),
                        rows: s.orphans.filter(\.selected).map { ReviewRow(name: $0.name, detail: Fmt.size(Double($0.size)), path: $0.url.path) },
                        action: L("휴지통으로 이동")) { Task { await s.removeOrphans() } }
        }
    }
}

/// 옮기지 못한 항목과 이유, 권한 설정으로 가는 버튼
struct TrashFailureCard: View {
    var failures: [TrashFailure]
    var hint: String
    var retry: (() -> Void)? = nil
    var working = false

    var body: some View {
        Card(title: L("옮기지 못한 항목 (\(failures.count))")) {
            ForEach(failures) { f in
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(f.url.path).lineLimit(1).truncationMode(.middle)
                        Text(f.message).font(.caption).foregroundStyle(.orange)
                    }
                    Spacer()
                    Button { NSWorkspace.shared.activateFileViewerSelecting([f.url]) } label: { Image(systemName: "magnifyingglass") }
                        .buttonStyle(.borderless).help(L("Finder에서 보기"))
                        .accessibilityLabel(L("Finder에서 보기"))
                }
                .font(.callout)
            }
            if failures.contains(where: \.needsPrivacyPermission) {
                Text(L("시스템 설정 > 개인정보 보호 및 보안에서 위에 적힌 권한을 Corewise에 허용하고 Corewise를 다시 열어 주세요. ") + hint)
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                if failures.contains(where: \.needsPrivacyPermission) {
                    Button(L("개인정보 보호 설정 열기")) {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
                if let retry { Button(L("남은 항목 다시 시도"), action: retry).disabled(working) }
            }
        }
    }
}

struct BackgroundRow: View {
    @Binding var item: BackgroundItem
    var body: some View {
        HStack {
            Toggle("", isOn: $item.selected).labelsHidden()
            Image(systemName: item.orphan ? "exclamationmark.triangle.fill" : "gearshape.2")
                .foregroundStyle(item.orphan ? .orange : .secondary).frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.label).lineLimit(1).truncationMode(.middle)
                Text("\(T(item.kind.rawValue)) · \(item.status)").font(.caption).foregroundStyle(item.orphan ? .orange : .secondary)
            }
            Button { NSWorkspace.shared.activateFileViewerSelecting([item.url]) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless).help(item.program ?? item.url.path)
                .accessibilityLabel(L("Finder에서 보기"))
            Spacer()
            if item.needsAdmin { Image(systemName: "lock.fill").foregroundStyle(.tertiary).help(L("관리자 암호 필요")) }
        }
        .font(.callout)
    }
}

struct ReviewRow: Identifiable {
    var id: String { path }
    var name: String
    var detail: String
    var path: String
    var warn = false
}

/// 삭제 전 확인: 지울 항목을 모두 보여주고, 확인 체크 후에만 실행
struct ReviewSheet: View {
    var title: String
    var message: String
    var rows: [ReviewRow]
    var action: String
    var perform: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var checked = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title3.weight(.semibold))
            Text(message).font(.callout).foregroundStyle(.secondary)
            Text(L("\(rows.count)개 항목")).font(.caption.weight(.semibold))
            List(rows) { r in
                HStack {
                    Image(systemName: r.warn ? "exclamationmark.triangle.fill" : "trash").foregroundStyle(r.warn ? .orange : .secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(r.name).lineLimit(1).truncationMode(.middle)
                        Text(r.detail).font(.caption).foregroundStyle(r.warn ? .orange : .secondary)
                        Text(r.path).font(.caption2).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    Button { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: r.path)]) } label: { Image(systemName: "magnifyingglass") }
                        .buttonStyle(.borderless)
                        .help(L("Finder에서 보기"))
                        .accessibilityLabel(L("Finder에서 보기"))
                }
            }
            .frame(minHeight: 220)
            if rows.contains(where: \.warn) {
                Label(L("주황색 항목은 설치된 앱이 사용 중일 수 있습니다."), systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
            }
            Toggle(L("목록을 확인했고, 휴지통으로 옮기는 데 동의합니다"), isOn: $checked)
            HStack {
                Spacer()
                Button(L("취소")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(action) { dismiss(); perform() }
                    .buttonStyle(.borderedProminent).tint(.red).disabled(!checked || rows.isEmpty)
            }
        }
        .padding(18)
        .frame(width: 520, height: 460)
    }
}
