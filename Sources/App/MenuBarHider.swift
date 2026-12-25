import AppKit
import Carbon.HIToolbox

/// 메뉴바 아이콘 관리 (Ice 앱의 기능 구성을 참고해 새로 작성).
///
/// 메뉴바 배치 (오른쪽 → 왼쪽):
///   [Corewise] [|  토글] [보이는 항목…] … 구분선 A … [숨김 구역] … 구분선 B … [항상 숨김 구역]
/// 실제로는 토글 바로 왼쪽에 구분선 A, 그 왼쪽에 구분선 B를 둔다.
/// 구분선의 길이를 아주 길게 만들면 그 왼쪽 항목들이 화면 밖으로 밀려나 보이지 않는다.
/// - 숨김: A를 길게 → A 왼쪽(숨김 + 항상 숨김) 모두 감춤
/// - 펼침: A는 보통, B를 길게 → 숨김 구역만 보이고 항상 숨김은 감춤
/// - 모두 펼침(⌥ 클릭): A·B 모두 보통
@MainActor
final class MenuBarHider: NSObject, ObservableObject {
    static let shared = MenuBarHider()

    enum State { case hidden, shown, showAll }
    enum Rehide: String, CaseIterable, Identifiable {
        case smart, timed, focus, never
        var id: String { rawValue }
        var title: String {
            switch self {
            case .smart: return L("메뉴바에서 마우스가 벗어나면")
            case .timed: return L("일정 시간 뒤")
            case .focus: return L("다른 앱으로 전환하면")
            case .never: return L("자동으로 숨기지 않음")
            }
        }
    }

    /// 마우스를 올린 뒤 펼치기까지, 메뉴바에서 벗어난 뒤 숨기기까지 기다리는 시간(초)
    static let hoverDelay: TimeInterval = 0.08
    static let leaveDelay: TimeInterval = 0.35

    private var toggle: NSStatusItem?
    private var sepHidden: NSStatusItem?
    private var sepAlways: NSStatusItem?
    @Published private(set) var state: State = .shown
    var collapsed: Bool { state == .hidden }

    // MARK: 설정
    private static let d = UserDefaults.standard
    @Published var enabled = d.bool(forKey: "hider.enabled") {
        didSet { Self.d.set(enabled, forKey: "hider.enabled"); enabled ? install() : uninstall() }
    }
    @Published var alwaysHiddenEnabled = d.object(forKey: "hider.always") as? Bool ?? true {
        didSet { Self.d.set(alwaysHiddenEnabled, forKey: "hider.always"); if enabled { reinstall() } }
    }
    /// 펼칠 때 항상 숨김 구역까지 함께 보여 줌 (끄면 ⌥클릭할 때만 보임)
    @Published var revealAlwaysOnExpand = d.object(forKey: "hider.revealAlways") as? Bool ?? true {
        didSet { Self.d.set(revealAlwaysOnExpand, forKey: "hider.revealAlways"); if toggle != nil, state != .hidden { apply(.shown, "setting") } }
    }
    @Published var showOnHover = d.object(forKey: "hider.hoverReveal") as? Bool ?? true {
        didSet { Self.d.set(showOnHover, forKey: "hider.hoverReveal") }
    }
    @Published var showOnClick = d.object(forKey: "hider.clickReveal") as? Bool ?? true {
        didSet { Self.d.set(showOnClick, forKey: "hider.clickReveal") }
    }
    @Published var showOnScroll = d.object(forKey: "hider.scrollReveal") as? Bool ?? true {
        didSet { Self.d.set(showOnScroll, forKey: "hider.scrollReveal") }
    }
    @Published var hotkeyEnabled = d.object(forKey: "hider.hotkey") as? Bool ?? true {
        didSet { Self.d.set(hotkeyEnabled, forKey: "hider.hotkey"); registerHotkey() }
    }
    @Published var rehide = Rehide(rawValue: d.string(forKey: "hider.rehide") ?? "") ?? .smart {
        didSet { Self.d.set(rehide.rawValue, forKey: "hider.rehide") }
    }
    @Published var autoCollapse: Double = d.object(forKey: "hider.autoCollapse") as? Double ?? 10 {
        didSet { Self.d.set(autoCollapse, forKey: "hider.autoCollapse") }
    }

