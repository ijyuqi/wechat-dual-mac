import Foundation
import Darwin

enum LauncherError: LocalizedError {
    case openFailed(String)
    case stillRunning([Int32])

    var errorDescription: String? {
        switch self {
        case let .openFailed(message):
            return "无法启动微信双开：\(message)"
        case let .stillRunning(pids):
            return "微信双开仍在运行（PID: \(pids.map(String.init).joined(separator: ", "))），请手动退出后重试。"
        }
    }
}

enum Launcher {
    /// PIDs of the clone's main process and its helper processes. Matches the clone's
    /// own `Contents/MacOS/` path, never `/Applications/WeChat.app`.
    ///
    /// `ps` may be unavailable in restricted/sandboxed environments, so use `pgrep`
    /// (which is what we can rely on here) and parse its PID list.
    static func runningPIDs(clonePath: URL = AppPaths.cloneApp) -> [Int32] {
        let prefix = clonePath.standardizedFileURL.path + "/Contents/MacOS/"
        let pattern = NSRegularExpression.escapedPattern(for: prefix)
        guard let result = try? Shell.run("/usr/bin/pgrep", ["-f", pattern]), result.succeeded else {
            return []
        }
        return result.stdout
            .split(whereSeparator: { $0 == "\n" || $0 == " " })
            .compactMap { Int32($0) }
    }

    static func isRunning(clonePath: URL = AppPaths.cloneApp) -> Bool {
        !runningPIDs(clonePath: clonePath).isEmpty
    }

    static func open(clonePath: URL = AppPaths.cloneApp) throws {
        let result = try Shell.run("/usr/bin/open", [clonePath.path])
        guard result.succeeded else {
            throw LauncherError.openFailed(result.output)
        }
    }

    @discardableResult
    static func waitForLaunch(clonePath: URL = AppPaths.cloneApp, timeout: TimeInterval = 25) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if isRunning(clonePath: clonePath) { return true }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return false
    }

    /// Sends SIGTERM to every process belonging to the clone. Never touches the original
    /// WeChat. If the process does not exit within the timeout, the caller gets an error
    /// instead of a silent SIGKILL.
    static func quit(clonePath: URL = AppPaths.cloneApp, timeout: TimeInterval = 15) throws {
        let pids = runningPIDs(clonePath: clonePath)
        guard !pids.isEmpty else { return }
        for pid in pids {
            _ = kill(pid, SIGTERM)
        }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if runningPIDs(clonePath: clonePath).isEmpty { return }
            Thread.sleep(forTimeInterval: 0.5)
        }
        throw LauncherError.stillRunning(runningPIDs(clonePath: clonePath))
    }
}
