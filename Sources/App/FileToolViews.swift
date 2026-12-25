import AppKit
import SwiftUI

/// 화면을 막지 않게 뒤에서 스캔하고, 호출한 Task를 취소하면 스캔도 멈춘다.
func runInBackground<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
    let task = Task.detached(priority: .userInitiated) { try work() }
    return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
}

@MainActor
private func chooseFolder(_ start: String) -> String? {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.directoryURL = URL(fileURLWithPath: start)
    panel.prompt = L("선택")
    return panel.runModal() == .OK ? panel.url?.path : nil
}

private let homePath = FileManager.default.homeDirectoryForCurrentUser.path

/// 시스템·앱이 관리하는 위치와 제외 목록은 건너뛴다.
private func skipRule() -> @Sendable (String) -> Bool {
    let exclusions = ExclusionStore.load(), home = homePath
    return { CleanupScope.isProtected($0, home: home) || exclusions.skips($0) }
}

private func reveal(_ path: String) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }

private func skippedText(_ skipped: FileWalk.Skipped) -> String? {
    var parts: [String] = []
    if skipped.unreadable > 0 { parts.append(L("읽을 수 없는 항목 \(skipped.unreadable)개")) }
    if skipped.cloudOnly > 0 { parts.append(L("이 Mac에 내려받지 않은 항목 \(skipped.cloudOnly)개")) }
    return parts.isEmpty ? nil : L("\(parts.joined(separator: ", "))는 뺐습니다.")
}

private let cloudWarning = L("iCloud Drive 같은 동기화 폴더에서 옮기면 다른 기기에서도 사라집니다.")

private struct RevealButton: View {
    var path: String
    var body: some View {
        Button { reveal(path) } label: { Image(systemName: "magnifyingglass") }
            .buttonStyle(.borderless).help(path).accessibilityLabel(L("Finder에서 보기"))
    }
}

private struct ResultLabel: View {
    var text: String?
    var failures: [TrashFailure]
    var body: some View {
        if let text {
            Label(text, systemImage: failures.isEmpty ? "checkmark.circle" : "exclamationmark.triangle")
                .foregroundStyle(failures.isEmpty ? .green : .orange).font(.callout)
        }
        if !failures.isEmpty { TrashFailureCard(failures: failures, hint: L("그런 다음 다시 시도하세요.")) }
    }
}

/// 폴더를 고르고 스캔을 시작하거나 멈추는 줄
private struct FolderBar: View {
    var folder: String
    var scanning: Bool
    var status: String
    var working: Bool
    var choose: (String) -> Void
    var scan: () -> Void
    var stop: () -> Void

    var body: some View {
        HStack {
            Image(systemName: "folder")
            Text(folder).lineLimit(1).truncationMode(.middle)
            Button(L("폴더 선택…")) { if let new = chooseFolder(folder) { choose(new) } }.disabled(scanning || working)
            Spacer()
            if scanning {
                ProgressView().controlSize(.small)
                Text(status).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                Button(L("중지"), action: stop)
            } else {
                Button(L("찾기"), action: scan).buttonStyle(.borderedProminent).disabled(working)
            }
        }
    }
}

// MARK: - 저장 공간 분석

@MainActor
final class SpaceState: ObservableObject {
    static let shared = SpaceState()
    @Published private(set) var folder = FileManager.default.homeDirectoryForCurrentUser.path
    @Published private(set) var usage: FolderUsage?
    @Published private(set) var scanning = false
    @Published private(set) var count = 0
    @Published private(set) var error: String?
    @Published private(set) var working = false
    @Published private(set) var result: String?
    @Published private(set) var failures: [TrashFailure] = []
    @Published var selected: Set<String> = []
    private var visited: [FolderUsage] = []
    private var task: Task<Void, Never>?

    var canGoBack: Bool { !visited.isEmpty && !scanning && !working }
    var selectedFiles: [FolderUsage.LargeFile] { usage?.largeFiles.filter { selected.contains($0.path) } ?? [] }

    func choose(_ path: String) { visited = []; folder = path; scan() }

    func open(_ path: String) {
        if let usage { visited.append(usage) }
        folder = path
        scan()
    }

    func back() {
        guard let last = visited.popLast() else { return }
        folder = last.root; usage = last; selected = []; result = nil; failures = []; error = nil
    }

