import AppKit
import Security
import ServiceManagement

/// Installs or updates the root control daemon (corewised) from inside the app, so users don't need
/// Terminal. macOS shows its own administrator-password dialog; the bundled install-daemon.sh is the
/// same script `sudo ./install.sh` uses.
///
/// SMAppService would be the modern route, but it requires the app and the daemon to be signed with
/// an Apple-issued identity, and Corewise is ad-hoc signed.
/// Call `install()` on the main thread (it shows the password dialog and waits for it).
enum DaemonInstaller {
    enum State: Equatable {
        case notInstalled
        /// Installed, but differs from the daemon bundled in this app (app was updated).
        case outdated
        case installed
    }

    static let installedPath = "/Library/PrivilegedHelperTools/corewised"
    static let installedPlist = URL(fileURLWithPath: "/Library/LaunchDaemons/local.corewise.app.daemon.plist")

    private static func bundled(_ name: String) -> String? {
        guard let path = Bundle.main.resourceURL?.appendingPathComponent(name).path,
              FileManager.default.fileExists(atPath: path) else { return nil }
        return path
    }

    /// Reads the installed daemon once; cheap enough for launch and after an install, not for every refresh.
    static func state() -> State {
        let fm = FileManager.default
        guard fm.fileExists(atPath: installedPath) else { return .notInstalled }
        if let bundledDaemon = bundled("corewised"), !sameProgram(bundledDaemon, installedPath) {
            return .outdated
        }
        // Up to 1.3.1 the daemon was registered under another name; installing again moves it to the new one.
        if !fm.fileExists(atPath: installedPlist.path) { return .outdated }
        return .installed
    }

    /// True when the daemon is switched off in System Settings > General > Login Items & Extensions.
    /// launchd then skips it at startup, and installing again only starts it until the next restart.
    static func isBlocked() -> Bool {
        SMAppService.statusForLegacyPlist(at: installedPlist) == .requiresApproval
    }

    /// Signing stores the time in the file, so the same code signed twice differs byte for byte.
    /// The code directory hash leaves that part out: equal hashes mean the same program.
    private static func sameProgram(_ a: String, _ b: String) -> Bool {
        if FileManager.default.contentsEqual(atPath: a, andPath: b) { return true }
        guard let x = codeHash(a), let y = codeHash(b) else { return false }
        return x == y
    }

    private static func codeHash(_ path: String) -> Data? {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code) == errSecSuccess, let code else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, [], &info) == errSecSuccess else { return nil }
        return (info as? [String: Any])?[kSecCodeInfoUnique as String] as? Data
    }

    /// Runs the bundled installer as root after macOS asks for an administrator password.
    /// Returns nil on success or when the user cancels, otherwise a message to show.
    static func install() -> String? {
        guard let daemon = bundled("corewised"),
              let plist = bundled("local.corewise.app.daemon.plist"),
              let script = bundled("install-daemon.sh") else {
            return L("앱 안에 설치 파일이 없습니다. ./build.sh로 다시 빌드하세요.")
        }
        switch runAsAdmin(["/bin/bash", script, daemon, plist], prompt: L("Corewise가 팬·충전 제어 데몬을 설치합니다.")) {
        case .done, .cancelled: return nil
        case .failed(let message): return L("제어 데몬 설치 실패: \(message)")
        }
    }

    enum AdminResult: Equatable { case done, cancelled, failed(String) }

    /// Removes the app, the daemon and the charge limit stored in hardware. The settings file is kept.
    static func uninstall() -> AdminResult {
        guard let script = bundled("uninstall.sh") else {
            return .failed(L("앱 안에 제거 파일이 없습니다. 최신 버전을 설치한 뒤 다시 시도하세요."))
        }
        return runAsAdmin(["/bin/bash", script, "--from-app"], prompt: L("Corewise와 팬·충전 제어 데몬을 제거합니다."))
    }

    private static func runAsAdmin(_ arguments: [String], prompt: String) -> AdminResult {
        let command = arguments.map(shellQuote).joined(separator: " ")
        let source = """
        do shell script "\(appleScriptEscape(command))" with administrator privileges \
        with prompt "\(appleScriptEscape(prompt))"
        """
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source) else { return .failed(L("알 수 없는 오류")) }
        script.executeAndReturnError(&error)
        guard let error else { return .done }
        if (error[NSAppleScript.errorNumber] as? Int) == -128 { return .cancelled }
        return .failed(error[NSAppleScript.errorMessage] as? String ?? L("알 수 없는 오류"))
    }

    static func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func appleScriptEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }
}
