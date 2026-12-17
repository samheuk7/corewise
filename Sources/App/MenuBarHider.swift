import AppKit

/// 메뉴바 아이콘 숨기기. 구분선(|) 왼쪽에 둔 아이콘들을 접어서 화면 밖으로 밀어냄.
/// 사용법: ⌘ 키를 누른 채 숨길 아이콘을 구분선 왼쪽으로 드래그.
@MainActor
final class MenuBarHider: NSObject, ObservableObject {
    static let shared = MenuBarHider()
    private var toggle: NSStatusItem?
    private var separator: NSStatusItem?
    private var collapseTimer: Timer?
    @Published private(set) var collapsed = false

    @Published var enabled: Bool = UserDefaults.standard.bool(forKey: "hider.enabled") {
        didSet { UserDefaults.standard.set(enabled, forKey: "hider.enabled"); enabled ? install() : uninstall() }
    }
    /// 펼친 뒤 자동으로 다시 접기까지 초 (0 = 안 접음)
    @Published var autoCollapse: Double = UserDefaults.standard.object(forKey: "hider.autoCollapse") as? Double ?? 10 {
        didSet { UserDefaults.standard.set(autoCollapse, forKey: "hider.autoCollapse") }
    }

    /// 마우스를 메뉴바(토글 근처)에 올리면 펼치고, 벗어나면 다시 접기
    @Published var hoverReveal: Bool = UserDefaults.standard.object(forKey: "hider.hoverReveal") as? Bool ?? true {
        didSet { UserDefaults.standard.set(hoverReveal, forKey: "hider.hoverReveal") }
    }
    private var hoverTimer: Timer?
    private var reorderTried = false
    private var revealedByHover = false
    private var outsideSince: Date?

    func start() { if enabled { install() } }

    /// 선명한 세로 막대(|) 템플릿 이미지. 펼쳤을 때는 막대 두 개(‖)로 구분.
    static func barImage(expanded: Bool) -> NSImage {
        let size = NSSize(width: expanded ? 9 : 6, height: 16)
        let img = NSImage(size: size, flipped: false) { r in
            NSColor.black.setFill()
            let w: CGFloat = 2.5, h: CGFloat = 15
            let xs: [CGFloat] = expanded ? [1, r.width - 1 - w] : [(r.width - w) / 2]
            for x in xs {
                NSBezierPath(roundedRect: NSRect(x: x, y: (r.height - h) / 2, width: w, height: h), xRadius: w / 2, yRadius: w / 2).fill()
            }
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = expanded ? "숨긴 아이콘 접기" : "숨긴 아이콘 펼치기"
        return img
    }

    /// 0.2초마다 마우스 위치 확인 (손쉬운 사용 권한 불필요)
    private func startHoverWatch() {
        hoverTimer?.invalidate()
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in
            Task { @MainActor in MenuBarHider.shared.hoverTick() }
        }
    }

    private func hoverTick() {
        guard hoverReveal, let tw = toggle?.button?.window, let screen = tw.screen ?? NSScreen.main else { return }
        let m = NSEvent.mouseLocation
        let barHeight = max(NSStatusBar.system.thickness, screen.frame.maxY - screen.visibleFrame.maxY)
        let inBar = screen.frame.contains(m) && m.y >= screen.frame.maxY - barHeight - 1
        if collapsed {
            // 토글(|) 위나 그 주변 40pt 안에 올리면 펼침
            if inBar, m.x >= tw.frame.minX - 40, m.x <= tw.frame.maxX + 4 {
                revealedByHover = true
                outsideSince = nil
                setCollapsed(false, timer: false)
            }
            return
        }
        guard revealedByHover else { return }
        if inBar || menuOpen() { outsideSince = nil; return }
        if outsideSince == nil { outsideSince = Date() }
        if let t = outsideSince, Date().timeIntervalSince(t) > 1.0 {
            revealedByHover = false
            setCollapsed(true)
        }
    }