    func scan() {
        task?.cancel()
        scanning = true; usage = nil; selected = []; count = 0; error = nil; result = nil; failures = []
        let path = folder
        task = Task {
            do {
                let found = try await runInBackground {
                    try FolderUsage.scan(path) { n in Task { @MainActor in SpaceState.shared.count = n } }
                }
                guard !Task.isCancelled else { return }
                usage = found
            } catch {
                guard !Task.isCancelled else { return }
                self.error = L("폴더를 읽지 못했습니다: \(error.localizedDescription)")
            }
            scanning = false
        }
    }

    func stop() { task?.cancel(); scanning = false }

    /// 시스템·앱이 관리하는 위치에 있거나 제외한 파일은 보여 주기만 한다.
    func canRemove(_ path: String) -> Bool {
        !CleanupScope.isProtected(path, home: homePath) && !ExclusionStore.shared.list.blocksRemoval(of: path)
    }

    func removeSelected() async {
        guard !working else { return }
        working = true
        defer { working = false }
        // 스캔한 뒤에 바뀐 파일은 쓰고 있을 수 있으므로 옮기지 않는다.
        let files = selectedFiles.filter { canRemove($0.path) }
        let same = files.filter { FileStamp(path: $0.path) == $0.stamp }
        let r = await Cleaner.moveToTrash(same.map { URL(fileURLWithPath: $0.path) })
        visited = []   // 상위 폴더의 용량도 달라졌으므로 다시 세게 한다
        scan()         // result와 failures를 지우므로 결과 문구보다 먼저 부른다
        result = L("큰 파일 \(r.moved)개를 휴지통으로 옮겼습니다.")
            + (files.count > same.count ? L(" \(files.count - same.count)개는 스캔한 뒤 바뀌어 그대로 두었습니다.") : "")
            + (r.failed.isEmpty ? "" : L(" \(r.failed.count)개는 옮기지 못했습니다."))
            + (r.moved > 0 ? L(" 휴지통을 비워야 공간이 확보됩니다.") : "")
        failures = r.failed
    }
}

struct SpacePage: View {
    @StateObject private var s = SpaceState.shared
    @State private var confirm = false

    var body: some View {
        Card(title: L("폴더별 용량")) {
            Text(L("폴더마다 디스크에서 차지하는 크기를 큰 순서로 보여 줍니다. 폴더 이름을 누르면 안쪽을 볼 수 있습니다. 스캔하는 동안 macOS가 폴더 접근 권한을 물을 수 있고, 허용하지 않은 폴더는 빼고 셉니다."))
                .font(.callout).foregroundStyle(.secondary)
            FolderBar(folder: s.folder, scanning: s.scanning, status: L("파일 \(s.count)개 확인"), working: s.working,
                      choose: s.choose, scan: s.scan, stop: s.stop)
            Button { s.back() } label: { Label(L("이전 폴더"), systemImage: "chevron.left") }.disabled(!s.canGoBack)
            if let error = s.error { Text(error).foregroundStyle(.orange).font(.callout) }
            ResultLabel(text: s.result, failures: s.failures)
            if let usage = s.usage {
                Row(label: L("합계"), value: Fmt.size(Double(usage.total)))
                ForEach(usage.entries.prefix(100)) { entry in EntryRow(entry: entry, total: usage.total) { s.open(entry.path) } }
                if usage.entries.count > 100 {
                    Text(L("큰 항목 100개만 표시합니다. (전체 \(usage.entries.count)개)")).font(.caption).foregroundStyle(.secondary)
                }
                if let text = skippedText(usage.skipped) { Text(text).font(.caption).foregroundStyle(.secondary) }
            }
        }
        if let usage = s.usage, !usage.largeFiles.isEmpty {
            Card(title: L("100MB가 넘는 파일 (\(usage.largeFiles.count))")) {
                Text(L("앱과 시스템이 관리하는 위치의 파일은 선택할 수 없습니다. \(cloudWarning)")).font(.caption).foregroundStyle(.secondary)
                HStack {
                    Spacer()
                    Text(L("선택 \(Fmt.size(Double(s.selectedFiles.reduce(0) { $0 + $1.stamp.allocated })))")).monospacedDigit()
                    Button(L("선택 항목 휴지통으로…")) { confirm = true }.disabled(s.selectedFiles.isEmpty || s.working)
                }
                ForEach(usage.largeFiles) { file in
                    HStack {
                        SelectionToggle(id: file.path, selected: $s.selected).disabled(!s.canRemove(file.path))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(file.name).lineLimit(1).truncationMode(.middle)
                            Text(file.path).font(.caption2).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
                        }
                        RevealButton(path: file.path)
                        Spacer()
                        Text(file.stamp.modified.formatted(date: .numeric, time: .omitted)).foregroundStyle(.secondary)
                        Text(Fmt.size(Double(file.stamp.allocated))).monospacedDigit()
                    }
                    .font(.callout)
                }
            }
            .sheet(isPresented: $confirm) {
                ReviewSheet(title: L("큰 파일 옮기기 확인"), message: L("직접 만든 파일일 수 있으니 하나씩 확인하세요. \(cloudWarning)"),
                            rows: s.selectedFiles.map { ReviewRow(name: $0.name, detail: Fmt.size(Double($0.stamp.allocated)), path: $0.path) },
                            action: L("휴지통으로 이동")) { Task { await s.removeSelected() } }
            }
        }
    }
}

