import Foundation

let logger = Logger()
let rawArgs = Array(CommandLine.arguments.dropFirst())

func stderr(_ text: String) {
    FileHandle.standardError.write(Data((text + "\n").utf8))
}

func fail(_ message: String, code: Int32 = 1) -> Never {
    stderr("错误：\(message)")
    logger.error(message)
    exit(code)
}

func hasFlag(_ flag: String) -> Bool {
    rawArgs.contains(flag)
}

func option(_ name: String) -> String? {
    guard let index = rawArgs.firstIndex(of: name), index + 1 < rawArgs.count else { return nil }
    return rawArgs[index + 1]
}

func resolveURL(_ path: String) -> URL {
    let expanded = NSString(string: path).expandingTildeInPath
    if expanded.hasPrefix("/") {
        return URL(fileURLWithPath: expanded, isDirectory: true)
    }
    return URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        .appendingPathComponent(expanded, isDirectory: true)
}

func printStatus(_ report: StatusReport) {
    print("源微信: \(report.sourceFound ? "\(report.sourceVersion) (\(report.sourceBuild)) \(report.sourceIsAppStore ? "App Store" : "非 App Store")" : "未找到")")
    print("源路径: \(report.sourcePath.isEmpty ? "-" : report.sourcePath)")
    print("副本: \(report.cloneExists ? report.clonePath : "未创建")")
    print("副本 Bundle ID: \(report.cloneBundleID.isEmpty ? "-" : report.cloneBundleID)")
    print("副本签名 ID: \(report.cloneSignedIdentifier.isEmpty ? "-" : report.cloneSignedIdentifier)")
    print("副本构建号: \(report.cloneBuild.isEmpty ? "-" : report.cloneBuild)")
    print("运行状态: \(report.cloneRunning ? "运行中" : "未运行")")
    print("数据目录: \(report.dataPath)（\(report.dataExists ? "存在" : "尚未创建")）")
    print("状态: \(report.cloneState.rawValue) — \(report.message)")
}

func commandQuit() {
    if !Launcher.isRunning(clonePath: AppPaths.cloneApp) {
        print("微信双开未运行。")
        return
    }
    do {
        try Launcher.quit(clonePath: AppPaths.cloneApp)
        print("微信双开已退出。原微信不受影响。")
    } catch {
        fail(error.localizedDescription, code: 3)
    }
}

func launchClone(_ cloneURL: URL) {
    do {
        try Launcher.open(clonePath: cloneURL)
    } catch {
        fail(error.localizedDescription, code: 6)
    }
    guard Launcher.waitForLaunch(clonePath: cloneURL) else {
        fail("副本已安装，但 25 秒内没有观察到进程。请查看日志：\(AppPaths.logFile.path)", code: 6)
    }
    print("微信双开已启动。首次使用请用第二个微信号扫码登录。")
    Thread.sleep(forTimeInterval: 3)
    let pids = Launcher.runningPIDs(clonePath: cloneURL)
    if let isolation = Inspector.dataIsolation(pids: pids) {
        print("数据隔离: \(isolation.cloneAccess ? "已访问副本容器" : "尚未观察到副本容器")")
        if isolation.originalAccess {
            stderr("⚠️ 检测到副本访问了原微信容器/Group，请查看日志并反馈。")
        }
    }
}

