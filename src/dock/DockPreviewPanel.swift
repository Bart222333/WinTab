import Cocoa

/// The floating panel that shows a hovered app's window thumbnails above its Dock icon.
///
/// Borderless and non-activating. Each window sits inside a rounded card with its app icon + title
/// header above the aspect-preserved thumbnail. Hovering a card highlights it and switches the
/// cursor to a pointing hand; clicking focuses that exact window without activating WinTab.
final class DockPreviewPanel: NSPanel {
    static var shared: DockPreviewPanel!

    /// Click-to-focus target of a thumbnail: `(pid, windowID)`. Set by the controller before showing.
    var onThumbnailClick: ((pid_t, CGWindowID) -> Void)?
    /// Click-to-close target of a card's `×` button: `(pid, windowID)`.
    var onCloseClick: ((pid_t, CGWindowID) -> Void)?

    private static let panelCornerRadius: CGFloat = 14
    private static let cardCornerRadius: CGFloat = 10
    private static let cardInset: CGFloat = 4
    private static let thumbnailCornerRadius: CGFloat = 7
    private static let accent = WinTabTheme.accentOnDark

    private let glass = FrostedGlassEffectView()
    private var cardEntries: [(pid: pid_t, wid: CGWindowID, window: DockCapturedWindow, view: NSView)] = []
    private var currentDockIconRect: CGRect?
    private var currentScreenFrame: CGRect?

    convenience init() {
        self.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // Stay above normal windows without covering native Dock right-click context menus (.popUpMenu).
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        ignoresMouseEvents = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovable = false
        isExcludedFromWindowsMenu = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        glass.updateAppearance(cornerRadius: Self.panelCornerRadius)
        glass.layer?.cornerCurve = .continuous
        glass.layer?.borderWidth = 0.75
        glass.layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor
        contentView = glass
    }