    // MARK: 내부 상태
    private var pollTimer: Timer?
    private var rehideTimer: Timer?
    private var monitors: [Any] = []
    private var appObserver: NSObjectProtocol?
    private var hotkeyRef: EventHotKeyRef?
    private var hotkeyHandler: EventHandlerRef?
    private var outsideSince: Date?
    private var hoverArmed = true          // 호버로 펼친 뒤 한 번 벗어나야 다시 호버 동작
    private var reorderTried = false
    private var hoverSince: Date?
    private var revealedByHover = false
    private var scrollAccum: CGFloat = 0
    private var scrollAt = Date.distantPast

    func start() { if enabled { install() } }

    // MARK: 설치 / 제거

    static let toggleKey = "NSStatusItem Preferred Position CorewiseHiderToggle"
    static let sepHiddenKey = "NSStatusItem Preferred Position CorewiseHiderSeparator"
    static let sepAlwaysKey = "NSStatusItem Preferred Position CorewiseHiderAlways"

    /// 새로 만든 상태 항목은 메뉴바 맨 왼쪽(앱 메뉴 뒤)에 생겨 가려지므로,
    /// Corewise 항목 바로 왼쪽부터 토글 → 구분선 A → 구분선 B 순서로 위치를 지정한다.
    /// (위치 값 = 화면 오른쪽 끝에서의 거리, 클수록 왼쪽)
    /// 점선(항상 숨김 구분선)은 메뉴바 아이콘들의 맨 왼쪽 → 처음엔 항상 숨김 구역이 비어 있음
    static let farLeft: Double = 5000

    private static func fixSavedOrder(force: Bool) {
        if !d.bool(forKey: "hider.alwaysFarLeft") {
            d.set(farLeft, forKey: sepAlwaysKey)
            d.set(true, forKey: "hider.alwaysFarLeft")
        }
        let t = d.object(forKey: toggleKey) as? Double
        let a = d.object(forKey: sepHiddenKey) as? Double
        let b = d.object(forKey: sepAlwaysKey) as? Double
        if !force, let t, let a, t < a, b.map({ a < $0 }) ?? true { return }
        let base = d.object(forKey: "NSStatusItem Preferred Position Item-0") as? Double ?? 200
        d.set(base + 1, forKey: toggleKey)
        d.set(base + 2, forKey: sepHiddenKey)
        d.set(farLeft, forKey: sepAlwaysKey)
    }

    private func makeItem(_ name: String) -> NSStatusItem {
        let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        i.autosaveName = name
        return i
    }

    private func install() {
        guard toggle == nil else { return }
        Self.fixSavedOrder(force: false)
        let t = makeItem("CorewiseHiderToggle")
        t.button?.target = self
        t.button?.action = #selector(toggleClicked)
        t.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        t.button?.toolTip = L("클릭: 숨긴 아이콘 펼치기/숨기기 · ⌥클릭: 항상 숨김까지 모두 보기")
        toggle = t
        sepHidden = makeItem("CorewiseHiderSeparator")
        sepHidden?.button?.toolTip = L("⌘+드래그로 이 선 왼쪽에 둔 아이콘이 숨겨집니다")
        sepHidden?.button?.setAccessibilityLabel(L("숨김 구분선"))
        if alwaysHiddenEnabled {
            sepAlways = makeItem("CorewiseHiderAlways")
            sepAlways?.button?.toolTip = L("이 선 왼쪽 아이콘은 ⌥클릭할 때만 보입니다")
            sepAlways?.button?.setAccessibilityLabel(L("항상 숨김 구분선"))
        }
        startWatching()
        registerHotkey()
        apply(.hidden, "install")
    }

