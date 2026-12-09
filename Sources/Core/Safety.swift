import Foundation

enum SafetyError: LocalizedError {
    case foreignClone(String)
    case cloneRunning
    case unsafePath(String)

    var errorDescription: String? {
        switch self {
        case let .foreignClone(id):
            return "目标位置不是本工具的副本（Bundle ID: \(id.isEmpty ? "无法读取" : id)），已停止。"
        case .cloneRunning:
            return "微信双开正在运行，请先退出后再操作。"
        case let .unsafePath(path):
            return "拒绝操作不安全的路径：\(path)"
        }
    }
}

enum Safety {
    @discardableResult
    static func removeCloneApp(bundleID: String = AppPaths.cloneBundleID) throws -> URL? {
        let app = AppPaths.cloneApp
        let fm = FileManager.default
        guard fm.fileExists(atPath: app.path) else { return nil }
        let existingID = Inspector.readBundleID(of: app)
        guard existingID == bundleID else { throw SafetyError.foreignClone(existingID) }
        guard !Launcher.isRunning(clonePath: app) else { throw SafetyError.cloneRunning }
        var resulting: NSURL?
        try fm.trashItem(at: app, resultingItemURL: &resulting)
        return resulting as URL?
    }

    /// Move the clone's containers to the Trash. Only exact clone bundle-id entries
    /// are considered; the original `com.tencent.xinWeChat` container can never match.
    @discardableResult
    static func purgeCloneData(bundleID: String = AppPaths.cloneBundleID) throws -> [URL] {
        guard bundleID.hasPrefix("com.tencent.xinWeChat."), bundleID != WeChatSource.officialBundleID else {
            throw SafetyError.unsafePath(bundleID)
        }
        let fm = FileManager.default
        var trashed: [URL] = []

        let containersRoot = AppPaths.realHome.appendingPathComponent("Library/Containers", isDirectory: true)
        if let entries = try? fm.contentsOfDirectory(at: containersRoot, includingPropertiesForKeys: [.isSymbolicLinkKey], options: [.skipsHiddenFiles]) {
            for url in entries {
                let name = url.lastPathComponent
                guard name == bundleID || name.hasPrefix(bundleID + ".") else { continue }
                let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey])
                guard values?.isSymbolicLink != true else { continue }
                var resulting: NSURL?
                try fm.trashItem(at: url, resultingItemURL: &resulting)
                trashed.append((resulting as URL?) ?? url)
            }
        }

        let groupsRoot = AppPaths.realHome.appendingPathComponent("Library/Group Containers", isDirectory: true)
        if let entries = try? fm.contentsOfDirectory(at: groupsRoot, includingPropertiesForKeys: [.isSymbolicLinkKey], options: [.skipsHiddenFiles]) {
            for url in entries {
                let name = url.lastPathComponent
                guard name.hasSuffix("." + bundleID) else { continue }
                let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey])
                guard values?.isSymbolicLink != true else { continue }
                var resulting: NSURL?
                try fm.trashItem(at: url, resultingItemURL: &resulting)
                trashed.append((resulting as URL?) ?? url)
            }
        }

        return trashed
    }

    static func deleteState() {
        StateStore().delete()
    }
}
