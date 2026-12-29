import Cocoa

class AboutTab {
    static let websiteURL = "https://github.com/Bart222333/app-updates/releases"
    static let websiteDisplay = "github.com/Bart222333/app-updates/releases"

    static func makeContentView(_ fitToContent: Bool = true, _ showFeedbackButton: Bool = true, _ centerHero: Bool = false) -> NSView {
        AboutCardView()
    }

    static func makeCheckUpdateButton() -> NSButton {
        let button = BrandActionButton(
            title: NSLocalizedString("Check for Updates…", comment: ""),
            symbolName: "arrow.triangle.2.circlepath",
            target: WinTabUpdateChecker.self,
            action: #selector(WinTabUpdateChecker.checkInteractive)
        )
        return button
    }
}

/// Minimalist, centered About content view featuring the app icon, title + version capsule,
/// branded Check for Updates button, and website link.
private final class AboutCardView: NSView {
    private let glowLayer = CAGradientLayer()
    private let versionPill = NSView()
    private let versionLabel = NSTextField(labelWithString: "v\(WinTabUpdateChecker.releaseVersion)")
    private let divider = NSView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true

        glowLayer.startPoint = CGPoint(x: 0.5, y: 1.0)
        glowLayer.endPoint = CGPoint(x: 0.5, y: 0.0)
        layer?.addSublayer(glowLayer)

        let iconContainer = NSView()
        iconContainer.translatesAutoresizingMaskIntoConstraints = false
        iconContainer.wantsLayer = true
        iconContainer.shadow = {
            let s = NSShadow()
            s.shadowBlurRadius = 16
            s.shadowOffset = NSSize(width: 0, height: -5)
            s.shadowColor = NSColor.black.withAlphaComponent(0.20)
            return s
        }()

        let appIcon = LightImageView()
        appIcon.translatesAutoresizingMaskIntoConstraints = false
        let iconSize = NSSize(width: 96, height: 96)
        appIcon.updateContents(.cgImage(App.appIcon), iconSize)
        appIcon.fit(96, 96)
        iconContainer.addSubview(appIcon)

        let nameLabel = NSTextField(labelWithString: App.name)
        nameLabel.font = NSFont.systemFont(ofSize: 20, weight: .bold)
        nameLabel.textColor = .labelColor
        nameLabel.alignment = .center
        nameLabel.translatesAutoresizingMaskIntoConstraints = false

        versionPill.translatesAutoresizingMaskIntoConstraints = false
        versionPill.wantsLayer = true
        versionPill.layer?.cornerRadius = 10
        versionPill.layer?.cornerCurve = .continuous
        versionPill.layer?.borderWidth = 0.5

