import Foundation

enum CloneState: String, Codable {
    case missing
    case ready
    case running
    case needsRebuild
    case broken
}

struct StatusReport: Codable {
    var sourceFound: Bool
    var sourcePath: String
    var sourceVersion: String
    var sourceBuild: String
    var sourceIsAppStore: Bool
    var cloneExists: Bool
    var clonePath: String
    var cloneBundleID: String
    var cloneBuild: String
    var cloneSignedIdentifier: String
    var cloneRunning: Bool
    var cloneState: CloneState
    var dataPath: String
    var dataExists: Bool
    var message: String
}

struct DataIsolation {
    var originalAccess: Bool
    var cloneAccess: Bool
    var paths: [String]
}

enum Inspector {
    static func readBundleID(of app: URL) -> String {
        guard let info = try? WeChatSource.readInfoPlist(app.appendingPathComponent("Contents/Info.plist")) else {
            return ""
        }
        return (info["CFBundleIdentifier"] as? String) ?? ""
    }

    static func readBuild(of app: URL) -> String {
        guard let info = try? WeChatSource.readInfoPlist(app.appendingPathComponent("Contents/Info.plist")) else {
            return ""
        }
        return (info["CFBundleVersion"] as? String) ?? ""
    }

    static func codesignIdentifier(of app: URL) -> String {
        guard let result = try? Shell.run("/usr/bin/codesign", ["-dv", "--verbose=4", app.path]) else {
            return ""
        }
        let text = result.stdout + "\n" + result.stderr
        for line in text.split(separator: "\n") where line.hasPrefix("Identifier=") {
            return String(line.dropFirst("Identifier=".count))
        }
        return ""
    }

    static func status() -> StatusReport {
        let source = try? WeChatSource.locate()
        let state = StateStore().load()
        let expectedID = state?.cloneBundleID ?? AppPaths.cloneBundleID
        let cloneURL = AppPaths.cloneApp
        let fm = FileManager.default
        let cloneExists = fm.fileExists(atPath: cloneURL.path)
        let cloneID = cloneExists ? readBundleID(of: cloneURL) : ""
        let cloneBuild = cloneExists ? readBuild(of: cloneURL) : ""
        let signedID = cloneExists ? codesignIdentifier(of: cloneURL) : ""
        let running = cloneExists && Launcher.isRunning(clonePath: cloneURL)
        let dataURL = AppPaths.containerURL(for: expectedID)
        let dataExists = fm.fileExists(atPath: dataURL.path)

        var cloneState: CloneState = .missing
        var message = "尚未创建副本。点击“创建并启动”生成独立的微信双开。"
        if cloneExists {
            if cloneID != expectedID {
                cloneState = .broken
                message = "目标位置已存在另一个应用（Bundle ID: \(cloneID.isEmpty ? "无法读取" : cloneID)），不是本工具创建的副本。"
            } else if running {
                cloneState = .running
                message = "微信双开正在运行。原微信不受影响。"
            } else if let source, (cloneBuild != source.build || state?.sourceBuild != source.build) {
                cloneState = .needsRebuild
                message = "原微信已更新（当前 \(source.shortVersion) / \(source.build)），建议重建副本。聊天记录不受影响。"
            } else if state == nil {
                cloneState = .needsRebuild
                message = "副本存在但状态文件缺失，建议重建以恢复版本记录。"
            } else {
                cloneState = .ready
                message = "副本已就绪，可以启动。首次使用请用第二个微信号扫码登录。"
            }
        } else if source == nil {
            cloneState = .broken
            message = "未找到官方微信，请先从 App Store 安装。"
        }

        return StatusReport(
            sourceFound: source != nil,
            sourcePath: source?.appURL.path ?? "",
            sourceVersion: source?.shortVersion ?? "",
            sourceBuild: source?.build ?? "",
            sourceIsAppStore: source?.isAppStore ?? false,
            cloneExists: cloneExists,
            clonePath: cloneURL.path,
            cloneBundleID: cloneID,
            cloneBuild: cloneBuild,
            cloneSignedIdentifier: signedID,
            cloneRunning: running,
            cloneState: cloneState,
            dataPath: dataURL.path,
            dataExists: dataExists,
            message: message
        )
    }

    /// Inspect the running clone's open files. Detects if it opened the original WeChat
    /// container/group instead of its own.
    static func dataIsolation(pids: [Int32]) -> DataIsolation? {
        guard let pid = pids.first else { return nil }
        guard let result = try? Shell.run("/usr/sbin/lsof", ["-p", "\(pid)"]), result.succeeded else {
            return nil
        }
        let relevant = result.stdout
            .split(separator: "\n")
            .map(String.init)
            .filter { $0.contains("/Library/Containers/") || $0.contains("/Library/Group Containers/") }
        let original = relevant.contains {
            $0.contains("/com.tencent.xinWeChat/") || $0.contains("/5A4RE8SF68.com.tencent.xinWeChat/")
        }
        let clone = relevant.contains { $0.contains("/com.tencent.xinWeChat.dual") }
        return DataIsolation(originalAccess: original, cloneAccess: clone, paths: relevant)
    }
}

