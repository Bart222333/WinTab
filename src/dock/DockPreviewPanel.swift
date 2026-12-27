import Cocoa

/// The floating panel that shows a hovered app's window thumbnails above its Dock icon.
///
/// Borderless and non-activating. Uses native Liquid Glass (`NSGlassEffectView`) on macOS 26+
/// with semantic `.labelColor` text so titles adapt to light and dark wallpapers automatically.
/// The frontmost window is marked with a subtle jade dot beside its title; only the hovered card
/// lights up with a 1.75pt jade glow border, micro-lift, and a 22×22pt close button fading in.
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
    private static let hoverDuration: CFTimeInterval = 0.14
    private static let reflowDuration: CFTimeInterval = 0.18
    private static let adaptiveAccent = NSColor(name: nil) { appearance in
        appearance.isDarkMode ? WinTabTheme.accentOnDark : WinTabTheme.accent
    }

    private let backdrop: EffectView
    private var cardEntries: [(pid: pid_t, wid: CGWindowID, window: DockCapturedWindow, view: PreviewCardView)] = []
    private var currentDockIconRect: CGRect?
    private var currentScreenFrame: CGRect?

    convenience init() {
        self.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    }

    override init(contentRect: NSRect, styleMask style: NSWindow.StyleMask, backing backingStoreType: NSWindow.BackingStoreType, defer flag: Bool) {
        self.backdrop = Self.makeBackdropView()
        super.init(contentRect: contentRect, styleMask: style, backing: backingStoreType, defer: flag)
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
        contentView = backdrop
    }

    private static func makeBackdropView() -> EffectView {
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.style = .regular
            glass.contentView = NSView()
            glass.wantsLayer = true
            glass.layer?.masksToBounds = true
            glass.layer?.cornerCurve = .continuous
            glass.updateAppearance(cornerRadius: panelCornerRadius)
            return glass
        }
        let frosted = FrostedGlassEffectView()
        frosted.updateAppearance(cornerRadius: panelCornerRadius)
        frosted.layer?.cornerCurve = .continuous
        frosted.layer?.borderWidth = 0.75
        frosted.layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor
        return frosted
    }

    func show(panelFrame: CGRect, thumbnails: [(window: DockCapturedWindow, frame: CGRect)]) {
        let wasHidden = !isVisible
        setFrame(panelFrame, display: false)
        backdrop.updateAppearance(cornerRadius: Self.panelCornerRadius)
        clearCardViews()
        for thumbnail in thumbnails {
            let cardFrame = cardFrame(for: thumbnail.frame, inPanel: panelFrame)
            let card = PreviewCardView(frame: cardFrame, window: thumbnail.window)
            card.onClick = { [onThumbnailClick] in
                onThumbnailClick?(thumbnail.window.pid, thumbnail.window.windowID)
            }
            card.onClose = { [onCloseClick] in
                onCloseClick?(thumbnail.window.pid, thumbnail.window.windowID)
            }
            backdrop.hostView.addSubview(card)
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
        guard let removedIndex = cardEntries.firstIndex(where: { $0.pid == pid && $0.wid == wid }) else { return }
        let removedEntry = cardEntries.remove(at: removedIndex)
        guard !cardEntries.isEmpty else {
            removedEntry.view.removeFromSuperview()
            hide()
            return
        }
        guard let screen = NSScreen.screens.first(where: { $0.frame.intersects(frame) }) ?? NSScreen.screens.first else {
            removedEntry.view.removeFromSuperview()
            hide()
            return
        }
        var options = DockPreviewLayout.Options()
        options.thumbnailHeight = Preferences.dockPreviewSize.thumbnailHeight
        let anchor = currentDockIconRect ?? CGRect(x: frame.midX - 30, y: frame.minY - options.dockGap - 60, width: 60, height: 60)
        let remainingWindows = cardEntries.map { $0.window }
        guard let layout = DockPreviewLayout.frames(windowSizes: remainingWindows.map { $0.size }, dockItem: anchor, screen: currentScreenFrame ?? screen.frame, options: options) else {
            removedEntry.view.removeFromSuperview()
            hide()
            return
        }
        let targetPanelFrame = layout.panel
        let targetCardFrames = layout.thumbnails.map { cardFrame(for: $0, inPanel: targetPanelFrame) }
        let remainingViews = cardEntries.map { $0.view }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Self.reflowDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            context.allowsImplicitAnimation = true
            removedEntry.view.animator().alphaValue = 0
            self.animator().setFrame(targetPanelFrame, display: true)
            for (view, targetFrame) in zip(remainingViews, targetCardFrames) {
                view.animator().frame = targetFrame
            }
        }, completionHandler: { [weak removedView = removedEntry.view] in
            removedView?.removeFromSuperview()
        })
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

    /// Converts a screen-space thumbnail rect into the card's frame inside the panel's host view.
    private func cardFrame(for screenThumbnailFrame: CGRect, inPanel panelFrame: CGRect) -> CGRect {
        let localX = screenThumbnailFrame.minX - panelFrame.minX
        let localY = screenThumbnailFrame.minY - panelFrame.minY
        return CGRect(
            x: localX - Self.cardInset,
            y: localY - Self.cardInset,
            width: screenThumbnailFrame.width + Self.cardInset * 2,
            height: screenThumbnailFrame.height + DockPreviewLayout.headerHeight + Self.cardInset
        )
    }

    private func clearCardViews() {
        for entry in cardEntries {
            entry.view.removeFromSuperview()
        }
        cardEntries.removeAll()
    }

    /// Interactive window preview card: single-line semantic title (with a jade dot for the
    /// frontmost window), 22×22pt fade-in close button, aspect-fill thumbnail, and hover-only
    /// 1.75pt jade glow + micro-lift.
    private final class PreviewCardView: NSView {
        var onClick: (() -> Void)?
        var onClose: (() -> Void)?

        private static let closeHitSize: CGFloat = 22
        private static let frontmostDotSize: CGFloat = 6

        private let isFrontmost: Bool
        private var isHovered = false
        private var trackingAreaRef: NSTrackingArea?
        private let frontmostDot: NSView?
        private let titleLabel: NSTextField
        private let closeButton: CloseButtonView
        private let imageView: NSView

        init(frame: CGRect, window: DockCapturedWindow) {
            self.isFrontmost = window.isFrontmost
            if window.isFrontmost {
                let dot = NSView(frame: .zero)
                dot.wantsLayer = true
                dot.layer?.cornerRadius = Self.frontmostDotSize / 2
                self.frontmostDot = dot
            } else {
                self.frontmostDot = nil
            }

            let titleText = (window.title?.isEmpty == false ? window.title : window.appName) ?? "Window"
            let title = NSTextField(labelWithString: titleText)
            title.font = NSFont.systemFont(ofSize: 11.5, weight: window.isFrontmost ? .semibold : .medium)
            title.textColor = window.isFrontmost ? .labelColor : NSColor.labelColor.withAlphaComponent(0.84)
            title.lineBreakMode = .byTruncatingTail
            title.usesSingleLineMode = true
            title.maximumNumberOfLines = 1
            title.backgroundColor = .clear
            title.isBezeled = false
            title.isEditable = false
            title.isSelectable = false
            self.titleLabel = title

            self.closeButton = CloseButtonView(frame: .zero)
            self.closeButton.alphaValue = 0

            let img = NSView(frame: .zero)
            img.wantsLayer = true
            img.layer?.contents = window.image
            img.layer?.contentsGravity = .resizeAspectFill
            img.layer?.cornerRadius = DockPreviewPanel.thumbnailCornerRadius
            img.layer?.cornerCurve = .continuous
            img.layer?.masksToBounds = true
            img.layer?.borderWidth = 0.75
            self.imageView = img

            super.init(frame: frame)
            wantsLayer = true
            layer?.cornerRadius = DockPreviewPanel.cardCornerRadius
            layer?.cornerCurve = .continuous
            layer?.masksToBounds = false

            if let dot = frontmostDot {
                addSubview(dot)
            }
            addSubview(titleLabel)
            closeButton.onClick = { [weak self] in
                self?.onClose?()
            }
            addSubview(closeButton)
            addSubview(imageView)

            layoutSubviews()
            applyVisualState(animated: false)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layout() {
            super.layout()
            layoutSubviews()
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            applyVisualState(animated: false)
        }

        private func layoutSubviews() {
            let inset = DockPreviewPanel.cardInset
            let thumbWidth = max(0, bounds.width - inset * 2)
            let thumbHeight = max(0, bounds.height - DockPreviewLayout.headerHeight - inset)
            let thumbRect = CGRect(x: inset, y: inset, width: thumbWidth, height: thumbHeight)
            imageView.frame = thumbRect

            let headerMinY = thumbRect.maxY + 1
            let headerHeight = max(0, bounds.height - headerMinY - 1)
            let closeY = headerMinY + (headerHeight - Self.closeHitSize) / 2
            closeButton.frame = CGRect(x: thumbRect.maxX - Self.closeHitSize + 2, y: closeY, width: Self.closeHitSize, height: Self.closeHitSize)

            var titleX = thumbRect.minX + 2
            if let dot = frontmostDot {
                let dotY = headerMinY + (headerHeight - Self.frontmostDotSize) / 2
                dot.frame = CGRect(x: titleX, y: dotY, width: Self.frontmostDotSize, height: Self.frontmostDotSize)
                titleX = dot.frame.maxX + 6
            }
            let titleHeight: CGFloat = 16
            let titleMaxX = closeButton.frame.minX - 2
            let titleWidth = max(0, titleMaxX - titleX)
            titleLabel.frame = CGRect(x: titleX, y: headerMinY + (headerHeight - titleHeight) / 2, width: titleWidth, height: titleHeight)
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
            applyVisualState(animated: true)
        }

        override func mouseExited(with event: NSEvent) {
            isHovered = false
            applyVisualState(animated: true)
        }

        override func cursorUpdate(with event: NSEvent) {
            NSCursor.pointingHand.set()
        }

        override func mouseDown(with event: NSEvent) {
            onClick?()
        }

        private func applyVisualState(animated: Bool) {
            var accentCG: CGColor = WinTabTheme.accentOnDark.cgColor
            var cardBgCG: CGColor = NSColor.clear.cgColor
            var cardBorderCG: CGColor = NSColor.clear.cgColor
            var thumbBgCG: CGColor = NSColor.black.withAlphaComponent(0.18).cgColor
            var thumbBorderCG: CGColor = NSColor.separatorColor.cgColor

            effectiveAppearance.performAsCurrentDrawingAppearance {
                let accent = DockPreviewPanel.adaptiveAccent
                accentCG = accent.cgColor
                if isHovered {
                    cardBgCG = accent.withAlphaComponent(0.14).cgColor
                    cardBorderCG = accent.cgColor
                } else {
                    cardBgCG = NSColor.labelColor.withAlphaComponent(0.035).cgColor
                    cardBorderCG = NSColor.separatorColor.withAlphaComponent(0.28).cgColor
                }
                thumbBgCG = NSColor.black.withAlphaComponent(0.18).cgColor
                thumbBorderCG = NSColor.separatorColor.withAlphaComponent(0.32).cgColor
            }

            frontmostDot?.layer?.backgroundColor = accentCG
            imageView.layer?.backgroundColor = thumbBgCG
            imageView.layer?.borderColor = thumbBorderCG

            let borderWidth: CGFloat = isHovered ? 1.75 : 0.75
            let transform = isHovered ? CATransform3DMakeTranslation(0, 2, 0) : CATransform3DIdentity
            let shadowOpacity: Float = isHovered ? 0.28 : 0

            let applyLayerChanges = {
                self.layer?.backgroundColor = cardBgCG
                self.layer?.borderWidth = borderWidth
                self.layer?.borderColor = cardBorderCG
                self.layer?.transform = transform
                self.layer?.shadowColor = accentCG
                self.layer?.shadowRadius = 7
                self.layer?.shadowOffset = .zero
                self.layer?.shadowOpacity = shadowOpacity
            }

            if animated {
                CATransaction.begin()
                CATransaction.setAnimationDuration(DockPreviewPanel.hoverDuration)
                CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
                applyLayerChanges()
                CATransaction.commit()

                NSAnimationContext.runAnimationGroup { context in
                    context.duration = DockPreviewPanel.hoverDuration
                    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    closeButton.animator().alphaValue = isHovered ? 1 : 0
                }
            } else {
                caTransaction(applyLayerChanges)
                closeButton.alphaValue = isHovered ? 1 : 0
            }
        }
    }

    /// 22×22pt hit-target circular close (`×`) button in each preview card's top-right corner.
    /// Hidden at rest, fades in on card hover, and turns red on direct hover.
    private final class CloseButtonView: NSView {
        var onClick: (() -> Void)?

        private static let visualDiameter: CGFloat = 16
        private var isButtonHovered = false
        private var trackingAreaRef: NSTrackingArea?

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            toolTip = NSLocalizedString("Close window", comment: "")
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
            guard alphaValue > 0.05 else {
                super.mouseDown(with: event)
                return
            }
            onClick?()
        }

        override func draw(_ dirtyRect: NSRect) {
            let circleRect = CGRect(
                x: (bounds.width - Self.visualDiameter) / 2,
                y: (bounds.height - Self.visualDiameter) / 2,
                width: Self.visualDiameter,
                height: Self.visualDiameter
            )
            let bg: NSColor
            let fg: NSColor
            if isButtonHovered {
                bg = NSColor(srgbRed: 0.86, green: 0.27, blue: 0.27, alpha: 0.96)
                fg = .white
            } else {
                bg = NSColor.labelColor.withAlphaComponent(0.16)
                fg = NSColor.labelColor.withAlphaComponent(0.9)
            }
            bg.setFill()
            NSBezierPath(ovalIn: circleRect).fill()

            let path = NSBezierPath()
            let inset: CGFloat = 4.6
            path.move(to: CGPoint(x: circleRect.minX + inset, y: circleRect.minY + inset))
            path.line(to: CGPoint(x: circleRect.maxX - inset, y: circleRect.maxY - inset))
            path.move(to: CGPoint(x: circleRect.maxX - inset, y: circleRect.minY + inset))
            path.line(to: CGPoint(x: circleRect.minX + inset, y: circleRect.maxY - inset))
            path.lineWidth = 1.4
            path.lineCapStyle = .round
            fg.setStroke()
            path.stroke()
        }
    }
}
