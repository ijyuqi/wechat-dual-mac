import Foundation

struct BuildProgress {
    let phase: String
    let detail: String
    let fraction: Double?

    init(_ phase: String, _ detail: String = "", _ fraction: Double? = nil) {
        self.phase = phase
        self.detail = detail
        self.fraction = fraction
    }
}

struct BuildResult {
    let cloneURL: URL
    let bundleID: String
    let sourceBuild: String
    let sourceVersion: String
    let displayName: String
}

enum BuildError: LocalizedError {
    case sourceInvalid(String)
    case destinationForeign(String)
    case cloneRunning
    case notEnoughSpace(Int64)
    case copyFailed(String)
    case plistFailed(String)
    case codesignFailed(step: String, output: String)
    case verifyFailed(String)
    case identifierMismatch(String)
    case entitlementMismatch(String)
    case sourceChanged
    case swapFailed(String)

    var errorDescription: String? {
        switch self {
        case let .sourceInvalid(message):
            return message
        case let .destinationForeign(id):
            return "目标位置已存在另一个应用（Bundle ID: \(id.isEmpty ? "无法读取" : id)），为避免覆盖已停止。请移走它或换一个目标路径。"
        case .cloneRunning:
            return "微信双开正在运行。请先完全退出它（⌘Q，等待约 10 秒），再重建。"
        case let .notEnoughSpace(bytes):
            return "磁盘空间不足：至少需要 2GB，当前可用 \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))。"
        case let .copyFailed(message):
            return "复制微信 App 失败：\(message)"
        case let .plistFailed(message):
            return "修改副本 Info.plist 失败：\(message)"
        case let .codesignFailed(step, output):
            return "重签名失败（\(step)）：\(output)"
        case let .verifyFailed(message):
            return "签名/权限校验失败：\(message)"
        case let .identifierMismatch(message):
            return "副本签名标识不正确：\(message)"
        case let .entitlementMismatch(message):
            return "副本权限与预期不一致：\(message)"
        case .sourceChanged:
            return "构建期间原微信发生了变化（可能正在被 App Store 更新）。已取消本次构建，原微信未受影响，请重试。"
        case let .swapFailed(message):
            return "替换副本失败：\(message)"
        }
    }
}

final class CloneBuilder {
    private struct Profile {
        let url: URL
        let isRoot: Bool
        let original: Data?
        let desired: Data?
        let desiredURL: URL?
    }

    private let logger: Logger

    init(logger: Logger = Logger()) {
        self.logger = logger
    }

    func build(
        source: WeChatSource,
        destination: URL = AppPaths.cloneApp,
        bundleID: String = AppPaths.cloneBundleID,
        displayName: String = AppPaths.displayName,
        progress: @escaping (BuildProgress) -> Void
    ) throws -> BuildResult {
        let fm = FileManager.default
        let sourceURL = source.appURL.standardizedFileURL
        let dest = destination.standardizedFileURL

        guard sourceURL.path != dest.path else {
            throw BuildError.destinationForeign("目标不能与原微信相同")
        }

        logger.info("=== build start source=\(sourceURL.path) build=\(source.build) dest=\(dest.path) id=\(bundleID) ===")
        try source.validateForBuild()
        progress(BuildProgress("检查环境", "已确认原微信 \(source.shortVersion) (\(source.build))", 0.02))

        if fm.fileExists(atPath: dest.path) {
            let existingID = Inspector.readBundleID(of: dest)
            guard existingID == bundleID else {
                throw BuildError.destinationForeign(existingID)
            }
            guard !Launcher.isRunning(clonePath: dest) else {
                throw BuildError.cloneRunning
            }
        }

        let parent = dest.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        try checkSpace(at: parent)

        let work = parent.appendingPathComponent(".wechat-dual-build-\(UUID().uuidString.prefix(8)).app", isDirectory: true)
        let entTemp = parent.appendingPathComponent(".wechat-dual-ent-\(UUID().uuidString.prefix(8))", isDirectory: true)
        var installed = false
        defer {
            if !installed {
                try? fm.removeItem(at: work)
            }
            try? fm.removeItem(at: entTemp)
        }

        progress(BuildProgress("复制应用", "APFS 克隆微信 App（约 1GB）…", 0.05))
        try copy(source: sourceURL, to: work)
        logger.info("copied to \(work.path)")

        progress(BuildProgress("读取权限", "读取嵌套组件签名权限…", 0.15))
        let bundles = try enumerateBundles(root: work)
        let profiles = try makeProfiles(bundles: bundles, root: work, tempDir: entTemp)
        logger.info("profiles: \(profiles.count), with entitlements: \(profiles.filter { $0.desired != nil }.count)")

        progress(BuildProgress("修改标识", "设置独立的 Bundle ID 与显示名…", 0.22))
        try editInfoPlist(app: work, bundleID: bundleID, displayName: displayName)

        progress(BuildProgress("修改图标", "替换为自绘独立图标…", 0.24))
        installIcon(app: work)

        progress(BuildProgress("重签名", "重签名 \(profiles.count - 1) 个嵌套组件…", 0.25))
        try signProfiles(profiles, root: work, bundleID: bundleID, progress: progress)

        progress(BuildProgress("校验", "校验签名与权限…", 0.95))
        try verify(profiles: profiles, root: work, bundleID: bundleID)

        let after = try WeChatSource.inspect(appURL: sourceURL)
        guard after.buildFingerprint == source.buildFingerprint else {
            throw BuildError.sourceChanged
        }

        progress(BuildProgress("替换副本", "替换旧副本（如有）…", 0.98))
        try swap(work: work, to: dest)
        installed = true
        registerWithLaunchServices(dest)

        let state = AppState.make(source: source, clonePath: dest, bundleID: bundleID)
        do {
            try StateStore().save(state)
        } catch {
            logger.error("保存状态失败：\(error.localizedDescription)")
        }

        logger.info("=== build success \(dest.path) ===")
        progress(BuildProgress("完成", "副本已就绪：\(dest.path)", 1.0))

        return BuildResult(
            cloneURL: dest,
            bundleID: bundleID,
            sourceBuild: source.build,
            sourceVersion: source.shortVersion,
            displayName: displayName
        )
    }

