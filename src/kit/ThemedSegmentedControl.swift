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
/// `draw(_:)` in windowed contexts — verified offscreen in a real window: the override never
/// fires there, while the same override fires reliably for `NSButton` — so subclassing
/// `NSSwitch` always showed the system `controlAccentColor` green. A borderless `.toggle`
/// `NSButton` with a full custom draw keeps the theme deterministic; clicks, `state` and
/// target/action all come from `NSButton`. The track and knob are simple capsules/circles.
/// No slide animation; the state change is instant.
final class ThemedSwitch: NSButton {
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
    }

    override func draw(_ dirtyRect: NSRect) {
        let track = bounds.insetBy(dx: 1, dy: 1)
        let path = NSBezierPath(roundedRect: track, xRadius: track.height / 2, yRadius: track.height / 2)
        let on = state == .on
        (on ? WinTabTheme.accent : NSColor.quaternaryLabelColor.withAlphaComponent(0.35)).setFill()
        path.fill()
        let knobSide = track.height - 4
        let knobX = on ? track.maxX - knobSide - 2 : track.minX + 2
        let knob = NSBezierPath(ovalIn: CGRect(x: knobX, y: track.minY + 2, width: knobSide, height: knobSide))
        NSColor.white.setFill()
        knob.fill()
    }
}
