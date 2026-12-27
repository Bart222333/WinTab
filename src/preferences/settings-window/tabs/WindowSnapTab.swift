import Cocoa

/// Settings section for global window snapping and hotkey toggles, featuring a master switch
/// above a 2×3 grid of mini-screen visual cards with independent switches.
class WindowSnapTab {
    private static var masterToggle: Switch?
    private static var cards: [SnapActionCardView] = []

    private struct CardSpec {
        let action: WindowSnapper.Action
        let title: String
        let shortcut: String
    }

    static func initTab() -> NSView {
        cleanup()
        let toggle = LabelAndControl.makeSwitch("windowSnapEnabled") { _ in
            refreshCardStates()
        }
        masterToggle = toggle

        let masterRow = TableGroupView.Row(
            leftTitle: NSLocalizedString("Enable window snapping hotkeys", comment: "Window snapping settings"),
            subTitle: NSLocalizedString("Use keyboard shortcuts to snap, maximize, move across displays, or minimize the active window.", comment: "Window snapping settings"),
            rightViews: [toggle]
        )
        let masterTable = TableGroupView(width: SettingsWindow.contentWidth)
        masterTable.addRow(masterRow)

        let primarySpecs: [CardSpec] = [
            CardSpec(action: .leftHalf, title: NSLocalizedString("Left Half", comment: "Menubar option"), shortcut: "⌃⌥←"),
            CardSpec(action: .rightHalf, title: NSLocalizedString("Right Half", comment: "Menubar option"), shortcut: "⌃⌥→"),
            CardSpec(action: .maximize, title: NSLocalizedString("Maximize", comment: "Menubar option"), shortcut: "⌃⌥↩"),
            CardSpec(action: .nextDisplay, title: NSLocalizedString("Next Display", comment: "Menubar option"), shortcut: "⌃⌥⌘→"),
            CardSpec(action: .previousDisplay, title: NSLocalizedString("Previous Display", comment: "Menubar option"), shortcut: "⌃⌥⌘←"),
            CardSpec(action: .minimize, title: NSLocalizedString("Minimize Window", comment: "Menubar option"), shortcut: "⌥Q"),
        ]
        let quarterSpecs: [CardSpec] = [
            CardSpec(action: .topLeftQuarter, title: NSLocalizedString("Top Left", comment: "Menubar option"), shortcut: "⌃⌥U"),
            CardSpec(action: .topRightQuarter, title: NSLocalizedString("Top Right", comment: "Menubar option"), shortcut: "⌃⌥I"),
            CardSpec(action: .bottomLeftQuarter, title: NSLocalizedString("Bottom Left", comment: "Menubar option"), shortcut: "⌃⌥J"),
            CardSpec(action: .bottomRightQuarter, title: NSLocalizedString("Bottom Right", comment: "Menubar option"), shortcut: "⌃⌥K"),
        ]

        let primaryCards = primarySpecs.map { spec in
            SnapActionCardView(action: spec.action, title: spec.title, shortcut: spec.shortcut) {
                refreshCardStates()
            }
        }
        let quarterCards = quarterSpecs.map { spec in
            SnapActionCardView(action: spec.action, title: spec.title, shortcut: spec.shortcut) {
                refreshCardStates()
            }
        }
        cards = primaryCards + quarterCards

        let row1 = makeCardRow(Array(primaryCards[0..<3]))
        let row2 = makeCardRow(Array(primaryCards[3..<6]))
        let primaryGrid = NSStackView(views: [row1, row2])
        primaryGrid.orientation = .vertical
        primaryGrid.spacing = 12
        primaryGrid.alignment = .leading
        primaryGrid.translatesAutoresizingMaskIntoConstraints = false
        primaryGrid.widthAnchor.constraint(equalToConstant: SettingsWindow.contentWidth).isActive = true
        row1.widthAnchor.constraint(equalTo: primaryGrid.widthAnchor).isActive = true
        row2.widthAnchor.constraint(equalTo: primaryGrid.widthAnchor).isActive = true

        let quarterHeader = TableGroupView.makeText(NSLocalizedString("Quarter Screen", comment: "Window snapping settings"), bold: true)
        quarterHeader.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        quarterHeader.textColor = .secondaryLabelColor
        quarterHeader.translatesAutoresizingMaskIntoConstraints = false

        let quarterRow1 = makeCardRow(Array(quarterCards[0..<2]))
        let quarterRow2 = makeCardRow(Array(quarterCards[2..<4]))
        let quarterGrid = NSStackView(views: [quarterRow1, quarterRow2])
        quarterGrid.orientation = .vertical
        quarterGrid.spacing = 12
        quarterGrid.alignment = .leading
        quarterGrid.translatesAutoresizingMaskIntoConstraints = false
        quarterGrid.widthAnchor.constraint(equalToConstant: SettingsWindow.contentWidth).isActive = true
        quarterRow1.widthAnchor.constraint(equalTo: quarterGrid.widthAnchor).isActive = true
        quarterRow2.widthAnchor.constraint(equalTo: quarterGrid.widthAnchor).isActive = true

        refreshCardStates()

        let root = NSStackView(views: [masterTable, primaryGrid, quarterHeader, quarterGrid])
        root.orientation = .vertical
        root.spacing = 14
        root.setCustomSpacing(18, after: primaryGrid)
        root.setCustomSpacing(8, after: quarterHeader)
        root.alignment = .leading
        root.translatesAutoresizingMaskIntoConstraints = false
        return root
    }

