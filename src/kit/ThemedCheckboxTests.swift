import XCTest

/// Offscreen pixel checks for `ThemedCheckbox`. The system checkbox fill follows
/// `controlAccentColor` (a foreign bright green in WinTab), so the checked state must instead
/// carry `WinTabTheme.accent`, and the unchecked state must not paint any accent. Rendering goes
/// through `NSButton.draw(_:)` into a bitmap context — no window or screen required.
final class ThemedCheckboxTests: XCTestCase {
    private static let tolerance = 8.0 / 255.0

    private func render(_ button: NSButton) -> (NSBitmapImageRep, Int, NSRect) {
        button.appearance = NSAppearance(named: .aqua)
        let size = button.bounds.size
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        button.draw(button.bounds)
        NSGraphicsContext.restoreGraphicsState()
        let box = (button.cell as! NSButtonCell).imageRect(forBounds: button.bounds)
        return (rep, Int(size.height), box)
    }

    /// Samples an unflipped-coordinate point; the bitmap's row axis is top-down.
    private func color(_ rep: NSBitmapImageRep, _ x: Int, _ y: Int, height: Int) -> NSColor? {
        rep.colorAt(x: x, y: height - 1 - y)?.usingColorSpace(.deviceRGB)
    }

    private func isAccent(_ rep: NSBitmapImageRep, _ x: Int, _ y: Int, height: Int) -> Bool {
        guard let c = color(rep, x, y, height: height) else { return false }
        let accent = WinTabTheme.accent.usingColorSpace(.deviceRGB)!
        return abs(c.redComponent - accent.redComponent) <= Self.tolerance
            && abs(c.greenComponent - accent.greenComponent) <= Self.tolerance
            && abs(c.blueComponent - accent.blueComponent) <= Self.tolerance
    }

    func testCheckedBoxIsPaintedInThemeAccent() {
        let button = ThemedCheckbox(checkboxWithTitle: "Test", target: nil, action: nil)
        button.frame = NSRect(x: 0, y: 0, width: 120, height: 22)
        button.state = .on
        let (rep, height, box) = render(button)
        // Patch inside the box, clear of the checkmark stroke and the rounded corners:
        // the short arm starts at ~24% width near mid-height, the long arm ends near the top right.
        let samples = [(3, -4), (4, -4), (5, -4), (3, -3), (4, -3), (5, -3), (4, -2), (5, -2), (6, -3)]
            .map { (Int(box.minX) + $0.0, Int(box.maxY) + $0.1) }
        for (x, y) in samples {
            XCTAssertTrue(isAccent(rep, x, y, height: height), "pixel (\(x), \(y)) should be \(WinTabTheme.accent)")
        }
        // The white checkmark must be present inside the box.
        var whitePixels = 0
        for x in Int(box.minX)...Int(box.maxX) {
            for y in Int(box.minY)...Int(box.maxY) {
                guard let c = color(rep, x, y, height: height) else { continue }
                if c.redComponent > 0.94 && c.greenComponent > 0.94 && c.blueComponent > 0.94 {
                    whitePixels += 1
                }
            }
        }
        XCTAssertGreaterThan(whitePixels, 0, "checked box should contain a white checkmark")
    }

    func testUncheckedBoxPaintsNoAccent() {
        let button = ThemedCheckbox(checkboxWithTitle: "Test", target: nil, action: nil)
        button.frame = NSRect(x: 0, y: 0, width: 120, height: 22)
        button.state = .off
        let (rep, height, box) = render(button)
        var accentPixels = 0
        var drawnPixels = 0
        for x in Int(box.minX)...Int(box.maxX) {
            for y in Int(box.minY)...Int(box.maxY) {
                guard let c = color(rep, x, y, height: height) else { continue }
                if c.alphaComponent > 0 { drawnPixels += 1 }
                if isAccent(rep, x, y, height: height) { accentPixels += 1 }
            }
        }
        XCTAssertEqual(accentPixels, 0, "unchecked box must not paint the theme accent")
        XCTAssertGreaterThan(drawnPixels, 0, "the system should still draw the unchecked box")
    }
}
