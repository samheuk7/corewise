import AppKit
import Foundation

/// 정리 대상 항목. 삭제는 항상 휴지통으로 이동(복구 가능).
struct CleanItem: Identifiable, Hashable {
    var id: URL { url }
    var url: URL
    var size: Int64
    var selected: Bool
    /// 폴더 이름만으로는 무엇인지 알기 어려울 때 대신 보여 줄 이름
    var label: String? = nil
    var name: String { label ?? url.lastPathComponent }
}

struct CleanCategory: Identifiable {
    var id: String
    var title: String
    var detail: String
    var icon: String
    var items: [CleanItem]
    var size: Int64 { items.reduce(0) { $0 + $1.size } }
    var selectedSize: Int64 { items.filter(\.selected).reduce(0) { $0 + $1.size } }
}

enum FileSize {
    static func of(_ url: URL) -> Int64 {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .isDirectoryKey, .isSymbolicLinkKey]
        guard let v = try? url.resourceValues(forKeys: Set(keys)) else { return 0 }
        if v.isSymbolicLink == true { return 0 }
        if v.isDirectory != true { return Int64(v.totalFileAllocatedSize ?? 0) }
        var total: Int64 = 0
        let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.totalFileAllocatedSizeKey],
                                               options: [], errorHandler: { _, _ in true })
        while let f = e?.nextObject() as? URL {
            total += Int64((try? f.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0)
        }
        return total
    }
}

enum Cleaner {
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static func lib(_ p: String) -> URL { home.appendingPathComponent("Library/\(p)") }

    /// 지우면 안 되거나 지워도 의미 없는 캐시
    static let protectedNames: Set<String> = [
        "com.apple.HomeKit", "CloudKit", "com.apple.containermanagerd", "com.apple.ap.adprivacyd",
        "FamilyCircle", "com.apple.akd", "local.corewise.app",
    ]

