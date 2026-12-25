import AppKit
import Foundation

/// 백그라운드 항목: LaunchAgent / LaunchDaemon / 권한 헬퍼.
/// 앱을 지워도 남아서 로그인할 때마다 실행되거나 백그라운드에서 계속 도는 경우가 많다.
struct BackgroundItem: Identifiable, Hashable {
    enum Kind: String { case userAgent = "사용자 에이전트", agent = "전역 에이전트", daemon = "시스템 데몬", helper = "권한 헬퍼" }
    var id: URL { url }
    var url: URL
    var label: String
    var kind: Kind
    var program: String?
    var owner: String?          // 연결된 설치 앱 이름 (단독 소유)
    var sharedBy: [String] = [] // 같은 회사 앱 여러 개가 함께 쓰는 공용 항목
    var orphan: Bool            // 실행 파일 또는 소유 앱이 사라짐
    var selected: Bool
    var needsAdmin: Bool { kind != .userAgent }
    var status: String {
        if orphan { return L("삭제된 앱의 잔여 항목") }
        if !sharedBy.isEmpty { return sharedBy.count > 3
            ? L("공용 — \(sharedBy.prefix(3).joined(separator: ", ")) 외 \(sharedBy.count - 3)개 사용 중") : L("공용 — \(sharedBy.joined(separator: ", ")) 사용 중") }
        return owner.map { L("\($0) 사용 중") } ?? L("알 수 없는 앱")
    }
}

extension Cleaner {
    static let launchDirs: [(URL, BackgroundItem.Kind)] = [
        (lib("LaunchAgents"), .userAgent),
        (URL(fileURLWithPath: "/Library/LaunchAgents"), .agent),
        (URL(fileURLWithPath: "/Library/LaunchDaemons"), .daemon),
    ]
    static let helperDir = URL(fileURLWithPath: "/Library/PrivilegedHelperTools")

    static func isProtectedLabel(_ l: String) -> Bool {
        let x = l.lowercased()
        return x.hasPrefix("com.apple.") || x.hasPrefix("local.corewise") || x == "corewised"
    }

    /// 번들 ID의 회사 부분 (com.microsoft.Word → com.microsoft)
    static func vendor(_ id: String) -> String {
        id.lowercased().split(separator: ".").prefix(2).joined(separator: ".")
    }

    /// plist가 가리키는 실제 실행 파일. /usr/bin/open 처럼 래퍼면 인자 속 경로를 사용.
    static func programPaths(_ plist: [String: Any]) -> [String] {
        var paths: [String] = []
        if let p = plist["Program"] as? String { paths.append(p) }
        if let args = plist["ProgramArguments"] as? [String] { paths += args.filter { $0.hasPrefix("/") } }
        let real = paths.filter { !AppFiles.wrappers.contains($0) }
        return real.isEmpty ? Array(paths.prefix(1)) : real
    }

    /// 소유 앱 판별. 같은 회사 앱이 여러 개면 공용으로 보고 단독 소유자를 정하지 않는다.
    static func ownerApp(label: String, programs: [String], installed: [AppEntry]) -> (owner: AppEntry?, shared: [String]) {
        let l = label.lowercased()
        // 1) 실행 파일이 앱 번들 안에 있음
        for a in installed where programs.contains(where: { $0.hasPrefix(a.url.path + "/") }) { return (a, []) }
        // 2) 레이블이 번들 ID로 시작. 여러 앱이 맞으면 가장 구체적인 ID의 앱
        let named = installed.filter { l == $0.bundleID.lowercased() || l.hasPrefix($0.bundleID.lowercased() + ".") }
        if let a = named.max(by: { $0.bundleID.count < $1.bundleID.count }) { return (a, []) }
        // 3) 같은 회사 (us.zoom.ZoomDaemon ↔ us.zoom.xos)
        let v = vendor(l)
        guard v.split(separator: ".").count == 2, !AppFiles.sharedVendors.contains(v) else { return (nil, []) }
        let same = installed.filter { vendor($0.bundleID) == v }
        if same.count == 1 { return (same[0], []) }
        return (nil, same.map(\.name))
    }