    // MARK: - Copy

    private func copy(source: URL, to work: URL) throws {
        let cp = try Shell.run("/bin/cp", ["-Rc", source.path, work.path])
        logger.command(cp)
        if cp.succeeded, FileManager.default.fileExists(atPath: work.path) {
            return
        }
        logger.error("cp -Rc 失败，回退到 ditto 完整复制")
        let ditto = try Shell.run("/usr/bin/ditto", [source.path, work.path])
        logger.command(ditto)
        guard ditto.succeeded, FileManager.default.fileExists(atPath: work.appendingPathComponent("Contents/Info.plist").path) else {
            throw BuildError.copyFailed(ditto.output.isEmpty ? cp.output : ditto.output)
        }
    }

    private func checkSpace(at parent: URL) throws {
        guard let values = try? parent.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
              let capacity = values.volumeAvailableCapacityForImportantUsage else {
            return
        }
        let minimum: Int64 = 2 * 1024 * 1024 * 1024
        guard capacity >= minimum else {
            throw BuildError.notEnoughSpace(capacity)
        }
    }

    // MARK: - Bundles / entitlements

    private func enumerateBundles(root: URL) throws -> [URL] {
        var result: [URL] = [root]
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: Array(keys),
            options: [],
            errorHandler: { _, _ in true }
        ) else {
            return result
        }
        let bundleExtensions: Set<String> = ["app", "appex", "framework", "plugin", "xpc"]
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: keys),
                  values.isDirectory == true,
                  values.isSymbolicLink != true else { continue }
            guard bundleExtensions.contains(url.pathExtension.lowercased()) else { continue }
            if !result.contains(where: { $0.standardizedFileURL == url.standardizedFileURL }) {
                result.append(url)
            }
        }
        let rootPath = root.standardizedFileURL
        result.sort { lhs, rhs in
            let lRoot = lhs.standardizedFileURL == rootPath
            let rRoot = rhs.standardizedFileURL == rootPath
            if lRoot != rRoot { return !lRoot }
            let ld = lhs.pathComponents.count
            let rd = rhs.pathComponents.count
            if ld != rd { return ld > rd }
            return lhs.path > rhs.path
        }
        return result
    }

    private func makeProfiles(bundles: [URL], root: URL, tempDir: URL) throws -> [Profile] {
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        var profiles: [Profile] = []
        for (index, bundle) in bundles.enumerated() {
            let original = try Entitlements.capture(at: bundle)
            let desired = try Entitlements.sanitize(original)
            let problems = Entitlements.audit(original: original, desired: desired)
            if !problems.isEmpty {
                throw BuildError.entitlementMismatch(problems.joined(separator: "；") + "（\(bundle.lastPathComponent)）")
            }
            var desiredURL: URL?
            if let desired {
                let file = tempDir.appendingPathComponent("ent-\(index).plist")
                try desired.write(to: file, options: .atomic)
                desiredURL = file
            }
            let isRoot = bundle.standardizedFileURL == root.standardizedFileURL
            profiles.append(Profile(url: bundle, isRoot: isRoot, original: original, desired: desired, desiredURL: desiredURL))
            if let original {
                logger.info("profile \(isRoot ? "root" : bundle.lastPathComponent): \(Entitlements.describeKeys(original))")
            }
        }
        return profiles
    }

    // MARK: - Info.plist

    private func editInfoPlist(app: URL, bundleID: String, displayName: String) throws {
        do {
            let infoURL = app.appendingPathComponent("Contents/Info.plist")
            var info = try WeChatSource.readInfoPlist(infoURL)
            info["CFBundleIdentifier"] = bundleID
            info["CFBundleName"] = displayName
            info["CFBundleDisplayName"] = displayName
            info["CFBundleIconFile"] = "AppIcon"
            // WeChat ships an Assets.car with an "AppIcon" image stack and a matching
            // CFBundleIconName. macOS prefers that asset-catalog icon over AppIcon.icns,
            // so replacing the .icns alone leaves the Dock/Finder icon unchanged. Keep
            // Assets.car for WeChat's UI assets, but drop the name so the system falls
            // back to the custom AppIcon.icns we installed.
            info.removeValue(forKey: "CFBundleIconName")
            try writePlist(info, to: infoURL)

            let resources = app.appendingPathComponent("Contents/Resources", isDirectory: true)
            if let entries = try? FileManager.default.contentsOfDirectory(at: resources, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
                for lproj in entries where lproj.pathExtension == "lproj" {
                    let strings = lproj.appendingPathComponent("InfoPlist.strings")
                    guard FileManager.default.fileExists(atPath: strings.path) else { continue }
                    var dict = try WeChatSource.readInfoPlist(strings)
                    dict["CFBundleName"] = displayName
                    dict["CFBundleDisplayName"] = displayName
                    try writePlist(dict, to: strings)
                }
            }
            logger.info("Info.plist and localized names updated (\(bundleID), \(displayName))")
        } catch let error as BuildError {
            throw error
        } catch {
            throw BuildError.plistFailed(error.localizedDescription)
        }
    }

    private func writePlist(_ dict: [String: Any], to url: URL) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
        try data.write(to: url, options: .atomic)
    }

    /// Replace WeChat's icon with our custom one. This is a resource change, so it must
    /// happen before the final root signature. A missing icon is not fatal: the copy
    /// keeps WeChat's icon and the build still succeeds.
    private func installIcon(app: URL) {
        guard let icon = CloneIcon.locate() else {
            logger.error("未找到 CloneIcon.icns，副本将沿用微信原图标")
            return
        }
        let destination = app.appendingPathComponent("Contents/Resources/AppIcon.icns", isDirectory: false)
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: icon, to: destination)
            logger.info("clone icon installed from \(icon.path)")
        } catch {
            logger.error("替换副本图标失败：\(error.localizedDescription)")
        }
    }

    // MARK: - Signing

    private func signProfiles(
        _ profiles: [Profile],
        root: URL,
        bundleID: String,
        progress: @escaping (BuildProgress) -> Void
    ) throws {
        let nested = profiles.filter { !$0.isRoot }
        for (index, profile) in nested.enumerated() {
            try signBundle(profile, identifier: nil)
            let fraction = nested.isEmpty ? 0.85 : 0.25 + 0.65 * (Double(index + 1) / Double(nested.count))
            progress(BuildProgress("重签名", "\(index + 1)/\(nested.count) \(profile.url.lastPathComponent)", fraction))
        }
        guard let rootProfile = profiles.first(where: { $0.isRoot }) else {
            throw BuildError.codesignFailed(step: "root", output: "内部错误：找不到根 App")
        }
        try signBundle(rootProfile, identifier: bundleID)
        logger.info("root signed with identifier \(bundleID)")
    }

    private func signBundle(_ profile: Profile, identifier: String?) throws {
        var args = ["--force", "--sign", "-", "--timestamp=none"]
        if let identifier {
            args += ["--identifier", identifier, "--preserve-metadata=flags,runtime"]
        } else {
            args += ["--preserve-metadata=identifier,flags,runtime"]
        }
        if let ent = profile.desiredURL {
            args += ["--entitlements", ent.path]
        }
        args.append(profile.url.path)
        let result = try Shell.run("/usr/bin/codesign", args)
        logger.command(result)
        guard result.succeeded else {
            throw BuildError.codesignFailed(step: profile.url.lastPathComponent, output: result.output)
        }
    }

    private func verify(profiles: [Profile], root: URL, bundleID: String) throws {
        let verifyResult = try Shell.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", "--verbose=2", root.path])
        logger.command(verifyResult)
        guard verifyResult.succeeded else {
            throw BuildError.verifyFailed(verifyResult.output)
        }

        let identifier = Inspector.codesignIdentifier(of: root)
        guard identifier == bundleID else {
            throw BuildError.identifierMismatch("期望 \(bundleID)，实际 \(identifier.isEmpty ? "空" : identifier)")
        }

        let info = try WeChatSource.readInfoPlist(root.appendingPathComponent("Contents/Info.plist"))
        let infoID = (info["CFBundleIdentifier"] as? String) ?? ""
        guard infoID == bundleID else {
            throw BuildError.identifierMismatch("Info.plist 为 \(infoID)，期望 \(bundleID)")
        }

        for _ in 0..<2 {
            var drifted: [Profile] = []
            for profile in profiles {
                let current = try Entitlements.capture(at: profile.url)
                if !Entitlements.equal(current, profile.desired) {
                    drifted.append(profile)
                }
            }
            if drifted.isEmpty { break }
            logger.error("检测到 \(drifted.count) 个组件权限漂移，重新签名")
            let nested = drifted.filter { !$0.isRoot }.sorted { $0.url.pathComponents.count > $1.url.pathComponents.count }
            for profile in nested {
                try signBundle(profile, identifier: nil)
            }
            // Any nested signature change invalidates the root seal, so re-sign the
            // root even when only a nested profile drifted.
            if let rootProfile = profiles.first(where: { $0.isRoot }) {
                try signBundle(rootProfile, identifier: bundleID)
            }
            let recheck = try Shell.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", "--verbose=2", root.path])
            guard recheck.succeeded else {
                throw BuildError.verifyFailed(recheck.output)
            }
        }

        // Final entitlement audit: nothing identity-bound may remain, and all
        // ordinary original keys must still be present with the same value.
        for profile in profiles {
            let current = try Entitlements.capture(at: profile.url)
            let problems = Entitlements.audit(original: profile.original, desired: current)
            if !problems.isEmpty {
                throw BuildError.entitlementMismatch(problems.joined(separator: "；") + "（\(profile.url.lastPathComponent)）")
            }
        }

        let xattr = try Shell.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", root.path])
        logger.command(xattr)
        removeSigningLeftovers(root)
        logger.info("codesign --verify --deep --strict: OK")
    }

    private func removeSigningLeftovers(_ root: URL) {
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return }
        var leftovers: [URL] = []
        for case let url as URL in enumerator where url.lastPathComponent.contains(".cstemp") {
            leftovers.append(url)
        }
        for url in leftovers {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Refresh LaunchServices so Finder/Dock pick up the new name and icon.
    private func registerWithLaunchServices(_ app: URL) {
        let path = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
        guard FileManager.default.isExecutableFile(atPath: path) else { return }
        if let result = try? Shell.run(path, ["-f", app.path]) {
            logger.command(result)
        }
    }

    // MARK: - Swap

    private func swap(work: URL, to dest: URL) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: dest.path) {
            guard !Launcher.isRunning(clonePath: dest) else { throw BuildError.cloneRunning }
            var trashed: NSURL?
            do {
                try fm.trashItem(at: dest, resultingItemURL: &trashed)
                logger.info("旧副本已移到废纸篓：\(dest.path)")
            } catch {
                logger.error("无法移到废纸篓，改为删除：\(error.localizedDescription)")
                try fm.removeItem(at: dest)
            }
            do {
                try fm.moveItem(at: work, to: dest)
            } catch {
                if let trashed {
                    try? fm.moveItem(at: trashed as URL, to: dest)
                }
                throw BuildError.swapFailed(error.localizedDescription)
            }
        } else {
            do {
                try fm.moveItem(at: work, to: dest)
            } catch {
                throw BuildError.swapFailed(error.localizedDescription)
            }
        }
    }
}
