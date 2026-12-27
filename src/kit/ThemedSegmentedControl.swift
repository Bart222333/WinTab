import Cocoa

/// Paints the selected segment with `WinTabTheme.accent` instead of the system accent, so every
/// selection in WinTab carries the icon's deep green. `NSSegmentedControl` exposes no segment-rect
/// API, so the theming happens in the cell's per-segment draw hook: the system pill and content are
/// drawn first, the themed pill is painted over them, and the segment's symbol + label are redrawn
/// in white on top.
final class ThemedSegmentedCell: NSSegmentedCell {
    private static let pillRadius: CGFloat = 5
    private static let iconGap: CGFloat = 4

    override func drawSegment(_ segment: Int, inFrame frame: NSRect, with controlView: NSView) {
        if isSelected(forSegment: segment) {
            // Skip `super.drawSegment` for selected segments: macOS paints a bright blue system
            // highlight/focus ring beneath the segment that bleeds outside our inset pill.
            let pill = frame.insetBy(dx: 0.5, dy: 0.5)
            let path = NSBezierPath(roundedRect: pill, xRadius: Self.pillRadius, yRadius: Self.pillRadius)
            WinTabTheme.accent.setFill()
            path.fill()
            drawContent(of: segment, in: pill)
            return
        }
        super.drawSegment(segment, inFrame: frame, with: controlView)
    }

    private func drawContent(of segment: Int, in rect: NSRect) {
        let image = image(forSegment: segment)
        let label = label(forSegment: segment) ?? ""
        let font = NSFont.systemFont(ofSize: 11, weight: .medium)
        let attributed = NSAttributedString(string: label,
                                            attributes: [.font: font, .foregroundColor: NSColor.white])
        let textSize = label.isEmpty ? .zero : attributed.size()
        let imageSize = image?.size ?? .zero
        let gap = image == nil ? 0 : Self.iconGap
        let totalWidth = textSize.width + gap + imageSize.width
        var x = rect.midX - totalWidth / 2
        if let image {
            tintedWhite(image).draw(in: CGRect(x: x, y: rect.midY - imageSize.height / 2,
                                               width: imageSize.width, height: imageSize.height))
            x += imageSize.width + gap
        }
        if !label.isEmpty {
            attributed.draw(at: CGPoint(x: x, y: rect.midY - textSize.height / 2))
        }
    }

    /// Template symbols ship black; the themed pill is dark, so tint the copy white.
    private func tintedWhite(_ image: NSImage) -> NSImage {
        let copy = image.copy() as! NSImage
        copy.isTemplate = true
        copy.lockFocus()
        NSColor.white.set()
        NSRect(origin: .zero, size: copy.size).fill(using: .sourceAtop)
        copy.unlockFocus()
        return copy
    }
}

/// `NSSegmentedControl` whose cell is `ThemedSegmentedCell`, so selected segments render in the
/// WinTab accent. Created by `LabelAndControl.makeSegmentedControl`.
final class ThemedSegmentedControl: NSSegmentedControl {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        cell = ThemedSegmentedCell()
        focusRingType = .none
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        cell = ThemedSegmentedCell()
        focusRingType = .none
    }
}

/// Hand-drawn WinTab-accent switch. `NSSwitch` renders through an internal path that bypasses
/// `draw(_:)` in windowed contexts, so subclassing `NSSwitch` always showed the system
/// `controlAccentColor`. A borderless `.toggle` `NSButton` backed by explicit `CALayer`s keeps the
/// theme deterministic while animating the knob slide and track color crossfade over 0.15s.
final class ThemedSwitch: NSButton {
    private static let animationDuration: CFTimeInterval = 0.15

    private let trackLayer = CALayer()
    private let knobLayer = CALayer()

    override var state: NSControl.StateValue {
        didSet {
            guard state != oldValue else { return }
            updateLayers(animated: window != nil && bounds.width > 0)
        }
    }

    override var isEnabled: Bool {
        didSet {
            alphaValue = isEnabled ? 1.0 : 0.45
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        commonSetup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonSetup()
    }

    private func commonSetup() {
        setButtonType(.toggle)
        isBordered = false
        title = ""
        wantsLayer = true
        trackLayer.masksToBounds = true
        knobLayer.backgroundColor = NSColor.white.cgColor
        knobLayer.shadowColor = NSColor.black.cgColor
        knobLayer.shadowOpacity = 0.22
        knobLayer.shadowRadius = 1.5
        knobLayer.shadowOffset = CGSize(width: 0, height: -0.5)
        layer?.addSublayer(trackLayer)
        layer?.addSublayer(knobLayer)
    }

    override func layout() {
        super.layout()
        updateLayers(animated: false)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateLayers(animated: false)
    }

    override func draw(_ dirtyRect: NSRect) {
        // Rendered via `trackLayer` and `knobLayer`.
    }

    private func updateLayers(animated: Bool) {
        let track = bounds.insetBy(dx: 1, dy: 1)
        guard track.width > 0, track.height > 0 else { return }
        let on = state == .on
        let knobSide = max(0, track.height - 4)
        let knobX = on ? track.maxX - knobSide - 2 : track.minX + 2
        let knobFrame = CGRect(x: knobX, y: track.minY + 2, width: knobSide, height: knobSide)
        var resolvedTrackColor: CGColor = WinTabTheme.accent.cgColor
        effectiveAppearance.performAsCurrentDrawingAppearance {
            resolvedTrackColor = (on ? WinTabTheme.accent : NSColor.quaternaryLabelColor.withAlphaComponent(0.35)).cgColor
        }
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        if animated {
            CATransaction.begin()
            CATransaction.setAnimationDuration(Self.animationDuration)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
            trackLayer.backgroundColor = resolvedTrackColor
            knobLayer.frame = knobFrame
            CATransaction.commit()
        } else {
            caTransaction {
                trackLayer.contentsScale = scale
                trackLayer.frame = track
                trackLayer.cornerRadius = track.height / 2
                trackLayer.backgroundColor = resolvedTrackColor
                knobLayer.contentsScale = scale
                knobLayer.frame = knobFrame
                knobLayer.cornerRadius = knobSide / 2
            }
        }
    }
}