    static func cleanup() {
        masterToggle = nil
        cards.removeAll()
    }

    private static func makeCardRow(_ rowCards: [SnapActionCardView]) -> NSStackView {
        let row = NSStackView(views: rowCards)
        row.orientation = .horizontal
        row.distribution = .fillEqually
        row.spacing = 12
        row.alignment = .top
        row.translatesAutoresizingMaskIntoConstraints = false
        return row
    }

    private static func refreshCardStates() {
        let masterOn = Preferences.windowSnapEnabled
        for card in cards {
            card.refreshVisualState(masterEnabled: masterOn)
        }
    }
}

/// One card in the 2×3 Window Snapping grid: mini-screen diagram on top, title + keycap badge +
/// independent switch on the bottom.
private final class SnapActionCardView: NSView {
    private let action: WindowSnapper.Action
    private let diagram: MiniScreenDiagramView
    private let toggle: Switch
    private let hoverOutline = NSView()
    private var isHovered = false
    private var trackingAreaRef: NSTrackingArea?

    init(action: WindowSnapper.Action, title: String, shortcut: String, onToggle: @escaping () -> Void) {
        self.action = action
        self.diagram = MiniScreenDiagramView(action: action)
        self.toggle = LabelAndControl.makeSwitch(action.preferenceKey) { _ in onToggle() }
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = TableGroupView.cardCornerRadius
        layer?.cornerCurve = .continuous

        let card = TableGroupView.makeCard()
        addSubview(card)

        hoverOutline.translatesAutoresizingMaskIntoConstraints = false
        hoverOutline.wantsLayer = true
        hoverOutline.layer?.cornerRadius = TableGroupView.cardCornerRadius
        hoverOutline.layer?.cornerCurve = .continuous
        hoverOutline.layer?.borderWidth = 1.25
        hoverOutline.alphaValue = 0
        addSubview(hoverOutline)

        diagram.translatesAutoresizingMaskIntoConstraints = false

        let titleLabel = TableGroupView.makeText(title, bold: true)
        titleLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        let badge = KeycapBadgeView(text: shortcut)
        badge.translatesAutoresizingMaskIntoConstraints = false

        let textStack = NSStackView(views: [titleLabel, badge])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 4
        textStack.translatesAutoresizingMaskIntoConstraints = false

        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        toggle.translatesAutoresizingMaskIntoConstraints = false
        toggle.setContentHuggingPriority(.required, for: .horizontal)

        let footer = NSStackView(views: [textStack, spacer, toggle])
        footer.orientation = .horizontal
        footer.alignment = .centerY
        footer.spacing = 8
        footer.translatesAutoresizingMaskIntoConstraints = false

        addSubview(diagram)
        addSubview(footer)

        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: topAnchor),
            card.leadingAnchor.constraint(equalTo: leadingAnchor),
            card.trailingAnchor.constraint(equalTo: trailingAnchor),
            card.bottomAnchor.constraint(equalTo: bottomAnchor),

            hoverOutline.topAnchor.constraint(equalTo: topAnchor),
            hoverOutline.leadingAnchor.constraint(equalTo: leadingAnchor),
            hoverOutline.trailingAnchor.constraint(equalTo: trailingAnchor),
            hoverOutline.bottomAnchor.constraint(equalTo: bottomAnchor),

