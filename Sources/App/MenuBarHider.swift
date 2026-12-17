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

    func start() { if enabled { install() } }

    private func install() {
        guard toggle == nil else { return }
        let t = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        t.autosaveName = "CorewiseHiderToggle"
        t.button?.target = self
        t.button?.action = #selector(toggleClicked)
        t.button?.toolTip = "숨긴 메뉴바 아이콘 보이기/숨기기"
        let s = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        s.autosaveName = "CorewiseHiderSeparator"
        s.button?.title = "|"
        s.button?.appearsDisabled = true
        s.button?.toolTip = "⌘+드래그로 이 선 왼쪽에 둔 아이콘이 숨겨집니다"
        toggle = t
        separator = s
        setCollapsed(true)
    }

    private func uninstall() {
        setCollapsed(false)
        [toggle, separator].compactMap { $0 }.forEach(NSStatusBar.system.removeStatusItem)
        toggle = nil
        separator = nil
    }

    @objc private func toggleClicked() { setCollapsed(!collapsed) }

    func setCollapsed(_ c: Bool) {
        collapsed = c
        // 구분선 길이를 크게 늘리면 그 왼쪽 아이콘들이 화면 밖으로 밀려남
        separator?.length = c ? 10_000 : NSStatusItem.variableLength
        separator?.button?.title = c ? "" : "|"
        toggle?.button?.image = NSImage(systemSymbolName: c ? "chevron.left" : "chevron.right",
                                        accessibilityDescription: "메뉴바 아이콘")
        collapseTimer?.invalidate()
        if !c, autoCollapse > 0, toggle != nil {
            collapseTimer = Timer.scheduledTimer(withTimeInterval: autoCollapse, repeats: false) { _ in
                Task { @MainActor in MenuBarHider.shared.setCollapsed(true) }
            }
        }
    }
}