    static func children(_ dir: URL, minSize: Int64 = 0, selected: Bool = true, filter: (URL) -> Bool = { _ in true }) -> [CleanItem] {
        let fm = FileManager.default
        guard let list = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: []) else { return [] }
        let exclusions = ExclusionStore.load()
        return list.filter { !protectedNames.contains($0.lastPathComponent) && !exclusions.blocksRemoval(of: $0.path) && filter($0) }
            .map { CleanItem(url: $0, size: FileSize.of($0), selected: selected) }
            .filter { $0.size > minSize }
            .sorted { $0.size > $1.size }
    }

    /// 홈 폴더의 개발 도구 캐시. 쓰는 중인 도구의 캐시는 보여 주기만 하고 선택하지 않는다.
    static func devCaches() -> [CleanItem] {
        let exclusions = ExclusionStore.load()
        return DevCache.all.compactMap { cache in
            let url = home.appendingPathComponent(cache.path)
            guard FileManager.default.fileExists(atPath: url.path), !exclusions.blocksRemoval(of: url.path) else { return nil }
            let size = FileSize.of(url)
            guard size > 0 else { return nil }
            let busy = cache.busy.map { run("/usr/bin/pgrep", $0) == 0 } ?? false
            return CleanItem(url: url, size: size, selected: cache.selected && !busy,
                             label: T(cache.name) + (busy ? L(" · 지금 사용 중") : ""))
        }
        .sorted { $0.size > $1.size }
    }

    /// 불필요한 파일 스캔 (사용자 영역만, 시스템 파일은 건드리지 않음)
    /// only: 예약 정리처럼 일부 분류만 필요할 때. 나머지는 읽지 않아 폴더 접근 권한도 묻지 않는다.
    static func scanJunk(only: Set<String>? = nil) -> [CleanCategory] {
        func want(_ id: String) -> Bool { only?.contains(id) ?? true }
        let old = Date().addingTimeInterval(-30 * 86400)
        func isOld(_ u: URL) -> Bool {
            ((try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()) < old
        }
        var cats: [CleanCategory] = [
            CleanCategory(id: "caches", title: L("사용자 캐시"), detail: L("앱이 다시 만들어 쓰는 임시 데이터"), icon: "internaldrive",
                          items: children(lib("Caches"), minSize: 1 << 20)),
            CleanCategory(id: "logs", title: L("로그 파일"), detail: L("앱·시스템 진단 기록"), icon: "doc.text",
                          items: children(lib("Logs"))),
            CleanCategory(id: "saved", title: L("저장된 앱 상태"), detail: L("창 복원용 데이터"), icon: "macwindow",
                          items: want("saved") ? children(lib("Saved Application State")) : []),
            CleanCategory(id: "xcode", title: L("개발 도구 캐시"), detail: L("Xcode DerivedData · 시뮬레이터 캐시 · npm·pip·uv·Gradle·Cargo 등 패키지 캐시"), icon: "hammer",
                          items: children(lib("Developer/Xcode/DerivedData"))
                            + children(lib("Developer/Xcode/iOS DeviceSupport"), selected: false)
                            + children(lib("Developer/CoreSimulator/Caches"))
                            + devCaches()),
            CleanCategory(id: "mail", title: L("메일 첨부 다운로드"), detail: L("Mail에서 연 첨부 파일 사본. 직접 고친 파일이 있을 수 있음 (기본 해제)"), icon: "paperclip",
                          items: want("mail") ? children(lib("Containers/com.apple.mail/Data/Library/Mail Downloads"), selected: false) : []),
            CleanCategory(id: "installers", title: L("오래된 설치 파일"), detail: L("다운로드 폴더의 30일 지난 .dmg/.pkg/.zip (기본 해제)"), icon: "shippingbox",
                          items: !want("installers") ? [] : children(home.appendingPathComponent("Downloads"), selected: false) {
                              ["dmg", "pkg", "zip", "xip"].contains($0.pathExtension.lowercased()) && isOld($0)
                          }),
        ]
        cats.removeAll { $0.items.isEmpty }
        return cats
    }

    // MARK: 앱 제거

    struct AppEntry: Identifiable, Hashable {
        var id: URL { url }
        var url: URL
        var name: String
        var bundleID: String
        var size: Int64
        var icon: NSImage { NSWorkspace.shared.icon(forFile: url.path) }
    }

    static func installedApps() -> [AppEntry] {
        let dirs = [URL(fileURLWithPath: "/Applications"), home.appendingPathComponent("Applications")]
        var out: [AppEntry] = []
        for d in dirs {
            for u in appBundles(in: d, depth: 2) {
                guard let b = Bundle(url: u), let id = b.bundleIdentifier, !id.hasPrefix("com.apple."),
                      id != Bundle.main.bundleIdentifier else { continue }
                let name = (b.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (b.object(forInfoDictionaryKey: "CFBundleName") as? String) ?? u.deletingPathExtension().lastPathComponent
                out.append(AppEntry(url: u, name: name, bundleID: id, size: 0))
            }
        }
        return out.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// 폴더 바로 아래와 하위 폴더(Adobe, Microsoft 등 제품 폴더)에 든 앱
    private static func appBundles(in dir: URL, depth: Int) -> [URL] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey]
        guard let list = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys,
                                                                      options: [.skipsHiddenFiles]) else { return [] }
        return list.flatMap { u -> [URL] in
            if u.pathExtension == "app" { return [u] }
            guard depth > 0, let v = try? u.resourceValues(forKeys: Set(keys)),
                  v.isDirectory == true, v.isSymbolicLink != true, v.isPackage != true else { return [] }
            return appBundles(in: u, depth: depth - 1)
        }
    }

    /// 같은 앱이 다른 위치에도 설치되어 있는지. 그러면 관련 파일을 함께 쓰므로 지울 대상으로 보여 주지 않는다.
    static func hasOtherCopy(_ app: AppEntry, installed: [AppEntry]) -> Bool {
        AppFiles.hasOtherCopy(id: app.bundleID, path: app.url.path, installed: installed.map { ($0.bundleID, $0.url.path) })
    }

    static let leftoverDirs = [
        "Application Support", "Caches", "Preferences", "Containers", "Group Containers", "Saved Application State",
        "HTTPStorages", "WebKit", "Logs", "LaunchAgents", "Application Scripts", "Cookies",
    ]

    /// 특정 앱이 남긴 파일 (번들 ID 또는 앱 이름이 정확히 일치하는 항목만). 설치된 다른 앱의 파일은 뺀다.
    static func leftovers(for app: AppEntry, installed: [AppEntry]) -> [CleanItem] {
        guard !hasOtherCopy(app, installed: installed) else { return [] }
        let ids = installed.map(\.bundleID)
        let names = Set([app.name.lowercased(), app.url.deletingPathExtension().lastPathComponent.lowercased()])
        var out: [CleanItem] = []
        for d in leftoverDirs {
            let dir = lib(d)
            guard let list = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            for u in list {
                let n = u.lastPathComponent.lowercased()
                let base = (n as NSString).deletingPathExtension
                let match = AppFiles.belongs(n, to: app.bundleID, installed: ids) || names.contains(base)
                if match { out.append(CleanItem(url: u, size: FileSize.of(u), selected: true)) }
            }
        }
        return out.sorted { $0.size > $1.size }
    }

    /// 이미 삭제된 앱이 남긴 파일 (설치된 앱과 연결되지 않는 번들 ID 폴더). 오탐 가능성 때문에 기본 해제.
    static func orphans(installed: [AppEntry]) -> [CleanItem] {
        let ids = Set(installed.map { $0.bundleID.lowercased() })
        var out: [CleanItem] = []
        for d in ["Application Support", "Caches", "Containers", "Preferences", "Saved Application State", "HTTPStorages", "WebKit"] {
            guard let list = try? FileManager.default.contentsOfDirectory(at: lib(d), includingPropertiesForKeys: nil) else { continue }
            for u in list {
                var n = u.lastPathComponent
                for ext in [".plist", ".savedState", ".binarycookies"] where n.hasSuffix(ext) { n = String(n.dropLast(ext.count)) }
                let lower = n.lowercased()
                guard lower.split(separator: ".").count >= 3, !lower.hasPrefix("com.apple."), !protectedNames.contains(n),
                      !lower.hasPrefix("group."), !lower.contains("globalpreferences") else { continue }
                if ids.contains(where: { lower == $0 || lower.hasPrefix($0 + ".") || $0.hasPrefix(lower + ".") }) { continue }
                if NSWorkspace.shared.urlForApplication(withBundleIdentifier: n) != nil { continue }
                out.append(CleanItem(url: u, size: FileSize.of(u), selected: false))
            }
        }
        return out.sorted { $0.size > $1.size }
    }

    /// 휴지통에 항목이 있을 때만 비우고, 비운 항목 수를 돌려준다.
    private static let emptyTrashScript = """
    with timeout of 3600 seconds
        tell application "Finder"
            set n to count of items of trash
            if n > 0 then empty trash
            return n
        end tell
    end timeout
    """

    /// Finder에 휴지통 비우기를 맡긴다. 되돌릴 수 없으므로 먼저 물어본 뒤에만 부른다.
    static func emptyTrash() async -> (count: Int, failure: TrashFailure.Reason?) {
        let r = await CommandRunner.run("/usr/bin/osascript", ["-e", emptyTrashScript], timeout: 3600)
        guard r.ok else { return (0, finderFailure(r.err)) }
        return (Int(r.out.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0, nil)
    }

    /// 휴지통으로 이동. 바로 옮기지 못한 항목은 NSWorkspace로 한 번 더 시도하고, 그래도 남으면 이유를 함께 돌려준다.
    /// askFinder: 관리자 소유라서 남은 항목을 Finder에 맡긴다. 관리자 암호는 Finder가 직접 묻는다.
    static func moveToTrash(_ urls: [URL], askFinder: Bool = false) async -> (moved: Int, failed: [TrashFailure]) {
        guard !urls.isEmpty else { return (0, []) }
        var errors: [(url: URL, error: Error)] = []
        for u in urls {
            do { try FileManager.default.trashItem(at: u, resultingItemURL: nil) }
            catch { errors.append((u, error)) }
        }
        if !errors.isEmpty {
            let retry = errors.map { $0.url }
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                NSWorkspace.shared.recycle(retry) { _, _ in c.resume() }
            }
        }
        // 성공 여부는 원래 자리에 파일이 남아 있는지로 판단한다.
        var failed = errors.filter { stillExists($0.url) }.map { TrashFailure(url: $0.url, error: $0.error) }
        let owned = failed.filter { $0.reason == .otherOwner }.map(\.url)
        if askFinder, !owned.isEmpty {
            let reason = await trashWithFinder(owned)
            failed = failed.filter { stillExists($0.url) }.map { f in
                guard let reason, owned.contains(f.url) else { return f }
                var g = f; g.reason = reason; return g
            }
        }
        return (urls.count - failed.count, failed)
    }

    /// 경로는 스크립트 문자열에 끼워 넣지 않고 인자로 넘긴다.
    private static let finderTrashScript = """
    on run argv
        set theItems to {}
        repeat with p in argv
            set end of theItems to (POSIX file (contents of p)) as alias
        end repeat
        with timeout of 600 seconds
            tell application "Finder" to delete theItems
        end timeout
    end run
    """

    /// Finder에 휴지통 이동을 요청한다. 실패 이유를 알 수 있으면 돌려준다.
    private static func trashWithFinder(_ urls: [URL]) async -> TrashFailure.Reason? {
        await Task.detached { () -> TrashFailure.Reason? in
            let p = Process()
            let err = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", finderTrashScript] + urls.map(\.path)
            p.standardOutput = FileHandle.nullDevice
            p.standardError = err
            do { try p.run() } catch { return .other(error.localizedDescription) }
            let data = err.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return p.terminationStatus == 0 ? nil : finderFailure(String(decoding: data, as: UTF8.self))
        }.value
    }

    /// osascript는 오류 번호를 메시지 끝의 괄호 안에 적는다.
    static func finderFailure(_ message: String) -> TrashFailure.Reason {
        if message.contains("(-1743)") { return .finderAutomation }
        if message.contains("(-128)") { return .cancelled }
        return .other(L("Finder가 옮기지 못했습니다. ") + message.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// 끊어진 심볼릭 링크도 남아 있는 것으로 본다.
    private static func stillExists(_ url: URL) -> Bool {
        var st = stat()
        return lstat(url.path, &st) == 0 || errno != ENOENT
    }
}

/// 휴지통으로 옮기지 못한 항목과 그 이유.
struct TrashFailure: Identifiable {
    enum Reason: Equatable {
        case appManagement      // 다른 앱의 번들: 앱 관리 권한
        case fullDiskAccess     // 다른 앱의 데이터: 전체 디스크 접근 권한
        case otherOwner         // root 등 다른 사용자 소유
        case finderAutomation   // Finder 제어(자동화) 권한이 꺼져 있음
        case cancelled          // 관리자 암호 창에서 취소
        case other(String)
    }
    var id: URL { url }
    var url: URL
    var reason: Reason

    init(url: URL, error: Error) {
        self.url = url
        var st = stat()
        if !Self.isPermissionError(error as NSError) {
            reason = .other(error.localizedDescription)
        } else if lstat(url.path, &st) == 0, st.st_uid != getuid() {
            reason = .otherOwner
        } else {
            reason = url.pathExtension == "app" ? .appManagement : .fullDiskAccess
        }
    }

    var message: String {
        switch reason {
        case .appManagement: return L("macOS가 막았습니다. 앱 관리 권한이 필요합니다.")
        case .fullDiskAccess: return L("macOS가 막았습니다. 전체 디스크 접근 권한이 필요합니다.")
        case .otherOwner: return L("관리자 소유 항목입니다. Finder에서 직접 휴지통으로 옮겨 주세요.")
        case .finderAutomation: return L("관리자 소유 항목입니다. 개인정보 보호 및 보안 > 자동화에서 Corewise 아래의 Finder를 켜 주세요.")
        case .cancelled: return L("관리자 암호 입력을 취소해 그대로 두었습니다.")
        case .other(let text): return text
        }
    }

    var needsPrivacyPermission: Bool { reason == .appManagement || reason == .fullDiskAccess }

    private static func isPermissionError(_ error: NSError) -> Bool {
        if error.domain == NSCocoaErrorDomain,
           [NSFileWriteNoPermissionError, NSFileReadNoPermissionError].contains(error.code) { return true }
        if error.domain == NSPOSIXErrorDomain, [Int(EPERM), Int(EACCES)].contains(error.code) { return true }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError { return isPermissionError(underlying) }
        return false
    }
}
