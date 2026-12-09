import Foundation

/// All filesystem locations the tool uses. Every path can be redirected with an
/// environment variable so the smoke tests never touch the real installation.
enum AppPaths {
    static let appVersion = "0.1.0"
    static let stateSchema = 1

    /// The clone's bundle identifier. The data container is keyed by it.
    static let cloneBundleID = "com.tencent.xinWeChat.dual"
    static let controllerBundleID = "com.wechatdual.helper"
    static let displayName = "微信双开"

    static var realHome: URL {
        FileManager.default.homeDirectoryForCurrentUser
    }

    private static func env(_ name: String) -> String? {
        guard let value = ProcessInfo.processInfo.environment[name], !value.isEmpty else { return nil }
        return value
    }

    private static func expand(_ path: String) -> String {
        NSString(string: path).expandingTildeInPath
    }

    /// Overridable only for tests. In normal use this is the real home directory.
    static var home: URL {
        if let value = env("WECHAT_DUAL_HOME") {
            return URL(fileURLWithPath: expand(value), isDirectory: true)
        }
        return realHome
    }

    /// Source WeChat.app. `WECHAT_DUAL_SOURCE` wins over the standard locations.
    static var sourceCandidates: [URL] {
        if let value = env("WECHAT_DUAL_SOURCE") {
            return [URL(fileURLWithPath: expand(value), isDirectory: true)]
        }
        var candidates: [URL] = [
            URL(fileURLWithPath: "/Applications/WeChat.app", isDirectory: true),
            URL(fileURLWithPath: "/Applications/微信.app", isDirectory: true),
        ]
        let local = home.appendingPathComponent("Applications/WeChat.app", isDirectory: true)
        if !candidates.contains(where: { $0.standardizedFileURL == local.standardizedFileURL }) {
            candidates.append(local)
        }
        return candidates
    }

    static var sourceApp: URL {
        sourceCandidates[0]
    }

    /// The independent WeChat copy.
    static var cloneApp: URL {
        if let value = env("WECHAT_DUAL_CLONE_PATH") {
            return URL(fileURLWithPath: expand(value), isDirectory: true)
        }
        return home.appendingPathComponent("Applications/微信双开.app", isDirectory: true)
    }

    /// The controller app (the thing the user double-clicks).
    static var controllerApp: URL {
        home.appendingPathComponent("Applications/微信双开助手.app", isDirectory: true)
    }

    static var stateDirectory: URL {
        if let value = env("WECHAT_DUAL_STATE_DIR") {
            return URL(fileURLWithPath: expand(value), isDirectory: true)
        }
        return home.appendingPathComponent("Library/Application Support/微信双开助手", isDirectory: true)
    }

    static var logDirectory: URL {
        if let value = env("WECHAT_DUAL_LOG_DIR") {
            return URL(fileURLWithPath: expand(value), isDirectory: true)
        }
        return home.appendingPathComponent("Library/Logs/微信双开助手", isDirectory: true)
    }

    static var stateFile: URL {
        stateDirectory.appendingPathComponent("state.json", isDirectory: false)
    }

    static var logFile: URL {
        logDirectory.appendingPathComponent("wechat-dual.log", isDirectory: false)
    }

    /// The expected data container for a clone bundle identifier.
    static func containerURL(for bundleID: String = cloneBundleID) -> URL {
        if let value = env("WECHAT_DUAL_CONTAINER") {
            return URL(fileURLWithPath: expand(value), isDirectory: true)
        }
        return realHome.appendingPathComponent("Library/Containers/\(bundleID)", isDirectory: true)
    }

    static var cloneParent: URL {
        cloneApp.deletingLastPathComponent()
    }

    static func workAppURL(bundleID: String = cloneBundleID) -> URL {
        let suffix = UUID().uuidString.prefix(8)
        return cloneParent.appendingPathComponent(".wechat-dual-build-\(suffix).app", isDirectory: true)
    }

    static func entitlementsTempDirectory() -> URL {
        cloneParent.appendingPathComponent(".wechat-dual-ent-\(UUID().uuidString.prefix(8))", isDirectory: true)
    }
}
