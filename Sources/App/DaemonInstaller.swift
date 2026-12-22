import AppKit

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

    private static func bundled(_ name: String) -> String? {
        guard let path = Bundle.main.resourceURL?.appendingPathComponent(name).path,
              FileManager.default.fileExists(atPath: path) else { return nil }
        return path
    }

    /// Reads the installed daemon once; cheap enough for launch and after an install, not for every refresh.
    static func state() -> State {
        let fm = FileManager.default
        guard fm.fileExists(atPath: installedPath) else { return .notInstalled }
        if let bundledDaemon = bundled("corewised"), !fm.contentsEqual(atPath: bundledDaemon, andPath: installedPath) {
            return .outdated
        }
        return .installed
    }

    /// Runs the bundled installer as root after macOS asks for an administrator password.
    /// Returns nil on success or when the user cancels, otherwise a message to show.
    static func install() -> String? {
        guard let daemon = bundled("corewised"),
              let plist = bundled("local.corewise.daemon.plist"),
              let script = bundled("install-daemon.sh") else {
            return "앱 안에 설치 파일이 없습니다. ./build.sh로 다시 빌드하세요."
        }
        let command = ["/bin/bash", script, daemon, plist].map(shellQuote).joined(separator: " ")
        let source = """
        do shell script "\(appleScriptEscape(command))" with administrator privileges \
        with prompt "Corewise가 팬·충전 제어 데몬을 설치합니다."
        """
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        guard let error else { return nil }
        if (error[NSAppleScript.errorNumber] as? Int) == -128 { return nil }   // user cancelled
        let message = error[NSAppleScript.errorMessage] as? String ?? "알 수 없는 오류"
        return "제어 데몬 설치 실패: \(message)"
    }

    static func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func appleScriptEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }
}