func buildClone(launch: Bool) {
    let source: WeChatSource
    do {
        source = try WeChatSource.locate()
    } catch {
        fail(error.localizedDescription, code: 2)
    }

    let destination = option("--to").map(resolveURL) ?? AppPaths.cloneApp
    let bundleID = option("--bundle-id") ?? AppPaths.cloneBundleID
    let displayName = option("--name") ?? AppPaths.displayName

    print("源微信: \(source.shortVersion) (\(source.build)) \(source.appURL.path)")
    print("目标副本: \(destination.path)")
    print("Bundle ID: \(bundleID)")

    let builder = CloneBuilder(logger: logger)
    let result: BuildResult
    do {
        result = try builder.build(
            source: source,
            destination: destination,
            bundleID: bundleID,
            displayName: displayName
        ) { progress in
            let fraction = progress.fraction.map { String(format: " %.0f%%", $0 * 100) } ?? ""
            print("[\(progress.phase)]\(fraction) \(progress.detail)")
        }
    } catch {
        fail(error.localizedDescription, code: 4)
    }

    print("副本已创建: \(result.cloneURL.path)")
    print("Bundle ID: \(result.bundleID)")
    if launch {
        launchClone(result.cloneURL)
    }
}

func commandLaunch() {
    let cloneURL = AppPaths.cloneApp
    guard FileManager.default.fileExists(atPath: cloneURL.path) else {
        fail("副本尚未创建，请先运行：wechat-dual build", code: 5)
    }
    launchClone(cloneURL)
}

func commandUninstall() {
    let bundleID = option("--bundle-id") ?? AppPaths.cloneBundleID
    if Launcher.isRunning(clonePath: AppPaths.cloneApp) {
        fail("微信双开正在运行，请先退出后再卸载。", code: 3)
    }
    do {
        if let trashed = try Safety.removeCloneApp(bundleID: bundleID) {
            print("副本已移到废纸篓: \(trashed.path)")
        } else {
            print("副本不存在，无需删除。")
        }
        if hasFlag("--purge-data") {
            guard hasFlag("--yes") else {
                fail("删除聊天数据需要同时传入 --yes 确认。", code: 1)
            }
            let trashed = try Safety.purgeCloneData(bundleID: bundleID)
            if trashed.isEmpty {
                print("没有找到副本数据目录。")
            } else {
                for url in trashed {
                    print("数据已移到废纸篓: \(url.path)")
                }
            }
        } else {
            print("聊天数据保留在: \(AppPaths.containerURL(for: bundleID).path)")
        }
        Safety.deleteState()
    } catch {
        fail(error.localizedDescription, code: 4)
    }
}

func commandStatus() {
    let report = Inspector.status()
    if hasFlag("--json") {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(report), let text = String(data: data, encoding: .utf8) {
            print(text)
            return
        }
    }
    printStatus(report)
}

func commandDoctor() {
    let report = Doctor.run()
    if hasFlag("--json") {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(report), let text = String(data: data, encoding: .utf8) {
            print(text)
            return
        }
    }
    for line in report.lines {
        print(line)
    }
}

func usage() {
    print("""
    微信双开助手命令行

    用法:
      wechat-dual build [--launch] [--to <副本路径>] [--bundle-id <ID>] [--name <名称>]
      wechat-dual rebuild [--launch]
      wechat-dual launch
      wechat-dual status [--json]
      wechat-dual doctor [--json]
      wechat-dual quit
      wechat-dual uninstall [--purge-data --yes]
      wechat-dual logs
      wechat-dual version

    默认路径:
      源微信: /Applications/WeChat.app
      副本:   \(AppPaths.cloneApp.path)
      数据:   \(AppPaths.containerURL().path)
      日志:   \(AppPaths.logFile.path)
    """)
}

guard let command = rawArgs.first else {
    usage()
    exit(0)
}

switch command {
case "build":
    buildClone(launch: hasFlag("--launch"))
case "rebuild":
    buildClone(launch: true)
case "launch", "open":
    commandLaunch()
case "quit", "stop":
    commandQuit()
case "status":
    commandStatus()
case "doctor":
    commandDoctor()
case "uninstall":
    commandUninstall()
case "logs":
    print("日志文件: \(AppPaths.logFile.path)")
    print(logger.tail())
case "version", "--version", "-v":
    print("wechat-dual \(AppPaths.appVersion)")
case "help", "--help", "-h":
    usage()
default:
    stderr("未知命令：\(command)")
    usage()
    exit(1)
}
