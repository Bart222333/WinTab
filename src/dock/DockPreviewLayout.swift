import CoreGraphics

/// Placement of the Dock hover preview: a row of window thumbnails floating beside the hovered Dock
/// icon, Windows-taskbar style. Pure geometry; tests pin the edge cases.
enum DockPreviewLayout {
    struct Options {
        var thumbnailHeight: CGFloat = 116
        var thumbnailGap: CGFloat = 10
        var maxThumbnailWidth: CGFloat = 480
        /// Thumbnails are clamped to this width-to-height ratio range so a 32:9 window does not become
        /// a sliver and a near-square window does not become a slab.
        var minAspect: CGFloat = 0.25
        var maxAspect: CGFloat = 4
        var contentPadding: CGFloat = 12
        var dockGap: CGFloat = 10
        var screenMargin: CGFloat = 8
        /// 0 derives the row width budget from the screen.
        var maxTotalWidth: CGFloat = 0
    }

    /// Height reserved above each thumbnail for the app icon + window title header (Windows-style).
    /// Fixed, not an option: the panel view derives header frames from it.
    static let headerHeight: CGFloat = 24

    enum Side {
        case above
        case below
        case left
        case right
    }

    /// Which screen edge the Dock icon hugs decides where the panel goes: on the side facing the screen
    /// interior, so a bottom Dock previews above its icon and a left Dock previews to its right.
    static func panelSide(dockItem: CGRect, screen: CGRect) -> Side {
        let toLeft = dockItem.midX - screen.minX
        let toRight = screen.maxX - dockItem.midX
        let toBottom = dockItem.midY - screen.minY
        let toTop = screen.maxY - dockItem.midY
        if toBottom <= toLeft, toBottom <= toRight, toBottom <= toTop { return .above }
        if toTop <= toLeft, toTop <= toRight, toTop <= toBottom { return .below }
        if toLeft <= toBottom, toLeft <= toTop, toLeft <= toRight { return .right }
        if toRight <= toBottom, toRight <= toTop, toRight <= toLeft { return .left }
        return .above
    }

    /// Returns the panel frame and each thumbnail's frame inside it, in screen coordinates, or nil when
    /// there is nothing to show. The row shrinks proportionally when it does not fit the screen instead
    /// of dropping windows: Windows shrinks taskbar previews the same way, and a dropped window would
    /// have no other preview affordance here.
    static func frames(windowSizes: [CGSize], dockItem: CGRect, screen: CGRect, options: Options = Options()) -> (panel: CGRect, thumbnails: [CGRect])? {
        guard !windowSizes.isEmpty, dockItem.width > 0, dockItem.height > 0, screen.width > 0, screen.height > 0 else {
            return nil
        }
        var sizes = windowSizes.map { size in
            let height = size.height > 0 ? size.width / size.height : 1
            let aspect = min(max(height, options.minAspect), options.maxAspect)
            return CGSize(width: min(options.thumbnailHeight * aspect, options.maxThumbnailWidth), height: options.thumbnailHeight)
        }
        let rowBudget = options.maxTotalWidth > 0 ? options.maxTotalWidth : max(1, screen.width - 2 * options.screenMargin - 2 * options.contentPadding)
        var gap = options.thumbnailGap
        var gaps = gap * CGFloat(max(0, sizes.count - 1))
        let natural = totalWidth(sizes) + gaps
        if natural > rowBudget {
            let scale = rowBudget / natural
            sizes = sizes.map { CGSize(width: $0.width * scale, height: $0.height * scale) }
            gap *= scale
            gaps = gap * CGFloat(max(0, sizes.count - 1))
        }
        let panelSize = CGSize(width: totalWidth(sizes) + gaps + 2 * options.contentPadding,
                               height: sizes[0].height + Self.headerHeight + 2 * options.contentPadding)
        let panel = CGRect(origin: panelPlacement(dockItem: dockItem, screen: screen, panelSize: panelSize, options: options), size: panelSize)
        var thumbnails: [CGRect] = []
        thumbnails.reserveCapacity(sizes.count)
        var x = panel.minX + options.contentPadding
        for size in sizes {
            thumbnails.append(CGRect(origin: CGPoint(x: x, y: panel.minY + options.contentPadding), size: size))
            x += size.width + gap
        }
        return (panel, thumbnails)
    }

    private static func totalWidth(_ sizes: [CGSize]) -> CGFloat {
        sizes.reduce(0) { $0 + $1.width }
    }

    private static func panelPlacement(dockItem: CGRect, screen: CGRect, panelSize: CGSize, options: Options) -> CGPoint {
        switch panelSide(dockItem: dockItem, screen: screen) {
        case .above:
            return CGPoint(x: clampedOrigin(center: dockItem.midX, extent: panelSize.width, lower: screen.minX, upper: screen.maxX, margin: options.screenMargin),
                           y: dockItem.maxY + options.dockGap)
        case .below:
            return CGPoint(x: clampedOrigin(center: dockItem.midX, extent: panelSize.width, lower: screen.minX, upper: screen.maxX, margin: options.screenMargin),
                           y: dockItem.minY - options.dockGap - panelSize.height)
        case .right:
            return CGPoint(x: dockItem.maxX + options.dockGap,
                           y: clampedOrigin(center: dockItem.midY, extent: panelSize.height, lower: screen.minY, upper: screen.maxY, margin: options.screenMargin))
        case .left:
            return CGPoint(x: dockItem.minX - options.dockGap - panelSize.width,
                           y: clampedOrigin(center: dockItem.midY, extent: panelSize.height, lower: screen.minY, upper: screen.maxY, margin: options.screenMargin))
        }
    }

    /// Centres the panel on the icon along `lower`…`upper`, clamped inside the screen margin.
    private static func clampedOrigin(center: CGFloat, extent: CGFloat, lower: CGFloat, upper: CGFloat, margin: CGFloat) -> CGFloat {
        let minOrigin = lower + margin
        let maxOrigin = upper - margin - extent
        guard maxOrigin > minOrigin else {
            return minOrigin
        }
        return min(max(center - extent / 2, minOrigin), maxOrigin)
    }
}
