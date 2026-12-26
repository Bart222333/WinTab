import XCTest

final class DockHoverKernelTests: XCTestCase {
    private func id(_ name: String) -> DockItemId {
        DockItemId(bundleIdentifier: name, label: name)
    }

    private func item(_ name: String, x: CGFloat) -> DockHitItem {
        DockHitItem(id: id(name), rect: CGRect(x: x, y: 0, width: 60, height: 60))
    }

    private let band = CGRect(x: 90, y: -10, width: 180, height: 80)

    func testEntrySchedulesAndElapsedDelayShows() {
        let kernel = DockHoverKernel(delay: 0.4)
        let items = [item("a", x: 100), item("b", x: 200)]
        XCTAssertEqual(kernel.pointerMoved(CGPoint(x: 120, y: 30), band: band, items: items, keepRect: nil, now: 10), .scheduleShow(id("a")))
        XCTAssertEqual(kernel.timerFired(now: 10.3), .none)
        XCTAssertEqual(kernel.timerFired(now: 10.4), .show(id("a")))
    }

    func testStayingOnTheSameIconIsSilent() {
        let kernel = DockHoverKernel(delay: 0.4)
        let items = [item("a", x: 100)]
        XCTAssertEqual(kernel.pointerMoved(CGPoint(x: 120, y: 30), band: band, items: items, keepRect: nil, now: 10), .scheduleShow(id("a")))
        XCTAssertEqual(kernel.pointerMoved(CGPoint(x: 130, y: 35), band: band, items: items, keepRect: nil, now: 10.1), .none)
        XCTAssertEqual(kernel.timerFired(now: 10.4), .show(id("a")))
        XCTAssertEqual(kernel.pointerMoved(CGPoint(x: 125, y: 30), band: band, items: items, keepRect: nil, now: 10.5), .none)
    }

    func testMovingToAnotherIconRestartsTheDelay() {
        let kernel = DockHoverKernel(delay: 0.4)
        let items = [item("a", x: 100), item("b", x: 200)]
        XCTAssertEqual(kernel.pointerMoved(CGPoint(x: 120, y: 30), band: band, items: items, keepRect: nil, now: 10), .scheduleShow(id("a")))
        XCTAssertEqual(kernel.pointerMoved(CGPoint(x: 220, y: 30), band: band, items: items, keepRect: nil, now: 10.2), .scheduleShow(id("b")))
        XCTAssertEqual(kernel.timerFired(now: 10.5), .none)
        XCTAssertEqual(kernel.timerFired(now: 10.6), .show(id("b")))
    }

    func testLeavingTheBandHides() {
        let kernel = DockHoverKernel(delay: 0.4)
        let items = [item("a", x: 100)]
        _ = kernel.pointerMoved(CGPoint(x: 120, y: 30), band: band, items: items, keepRect: nil, now: 10)
        XCTAssertEqual(kernel.pointerMoved(CGPoint(x: 400, y: 30), band: band, items: items, keepRect: nil, now: 10.1), .hide)
        XCTAssertEqual(kernel.timerFired(now: 10.5), .none)
    }

    func testGapBetweenIconsHides() {
        let kernel = DockHoverKernel(delay: 0.4)
        let items = [item("a", x: 100), item("b", x: 200)]
        _ = kernel.pointerMoved(CGPoint(x: 120, y: 30), band: band, items: items, keepRect: nil, now: 10)
        XCTAssertEqual(kernel.pointerMoved(CGPoint(x: 170, y: 30), band: band, items: items, keepRect: nil, now: 10.1), .hide)
    }

    func testPanelKeepRectHoldsThePreview() {
        let kernel = DockHoverKernel(delay: 0.4)
        let items = [item("a", x: 100)]
        _ = kernel.pointerMoved(CGPoint(x: 120, y: 30), band: band, items: items, keepRect: nil, now: 10)
        _ = kernel.timerFired(now: 10.4)
        let panelFrame = CGRect(x: 60, y: 80, width: 200, height: 160)
        XCTAssertEqual(kernel.pointerMoved(CGPoint(x: 150, y: 120), band: band, items: items, keepRect: panelFrame, now: 10.5), .none)
        // Moving through the vertical gap between the Dock icon (maxY=60) and panel (minY=80)
        // must keep the preview alive instead of dropping it mid-travel.
        XCTAssertEqual(kernel.pointerMoved(CGPoint(x: 130, y: 69), band: band, items: items, keepRect: panelFrame, now: 10.55), .none)
        XCTAssertEqual(kernel.pointerMoved(CGPoint(x: 500, y: 500), band: band, items: items, keepRect: panelFrame, now: 10.6), .hide)
    }

    func testResetClearsPendingState() {
        let kernel = DockHoverKernel(delay: 0.4)
        let items = [item("a", x: 100)]
        _ = kernel.pointerMoved(CGPoint(x: 120, y: 30), band: band, items: items, keepRect: nil, now: 10)
        kernel.reset()
        XCTAssertEqual(kernel.timerFired(now: 10.5), .none)
        XCTAssertEqual(kernel.pointerMoved(CGPoint(x: 120, y: 30), band: band, items: items, keepRect: nil, now: 11), .scheduleShow(id("a")))
    }

    func testIdlePointerOutsideBandIsSilent() {
        let kernel = DockHoverKernel(delay: 0.4)
        let items = [item("a", x: 100)]
        XCTAssertEqual(kernel.pointerMoved(CGPoint(x: 400, y: 30), band: band, items: items, keepRect: nil, now: 10), .none)
    }

    func testSetShownAllowsPointerDepartureToHide() {
        let kernel = DockHoverKernel(delay: 0.4)
        let items = [item("a", x: 100), item("b", x: 200)]
        let panelFrame = CGRect(x: 60, y: 80, width: 200, height: 160)
        kernel.setShown(id("a"))
        XCTAssertEqual(kernel.hovered, id("a"))
        // Resting on the icon or the open panel keeps it alive.
        XCTAssertEqual(kernel.pointerMoved(CGPoint(x: 120, y: 30), band: band, items: items, keepRect: panelFrame, now: 10), .none)
        XCTAssertEqual(kernel.pointerMoved(CGPoint(x: 150, y: 120), band: band, items: items, keepRect: panelFrame, now: 10.1), .none)
        // Moving away to another app dismisses automatically without needing a click.
        XCTAssertEqual(kernel.pointerMoved(CGPoint(x: 500, y: 500), band: band, items: items, keepRect: panelFrame, now: 10.2), .hide)
        XCTAssertNil(kernel.hovered)
    }
}