    private func uninstall() {
        stopWatching()
        unregisterHotkey()
        apply(.showAll, "uninstall")
        [toggle, sepHidden, sepAlways].compactMap { $0 }.forEach(NSStatusBar.system.removeStatusItem)
        toggle = nil; sepHidden = nil; sepAlways = nil
    }

    private func reinstall() { uninstall(); install() }

    // MARK: 상태 전환

    private var orderIsValid: Bool {
        guard let tw = toggle?.button?.window, let aw = sepHidden?.button?.window else { return true }
        // 막 만들어져 아직 메뉴바에 배치되지 않은 상태(모두 같은 위치)는 판단하지 않음
        if tw.frame.minX == aw.frame.minX { return true }
        var ok = tw.frame.minX > aw.frame.minX
        if let bw = sepAlways?.button?.window { ok = ok && aw.frame.minX > bw.frame.minX }
        return ok
    }

    /// 진단 로그: ~/Library/Logs/Corewise/hider.log
    /// 펼칠 때마다 파일을 쓰면 전환이 느려지므로 켰을 때만 남김:
    ///   defaults write local.corewise.app hider.log -bool true
    static func log(_ msg: @autoclosure () -> String) {
        guard d.bool(forKey: "hider.log") else { return }
        let msg = msg()
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Corewise")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("hider.log")
        let m = NSEvent.mouseLocation
        let line = "\(ISO8601DateFormatter().string(from: Date())) mouse=(\(Int(m.x)),\(Int(m.y))) \(msg)\n"
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
        else { try? Data(line.utf8).write(to: url) }
    }

    func apply(_ requested: State, _ why: String = "") {
        // 펼치기는 설정에 따라 항상 숨김까지 모두 보여 줌
        let s: State = requested == .shown && revealAlwaysOnExpand && sepAlways != nil ? .showAll : requested
        if s != .hidden { revealedByHover = (why == "hover") } else { revealedByHover = false }
        let fr = { (i: NSStatusItem?) in i?.button?.window.map { "\(Int($0.frame.minX))..\(Int($0.frame.maxX))" } ?? "-" }
        MenuBarHider.log("apply \(s) from \(state) why=\(why) toggle=\(fr(toggle)) sepA=\(fr(sepHidden)) sepB=\(fr(sepAlways)) valid=\(orderIsValid)")
        if s != .showAll, toggle != nil, !orderIsValid {
            // ⌘+드래그 등으로 순서가 뒤집히면 한 번 재배치. 그래도 안 되면 토글이 사라지지 않도록 펼친 채 둠.
            if !reorderTried {
                MenuBarHider.log("order invalid → reinstall")
                reorderTried = true
                Self.fixSavedOrder(force: true)
                reinstall()
                return
            }
            setLengths(.showAll)
            return
        }
        setLengths(s)
        rehideTimer?.invalidate()
        if s != .hidden, rehide == .timed, autoCollapse > 0, toggle != nil {
            rehideTimer = Timer.scheduledTimer(withTimeInterval: autoCollapse, repeats: false) { _ in
                Task { @MainActor in MenuBarHider.shared.apply(.hidden, "timer") }
            }
        }
    }

    private func setLengths(_ s: State) {
        state = s
        let far: CGFloat = 10_000
        sepHidden?.length = s == .hidden ? far : NSStatusItem.variableLength
        sepAlways?.length = s == .shown ? far : NSStatusItem.variableLength
        // 펼친 상태에서만 구분선을 보여 ⌘+드래그로 정리할 수 있게 함
        sepHidden?.button?.image = s == .hidden ? nil : Self.lineImage(alpha: 0.55)
        sepAlways?.button?.image = s == .showAll ? Self.lineImage(alpha: 0.35, dashed: true) : nil
        toggle?.button?.image = Self.barImage(state: s)
    }

