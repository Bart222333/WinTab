import Cocoa

class AboutTab {
    static func makeContentView(_ fitToContent: Bool = true, _ showFeedbackButton: Bool = true, _ centerHero: Bool = false) -> NSView {
        let appIcon = LightImageView()
        appIcon.translatesAutoresizingMaskIntoConstraints = false
        let appIconSize = NSSize(width: 128, height: 128)
        appIcon.updateContents(.cgImage(App.appIcon), appIconSize)
        appIcon.fit(128, 128)
        let appText = StackView([
            BoldLabel(App.name),
            NSTextField(labelWithString: NSLocalizedString("Version", comment: "") + " " + App.version),
            NSTextField(labelWithString: App.licence),
            HyperlinkLabel(NSLocalizedString("Website", comment: ""), Endpoints.website),
            HyperlinkLabel(NSLocalizedString("Source code", comment: ""), App.repository),
        ], .vertical)
        appText.spacing = GridView.interPadding / 2
        let rowToSeparate = 3
        appText.views[rowToSeparate].topAnchor.constraint(equalTo: appText.views[rowToSeparate - 1].bottomAnchor, constant: GridView.interPadding).isActive = true
        let appInfo = NSStackView(views: [appIcon, appText])
        appIcon.translatesAutoresizingMaskIntoConstraints = false
        appInfo.spacing = GridView.interPadding
        appInfo.alignment = .centerY
        let supportProject = makeSupportProjectButton()
        let checkUpdate = makeCheckUpdateButton()
        let actionsRow = NSStackView(views: [checkUpdate, supportProject])
        actionsRow.spacing = 10
        let rows = [[appInfo], [actionsRow]]
        let grid = GridView(rows, 0)
        if centerHero {
            grid.cell(atColumnIndex: 0, rowIndex: 0).xPlacement = .center
        }
        let supportProjectCell = grid.cell(atColumnIndex: 0, rowIndex: showFeedbackButton ? 2 : 1)
        supportProjectCell.xPlacement = .center
        if fitToContent {
            grid.fit()
        }
        return grid
    }

    static func makeCheckUpdateButton() -> NSButton {
        let button = makeButtonWithIcon(NSLocalizedString("Check for Updates…", comment: ""), #selector(WinTabUpdateChecker.checkInteractive), "arrow.triangle.2.circlepath", nil, WinTabUpdateChecker.self)
        styleSupportProjectButton(button)
        return button
    }

    static func makeSupportProjectButton() -> NSButton {
        let button = makeButtonWithIcon(NSLocalizedString("Support this project", comment: ""), App.supportProjectAction, "heart.fill", .red, App.self)
        styleSupportProjectButton(button)
        return button
    }

    private static func styleSupportProjectButton(_ button: NSButton) {
        button.bezelStyle = .rounded
        button.translatesAutoresizingMaskIntoConstraints = false
    }

    private static func makeButtonWithIcon(_ title: String, _ selector: Selector, _ symbolName: String?, _ color: NSColor? = nil, _ target: AnyObject? = nil) -> NSButton {
        let button = NSButton(title: title, target: target, action: selector)
        if #available(macOS 26.0, *), let symbolName {
            button.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
            button.imagePosition = .imageLeading
            if let color {
                button.image = button.image?.withSymbolConfiguration(.init(paletteColors: [color]))
            }
        }
        return button
    }
}

class AboutWindow: NSPanel {
    private static let contentPadding = CGFloat(24)
    static var shared: AboutWindow?
    private var usageTextView: NSTextView!

    override var canBecomeKey: Bool { SecondaryWindows.canBecomeKey }

