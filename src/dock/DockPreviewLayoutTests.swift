import XCTest

final class DockPreviewLayoutTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)

    func testPanelAboveBottomDockIcon() throws {
        let icon = CGRect(x: 480, y: 0, width: 60, height: 60)
        guard let result = DockPreviewLayout.frames(windowSizes: [CGSize(width: 400, height: 300)], dockItem: icon, screen: screen) else {
            return XCTFail("expected frames")
        }
        XCTAssertEqual(DockPreviewLayout.panelSide(dockItem: icon, screen: screen), .above)
        XCTAssertEqual(result.panel.minY, icon.maxY + 10, accuracy: 0.001)
        XCTAssertEqual(result.panel.midX, icon.midX, accuracy: 0.001)
        XCTAssertEqual(result.panel.height, 116 + DockPreviewLayout.headerHeight + 24, accuracy: 0.001)
        XCTAssertEqual(result.thumbnails.count, 1)
        let thumb = try XCTUnwrap(result.thumbnails.first)
        XCTAssertEqual(thumb.width, DockPreviewLayout.Options().thumbnailHeight * 400 / 300, accuracy: 0.01)
        XCTAssertEqual(thumb.height, 116, accuracy: 0.001)
        // Thumbnails sit at the bottom of the panel; the header strip sits above them.
        XCTAssertEqual(thumb.minY, result.panel.minY + 12, accuracy: 0.001)
    }

    func testPanelClampedAtScreenLeftEdge() {
        let icon = CGRect(x: 0, y: 0, width: 60, height: 60)
        guard let result = DockPreviewLayout.frames(windowSizes: [CGSize(width: 400, height: 300)], dockItem: icon, screen: screen) else {
            return XCTFail("expected frames")
        }
        XCTAssertEqual(result.panel.minX, 8, accuracy: 0.001)
    }

    func testLeftDockPutsPanelToTheRight() {
        let icon = CGRect(x: 0, y: 300, width: 60, height: 60)
        guard let result = DockPreviewLayout.frames(windowSizes: [CGSize(width: 400, height: 300)], dockItem: icon, screen: screen) else {
            return XCTFail("expected frames")
        }
        XCTAssertEqual(DockPreviewLayout.panelSide(dockItem: icon, screen: screen), .right)
        XCTAssertEqual(result.panel.minX, icon.maxX + 10, accuracy: 0.001)
        XCTAssertEqual(result.panel.midY, icon.midY, accuracy: 0.001)
    }

    func testTopDockPutsPanelBelow() {
        let icon = CGRect(x: 480, y: 740, width: 60, height: 60)
        guard let result = DockPreviewLayout.frames(windowSizes: [CGSize(width: 400, height: 300)], dockItem: icon, screen: screen) else {
            return XCTFail("expected frames")
        }
        XCTAssertEqual(DockPreviewLayout.panelSide(dockItem: icon, screen: screen), .below)
        XCTAssertEqual(result.panel.maxY, icon.minY - 10, accuracy: 0.001)
    }

    func testWideRowShrinksToFitScreen() {
        let icon = CGRect(x: 480, y: 0, width: 60, height: 60)
        let sizes = Array(repeating: CGSize(width: 800, height: 600), count: 12)
        guard let result = DockPreviewLayout.frames(windowSizes: sizes, dockItem: icon, screen: screen) else {
            return XCTFail("expected frames")
        }
        XCTAssertLessThanOrEqual(result.panel.width, screen.width - 16 + 0.001)
        XCTAssertEqual(result.thumbnails.count, 12)
        // Rightmost thumbnail must stay symmetrically inset inside the panel so its close button is never clipped.
        if let last = result.thumbnails.last {
            XCTAssertEqual(result.panel.maxX - last.maxX, DockPreviewLayout.Options().contentPadding, accuracy: 0.001)
        }
    }

    func testThumbnailAspectClamped() throws {
        let icon = CGRect(x: 480, y: 0, width: 60, height: 60)
        guard let result = DockPreviewLayout.frames(windowSizes: [CGSize(width: 4000, height: 100)], dockItem: icon, screen: screen) else {
            return XCTFail("expected frames")
        }
        let thumb = try XCTUnwrap(result.thumbnails.first)
        // 40:1 clamps to maxAspect; the width cap no longer binds at the smaller default height.
        XCTAssertEqual(thumb.width, DockPreviewLayout.Options().thumbnailHeight * DockPreviewLayout.Options().maxAspect, accuracy: 0.01)
    }

    func testEmptyWindowListReturnsNil() {
        let icon = CGRect(x: 480, y: 0, width: 60, height: 60)
        XCTAssertNil(DockPreviewLayout.frames(windowSizes: [], dockItem: icon, screen: screen))
    }
}