            diagram.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            diagram.centerXAnchor.constraint(equalTo: centerXAnchor),
            diagram.widthAnchor.constraint(equalToConstant: 144),
            diagram.heightAnchor.constraint(equalToConstant: 82),

            footer.topAnchor.constraint(equalTo: diagram.bottomAnchor, constant: 12),
            footer.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            footer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            footer.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -13),
        ])

        updateHoverStyle(animated: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func refreshVisualState(masterEnabled: Bool) {
        let actionOn = CachedUserDefaults.bool(action.preferenceKey)
        toggle.isEnabled = masterEnabled
        diagram.isActive = masterEnabled && actionOn
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        updateHoverStyle(animated: true)
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        updateHoverStyle(animated: true)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateHoverStyle(animated: false)
    }

    private func updateHoverStyle(animated: Bool) {
        var borderCG: CGColor = WinTabTheme.accent.withAlphaComponent(0.35).cgColor
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let color = effectiveAppearance.isDarkMode ? WinTabTheme.accentOnDark : WinTabTheme.accent
            borderCG = color.withAlphaComponent(0.45).cgColor
        }
        hoverOutline.layer?.borderColor = borderCG
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                hoverOutline.animator().alphaValue = isHovered ? 1 : 0
            }
        } else {
            hoverOutline.alphaValue = isHovered ? 1 : 0
        }
    }
}

/// Compact keycap pill showing a shortcut string (e.g. `⌃⌥↩`), indexed by Settings global search.
private final class KeycapBadgeView: NSView {
    private let label: NSTextField

    init(text: String) {
        let field = NSTextField(labelWithString: text)
        field.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .medium)
        field.isEditable = false
        field.isSelectable = false
        field.isBezeled = false
        field.drawsBackground = false
        field.translatesAutoresizingMaskIntoConstraints = false
        self.label = field
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 5
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 0.5
        addSubview(field)
        NSLayoutConstraint.activate([
            field.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            field.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
        ])
        refreshColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshColors()
    }

    private func refreshColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let dark = effectiveAppearance.isDarkMode
            let bg = dark
                ? WinTabTheme.accentOnDark.withAlphaComponent(0.14)
                : WinTabTheme.secondaryAccent.withAlphaComponent(0.08)
            let border = dark
                ? WinTabTheme.accentOnDark.withAlphaComponent(0.28)
                : WinTabTheme.secondaryAccent.withAlphaComponent(0.18)
            let fg = dark
                ? WinTabTheme.accentOnDark
                : WinTabTheme.secondaryAccent
            layer?.backgroundColor = bg.cgColor
            layer?.borderColor = border.cgColor
            label.textColor = fg
        }
    }
}

/// Vector mini-screen diagram illustrating each window snapping action in WinTab's jade × indigo
/// brand palette. Automatically adapts to Light/Dark mode and dims smoothly when disabled.
private final class MiniScreenDiagramView: NSView {
    private let action: WindowSnapper.Action
    var isActive: Bool = true {
        didSet { needsDisplay = true }
    }