    @objc private func toggleClicked() {
        let e = NSApp.currentEvent
        hoverArmed = false
        if e?.modifierFlags.contains(.option) == true || e?.type == .rightMouseUp {
            apply(state == .showAll ? .hidden : .showAll, "toggle-option")
        } else {
            apply(state == .hidden ? .shown : .hidden, "toggle-click")
        }
    }

    func toggleFromHotkey() { hoverArmed = false; apply(state == .hidden ? .shown : .hidden, "hotkey") }

    // MARK: 마우스 감시 (손쉬운 사용 권한 불필요)

    private func startWatching() {
        pollTimer?.invalidate(); pollTimer = nil
        // 마우스가 움직이면 바로 판단 (전역 마우스 이동 감시는 손쉬운 사용 권한이 필요 없음).
        // 마우스를 멈춘 채 머무르거나 벗어난 시간을 재야 할 때만 짧은 타이머를 켠다 (updatePolling).
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved], handler: { _ in
            Task { @MainActor in MenuBarHider.shared.tick() }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved], handler: { e in
            Task { @MainActor in MenuBarHider.shared.tick() }
            return e
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown], handler: { _ in
            Task { @MainActor in MenuBarHider.shared.globalClick() }
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.scrollWheel], handler: { e in
            let dy = e.scrollingDeltaY
            Task { @MainActor in MenuBarHider.shared.globalScroll(dy) }
        }) { monitors.append(m) }
        appObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in
                let h = MenuBarHider.shared
                if h.rehide == .focus, h.state != .hidden, !h.menuOpen() { h.apply(.hidden, "focus") }
            }
        }
    }

    private func stopWatching() {
        pollTimer?.invalidate(); pollTimer = nil
        rehideTimer?.invalidate(); rehideTimer = nil
        monitors.forEach(NSEvent.removeMonitor); monitors = []
        if let o = appObserver { NSWorkspace.shared.notificationCenter.removeObserver(o); appObserver = nil }
    }

    private struct Geometry { var screen: NSScreen; var barMinY: CGFloat; var toggle: NSRect; var hiddenEdge: CGFloat }

    /// 현재 메뉴바 영역과, 보이는 상태 항목들의 왼쪽 끝(= 구분선 A의 오른쪽 끝)
    private func geometry() -> Geometry? {
        guard let tw = toggle?.button?.window, let screen = tw.screen ?? NSScreen.main else { return nil }
        let barHeight = max(NSStatusBar.system.thickness, screen.frame.maxY - screen.visibleFrame.maxY)
        let edge = sepHidden?.button?.window?.frame.maxX ?? tw.frame.minX
        return Geometry(screen: screen, barMinY: screen.frame.maxY - barHeight - 1, toggle: tw.frame, hiddenEdge: edge)
    }

    private func inMenuBar(_ p: NSPoint, _ g: Geometry) -> Bool { g.screen.frame.contains(p) && p.y >= g.barMinY }

    /// 호버 영역: | 토글 위, 또는 보이는 상태 아이콘 바로 왼쪽의 빈 공간(최대 120pt)
    private func inHoverZone(_ p: NSPoint, _ g: Geometry) -> Bool {
        guard inMenuBar(p, g) else { return false }
        if p.x >= g.toggle.minX - 4 && p.x <= g.toggle.maxX + 4 { return true }
        return p.x <= g.hiddenEdge && p.x >= g.hiddenEdge - 120
    }

    /// 호버 대기·벗어남 대기 중일 때만 0.05초 타이머를 돌리고, 아니면 끈다 (평소 CPU 깨우기 방지).
    private func updatePolling() {
        let pending = hoverSince != nil || outsideSince != nil
        if pending, pollTimer == nil {
            pollTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
                Task { @MainActor in MenuBarHider.shared.tick() }
            }
        } else if !pending, let t = pollTimer {
            t.invalidate(); pollTimer = nil
        }
    }

    private func tick() {
        defer { updatePolling() }
        guard let g = geometry() else { return }
        let p = NSEvent.mouseLocation
        let inBar = inMenuBar(p, g)
        if state == .hidden {
            if showOnHover, hoverArmed, inHoverZone(p, g) {
                if hoverSince == nil { hoverSince = Date() }
                if let t = hoverSince, Date().timeIntervalSince(t) >= Self.hoverDelay { hoverSince = nil; apply(.shown, "hover") }
            } else { hoverSince = nil }
            if !inBar { hoverArmed = true }
            outsideSince = nil
            return
        }
        hoverSince = nil   // 다른 방법으로 펼쳐졌으면 호버 대기는 끝 (타이머가 남지 않게)
        // 클릭·단축키·스크롤로 펼쳤으면 다시 누를 때까지 유지 (설정한 시간/앱 전환 규칙은 별도 적용)
        guard rehide == .smart, revealedByHover else { outsideSince = nil; return }
        let nearBar = g.screen.frame.contains(p) && p.y >= g.barMinY - 8
        if nearBar { outsideSince = nil; return }
        if outsideSince == nil { outsideSince = Date() }
        // 다른 앱 메뉴가 열려 있는지는 숨기기 직전에만 확인 (창 목록 조회는 비쌈)
        if let t = outsideSince, Date().timeIntervalSince(t) > Self.leaveDelay {
            if menuOpen() { outsideSince = Date(); return }
            outsideSince = nil
            hoverArmed = true
            apply(.hidden, "smart-left-bar")
        }
    }

    /// 메뉴바의 빈 공간(보이는 아이콘 왼쪽) 클릭 → 펼치기/숨기기
    private func globalClick() {
        guard showOnClick, let g = geometry() else { return }
        let p = NSEvent.mouseLocation
        guard state == .hidden, inMenuBar(p, g), p.x <= g.hiddenEdge, p.x >= g.hiddenEdge - 120 else { return }
        hoverArmed = false
        apply(.shown, "empty-click")
    }

    /// 메뉴바 위에서 스크롤: 위로 = 펼치기, 아래로 = 숨기기
    private func globalScroll(_ dy: CGFloat) {
        guard showOnScroll, let g = geometry(), inMenuBar(NSEvent.mouseLocation, g) else { scrollAccum = 0; return }
        if Date().timeIntervalSince(scrollAt) > 0.4 { scrollAccum = 0 }
        scrollAt = Date()
        scrollAccum += dy
        guard abs(scrollAccum) >= 12 else { return }
        let up = scrollAccum > 0
        scrollAccum = 0
        hoverArmed = false
        if up, state == .hidden { apply(.shown, "scroll-up") }
        else if !up, state != .hidden { apply(.hidden, "scroll-down") }
    }

    /// 다른 앱의 메뉴/팝업이 열려 있으면 숨기지 않음 (숨긴 앱의 메뉴를 쓰는 도중 사라지는 것 방지)
    func menuOpen() -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        let me = ProcessInfo.processInfo.processIdentifier
        let lo = Int(CGWindowLevelForKey(.popUpMenuWindow)), hi = Int(CGWindowLevelForKey(.screenSaverWindow))
        let barH = NSStatusBar.system.thickness + 12
        return list.contains { w in
            let layer = w[kCGWindowLayer as String] as? Int ?? 0
            let pid = w[kCGWindowOwnerPID as String] as? Int32 ?? 0
            guard pid != me else { return false }
            if layer >= lo && layer < hi { return true }
            // 상태 아이콘이 띄운 팝오버/패널: 일반 창이 아니고(레이어>0) 메뉴바 바로 아래에 붙어 있음
            guard layer > 0, ![20, 24, 25].contains(layer),
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat], let y = b["Y"], let h = b["Height"], h > 20
            else { return false }
            return y <= barH
        }
    }

    // MARK: 단축키 ⌃⌥⌘H (Carbon 전역 단축키 — 권한 불필요)

    private func registerHotkey() {
        unregisterHotkey()
        guard hotkeyEnabled, toggle != nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            Task { @MainActor in MenuBarHider.shared.toggleFromHotkey() }
            return noErr
        }, 1, &spec, nil, &hotkeyHandler)
        let id = EventHotKeyID(signature: OSType(0x43525753), id: 1) // 'CRWS'
        RegisterEventHotKey(UInt32(kVK_ANSI_H), UInt32(controlKey | optionKey | cmdKey), id,
                            GetApplicationEventTarget(), 0, &hotkeyRef)
    }

    private func unregisterHotkey() {
        if let r = hotkeyRef { UnregisterEventHotKey(r); hotkeyRef = nil }
        if let h = hotkeyHandler { RemoveEventHandler(h); hotkeyHandler = nil }
    }

    // MARK: 아이콘 간격 (macOS 전역 설정, 재로그인 후 적용)

    enum Spacing: String, CaseIterable, Identifiable {
        case standard, compact, tight
        var id: String { rawValue }
        var title: String { ["standard": L("기본"), "compact": L("좁게"), "tight": L("아주 좁게")][rawValue]! }
        var values: (spacing: Int, padding: Int)? {
            switch self { case .standard: return nil; case .compact: return (8, 6); case .tight: return (4, 4) }
        }
    }

    static func applySpacing(_ s: Spacing) {
        func run(_ args: [String]) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
            p.arguments = ["-currentHost"] + args
            try? p.run(); p.waitUntilExit()
        }
        if let v = s.values {
            run(["write", "-globalDomain", "NSStatusItemSpacing", "-int", "\(v.spacing)"])
            run(["write", "-globalDomain", "NSStatusItemSelectionPadding", "-int", "\(v.padding)"])
        } else {
            run(["delete", "-globalDomain", "NSStatusItemSpacing"])
            run(["delete", "-globalDomain", "NSStatusItemSelectionPadding"])
        }
        d.set(s.rawValue, forKey: "hider.spacing")
    }

    // MARK: 아이콘 그림

    /// 선명한 막대: 숨김 = | , 펼침 = ‖ , 모두 펼침 = ⦀(세 줄)
    static func barImage(state: State) -> NSImage {
        let n = state == .hidden ? 1 : state == .shown ? 2 : 3
        let w: CGFloat = 2.5, gap: CGFloat = 2.5, h: CGFloat = 15
        let width = CGFloat(n) * w + CGFloat(n - 1) * gap + 4
        let img = NSImage(size: NSSize(width: width, height: 16), flipped: false) { r in
            NSColor.black.setFill()
            for i in 0..<n {
                let x = 2 + CGFloat(i) * (w + gap)
                NSBezierPath(roundedRect: NSRect(x: x, y: (r.height - h) / 2, width: w, height: h), xRadius: w / 2, yRadius: w / 2).fill()
            }
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = state == .hidden ? L("숨긴 아이콘 펼치기") : L("숨긴 아이콘 접기")
        return img
    }

    /// 구분선 (펼친 상태에서만 표시)
    static func lineImage(alpha: CGFloat, dashed: Bool = false) -> NSImage {
        let img = NSImage(size: NSSize(width: 7, height: 16), flipped: false) { r in
            NSColor.black.withAlphaComponent(alpha).setFill()
            if dashed {
                var y: CGFloat = 1
                while y < r.height - 1 { NSRect(x: 3, y: y, width: 1.5, height: 2.5).fill(); y += 4.5 }
            } else {
                NSRect(x: 3, y: 1, width: 1.5, height: r.height - 2).fill()
            }
            return true
        }
        img.isTemplate = true
        return img
    }
}
