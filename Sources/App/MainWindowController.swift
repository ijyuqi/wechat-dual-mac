import AppKit

final class MainWindowController: NSWindowController {
    private let logger = Logger()
    private let sourceLabel = NSTextField(wrappingLabelWithString: "")
    private let cloneLabel = NSTextField(wrappingLabelWithString: "")
    private let dataLabel = NSTextField(wrappingLabelWithString: "")
    private let messageLabel = NSTextField(wrappingLabelWithString: "")
    private let phaseLabel = NSTextField(wrappingLabelWithString: "")
    private let progress = NSProgressIndicator()
    private let primaryButton = NSButton(title: "创建并启动", target: nil, action: nil)
    private let rebuildButton = NSButton(title: "重建副本", target: nil, action: nil)
    private let quitButton = NSButton(title: "退出双开微信", target: nil, action: nil)
    private let dataButton = NSButton(title: "打开数据目录", target: nil, action: nil)
    private let logsButton = NSButton(title: "查看日志", target: nil, action: nil)
    private let uninstallButton = NSButton(title: "卸载副本", target: nil, action: nil)
    private var timer: Timer?
    private var busy = false
    private var currentReport: StatusReport?

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 580, height: 460),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "微信双开助手"
        window.minSize = NSSize(width: 520, height: 420)
        window.center()
        super.init(window: window)
        buildUI()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        timer?.invalidate()
    }

    // MARK: - UI

    private func buildUI() {
        guard let window, let content = window.contentView else { return }

        let title = NSTextField(labelWithString: "微信双开")
        title.font = NSFont.systemFont(ofSize: 24, weight: .semibold)
        title.textColor = .labelColor

        let subtitle = NSTextField(wrappingLabelWithString: "不会修改原微信；副本有自己的 Bundle ID、登录和聊天记录。首次启动请用第二个微信号扫码。")
        subtitle.font = NSFont.systemFont(ofSize: 12)
        subtitle.textColor = .secondaryLabelColor

        for label in [sourceLabel, cloneLabel, dataLabel, messageLabel, phaseLabel] {
            label.font = NSFont.systemFont(ofSize: 12)
            label.textColor = .secondaryLabelColor
            label.maximumNumberOfLines = 0
            label.lineBreakMode = .byWordWrapping
        }
        messageLabel.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        messageLabel.textColor = .labelColor
        phaseLabel.isHidden = true

        progress.style = .bar
        progress.isIndeterminate = false
        progress.minValue = 0
        progress.maxValue = 100
        progress.doubleValue = 0
        progress.isHidden = true

        primaryButton.target = self
        primaryButton.action = #selector(primaryAction)
        primaryButton.keyEquivalent = "\r"
        primaryButton.bezelStyle = .rounded

        rebuildButton.target = self
        rebuildButton.action = #selector(rebuildAction)
        rebuildButton.bezelStyle = .rounded

        quitButton.target = self
        quitButton.action = #selector(quitAction)
        quitButton.bezelStyle = .rounded

        dataButton.target = self
        dataButton.action = #selector(openDataAction)
        dataButton.bezelStyle = .rounded

        logsButton.target = self
        logsButton.action = #selector(openLogsAction)
        logsButton.bezelStyle = .rounded

        uninstallButton.target = self
        uninstallButton.action = #selector(uninstallAction)
        uninstallButton.bezelStyle = .rounded

        let primaryRow = NSStackView(views: [primaryButton, rebuildButton])
        primaryRow.orientation = .horizontal
        primaryRow.spacing = 10
        primaryRow.distribution = .fillEqually

        let secondaryRow = NSStackView(views: [quitButton, dataButton, logsButton])
        secondaryRow.orientation = .horizontal
        secondaryRow.spacing = 10
        secondaryRow.distribution = .fillEqually

        let stack = NSStackView(views: [
            title,
            subtitle,
            sourceLabel,
            cloneLabel,
            dataLabel,
            messageLabel,
            progress,
            phaseLabel,
            primaryRow,
            secondaryRow,
            uninstallButton,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 22),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -22),
            primaryRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            secondaryRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            subtitle.widthAnchor.constraint(equalTo: stack.widthAnchor),
            sourceLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            cloneLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            dataLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            messageLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            phaseLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            progress.widthAnchor.constraint(equalTo: stack.widthAnchor),
            uninstallButton.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }

    // MARK: - Refresh

    private func refresh() {
        guard !busy else { return }
        let report = Inspector.status()
        currentReport = report

        sourceLabel.stringValue = report.sourceFound
            ? "原微信：\(report.sourceVersion) (\(report.sourceBuild)) · \(report.sourceIsAppStore ? "App Store 版" : "官网版")"
            : "原微信：未找到。请先从 App Store 安装微信。"
        cloneLabel.stringValue = report.cloneExists
            ? "副本：\(report.clonePath)\nBundle ID：\(report.cloneBundleID.isEmpty ? "无法读取" : report.cloneBundleID)"
            : "副本：尚未创建。"
        dataLabel.stringValue = "数据：\(report.dataPath)（\(report.dataExists ? "已创建" : "尚未创建")）"
        messageLabel.stringValue = report.message
        messageLabel.textColor = report.cloneState == .broken || report.cloneState == .needsRebuild
            ? .systemOrange
            : .labelColor

        let primaryTitle: String
        switch report.cloneState {
        case .missing:
            primaryTitle = "创建并启动"
        case .needsRebuild:
            primaryTitle = "重建并启动"
        case .running:
            primaryTitle = "切换到双开微信"
        case .broken:
            primaryTitle = "重新创建"
        case .ready:
            primaryTitle = "启动双开微信"
        }
        primaryButton.title = primaryTitle
        primaryButton.isEnabled = report.sourceFound || report.cloneExists
        rebuildButton.isEnabled = report.cloneExists && !report.cloneRunning
        quitButton.isEnabled = report.cloneRunning
        dataButton.isEnabled = report.dataExists
        uninstallButton.isEnabled = report.cloneExists || report.dataExists
    }

    private func setBusy(_ value: Bool, phase: String = "") {
        busy = value
        for button in [primaryButton, rebuildButton, quitButton, dataButton, logsButton, uninstallButton] {
            button.isEnabled = !value
        }
        progress.isHidden = !value
        phaseLabel.isHidden = !value
        if value {
            progress.doubleValue = 0
            phaseLabel.stringValue = phase
            messageLabel.stringValue = "正在处理，请稍候…"
            messageLabel.textColor = .labelColor
        } else {
            refresh()
        }
    }

    private func updateProgress(_ value: BuildProgress) {
        progress.isHidden = false
        phaseLabel.isHidden = false
        if let fraction = value.fraction {
            progress.doubleValue = max(0, min(100, fraction * 100))
        }
        phaseLabel.stringValue = "\(value.phase)：\(value.detail)"
    }

    private func startBuild(autoLaunch: Bool) {
        guard !busy else { return }
        let source: WeChatSource
        do {
            source = try WeChatSource.locate()
        } catch {
            showError(error)
            return
        }
        if Launcher.isRunning(clonePath: AppPaths.cloneApp) {
            showSimpleAlert(title: "微信双开正在运行", message: "请先退出微信双开，再重建副本。原微信不受影响。")
            return
        }
        setBusy(true, phase: "准备…")

        DispatchQueue.global(qos: .userInitiated).async {
            let builder = CloneBuilder(logger: self.logger)
            do {
                let result = try builder.build(source: source) { progress in
                    DispatchQueue.main.async { self.updateProgress(progress) }
                }
                DispatchQueue.main.async {
                    self.setBusy(false)
                    self.messageLabel.stringValue = "副本已就绪：\(result.cloneURL.path)"
                    self.refresh()
                    if autoLaunch {
                        self.launchClone()
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.setBusy(false)
                    self.showError(error)
                }
            }
        }
    }

    private func launchClone() {
        if Launcher.isRunning(clonePath: AppPaths.cloneApp) {
            try? Launcher.open(clonePath: AppPaths.cloneApp)
            refresh()
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try Launcher.open(clonePath: AppPaths.cloneApp)
                let ok = Launcher.waitForLaunch(clonePath: AppPaths.cloneApp)
                DispatchQueue.main.async {
                    if ok {
                        self.messageLabel.stringValue = "微信双开已启动。首次使用请用第二个微信号扫码登录。"
                        self.refresh()
                    } else {
                        self.showSimpleAlert(
                            title: "启动失败",
                            message: "副本已创建，但 25 秒内没有观察到进程。\n请查看日志：\(AppPaths.logFile.path)"
                        )
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.showError(error)
                }
            }
        }
    }

    private func quitClone() {
        guard Launcher.isRunning(clonePath: AppPaths.cloneApp) else {
            refresh()
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try Launcher.quit(clonePath: AppPaths.cloneApp)
                DispatchQueue.main.async {
                    self.messageLabel.stringValue = "微信双开已退出。原微信不受影响。"
                    self.refresh()
                }
            } catch {
                DispatchQueue.main.async { self.showError(error) }
            }
        }
    }

    func beginAutomaticBuild() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            self.startBuild(autoLaunch: true)
        }
    }

    // MARK: - Actions

    @objc private func primaryAction() {
        guard let report = currentReport else {
            refresh()
            return
        }
        switch report.cloneState {
        case .ready, .running:
            launchClone()
        case .missing, .needsRebuild:
            startBuild(autoLaunch: true)
        case .broken:
            if report.cloneExists && report.cloneBundleID != AppPaths.cloneBundleID {
                showSimpleAlert(
                    title: "目标位置已被占用",
                    message: "目标位置已存在另一个应用（Bundle ID: \(report.cloneBundleID.isEmpty ? "无法读取" : report.cloneBundleID)）。\n为避免覆盖，已停止。请移走它或换一个目标路径。"
                )
            } else {
                startBuild(autoLaunch: true)
            }
        }
    }

    @objc private func rebuildAction() {
        guard !busy else { return }
        if Launcher.isRunning(clonePath: AppPaths.cloneApp) {
            let alert = NSAlert()
            alert.messageText = "重建副本前需要退出微信双开"
            alert.informativeText = "原微信可以继续运行。退出副本不会影响聊天记录，重建后可能需要重新扫码。"
            alert.addButton(withTitle: "退出并重建")
            alert.addButton(withTitle: "取消")
            alert.alertStyle = .warning
            if alert.runModal() == .alertFirstButtonReturn {
                setBusy(true, phase: "正在退出旧副本…")
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        try Launcher.quit(clonePath: AppPaths.cloneApp)
                        DispatchQueue.main.async {
                            self.busy = false
                            self.startBuild(autoLaunch: true)
                        }
                    } catch {
                        DispatchQueue.main.async {
                            self.setBusy(false)
                            self.showError(error)
                        }
                    }
                }
            }
        } else {
            startBuild(autoLaunch: true)
        }
    }

    @objc private func quitAction() {
        guard !busy else { return }
        let alert = NSAlert()
        alert.messageText = "退出微信双开？"
        alert.informativeText = "只会退出副本，原微信不受影响。聊天记录保存在独立容器中。"
        alert.addButton(withTitle: "退出")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn {
            quitClone()
        }
    }

    @objc private func openDataAction() {
        let container = AppPaths.containerURL()
        let data = container.appendingPathComponent("Data", isDirectory: true)
        let target = FileManager.default.fileExists(atPath: data.path) ? data : container
        guard FileManager.default.fileExists(atPath: target.path) else {
            showSimpleAlert(title: "数据目录尚未创建", message: "副本登录后会在 \(container.path) 下创建数据。")
            return
        }
        NSWorkspace.shared.open(target)
    }

    @objc private func openLogsAction() {
        if FileManager.default.fileExists(atPath: AppPaths.logFile.path) {
            NSWorkspace.shared.open(AppPaths.logFile)
        } else {
            NSWorkspace.shared.open(AppPaths.logDirectory)
        }
    }

    @objc private func uninstallAction() {
        guard !busy else { return }
        if Launcher.isRunning(clonePath: AppPaths.cloneApp) {
            showSimpleAlert(title: "微信双开正在运行", message: "请先退出微信双开，再卸载。原微信不受影响。")
            return
        }
        let alert = NSAlert()
        alert.messageText = "卸载微信双开副本"
        alert.informativeText = "原微信不会被删除或修改。请选择是否同时删除副本的聊天记录。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "仅删除应用（保留聊天记录）")
        alert.addButton(withTitle: "删除应用和聊天记录")
        alert.addButton(withTitle: "取消")
        let response = alert.runModal()
        if response == .alertThirdButtonReturn { return }

        do {
            if let trashed = try Safety.removeCloneApp() {
                messageLabel.stringValue = "副本已移到废纸篓：\(trashed.path)"
            }
            if response == .alertSecondButtonReturn {
                let trashed = try Safety.purgeCloneData()
                messageLabel.stringValue = trashed.isEmpty
                    ? "副本已删除，未找到独立数据目录。"
                    : "副本和聊天数据已移到废纸篓。"
            }
            Safety.deleteState()
            refresh()
        } catch {
            showError(error)
        }
    }

    // MARK: - Alerts

    private func showSimpleAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    private func showError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "操作失败"
        alert.informativeText = "\(error.localizedDescription)\n\n日志：\(AppPaths.logFile.path)"
        alert.alertStyle = .critical
        alert.addButton(withTitle: "好")
        alert.addButton(withTitle: "查看日志")
        if alert.runModal() == .alertSecondButtonReturn {
            openLogsAction()
        }
    }
}