struct DoctorReport: Codable {
    let lines: [String]
    let ok: Bool
}

enum Doctor {
    static func run() -> DoctorReport {
        var lines: [String] = []
        var ok = true

        let os = ProcessInfo.processInfo.operatingSystemVersionString
        let arch = (try? Shell.run("/usr/bin/uname", ["-m"]))?.stdout.trimmingCharacters(in: .whitespacesAndNewlines) ?? "?"
        let sip = (try? Shell.run("/usr/bin/csrutil", ["status"]))?.output.trimmingCharacters(in: .whitespacesAndNewlines) ?? "unknown"
        lines.append("macOS: \(os) (\(arch))")
        lines.append("SIP: \(sip)")

        var source: WeChatSource?
        do {
            source = try WeChatSource.locate()
            if let source {
                let verify = try Shell.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", source.appURL.path])
                let sourceOK = verify.succeeded
                if !sourceOK { ok = false }
                lines.append("源微信: \(source.shortVersion) (\(source.build)) \(source.appURL.path)")
                lines.append("源渠道: \(source.isAppStore ? "App Store" : "官网版（v1 不支持）")")
                lines.append("源签名: \(sourceOK ? "通过" : "失败")")
                lines.append("源 Info.plist SHA-256: \(source.infoPlistHash)")
            } else {
                ok = false
                lines.append("源微信: 未找到")
            }
        } catch {
            ok = false
            lines.append("源微信: \(error.localizedDescription)")
            source = nil
        }

        let status = Inspector.status()
        lines.append("副本: \(status.clonePath)")
        lines.append("副本 Bundle ID: \(status.cloneBundleID.isEmpty ? "（不存在）" : status.cloneBundleID)")
        lines.append("副本签名 Identifier: \(status.cloneSignedIdentifier.isEmpty ? "（无）" : status.cloneSignedIdentifier)")
        lines.append("副本构建号: \(status.cloneBuild.isEmpty ? "（无）" : status.cloneBuild)")
        lines.append("副本状态: \(status.cloneState.rawValue) — \(status.message)")
        lines.append("数据目录: \(status.dataPath)（\(status.dataExists ? "存在" : "尚未创建")）")

        let cloneURL = AppPaths.cloneApp
        if FileManager.default.fileExists(atPath: cloneURL.path) {
            let verify = try? Shell.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", cloneURL.path])
            let cloneOK = verify?.succeeded ?? false
            if !cloneOK { ok = false }
            lines.append("副本签名校验: \(cloneOK ? "通过" : "失败")")

            if let ent = try? Entitlements.capture(at: cloneURL), let dict = Entitlements.dictionary(from: ent) {
                let identity = dict.keys.filter { Entitlements.isIdentityBound($0) }.sorted()
                let hasInjected = Entitlements.injected.allSatisfy { (dict[$0.key] as? Bool) == true }
                if !identity.isEmpty { ok = false }
                if !hasInjected { ok = false }
                lines.append("副本根权限: \(ent.count) 字节")
                lines.append("  身份绑定权限: \(identity.isEmpty ? "无" : identity.joined(separator: ", "))")
                lines.append("  注入权限: \(hasInjected ? "完整" : "缺失")")
                for key in ["com.apple.security.device.camera", "com.apple.security.device.audio-input", "com.apple.security.network.client"] {
                    if dict[key] != nil { lines.append("  保留: \(key)") }
                }
            } else {
                lines.append("副本根权限: 无法读取")
            }

            let pids = Launcher.runningPIDs()
            if pids.isEmpty {
                lines.append("运行状态: 未运行")
            } else {
                lines.append("运行状态: 运行中 PID \(pids.map(String.init).joined(separator: ", "))")
                if let isolation = Inspector.dataIsolation(pids: pids) {
                    lines.append("数据隔离: \(isolation.cloneAccess ? "访问副本容器" : "尚未观察到副本容器")")
                    if isolation.originalAccess {
                        ok = false
                        lines.append("  ⚠️ 检测到副本访问原微信容器/Group，存在冲突风险")
                    }
                    for path in isolation.paths.prefix(8) {
                        lines.append("  \(path)")
                    }
                } else {
                    lines.append("数据隔离: lsof 无结果")
                }
            }
        } else {
            lines.append("副本签名校验: 副本不存在")
        }

        if let values = try? cloneURL.deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let capacity = values.volumeAvailableCapacityForImportantUsage {
            lines.append("可用空间: \(ByteCountFormatter.string(fromByteCount: capacity, countStyle: .file))")
            if capacity < 2 * 1024 * 1024 * 1024 {
                ok = false
                lines.append("  ⚠️ 可用空间不足 2GB")
            }
        }

        lines.append("日志: \(AppPaths.logFile.path)")
        lines.append("结论: \(ok ? "正常" : "存在问题，请检查上面的 ⚠️ 项")")
        return DoctorReport(lines: lines, ok: ok)
    }
}