    init(action: WindowSnapper.Action) {
        self.action = action
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.isDarkMode
        let accent = isActive
            ? (dark ? WinTabTheme.accentOnDark : WinTabTheme.accent)
            : NSColor.tertiaryLabelColor
        let windowFill = isActive
            ? (dark ? WinTabTheme.accentOnDark.withAlphaComponent(0.28) : WinTabTheme.selectionFill.withAlphaComponent(0.92))
            : NSColor.quaternaryLabelColor.withAlphaComponent(0.22)
        let arrowColor = isActive
            ? (dark ? WinTabTheme.accentOnDark : WinTabTheme.secondaryAccent)
            : NSColor.tertiaryLabelColor

        switch action {
        case .leftHalf:
            let screen = singleScreenRect()
            drawScreenShell(in: screen, dark: dark)
            let work = workArea(in: screen)
            let leftRect = CGRect(x: work.minX, y: work.minY, width: work.width / 2 - 1.5, height: work.height)
            drawWindow(in: leftRect, fill: windowFill, border: accent, showDots: true)
        case .rightHalf:
            let screen = singleScreenRect()
            drawScreenShell(in: screen, dark: dark)
            let work = workArea(in: screen)
            let w = work.width / 2 - 1.5
            let rightRect = CGRect(x: work.maxX - w, y: work.minY, width: w, height: work.height)
            drawWindow(in: rightRect, fill: windowFill, border: accent, showDots: true)
        case .maximize:
            let screen = singleScreenRect()
            drawScreenShell(in: screen, dark: dark)
            let work = workArea(in: screen)
            drawWindow(in: work, fill: windowFill, border: accent, showDots: true)
        case .topLeftQuarter:
            let screen = singleScreenRect()
            drawScreenShell(in: screen, dark: dark)
            let work = workArea(in: screen)
            let w = work.width / 2 - 1.5
            let h = work.height / 2 - 1.5
            let rect = CGRect(x: work.minX, y: work.maxY - h, width: w, height: h)
            drawWindow(in: rect, fill: windowFill, border: accent, showDots: true)
        case .topRightQuarter:
            let screen = singleScreenRect()
            drawScreenShell(in: screen, dark: dark)
            let work = workArea(in: screen)
            let w = work.width / 2 - 1.5
            let h = work.height / 2 - 1.5
            let rect = CGRect(x: work.maxX - w, y: work.maxY - h, width: w, height: h)
            drawWindow(in: rect, fill: windowFill, border: accent, showDots: true)
        case .bottomLeftQuarter:
            let screen = singleScreenRect()
            drawScreenShell(in: screen, dark: dark)
            let work = workArea(in: screen)
            let w = work.width / 2 - 1.5
            let h = work.height / 2 - 1.5
            let rect = CGRect(x: work.minX, y: work.minY, width: w, height: h)
            drawWindow(in: rect, fill: windowFill, border: accent, showDots: true)
        case .bottomRightQuarter:
            let screen = singleScreenRect()
            drawScreenShell(in: screen, dark: dark)
            let work = workArea(in: screen)
            let w = work.width / 2 - 1.5
            let h = work.height / 2 - 1.5
            let rect = CGRect(x: work.maxX - w, y: work.minY, width: w, height: h)
            drawWindow(in: rect, fill: windowFill, border: accent, showDots: true)
        case .nextDisplay:
            let (leftScreen, rightScreen) = dualScreenRects()
            drawScreenShell(in: leftScreen, dark: dark)
            drawScreenShell(in: rightScreen, dark: dark)
            let leftWork = workArea(in: leftScreen).insetBy(dx: 7, dy: 6)
            let rightWork = workArea(in: rightScreen).insetBy(dx: 7, dy: 6)
            drawGhostWindow(in: leftWork, dark: dark)
            drawWindow(in: rightWork, fill: windowFill, border: accent, showDots: false)
            drawArrow(from: CGPoint(x: leftScreen.maxX - 4, y: leftScreen.midY),
                      to: CGPoint(x: rightScreen.minX + 4, y: rightScreen.midY),
                      color: arrowColor)
        case .previousDisplay:
            let (leftScreen, rightScreen) = dualScreenRects()
            drawScreenShell(in: leftScreen, dark: dark)
            drawScreenShell(in: rightScreen, dark: dark)
            let leftWork = workArea(in: leftScreen).insetBy(dx: 7, dy: 6)
            let rightWork = workArea(in: rightScreen).insetBy(dx: 7, dy: 6)
            drawWindow(in: leftWork, fill: windowFill, border: accent, showDots: false)
            drawGhostWindow(in: rightWork, dark: dark)
            drawArrow(from: CGPoint(x: rightScreen.minX + 4, y: rightScreen.midY),
                      to: CGPoint(x: leftScreen.maxX - 4, y: leftScreen.midY),
                      color: arrowColor)
        case .minimize:
            let screen = singleScreenRect()
            drawScreenShell(in: screen, dark: dark)
            let work = workArea(in: screen)
            let ghost = CGRect(x: work.midX - 24, y: work.midY - 8, width: 48, height: 28)
            drawGhostWindow(in: ghost, dark: dark)
            drawArrow(from: CGPoint(x: work.midX, y: ghost.minY - 1),
                      to: CGPoint(x: work.midX, y: screen.minY + 9),
                      color: arrowColor)
            // Highlighted Dock pill to indicate window minimizes into the Dock.
            let dockRect = CGRect(x: screen.midX - 18, y: screen.minY + 3, width: 36, height: 4)
            accent.setFill()
            NSBezierPath(roundedRect: dockRect, xRadius: 2, yRadius: 2).fill()
        }
    }

    private func singleScreenRect() -> CGRect {
        let w: CGFloat = 114
        let h: CGFloat = 72
        return CGRect(x: (bounds.width - w) / 2, y: (bounds.height - h) / 2, width: w, height: h)
    }

