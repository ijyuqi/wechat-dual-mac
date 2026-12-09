import Foundation
import CryptoKit

enum SourceError: LocalizedError {
    case notFound
    case unreadable(String)
    case wrongBundleID(String)
    case notAppStore
    case signatureInvalid(String)

    var errorDescription: String? {
        switch self {
        case .notFound:
            return "未找到微信 App。请先从 App Store 安装微信（默认路径 /Applications/WeChat.app）。"
        case let .unreadable(path):
            return "无法读取微信 Info.plist：\(path)"
        case let .wrongBundleID(id):
            return "当前 App 不是官方微信（Bundle ID: \(id)）。"
        case .notAppStore:
            return "当前微信不是 App Store 版本。本工具 v1 只支持 App Store 版微信；官网版需要额外处理内置更新器。"
        case let .signatureInvalid(message):
            return "原微信签名校验未通过：\(message)"
        }
    }
}

struct WeChatSource {
    static let officialBundleID = "com.tencent.xinWeChat"

    let appURL: URL
    let bundleID: String
    let build: String
    let shortVersion: String
    let fullVersion: String
    let isAppStore: Bool
    let infoPlistHash: String
    let cdhash: String

    var infoPlistURL: URL {
        appURL.appendingPathComponent("Contents/Info.plist")
    }

    static func locate() throws -> WeChatSource {
        for candidate in AppPaths.sourceCandidates {
            if FileManager.default.fileExists(atPath: candidate.path) {
                return try inspect(appURL: candidate)
            }
        }
        throw SourceError.notFound
    }

    static func inspect(appURL: URL) throws -> WeChatSource {
        let infoURL = appURL.appendingPathComponent("Contents/Info.plist")
        guard FileManager.default.isReadableFile(atPath: infoURL.path) else {
            throw SourceError.unreadable(infoURL.path)
        }
        let info = try readInfoPlist(infoURL)
        guard let bundleID = info["CFBundleIdentifier"] as? String, !bundleID.isEmpty else {
            throw SourceError.unreadable(infoURL.path)
        }
        let build = (info["CFBundleVersion"] as? String) ?? ""
        let shortVersion = (info["CFBundleShortVersionString"] as? String) ?? ""
        let fullVersion = (info["WeChatBundleVersion"] as? String) ?? shortVersion
        let receipt = appURL.appendingPathComponent("Contents/_MASReceipt/receipt")
        let isAppStore = FileManager.default.fileExists(atPath: receipt.path)
        let hash = try sha256(infoURL)
        let cdhash = (try? codesignCDHash(appURL)) ?? ""

        return WeChatSource(
            appURL: appURL.standardizedFileURL,
            bundleID: bundleID,
            build: build,
            shortVersion: shortVersion,
            fullVersion: fullVersion,
            isAppStore: isAppStore,
            infoPlistHash: hash,
            cdhash: cdhash
        )
    }

    func validateForBuild() throws {
        guard bundleID == Self.officialBundleID else {
            throw SourceError.wrongBundleID(bundleID)
        }
        guard isAppStore else {
            throw SourceError.notAppStore
        }
        let result = try Shell.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", appURL.path])
        guard result.succeeded else {
            throw SourceError.signatureInvalid(result.output)
        }
    }

    static func readInfoPlist(_ url: URL) throws -> [String: Any] {
        if let dict = NSDictionary(contentsOf: url) as? [String: Any] {
            return dict
        }
        let data = try Data(contentsOf: url)
        if let dict = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] {
            return dict
        }
        throw SourceError.unreadable(url.path)
    }

    static func sha256(_ url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func codesignCDHash(_ appURL: URL) throws -> String {
        let result = try Shell.run("/usr/bin/codesign", ["-dv", "--verbose=4", appURL.path])
        let text = result.stdout + "\n" + result.stderr
        for line in text.split(separator: "\n") where line.hasPrefix("CDHash=") {
            return String(line.dropFirst("CDHash=".count))
        }
        return ""
    }

    /// Build number + hash identifying the exact source build. Used to abort if the
    /// App Store updates WeChat in the middle of a clone.
    var buildFingerprint: String {
        "\(build)|\(infoPlistHash)"
    }
}