        versionLabel.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .medium)
        versionLabel.alignment = .center
        versionLabel.translatesAutoresizingMaskIntoConstraints = false
        versionPill.addSubview(versionLabel)

        divider.translatesAutoresizingMaskIntoConstraints = false
        divider.wantsLayer = true

        let updateButton = AboutTab.makeCheckUpdateButton()
        let websiteLink = SubtleWebsiteLink(displayText: AboutTab.websiteDisplay, urlString: AboutTab.websiteURL)

        addSubview(iconContainer)
        addSubview(nameLabel)
        addSubview(versionPill)
        addSubview(divider)
        addSubview(updateButton)
        addSubview(websiteLink)

        NSLayoutConstraint.activate([
            appIcon.topAnchor.constraint(equalTo: iconContainer.topAnchor),
            appIcon.bottomAnchor.constraint(equalTo: iconContainer.bottomAnchor),
            appIcon.leadingAnchor.constraint(equalTo: iconContainer.leadingAnchor),
            appIcon.trailingAnchor.constraint(equalTo: iconContainer.trailingAnchor),

            iconContainer.topAnchor.constraint(equalTo: topAnchor, constant: 34),
            iconContainer.centerXAnchor.constraint(equalTo: centerXAnchor),

            nameLabel.topAnchor.constraint(equalTo: iconContainer.bottomAnchor, constant: 12),
            nameLabel.centerXAnchor.constraint(equalTo: centerXAnchor),

            versionLabel.topAnchor.constraint(equalTo: versionPill.topAnchor, constant: 2.5),
            versionLabel.bottomAnchor.constraint(equalTo: versionPill.bottomAnchor, constant: -2.5),
            versionLabel.leadingAnchor.constraint(equalTo: versionPill.leadingAnchor, constant: 9),
            versionLabel.trailingAnchor.constraint(equalTo: versionPill.trailingAnchor, constant: -9),

            versionPill.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 6),
            versionPill.centerXAnchor.constraint(equalTo: centerXAnchor),

            divider.topAnchor.constraint(equalTo: versionPill.bottomAnchor, constant: 18),
            divider.centerXAnchor.constraint(equalTo: centerXAnchor),
            divider.widthAnchor.constraint(equalToConstant: 212),
            divider.heightAnchor.constraint(equalToConstant: 1),

            updateButton.topAnchor.constraint(equalTo: divider.bottomAnchor, constant: 18),
            updateButton.centerXAnchor.constraint(equalTo: centerXAnchor),
            updateButton.widthAnchor.constraint(equalToConstant: 186),
            updateButton.heightAnchor.constraint(equalToConstant: 32),

            websiteLink.topAnchor.constraint(equalTo: updateButton.bottomAnchor, constant: 12),
            websiteLink.centerXAnchor.constraint(equalTo: centerXAnchor),
            websiteLink.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -22),
        ])

        refreshAppearance()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        caTransaction {
            glowLayer.frame = CGRect(x: 0, y: bounds.height - 150, width: bounds.width, height: 150)
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshAppearance()
    }

    private func refreshAppearance() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let dark = effectiveAppearance.isDarkMode
            let topGlow = dark
                ? WinTabTheme.accentOnDark.withAlphaComponent(0.11)
                : WinTabTheme.accent.withAlphaComponent(0.08)
            glowLayer.colors = [topGlow.cgColor, NSColor.clear.cgColor]

            versionPill.layer?.backgroundColor = (dark
                ? WinTabTheme.accentOnDark.withAlphaComponent(0.13)
                : WinTabTheme.secondaryAccent.withAlphaComponent(0.07)).cgColor
            versionPill.layer?.borderColor = (dark
                ? WinTabTheme.accentOnDark.withAlphaComponent(0.24)
                : WinTabTheme.secondaryAccent.withAlphaComponent(0.16)).cgColor
            versionLabel.textColor = dark ? WinTabTheme.accentOnDark : WinTabTheme.secondaryAccent

            divider.layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(dark ? 0.25 : 0.35).cgColor
        }
    }
}

/// Branded jade-accent action button with smooth hover and press feedback.
private final class BrandActionButton: NSButton {
    private let symbolName: String
    private var isHovered = false
    private var trackingAreaRef: NSTrackingArea?

    init(title: String, symbolName: String, target: AnyObject?, action: Selector) {
        self.symbolName = symbolName
        super.init(frame: .zero)
        self.title = title
        self.target = target
        self.action = action
        self.isBordered = false
        self.bezelStyle = .regularSquare
        self.translatesAutoresizingMaskIntoConstraints = false
        self.wantsLayer = true
        self.layer?.cornerRadius = 8
        self.layer?.cornerCurve = .continuous
        self.layer?.borderWidth = 0.75
        self.imagePosition = .imageLeading
        self.imageHugsTitle = true
        refreshStyle(animated: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef { removeTrackingArea(existing) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        refreshStyle(animated: true)
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        refreshStyle(animated: true)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshStyle(animated: false)
    }

    private func refreshStyle(animated: Bool) {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let dark = effectiveAppearance.isDarkMode
            let bg: NSColor
            let border: NSColor
            let fg: NSColor
            if dark {
                bg = WinTabTheme.accentOnDark.withAlphaComponent(isHovered ? 0.26 : 0.18)
                border = WinTabTheme.accentOnDark.withAlphaComponent(isHovered ? 0.55 : 0.38)
                fg = WinTabTheme.accentOnDark
            } else {
                bg = isHovered ? WinTabTheme.accent.blended(withFraction: 0.12, of: .black) ?? WinTabTheme.accent : WinTabTheme.accent
                border = WinTabTheme.accent
                fg = .white
            }

            let applyColors = {
                self.layer?.backgroundColor = bg.cgColor
                self.layer?.borderColor = border.cgColor
            }
            if animated {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.14
                    applyColors()
                }
            } else {
                applyColors()
            }

            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 13, weight: .medium),
                .foregroundColor: fg,
            ]
            attributedTitle = NSAttributedString(string: title, attributes: attrs)
            if let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: title) {
                let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
                    .applying(.init(paletteColors: [fg]))
                image = symbol.withSymbolConfiguration(config) ?? symbol
            }
        }
    }
}