    func show(panelFrame: CGRect, thumbnails: [(window: DockCapturedWindow, frame: CGRect)]) {
        let wasHidden = !isVisible
        setFrame(panelFrame, display: false)
        clearCardViews()
        for thumbnail in thumbnails {
            let local = localFrame(of: thumbnail.frame)
            let cardFrame = CGRect(
                x: local.minX - Self.cardInset,
                y: local.minY - Self.cardInset,
                width: local.width + Self.cardInset * 2,
                height: local.height + DockPreviewLayout.headerHeight + Self.cardInset
            )
            let card = PreviewCardView(
                frame: cardFrame,
                thumbnailRect: CGRect(x: Self.cardInset, y: Self.cardInset, width: local.width, height: local.height),
                window: thumbnail.window
            )
            card.onClick = { [onThumbnailClick] in
                onThumbnailClick?(thumbnail.window.pid, thumbnail.window.windowID)
            }
            card.onClose = { [onCloseClick] in
                onCloseClick?(thumbnail.window.pid, thumbnail.window.windowID)
            }
            glass.addSubview(card)
            cardEntries.append((pid: thumbnail.window.pid, wid: thumbnail.window.windowID, window: thumbnail.window, view: card))
        }
        if wasHidden {
            alphaValue = 0
            orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                animator().alphaValue = 1
            }
        } else {
            alphaValue = 1
            orderFrontRegardless()
        }
    }

    func removeCard(pid: pid_t, wid: CGWindowID) {
        let remaining = cardEntries.filter { !($0.pid == pid && $0.wid == wid) }.map { $0.window }
        guard !remaining.isEmpty else {
            hide()
            return
        }
        guard let screen = NSScreen.screens.first(where: { $0.frame.intersects(frame) }) ?? NSScreen.screens.first else {
            hide()
            return
        }
        var options = DockPreviewLayout.Options()
        options.thumbnailHeight = Preferences.dockPreviewSize.thumbnailHeight
        let anchor = currentDockIconRect ?? CGRect(x: frame.midX - 30, y: frame.minY - options.dockGap - 60, width: 60, height: 60)
        guard let layout = DockPreviewLayout.frames(windowSizes: remaining.map { $0.size }, dockItem: anchor, screen: currentScreenFrame ?? screen.frame, options: options) else {
            hide()
            return
        }
        let thumbnails = zip(remaining, layout.thumbnails).map { (window: $0, frame: $1) }
        show(panelFrame: layout.panel, thumbnails: thumbnails)
    }

    func setAnchor(dockIconRect: CGRect, screenFrame: CGRect) {
        currentDockIconRect = dockIconRect
        currentScreenFrame = screenFrame
    }

    func hide() {
        guard isVisible else { return }
        orderOut(nil)
        clearCardViews()
    }

    /// Thumbnail frames arrive in screen coordinates; view frames live in the panel's content view.
    private func localFrame(of screenFrame: CGRect) -> CGRect {
        CGRect(x: screenFrame.minX - frame.minX, y: screenFrame.minY - frame.minY, width: screenFrame.width, height: screenFrame.height)
    }

    private func clearCardViews() {
        for entry in cardEntries {
            entry.view.removeFromSuperview()
        }
        cardEntries.removeAll()
    }

    /// Self-contained interactive window card: subtle backdrop, app icon + single-line title,
    /// close (`×`) button, aspect-fill clipped thumbnail, frontmost forest-green accent border,
    /// and hover feedback.
    private final class PreviewCardView: NSView {
        var onClick: (() -> Void)?
        var onClose: (() -> Void)?

        private let isFrontmost: Bool
        private var isHovered = false
        private var trackingAreaRef: NSTrackingArea?
        private let closeButton: CloseButtonView

        init(frame: CGRect, thumbnailRect: CGRect, window: DockCapturedWindow) {
            self.isFrontmost = window.isFrontmost
            let closeSize: CGFloat = 16
            let headerMinY = thumbnailRect.maxY + 2
            let headerHeight = max(0, frame.height - headerMinY - 2)
            self.closeButton = CloseButtonView(frame: CGRect(
                x: thumbnailRect.maxX - closeSize,
                y: headerMinY + (headerHeight - closeSize) / 2,
                width: closeSize,
                height: closeSize
            ))
            super.init(frame: frame)
            wantsLayer = true
            layer?.cornerRadius = DockPreviewPanel.cardCornerRadius
            layer?.cornerCurve = .continuous
            layer?.masksToBounds = true

            // Header row: 15x15 app icon + single-line truncated title + close (`×`) button.
            let iconSize: CGFloat = 15
            let iconView = NSImageView(frame: CGRect(x: thumbnailRect.minX, y: headerMinY + (headerHeight - iconSize) / 2, width: iconSize, height: iconSize))
            iconView.image = window.icon
            iconView.imageScaling = .scaleProportionallyUpOrDown
            addSubview(iconView)

            let titleText = (window.title?.isEmpty == false ? window.title : window.appName) ?? "Window"
            let title = NSTextField(labelWithString: titleText)
            title.font = NSFont.systemFont(ofSize: 11.5, weight: isFrontmost ? .semibold : .medium)
            title.textColor = NSColor.white.withAlphaComponent(isFrontmost ? 0.96 : 0.84)
            title.lineBreakMode = .byTruncatingTail
            title.usesSingleLineMode = true
            title.maximumNumberOfLines = 1
            title.backgroundColor = .clear
            title.isBezeled = false
            title.isEditable = false
            title.isSelectable = false
            let titleHeight: CGFloat = 16
            let titleX = iconView.frame.maxX + 6
            let titleWidth = max(0, closeButton.frame.minX - 4 - titleX)
            title.frame = CGRect(x: titleX, y: headerMinY + (headerHeight - titleHeight) / 2, width: titleWidth, height: titleHeight)
            addSubview(title)

            closeButton.onClick = { [weak self] in
                self?.onClose?()
            }
            addSubview(closeButton)

            // Thumbnail image view: aspect-fill keeps content crisp without squashing clamped ratios.
            let imageView = NSView(frame: thumbnailRect)
            imageView.wantsLayer = true
            imageView.layer?.contents = window.image
            imageView.layer?.contentsGravity = .resizeAspectFill
            imageView.layer?.cornerRadius = DockPreviewPanel.thumbnailCornerRadius
            imageView.layer?.cornerCurve = .continuous
            imageView.layer?.masksToBounds = true
            imageView.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.25).cgColor
            imageView.layer?.borderWidth = 0.75
            imageView.layer?.borderColor = NSColor.white.withAlphaComponent(0.14).cgColor
            addSubview(imageView)

            applyVisualState()
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let existing = trackingAreaRef {
                removeTrackingArea(existing)
            }
            let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .cursorUpdate], owner: self, userInfo: nil)
            addTrackingArea(area)
            trackingAreaRef = area
        }

        override func mouseEntered(with event: NSEvent) {
            isHovered = true
            applyVisualState()
        }

        override func mouseExited(with event: NSEvent) {
            isHovered = false
            applyVisualState()
        }

        override func cursorUpdate(with event: NSEvent) {
            NSCursor.pointingHand.set()
        }

        override func mouseDown(with event: NSEvent) {
            onClick?()
        }

        private func applyVisualState() {
            let accent = DockPreviewPanel.accent
            closeButton.setCardHovered(isHovered)
            if isHovered {
                layer?.backgroundColor = accent.withAlphaComponent(0.18).cgColor
                layer?.borderWidth = 1.75
                layer?.borderColor = accent.cgColor
            } else if isFrontmost {
                layer?.backgroundColor = accent.withAlphaComponent(0.08).cgColor
                layer?.borderWidth = 1.5
                layer?.borderColor = accent.withAlphaComponent(0.9).cgColor
            } else {
                layer?.backgroundColor = NSColor.white.withAlphaComponent(0.04).cgColor
                layer?.borderWidth = 0.75
                layer?.borderColor = NSColor.white.withAlphaComponent(0.10).cgColor
            }
        }
    }

    /// Compact circular close (`×`) button in each preview card's top-right corner.
    /// Faintly visible at rest, sharpens on card hover, and turns red on direct hover.
    private final class CloseButtonView: NSView {
        var onClick: (() -> Void)?

        private var isCardHovered = false
        private var isButtonHovered = false
        private var trackingAreaRef: NSTrackingArea?

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            layer?.cornerRadius = frameRect.height / 2
            layer?.masksToBounds = true
            toolTip = "Close Window"
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        func setCardHovered(_ hovered: Bool) {
            isCardHovered = hovered
            needsDisplay = true
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let existing = trackingAreaRef {
                removeTrackingArea(existing)
            }
            let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .cursorUpdate], owner: self, userInfo: nil)
            addTrackingArea(area)
            trackingAreaRef = area
        }

        override func mouseEntered(with event: NSEvent) {
            isButtonHovered = true
            needsDisplay = true
        }

        override func mouseExited(with event: NSEvent) {
            isButtonHovered = false
            needsDisplay = true
        }

        override func cursorUpdate(with event: NSEvent) {
            NSCursor.pointingHand.set()
        }

        override func mouseDown(with event: NSEvent) {
            onClick?()
        }

        override func draw(_ dirtyRect: NSRect) {
            let bg: NSColor
            let fg: NSColor
            if isButtonHovered {
                bg = NSColor(srgbRed: 0.85, green: 0.27, blue: 0.27, alpha: 0.95)
                fg = .white
            } else if isCardHovered {
                bg = NSColor.white.withAlphaComponent(0.22)
                fg = NSColor.white.withAlphaComponent(0.95)
            } else {
                bg = NSColor.white.withAlphaComponent(0.08)
                fg = NSColor.white.withAlphaComponent(0.45)
            }
            bg.setFill()
            NSBezierPath(ovalIn: bounds.insetBy(dx: 0.5, dy: 0.5)).fill()

            let path = NSBezierPath()
            let inset: CGFloat = 4.8
            path.move(to: CGPoint(x: bounds.minX + inset, y: bounds.minY + inset))
            path.line(to: CGPoint(x: bounds.maxX - inset, y: bounds.maxY - inset))
            path.move(to: CGPoint(x: bounds.maxX - inset, y: bounds.minY + inset))
            path.line(to: CGPoint(x: bounds.minX + inset, y: bounds.maxY - inset))
            path.lineWidth = 1.4
            path.lineCapStyle = .round
            fg.setStroke()
            path.stroke()
        }
    }
}
