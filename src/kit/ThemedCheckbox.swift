import Cocoa

/// `NSButton` checkbox whose checked state is painted in `WinTabTheme.accent`. The system checkbox
/// fill follows `controlAccentColor`, which cannot be overridden per control and here shows a
/// foreign bright green, so the themed box is overpainted after the system draws — same pattern as
/// `ThemedSwitch` and `ThemedSegmentedCell`. The unchecked state keeps the system drawing: it
/// carries no accent. The system focus ring is suppressed and redrawn as an accent stroke while
/// the control holds keyboard focus, mirroring `ImageTextButtonView.ImageButton`.
final class ThemedCheckbox: NSButton {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        focusRingType = .none
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        focusRingType = .none
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if state == .on, let cell = cell as? NSButtonCell {
            paintCheckedBox(at: cell.imageRect(forBounds: bounds))
        }
        if window?.firstResponder == self && NSApp.isActive {
            paintFocusRing()
        }
    }

    /// The system box is 16pt with anti-aliased edges; expanding the themed box by 0.5pt on each
    /// side covers every system pixel, so no foreign green peeks through at the borders.
    private func paintCheckedBox(at systemBox: NSRect) {
        let box = systemBox.insetBy(dx: -0.5, dy: -0.5)
        let path = NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4)
        WinTabTheme.accent.setFill()
        path.fill()
        let check = NSBezierPath()
        check.move(to: NSPoint(x: box.minX + box.width * 0.24, y: box.midY - box.height * 0.02))
        check.line(to: NSPoint(x: box.minX + box.width * 0.44, y: box.minY + box.height * 0.26))
        check.line(to: NSPoint(x: box.minX + box.width * 0.78, y: box.maxY - box.height * 0.28))
        check.lineWidth = 1.8
        check.lineCapStyle = .round
        check.lineJoinStyle = .round
        NSColor.white.setStroke()
        check.stroke()
    }

    private func paintFocusRing() {
        let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4)
        ring.lineWidth = 2
        WinTabTheme.accent.setStroke()
        ring.stroke()
    }
}
