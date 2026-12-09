import Foundation

/// Entitlement handling for the copy.
///
/// WeChat is sandboxed and its entitlements carry Tencent's identity and the shared
/// app group. A copy that keeps them shares WeChat's container/group and the
/// WeChatAppEx helpers crash when both apps are open. A copy signed ad-hoc also cannot
/// keep `com.apple.developer.*` (AMFI rejects restricted entitlements), and needs the
/// two hardened-runtime relaxations below to load frameworks and execute JIT pages.
enum Entitlements {
    static let injected: [String: Any] = [
        "com.apple.security.cs.disable-library-validation": true,
        "com.apple.security.cs.allow-unsigned-executable-memory": true,
    ]

    static let identityBoundExact: Set<String> = [
        "com.apple.security.app-sandbox",
        "com.apple.application-identifier",
        "com.apple.security.application-groups",
        "keychain-access-groups",
    ]

    static func isIdentityBound(_ key: String) -> Bool {
        if identityBoundExact.contains(key) { return true }
        if key.hasPrefix("com.apple.security.temporary-exception.") { return true }
        if key.hasPrefix("com.apple.developer.") { return true }
        return false
    }

    /// Read the current entitlement blob. `nil` means the code object is unsigned or
    /// carries no entitlements.
    static func capture(at url: URL) throws -> Data? {
        let result = try Shell.run("/usr/bin/codesign", ["-d", "--entitlements", "-", "--xml", url.path])
        guard result.succeeded else { return nil }
        let text = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.contains("<plist") else { return nil }
        return Data(text.utf8)
    }

    /// Remove identity-bound entitlements, add the two hardened-runtime keys, and keep
    /// every functional entitlement (camera, microphone, network, files, location, …).
    /// Returns nil when the result would be empty: signing without entitlements is cleaner.
    static func sanitize(_ data: Data?) throws -> Data? {
        guard let data else { return nil }
        guard var dict = dictionary(from: data) else { return nil }

        for key in Array(dict.keys) where isIdentityBound(key) {
            dict.removeValue(forKey: key)
        }
        for (key, value) in injected {
            dict[key] = value
        }
        if dict.isEmpty { return nil }
        return try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
    }

    static func dictionary(from data: Data?) -> [String: Any]? {
        guard let data else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any]
    }

    static func equal(_ lhs: Data?, _ rhs: Data?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil):
            return true
        case let (lhs?, rhs?):
            guard let a = dictionary(from: lhs), let b = dictionary(from: rhs) else {
                return lhs == rhs
            }
            return NSDictionary(dictionary: a).isEqual(to: b)
        default:
            return false
        }
    }

    /// Verify the sanitized profile still has every ordinary key from the original.
    /// Returns human-readable problems (empty when good).
    static func audit(original: Data?, desired: Data?) -> [String] {
        guard let original, let originalDict = dictionary(from: original) else { return [] }
        let desiredDict = dictionary(from: desired) ?? [:]
        var problems: [String] = []
        for (key, value) in originalDict where !isIdentityBound(key) {
            guard let after = desiredDict[key] else {
                problems.append("丢失权限：\(key)")
                continue
            }
            if !NSDictionary(dictionary: [key: value]).isEqual(to: [key: after]) {
                problems.append("权限值变化：\(key)")
            }
        }
        for key in desiredDict.keys where isIdentityBound(key) {
            problems.append("仍残留身份绑定权限：\(key)")
        }
        for (key, value) in injected {
            if !(desiredDict[key] as? Bool == value as? Bool) {
                problems.append("缺少注入权限：\(key)")
            }
        }
        return problems
    }

    static func describeKeys(_ data: Data?) -> String {
        guard let dict = dictionary(from: data) else { return "（无）" }
        return dict.keys.sorted().joined(separator: ", ")
    }
}