    /// 다른 앱의 메뉴/팝업이 열려 있으면 접지 않음 (메뉴 쓰는 도중 아이콘이 사라지는 것 방지)
    private func menuOpen() -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        let me = ProcessInfo.processInfo.processIdentifier
        return list.contains { w in
            let layer = w[kCGWindowLayer as String] as? Int ?? 0
            let pid = w[kCGWindowOwnerPID as String] as? Int32 ?? 0
            return layer >= Int(CGWindowLevelForKey(.popUpMenuWindow)) && layer < Int(CGWindowLevelForKey(.screenSaverWindow)) && pid != me
        }
    }

    static let toggleKey = "NSStatusItem Preferred Position CorewiseHiderToggle"
    static let separatorKey = "NSStatusItem Preferred Position CorewiseHiderSeparator"

    /// | 막대는 반드시 구분선 오른쪽에 있어야 함 (왼쪽이면 접을 때 함께 화면 밖으로 밀려나 사라짐).
    /// 위치 값은 화면 오른쪽 끝에서의 거리라서, 막대 값이 구분선 값보다 작아야 한다.
    private static func fixSavedOrder() {
        let d = UserDefaults.standard
        guard let t = d.object(forKey: toggleKey) as? Double, let s = d.object(forKey: separatorKey) as? Double, t >= s else { return }
        d.set(s, forKey: toggleKey)
        d.set(t, forKey: separatorKey)
    }

    /// 실행 중 사용자가 ⌘+드래그로 순서를 바꾼 경우 확인
    private var orderIsValid: Bool {
        guard let tw = toggle?.button?.window, let sw = separator?.button?.window else { return true }
        return tw.frame.minX > sw.frame.minX
    }

    private func install() {
        guard toggle == nil else { return }
        MenuBarHider.fixSavedOrder()
        let t = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        t.autosaveName = "CorewiseHiderToggle"
        t.button?.target = self
        t.button?.action = #selector(toggleClicked)
        t.button?.toolTip = "숨긴 메뉴바 아이콘 보이기/숨기기"
        let s = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        s.autosaveName = "CorewiseHiderSeparator"
        s.button?.title = "|"
        s.button?.toolTip = "⌘+드래그로 이 선 왼쪽에 둔 아이콘이 숨겨집니다"
        toggle = t
        separator = s
        setCollapsed(true)
        startHoverWatch()
    }

    private func uninstall() {
        hoverTimer?.invalidate(); hoverTimer = nil
        setCollapsed(false)
        [toggle, separator].compactMap { $0 }.forEach(NSStatusBar.system.removeStatusItem)
        toggle = nil
        separator = nil
    }

    @objc private func toggleClicked() { revealedByHover = false; setCollapsed(!collapsed) }

    func setCollapsed(_ c: Bool, timer: Bool = true) {
        if c, toggle != nil, !orderIsValid {
            // 한 번만 재배치 시도. 그래도 뒤집혀 있으면 막대가 사라지지 않도록 접지 않음
            guard !reorderTried else { return }
            reorderTried = true
            // 순서가 뒤집혔으면 다시 만들어 막대를 구분선 오른쪽으로 되돌림
            separator?.length = NSStatusItem.variableLength
            [toggle, separator].compactMap { $0 }.forEach(NSStatusBar.system.removeStatusItem)
            toggle = nil; separator = nil
            hoverTimer?.invalidate()
            UserDefaults.standard.removeObject(forKey: MenuBarHider.toggleKey)
            UserDefaults.standard.removeObject(forKey: MenuBarHider.separatorKey)
            install()
            return
        }
        collapsed = c
        // 구분선 길이를 크게 늘리면 그 왼쪽 아이콘들이 화면 밖으로 밀려남
        separator?.length = c ? 10_000 : NSStatusItem.variableLength
        separator?.button?.title = c ? "" : "|"
        toggle?.button?.image = MenuBarHider.barImage(expanded: !c)
        collapseTimer?.invalidate()
        if !c, timer, autoCollapse > 0, toggle != nil {
            collapseTimer = Timer.scheduledTimer(withTimeInterval: autoCollapse, repeats: false) { _ in
                Task { @MainActor in MenuBarHider.shared.setCollapsed(true) }
            }
        }
    }
}
