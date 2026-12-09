import Foundation

/// Locates the custom icon shipped with the CLI / controller. The clone build copies
/// it over WeChat's AppIcon.icns before re-signing, so the copy is visually distinct.
enum CloneIcon {
    static func locate() -> URL? {
        if let raw = ProcessInfo.processInfo.environment["WECHAT_DUAL_ICON"], !raw.isEmpty {
            if raw.lowercased() == "none" { return nil }
            let expanded = NSString(string: raw).expandingTildeInPath
            let url = URL(fileURLWithPath: expanded, isDirectory: false)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }

        if let bundled = Bundle.main.url(forResource: "CloneIcon", withExtension: "icns") {
            return bundled
        }

        var dir = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
        for _ in 0..<6 {
            let candidates = [
                dir.appendingPathComponent("Resources/CloneIcon.icns", isDirectory: false),
                dir.appendingPathComponent("CloneIcon.icns", isDirectory: false),
            ]
            for candidate in candidates where FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
            let parent = dir.deletingLastPathComponent()
            if parent.path == dir.path { break }
            dir = parent
        }

        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
            .appendingPathComponent("Resources/CloneIcon.icns", isDirectory: false)
        if FileManager.default.fileExists(atPath: cwd.path) { return cwd }
        return nil
    }
}