private struct EntryRow: View {
    var entry: FolderUsage.Entry
    var total: Int64
    var open: () -> Void

    var body: some View {
        HStack {
            Image(systemName: entry.canOpen ? "folder" : "doc").foregroundStyle(.secondary).frame(width: 18)
            if entry.canOpen {
                Button(entry.name, action: open).buttonStyle(.link).lineLimit(1)
            } else {
                Text(entry.name).lineLimit(1).truncationMode(.middle)
            }
            RevealButton(path: entry.path)
            Spacer()
            Bar(value: total > 0 ? Double(entry.size) / Double(total) : 0).frame(width: 120)
            Text(Fmt.size(Double(entry.size))).monospacedDigit().frame(width: 90, alignment: .trailing)
        }
        .font(.callout)
    }
}

private struct SelectionToggle: View {
    var id: String
    @Binding var selected: Set<String>
    var body: some View {
        Toggle("", isOn: Binding(get: { selected.contains(id) },
                                 set: { if $0 { selected.insert(id) } else { selected.remove(id) } }))
            .labelsHidden()
            .accessibilityLabel((id as NSString).lastPathComponent)
    }
}

// MARK: - 중복 파일

@MainActor
final class DuplicatesState: ObservableObject {
    static let shared = DuplicatesState()
    static let maxShown = 200
    @Published private(set) var folder = FileManager.default.homeDirectoryForCurrentUser.path + "/Downloads"
    @Published var minimumKB = 1000
    @Published private(set) var groups: [DuplicateGroup]?
    @Published private(set) var skipped = FileWalk.Skipped()
    @Published private(set) var scanning = false
    @Published private(set) var status = ""
    @Published private(set) var error: String?
    @Published private(set) var working = false
    @Published private(set) var result: String?
    @Published private(set) var failures: [TrashFailure] = []
    @Published var selected: Set<String> = []
    private var task: Task<Void, Never>?

    /// 화면에 보이는 묶음. 보이지 않는 파일은 선택되지도 않는다.
    var shown: ArraySlice<DuplicateGroup> { (groups ?? []).prefix(Self.maxShown) }
    var selectedFiles: [DuplicateGroup.File] { shown.flatMap { $0.files.filter { selected.contains($0.path) } } }

    func choose(_ path: String) {
        guard CleanupScope.canScan(path, home: homePath) else {
            error = L("시스템과 앱이 관리하는 폴더에서는 찾을 수 없습니다. 다른 폴더를 골라 주세요.")
            return
        }
        folder = path
        scan()
    }

    func scan() {
        task?.cancel()
        scanning = true; groups = nil; selected = []; status = L("목록을 만드는 중"); error = nil; result = nil; failures = []
        let path = folder, minimum = Int64(minimumKB) * 1000, skip = skipRule()
        task = Task {
            do {
                let report = try await runInBackground {
                    try Duplicates.scan(path, minSize: minimum, skip: skip) { progress in
                        Task { @MainActor in DuplicatesState.shared.show(progress) }
                    }
                }
                guard !Task.isCancelled else { return }
                groups = report.groups
                skipped = report.skipped
            } catch {
                guard !Task.isCancelled else { return }
                self.error = L("찾지 못했습니다: \(error.localizedDescription)")
            }
            scanning = false
        }
    }