/// Subtle, refined clickable website link with hover accent highlight.
private final class SubtleWebsiteLink: NSView {
    private let urlString: String
    private let iconView = NSImageView()
    private let textLabel: NSTextField
    private var isHovered = false
    private var trackingAreaRef: NSTrackingArea?

    init(displayText: String, urlString: String) {
        self.urlString = urlString
        self.textLabel = NSTextField(labelWithString: displayText)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        iconView.translatesAutoresizingMaskIntoConstraints = false
        if let sym = NSImage(systemSymbolName: "globe", accessibilityDescription: nil) {
            iconView.image = sym.withSymbolConfiguration(.init(pointSize: 11, weight: .regular)) ?? sym
        }

        textLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .regular)
        textLabel.isEditable = false
        textLabel.isSelectable = false
        textLabel.isBezeled = false
        textLabel.drawsBackground = false
        textLabel.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView(views: [iconView, textLabel])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
        ])

        refreshColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef { removeTrackingArea(existing) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        refreshColors()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        refreshColors()
    }

    override func mouseUp(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        guard bounds.contains(pt), let url = URL(string: urlString) else { return }
        NSWorkspace.shared.open(url)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshColors()
    }

    private func refreshColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let dark = effectiveAppearance.isDarkMode
            let color: NSColor = isHovered
                ? (dark ? WinTabTheme.accentOnDark : WinTabTheme.accent)
                : .secondaryLabelColor
            textLabel.textColor = color
            iconView.contentTintColor = color
        }
    }
}

class AboutWindow: NSPanel {
    static var shared: AboutWindow?

    override var canBecomeKey: Bool { SecondaryWindows.canBecomeKey }

    convenience init() {
        self.init(contentRect: NSRect(x: 0, y: 0, width: 300, height: 302), styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        setupWindow()
        setupView()
        setFrameAutosaveNameSafely("AboutWindow3")
        Self.shared = self
    }

    private func setupWindow() {
        applySecondaryWindowChrome(String(format: NSLocalizedString("About %@", comment: ""), App.name))
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        isMovableByWindowBackground = true
    }

    private func setupView() {
        let cardView = AboutTab.makeContentView()
        contentView = cardView
        let fitting = cardView.fittingSize
        setContentSize(NSSize(width: 300, height: max(296, ceil(fitting.height))))
    }

    override func close() {
        hideAppIfLastWindowIsClosed()
        super.close()
    }
}

/// 轻量级统一更新检查器：读取公开的 app-updates 清单（versions.json），源码仓库可保持私有
final class WinTabUpdateChecker: NSObject {
    private static let primaryAppKey = "BenTab"
    private static let legacyAppKey = "WinTab"
    /// 独立发布版本号（与上游 AltTab 的 CFBundleVersion=11.12.0 隔离，避免破坏 PreferencesMigrations）
    internal static let releaseVersion = "1.1.2"
    internal static let releaseBuild = 4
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

        let currentVersion = releaseVersion
        var req = URLRequest(url: manifestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        req.setValue("BenTab/\(currentVersion)", forHTTPHeaderField: "User-Agent")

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
                      let latest = manifest.apps[primaryAppKey] ?? manifest.apps[legacyAppKey] else {
                    if interactive {
                        showAlert(title: "检查更新失败", message: "更新清单暂不可用，请稍后重试。")
                    }
                    return
                }
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastCheckKey)
                let cmp = compareSemver(latest.version, currentVersion)
                let hasUpdate = cmp > 0 || (cmp == 0 && (latest.build ?? 0) > releaseBuild)
                if hasUpdate {
                    showUpdateAlert(latest: latest, currentVersion: currentVersion)
                } else if interactive {
                    showAlert(title: "已是最新版本", message: "当前 BenTab v\(currentVersion) 已是最新版本。")
                }
            }
        }.resume()
    }

    private static func compareSemver(_ a: String, _ b: String) -> Int {
        func normalize(_ v: String) -> [Int] {
            var s = v.trimmingCharacters(in: .whitespacesAndNewlines)
            if s.hasPrefix("v") || s.hasPrefix("V") { s.removeFirst() }
            if let dash = s.firstIndex(of: "-") { s = String(s[..<dash]) }
            return s.split(separator: ".").map { Int($0) ?? 0 }
        }
        let pa = normalize(a)
        let pb = normalize(b)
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
        alert.messageText = "发现 BenTab 新版本 v\(latest.version)"
        var details = "当前版本：v\(currentVersion) (build \(releaseBuild))\n最新版本：v\(latest.version)"
        if let latestBuild = latest.build { details += " (build \(latestBuild))" }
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