    convenience init() {
        self.init(contentRect: NSRect(x: 0, y: 0, width: 380, height: 450), styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        setupWindow()
        setupView()
        setFrameAutosaveNameSafely("AboutWindow2")
        Self.shared = self
    }

    override func makeKeyAndOrderFront(_ sender: Any?) {
        updateUsageStats()
        super.makeKeyAndOrderFront(sender)
    }

    private func setupWindow() {
        applySecondaryWindowChrome(String(format: NSLocalizedString("About %@", comment: ""), App.name))
    }

    private func setupView() {
        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.scrollerStyle = .overlay
        let documentView = FlippedView(frame: .zero)
        documentView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = documentView
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 30
        stack.translatesAutoresizingMaskIntoConstraints = false
        let aboutView = AboutTab.makeContentView(false, false, true)
        let columnWidth = frame.width - 2 * Self.contentPadding
        usageTextView = NSTextView.makeReadOnlyMarkdownView(columnWidth)
        let acknowledgmentsView = AcknowledgmentsTab.makeContentView(columnWidth: columnWidth, shouldFit: false, verticallyStacked: true)
        acknowledgmentsView.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(aboutView)
        stack.addArrangedSubview(usageTextView)
        stack.addArrangedSubview(acknowledgmentsView)
        stack.setCustomSpacing(15, after: usageTextView)
        documentView.addSubview(stack)
        contentView = scrollView
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: documentView.topAnchor, constant: Self.contentPadding),
            stack.leadingAnchor.constraint(equalTo: documentView.leadingAnchor, constant: Self.contentPadding),
            stack.trailingAnchor.constraint(equalTo: documentView.trailingAnchor, constant: -Self.contentPadding),
            stack.bottomAnchor.constraint(equalTo: documentView.bottomAnchor, constant: -Self.contentPadding),
            documentView.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),
            aboutView.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            aboutView.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
            usageTextView.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            usageTextView.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
            acknowledgmentsView.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            acknowledgmentsView.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
        ])
    }

    private func updateUsageStats() {
        let now = Date()
        let weekCount = UsageStats.count("triggers", since: now.addingTimeInterval(-7 * 24 * 3600))
        let monthCount = UsageStats.count("triggers", since: now.addingTimeInterval(-30 * 24 * 3600))
        let yearCount = UsageStats.count("triggers", since: now.addingTimeInterval(-365 * 24 * 3600))
        let markdown = "## \(NSLocalizedString("Usage", comment: ""))\n\nYou have used WinTab:\n\u{2022} **\(weekCount)** times in the past week\n\u{2022} **\(monthCount)** times in the past month\n\u{2022} **\(yearCount)** times in the past year"
        usageTextView.textStorage!.setAttributedString(Markdown.toAttributedString(markdown))
        usageTextView.layoutManager!.ensureLayout(for: usageTextView.textContainer!)
        let usedRect = usageTextView.layoutManager!.usedRect(for: usageTextView.textContainer!)
        usageTextView.invalidateIntrinsicContentSize()
        usageTextView.fit(usedRect.width, usedRect.height)
    }

    override func close() {
        hideAppIfLastWindowIsClosed()
        super.close()
    }
}

/// 轻量级统一更新检查器：读取公开的 app-updates 清单（versions.json），源码仓库可保持私有
final class WinTabUpdateChecker: NSObject {
    private static let appKey = "WinTab"
    private static let manifestURL = URL(string: "https://raw.githubusercontent.com/Bart222333/app-updates/main/versions.json")!
    private static let lastCheckKey = "WinTab.UpdateChecker.lastCheckTimestamp"
    private static let autoCheckInterval: TimeInterval = 24 * 60 * 60
    private static var isChecking = false

    private struct Manifest: Decodable {
        let apps: [String: AppRelease]
    }

    private struct AppRelease: Decodable {
        let version: String
        let build: Int?
        let release_date: String?
        let notes: String?
        let download_url: String?
    }

    @objc static func checkInteractive() {
        check(interactive: true)
    }

    static func checkInBackgroundIfNeeded() {
        let last = UserDefaults.standard.double(forKey: lastCheckKey)
        if Date().timeIntervalSince1970 - last < autoCheckInterval { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) {
            check(interactive: false)
        }
    }

    static func check(interactive: Bool) {
        guard !isChecking else { return }
        isChecking = true

        let currentVersion = App.version
        var req = URLRequest(url: manifestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        req.setValue("WinTab/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { data, response, error in
            DispatchQueue.main.async {
                isChecking = false
                if let error {
                    if interactive {
                        showAlert(title: "检查更新失败", message: "无法连接到更新服务器：\(error.localizedDescription)")
                    }
                    return
                }
                guard let http = response as? HTTPURLResponse,
                      (200...299).contains(http.statusCode),
                      let data,
                      let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
                      let latest = manifest.apps[appKey] else {
                    if interactive {
                        showAlert(title: "检查更新失败", message: "更新清单暂不可用，请稍后重试。")
                    }
                    return
                }
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastCheckKey)
                if compareSemver(latest.version, currentVersion) > 0 {
                    showUpdateAlert(latest: latest, currentVersion: currentVersion)
                } else if interactive {
                    showAlert(title: "已是最新版本", message: "当前 WinTab v\(currentVersion) 已是最新版本。")
                }
            }
        }.resume()
    }

    private static func compareSemver(_ a: String, _ b: String) -> Int {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let va = i < pa.count ? pa[i] : 0
            let vb = i < pb.count ? pb[i] : 0
            if va != vb { return va > vb ? 1 : -1 }
        }
        return 0
    }

    private static func activateApp() {
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private static func showUpdateAlert(latest: AppRelease, currentVersion: String) {
        activateApp()
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "发现 WinTab 新版本 v\(latest.version)"
        var details = "当前版本：v\(currentVersion)\n最新版本：v\(latest.version)"
        if let date = latest.release_date, !date.isEmpty { details += "（\(date)）" }
        if let notes = latest.notes, !notes.isEmpty { details += "\n\n更新内容：\n\(notes)" }
        alert.informativeText = details
        alert.addButton(withTitle: "前往下载")
        alert.addButton(withTitle: "稍后再说")
        if alert.runModal() == .alertFirstButtonReturn,
           let urlStr = latest.download_url,
           let url = URL(string: urlStr) {
            NSWorkspace.shared.open(url)
        }
    }

    private static func showAlert(title: String, message: String) {
        activateApp()
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "好")
        alert.runModal()
    }
}