    func stop() { task?.cancel(); scanning = false }

    private func show(_ progress: Duplicates.Progress) {
        switch progress {
        case .listing(let n): status = L("파일 \(n)개 확인")
        case .comparing(let n, let total): status = L("내용 비교 \(n)/\(total)")
        }
    }

    /// 묶음에서 마지막으로 남은 파일은 선택할 수 없다.
    func canSelect(_ file: DuplicateGroup.File, in group: DuplicateGroup) -> Bool {
        selected.contains(file.path) || group.files.contains { $0.path != file.path && !selected.contains($0.path) }
    }

    func selectAllButOldest() { selected = Set(shown.flatMap { $0.files.dropFirst().map(\.path) }) }

    func removeSelected() async {
        guard !working else { return }
        working = true
        defer { working = false }
        result = nil; failures = []
        var moved = Set<String>(), failed: [TrashFailure] = [], kept = 0
        let chosen = selected
        for group in shown where group.files.contains(where: { chosen.contains($0.path) }) {
            // 묶음마다 옮기기 직전에 내용을 다시 읽어 확인한다.
            let check = await Task.detached(priority: .userInitiated) { Duplicates.check(group, selected: chosen) }.value
            kept += check.changed.count
            if check.noKeeper { kept += group.files.filter { chosen.contains($0.path) }.count }
            let r = await Cleaner.moveToTrash(check.removable.map { URL(fileURLWithPath: $0) })
            let left = Set(r.failed.map { $0.url.path })
            moved.formUnion(check.removable.filter { !left.contains($0) })
            failed += r.failed
        }
        groups = groups?.compactMap { group in
            var group = group
            group.files.removeAll { moved.contains($0.path) }
            return group.files.count > 1 ? group : nil
        }
        selected = []
        result = L("중복 파일 \(moved.count)개를 휴지통으로 옮겼습니다.")
            + (kept > 0 ? L(" \(kept)개는 스캔한 뒤 바뀌어 그대로 두었습니다. 다시 찾아 주세요.") : "")
            + (failed.isEmpty ? "" : L(" \(failed.count)개는 옮기지 못했습니다."))
            + (moved.isEmpty ? "" : L(" 휴지통을 비워야 공간이 확보됩니다."))
        failures = failed
    }
}

struct DuplicatesPage: View {
    @StateObject private var s = DuplicatesState.shared
    @State private var confirm = false