    static func backgroundItems(installed: [AppEntry]) -> [BackgroundItem] {
        let fm = FileManager.default
        var out: [BackgroundItem] = []
        var referenced = Set<String>(), labels = Set<String>()
        for (dir, kind) in launchDirs {
            guard let list = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            for u in list where u.pathExtension == "plist" {
                let plist = (NSDictionary(contentsOf: u) as? [String: Any]) ?? [:]
                let label = plist["Label"] as? String ?? u.deletingPathExtension().lastPathComponent
                labels.insert(label)
                guard !isProtectedLabel(label) else { continue }
                let progs = programPaths(plist)
                progs.forEach { referenced.insert($0) }
                let (owner, shared) = ownerApp(label: label, programs: progs, installed: installed)
                let orphan = AppFiles.isAbandoned(program: plist["Program"] as? String, arguments: plist["ProgramArguments"] as? [String] ?? [])
                out.append(BackgroundItem(url: u, label: label, kind: kind, program: progs.first,
                                          owner: owner?.name, sharedBy: shared, orphan: orphan, selected: orphan))
            }
        }
        if let list = try? fm.contentsOfDirectory(at: helperDir, includingPropertiesForKeys: nil) {
            for u in list {
                let label = u.lastPathComponent
                guard !isProtectedLabel(label) else { continue }
                let (owner, shared) = ownerApp(label: label, programs: [u.path], installed: installed)
                // 어떤 데몬도 실행하지 않고, 소유 앱·공용 앱도 없는 헬퍼 = 잔여
                // (내용을 읽을 수 없는 데몬 plist는 이름으로 연결된 것으로 봄)
                let orphan = owner == nil && shared.isEmpty && !referenced.contains(u.path) && !labels.contains(label)
                out.append(BackgroundItem(url: u, label: label, kind: .helper, program: u.path,
                                          owner: owner?.name, sharedBy: shared, orphan: orphan, selected: orphan))
            }
        }
        return out.sorted { ($0.orphan ? 0 : 1, $0.label.lowercased()) < ($1.orphan ? 0 : 1, $1.label.lowercased()) }
    }

    /// 특정 앱에 딸린 백그라운드 항목 + 시스템 영역(/Library) 잔여 파일
    static func backgroundItems(for app: AppEntry, all: [BackgroundItem]) -> [BackgroundItem] {
        all.filter { $0.owner == app.name }.map { var b = $0; b.selected = true; return b }
    }

    static func systemLeftovers(for app: AppEntry, installed: [AppEntry]) -> [CleanItem] {
        guard !hasOtherCopy(app, installed: installed) else { return [] }
        let ids = installed.map(\.bundleID)
        var out: [CleanItem] = []
        for d in ["Application Support", "Caches", "Preferences"] {
            let dir = URL(fileURLWithPath: "/Library/\(d)")
            guard let list = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            for u in list {
                if AppFiles.belongs(u.lastPathComponent, to: app.bundleID, installed: ids) { out.append(CleanItem(url: u, size: FileSize.of(u), selected: true)) }
            }
        }
        return out
    }

    /// 백그라운드 항목 중지 후 휴지통으로 이동. 시스템 항목은 관리자 암호를 한 번 요청.
    static func removeBackground(_ items: [BackgroundItem]) async -> (moved: Int, failed: Int, error: String?) {
        guard !items.isEmpty else { return (0, 0, nil) }
        let uid = getuid()
        let trash = home.appendingPathComponent(".Trash").path
        var moved = 0, failed = 0
        // 사용자 에이전트: 권한 없이 처리
        for b in items where !b.needsAdmin {
            _ = run("/bin/launchctl", ["bootout", "gui/\(uid)", b.url.path])
            do { try FileManager.default.trashItem(at: b.url, resultingItemURL: nil); moved += 1 } catch { failed += 1 }
        }
        // 시스템 항목: launchctl bootout 후 사용자 휴지통으로 이동 (되돌리기 가능)
        let admin = items.filter(\.needsAdmin)
        guard !admin.isEmpty else { return (moved, failed, nil) }
        func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let stamp = Int(Date().timeIntervalSince1970)
        var cmds: [String] = []
        for b in admin {
            switch b.kind {
            case .daemon: cmds.append("launchctl bootout system \(q(b.url.path)) 2>/dev/null")
            case .agent: cmds.append("launchctl bootout gui/\(uid) \(q(b.url.path)) 2>/dev/null")
            case .helper: cmds.append("launchctl bootout system/\(q(b.label)) 2>/dev/null; pkill -f \(q(b.url.path)) 2>/dev/null")
            case .userAgent: break
            }
            let dest = "\(trash)/\(b.url.lastPathComponent)-\(stamp)"
            cmds.append("mv -f \(q(b.url.path)) \(q(dest)) && chown \(uid) \(q(dest))")
        }
        let script = cmds.joined(separator: "; ") + "; true"
        let apple = "do shell script \"\(script.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\" with administrator privileges with prompt \"\(DaemonInstaller.appleScriptEscape(L("Corewise가 백그라운드 잔여 항목을 제거하려고 합니다.")))\""
        let err: String? = await MainActor.run {
            var e: NSDictionary?
            NSAppleScript(source: apple)?.executeAndReturnError(&e)
            return e.map { ($0[NSAppleScript.errorMessage] as? String) ?? L("취소됨") }
        }
        for b in admin { if FileManager.default.fileExists(atPath: b.url.path) { failed += 1 } else { moved += 1 } }
        return (moved, failed, err)
    }

    @discardableResult
    static func run(_ path: String, _ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }
}