    private func dualScreenRects() -> (CGRect, CGRect) {
        let gap: CGFloat = 14
        let w: CGFloat = 62
        let h: CGFloat = 52
        let total = w * 2 + gap
        let startX = (bounds.width - total) / 2
        let y = (bounds.height - h) / 2
        return (
            CGRect(x: startX, y: y, width: w, height: h),
            CGRect(x: startX + w + gap, y: y, width: w, height: h)
        )
    }

    private func workArea(in screen: CGRect) -> CGRect {
        let topBar: CGFloat = 9
        let bottomDock: CGFloat = 10
        let sidePad: CGFloat = 4
        return CGRect(
            x: screen.minX + sidePad,
            y: screen.minY + bottomDock,
            width: screen.width - sidePad * 2,
            height: screen.height - topBar - bottomDock
        )
    }

    private func drawScreenShell(in rect: CGRect, dark: Bool) {
        let bg = dark ? NSColor.white.withAlphaComponent(0.05) : NSColor.black.withAlphaComponent(0.035)
        let border = dark ? NSColor.white.withAlphaComponent(0.16) : NSColor.black.withAlphaComponent(0.14)
        let shell = NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7)
        bg.setFill()
        shell.fill()
        border.setStroke()
        shell.lineWidth = 1
        shell.stroke()

        // Menu bar divider near the top edge.
        let barY = rect.maxY - 6.5
        let barLine = NSBezierPath()
        barLine.move(to: CGPoint(x: rect.minX + 1, y: barY))
        barLine.line(to: CGPoint(x: rect.maxX - 1, y: barY))
        border.withAlphaComponent(0.55).setStroke()
        barLine.lineWidth = 0.75
        barLine.stroke()

        // Subtle Dock pill along the bottom edge.
        let dockW = min(32, rect.width * 0.34)
        let dockRect = CGRect(x: rect.midX - dockW / 2, y: rect.minY + 3, width: dockW, height: 3.5)
        border.withAlphaComponent(0.6).setFill()
        NSBezierPath(roundedRect: dockRect, xRadius: 1.75, yRadius: 1.75).fill()
    }

    private func drawWindow(in rect: CGRect, fill: NSColor, border: NSColor, showDots: Bool) {
        let path = NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4)
        fill.setFill()
        path.fill()
        border.setStroke()
        path.lineWidth = 1.4
        path.stroke()

        guard showDots, rect.width >= 26, rect.height >= 16 else { return }
        let dotSize: CGFloat = 2.6
        let dotY = rect.maxY - 5.5
        for i in 0..<3 {
            let dotRect = CGRect(x: rect.minX + 4.5 + CGFloat(i) * 4.5, y: dotY, width: dotSize, height: dotSize)
            border.withAlphaComponent(0.75).setFill()
            NSBezierPath(ovalIn: dotRect).fill()
        }
    }

    private func drawGhostWindow(in rect: CGRect, dark: Bool) {
        let path = NSBezierPath(roundedRect: rect, xRadius: 3.5, yRadius: 3.5)
        let stroke = dark ? NSColor.white.withAlphaComponent(0.28) : NSColor.black.withAlphaComponent(0.24)
        let dash: [CGFloat] = [3, 2.5]
        path.setLineDash(dash, count: dash.count, phase: 0)
        path.lineWidth = 1
        stroke.setStroke()
        path.stroke()
    }

    private func drawArrow(from start: CGPoint, to end: CGPoint, color: NSColor) {
        let line = NSBezierPath()
        line.move(to: start)
        line.line(to: end)
        line.lineWidth = 1.6
        line.lineCapStyle = .round
        color.setStroke()
        line.stroke()

        let angle = atan2(end.y - start.y, end.x - start.x)
        let headLen: CGFloat = 5
        let spread: CGFloat = .pi / 5.5
        let head = NSBezierPath()
        head.move(to: CGPoint(x: end.x - headLen * cos(angle - spread), y: end.y - headLen * sin(angle - spread)))
        head.line(to: end)
        head.line(to: CGPoint(x: end.x - headLen * cos(angle + spread), y: end.y - headLen * sin(angle + spread)))
        head.lineWidth = 1.6
        head.lineCapStyle = .round
        head.lineJoinStyle = .round
        color.setStroke()
        head.stroke()
    }
}