    var body: some View {
        Card(title: L("중복 파일")) {
            Text(L("이름이 달라도 내용이 완전히 같은 파일을 찾습니다. 묶음마다 적어도 하나는 남깁니다. 숨김 파일과 앱·사진 보관함 안의 파일은 찾지 않습니다."))
                .font(.callout).foregroundStyle(.secondary)
            FolderBar(folder: s.folder, scanning: s.scanning, status: s.status, working: s.working,
                      choose: s.choose, scan: s.scan, stop: s.stop)
            Picker(L("찾을 파일 크기"), selection: $s.minimumKB) {
                Text(L("모두")).tag(0); Text(L("1MB 이상")).tag(1000); Text(L("10MB 이상")).tag(10_000); Text(L("100MB 이상")).tag(100_000)
            }
            .frame(maxWidth: 260).disabled(s.scanning)
            if let error = s.error { Text(error).foregroundStyle(.orange).font(.callout) }
            ResultLabel(text: s.result, failures: s.failures)
            if let groups = s.groups {
                if groups.isEmpty {
                    Text(L("중복 파일이 없습니다.")).foregroundStyle(.secondary)
                } else {
                    Row(label: L("\(groups.count)묶음 · 하나씩만 남기면"), value: L("최대 ") + Fmt.size(Double(groups.reduce(0) { $0 + $1.extraSize })))
                    HStack {
                        Button(L("가장 오래된 파일만 남기고 선택")) { s.selectAllButOldest() }
                        Button(L("선택 해제")) { s.selected = [] }.disabled(s.selected.isEmpty)
                        Spacer()
                        Text(L("선택 \(Fmt.size(Double(s.selectedFiles.reduce(0) { $0 + $1.stamp.size })))")).monospacedDigit()
                        Button(L("선택 항목 휴지통으로…")) { confirm = true }.disabled(s.selectedFiles.isEmpty)
                    }
                    .disabled(s.working)
                    Text(L("Finder에서 복제한 파일은 저장 공간을 함께 쓰고 있어, 실제로 늘어나는 공간은 표시보다 적을 수 있습니다. \(cloudWarning)"))
                        .font(.caption).foregroundStyle(.secondary)
                    if groups.count > DuplicatesState.maxShown {
                        Text(L("용량이 큰 \(DuplicatesState.maxShown)묶음만 표시합니다.")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let text = skippedText(s.skipped) { Text(text).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .sheet(isPresented: $confirm) {
            ReviewSheet(title: L("중복 파일 옮기기 확인"), message: L("내용이 같은 파일이 묶음마다 하나 이상 남습니다. 옮기기 직전에 내용을 다시 확인합니다. \(cloudWarning)"),
                        rows: s.selectedFiles.map { ReviewRow(name: $0.name, detail: Fmt.size(Double($0.stamp.size)), path: $0.path) },
                        action: L("휴지통으로 이동")) { Task { await s.removeSelected() } }
        }
        LazyVStack(spacing: 14) {
            ForEach(s.shown) { group in
                Card(title: L("\(Fmt.size(Double(group.size))) × \(group.files.count)개")) {
                    ForEach(group.files) { file in
                        HStack {
                            SelectionToggle(id: file.path, selected: $s.selected).disabled(!s.canSelect(file, in: group) || s.working)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(file.name).lineLimit(1).truncationMode(.middle)
                                Text(file.folder).font(.caption2).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
                            }
                            RevealButton(path: file.path)
                            Spacer()
                            Text(file.stamp.modified.formatted(date: .numeric, time: .shortened)).foregroundStyle(.secondary)
                        }
                        .font(.callout)
                    }
                }
            }
        }
    }
}

// MARK: - 비슷한 사진

@MainActor
final class PhotosState: ObservableObject {
    static let shared = PhotosState()
    @Published private(set) var folder = FileManager.default.homeDirectoryForCurrentUser.path + "/Pictures"
    @Published private(set) var groups: [SimilarPhotos]?
    @Published private(set) var note: String?
    @Published private(set) var scanning = false
    @Published private(set) var status = ""
    @Published private(set) var error: String?
    @Published private(set) var working = false
    @Published private(set) var result: String?
    @Published private(set) var failures: [TrashFailure] = []
    @Published var selected: Set<String> = []
    private var task: Task<Void, Never>?

    var selectedPhotos: [SimilarPhotos.Photo] { (groups ?? []).flatMap { $0.photos.filter { selected.contains($0.path) } } }

    func choose(_ path: String) {
        guard CleanupScope.canScan(path, home: homePath) else {
            error = L("시스템과 앱이 관리하는 폴더에서는 찾을 수 없습니다. 다른 폴더를 골라 주세요.")
            return
        }
        folder = path
        scan()
    }

    func scan() {
        task?.cancel()
        scanning = true; groups = nil; note = nil; selected = []; status = L("목록을 만드는 중"); error = nil; result = nil; failures = []
        let path = folder, skip = skipRule()
        task = Task {
            do {
                let report = try await runInBackground {
                    try PhotoScanner.scan(path, skip: skip) { n, total in
                        Task { @MainActor in PhotosState.shared.status = L("사진 비교 \(n)/\(total)") }
                    }
                }
                guard !Task.isCancelled else { return }
                groups = report.groups
                note = [L("사진 \(report.photoCount)장을 확인했습니다."),
                        report.reachedLimit ? L("한 번에 \(PhotoScanner.maxPhotos)장까지만 비교합니다. 더 작은 폴더를 골라 나누어 찾아 주세요.") : nil,
                        skippedText(report.skipped)].compactMap { $0 }.joined(separator: " ")
            } catch {
                guard !Task.isCancelled else { return }
                self.error = L("찾지 못했습니다: \(error.localizedDescription)")
            }
            scanning = false
        }
    }

    func stop() { task?.cancel(); scanning = false }

    func canSelect(_ photo: SimilarPhotos.Photo, in group: SimilarPhotos) -> Bool {
        selected.contains(photo.path) || group.photos.contains { $0.path != photo.path && !selected.contains($0.path) }
    }

    func removeSelected() async {
        guard !working else { return }
        working = true
        defer { working = false }
        let photos = selectedPhotos
        // 남길 사진이 그 사이 사라진 묶음은 그대로 둔다.
        let kept = Set((groups ?? []).filter { group in
            group.photos.contains { !selected.contains($0.path) && FileStamp(path: $0.path) == $0.stamp }
        }.flatMap { $0.photos.map(\.path) })
        let same = photos.filter { kept.contains($0.path) && FileStamp(path: $0.path) == $0.stamp }
        let r = await Cleaner.moveToTrash(same.map { URL(fileURLWithPath: $0.path) })
        let left = Set(r.failed.map { $0.url.path })
        let moved = Set(same.map(\.path)).subtracting(left)
        groups = groups?.compactMap { group in
            var group = group
            group.photos.removeAll { moved.contains($0.path) }
            return group.photos.count > 1 ? group : nil
        }
        selected = []
        result = L("사진 \(moved.count)장을 휴지통으로 옮겼습니다.")
            + (photos.count > same.count ? L(" \(photos.count - same.count)장은 그 사이 바뀌어 그대로 두었습니다.") : "")
            + (r.failed.isEmpty ? "" : L(" \(r.failed.count)장은 옮기지 못했습니다."))
        failures = r.failed
    }
}

struct PhotosPage: View {
    @StateObject private var s = PhotosState.shared
    @State private var confirm = false

    var body: some View {
        Card(title: L("비슷한 사진")) {
            Text(L("크기나 화질만 다르거나 연달아 찍은 사진처럼 비슷해 보이는 사진을 묶어 줍니다. 추정이므로 직접 비교한 뒤 고르세요. 사진 앱의 보관함 안은 찾지 않습니다."))
                .font(.callout).foregroundStyle(.secondary)
            FolderBar(folder: s.folder, scanning: s.scanning, status: s.status, working: s.working,
                      choose: s.choose, scan: s.scan, stop: s.stop)
            if let error = s.error { Text(error).foregroundStyle(.orange).font(.callout) }
            ResultLabel(text: s.result, failures: s.failures)
            if let note = s.note { Text(note).font(.caption).foregroundStyle(.secondary) }
            if let groups = s.groups {
                if groups.isEmpty {
                    Text(L("비슷한 사진이 없습니다.")).foregroundStyle(.secondary)
                } else {
                    HStack {
                        Text(L("\(groups.count)묶음 · 해상도가 높은 사진이 앞에 있습니다.")).foregroundStyle(.secondary)
                        Spacer()
                        Text(L("선택 \(s.selectedPhotos.count)장")).monospacedDigit()
                        Button(L("선택 항목 휴지통으로…")) { confirm = true }.disabled(s.selectedPhotos.isEmpty || s.working)
                    }
                    Text(cloudWarning).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .sheet(isPresented: $confirm) {
            ReviewSheet(title: L("사진 옮기기 확인"), message: L("비슷하지만 같은 사진은 아닐 수 있습니다. \(cloudWarning)"),
                        rows: s.selectedPhotos.map { ReviewRow(name: $0.name, detail: "\($0.width)×\($0.height) · \(Fmt.size(Double($0.stamp.size)))", path: $0.path) },
                        action: L("휴지통으로 이동")) { Task { await s.removeSelected() } }
        }
        LazyVStack(spacing: 14) {
            ForEach(s.groups ?? []) { group in
                Card(title: L("비슷한 사진 \(group.photos.count)장")) {
                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(group.photos) { photo in
                                VStack(alignment: .leading, spacing: 4) {
                                    PhotoThumbnail(path: photo.path)
                                    HStack {
                                        SelectionToggle(id: photo.path, selected: $s.selected)
                                            .disabled(!s.canSelect(photo, in: group) || s.working)
                                        Text(photo.name).lineLimit(1).truncationMode(.middle)
                                        RevealButton(path: photo.path)
                                    }
                                    Text("\(photo.width)×\(photo.height) · \(Fmt.size(Double(photo.stamp.size)))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                .frame(width: 180)
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct PhotoThumbnail: View {
    var path: String
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8).fill(.quaternary)
            if let image {
                Image(decorative: image, scale: 2).resizable().scaledToFit()
            }
        }
        .frame(width: 180, height: 135)
        .task(id: path) {
            let path = path
            image = await Task.detached(priority: .utility) { PhotoScanner.thumbnail(path, maxPixel: 360) }.value
        }
    }
}
