import CoreGraphics

/// Stable identity of a Dock icon across geometry refreshes: the rectangle moves when the Dock reflows,
/// the bundle identifier does not.
struct DockItemId: Equatable {
    let bundleIdentifier: String?
    let label: String?
}

/// A Dock icon's current hit rectangle plus the identity used to look up its windows.
struct DockHitItem {
    let id: DockItemId
    let rect: CGRect
}

/// What the controller must do after one pointer sample or one delay-timer fire.
enum DockHoverAction: Equatable {
    case none
    /// The pointer entered a Dock icon: (re)start the hover delay for it.
    case scheduleShow(DockItemId)
    /// The delay elapsed on the icon the pointer still rests on: capture and show its preview.
    case show(DockItemId)
    /// The pointer left every icon (and the open panel): cancel any pending show and hide.
    case hide
}

/// Pure hover-delay state machine behind the Dock preview. Time is injected so tests drive the clock;
/// every call happens on the main thread. The controller owns the actual timer and feeds the result of
/// a fire back through `timerFired`.
final class DockHoverKernel {
    private let delay: Double
    /// Slack so a timer that fires a hair early still counts as elapsed.
    private let timerTolerance = 0.05
    /// How far outside the open panel's frame the pointer may travel while the preview stays alive.
    private let keepMargin: CGFloat = 10
    private(set) var hovered: DockItemId?
    private var pendingSince: Double?

    init(delay: Double) {
        self.delay = delay
    }

    /// Feed one pointer sample. `keepRect` is the open panel's frame (nil when hidden): resting on the
    /// panel or travelling across the bridge corridor between the hovered Dock icon and the panel
    /// keeps the current preview alive instead of hiding it. The keep check runs before the band
    /// check because the panel floats above the Dock band, outside it.
    func pointerMoved(_ point: CGPoint, band: CGRect?, items: [DockHitItem], keepRect: CGRect?, now: Double) -> DockHoverAction {
        if let keepRect, let hovered {
            if keepRect.insetBy(dx: -keepMargin, dy: -keepMargin).contains(point) {
                return .none
            }
            if let hoveredRect = items.first(where: { $0.id == hovered })?.rect,
               Self.bridgeCorridor(between: hoveredRect, and: keepRect, margin: keepMargin).contains(point) {
                return .none
            }
        }
        guard let band, band.contains(point) else {
            return leave()
        }
        guard let item = items.first(where: { $0.rect.contains(point) }) else {
            return leave()
        }
        // Same icon as the current hover (preview open or delay running for it): nothing to do.
        guard item.id != hovered else {
            return .none
        }
        hovered = item.id
        pendingSince = now
        return .scheduleShow(item.id)
    }

    /// The controller's delay timer fired: show when the delay elapsed on the pending icon.
    func timerFired(now: Double) -> DockHoverAction {
        guard let pendingSince, let hovered, now - pendingSince >= delay - timerTolerance else {
            return .none
        }
        self.pendingSince = nil
        return .show(hovered)
    }

    /// Marks `id` as actively hovered and already shown (no pending delay), e.g. when a Dock icon
    /// click opens its preview immediately while still letting pointer travel dismiss it normally.
    func setShown(_ id: DockItemId) {
        hovered = id
        pendingSince = nil
    }

    func reset() {
        hovered = nil
        pendingSince = nil
    }

    private func leave() -> DockHoverAction {
        guard hovered != nil else {
            return .none
        }
        reset()
        return .hide
    }

    /// Builds a bridge rectangle spanning the gap between the hovered Dock icon and the floating
    /// preview panel so moving diagonally or straight across `dockGap` never drops the preview.
    static func bridgeCorridor(between icon: CGRect, and panel: CGRect, margin: CGFloat) -> CGRect {
        let horizontalOverlap = min(icon.maxX, panel.maxX) - max(icon.minX, panel.minX)
        if horizontalOverlap > -margin * 2 {
            // Bottom or top Dock: vertical gap between icon and panel.
            let minX = min(icon.minX, panel.minX) - margin
            let maxX = max(icon.maxX, panel.maxX) + margin
            let minY = min(icon.minY, panel.minY)
            let maxY = max(icon.maxY, panel.maxY)
            // Keep the corridor tight horizontally near the icon so drifting sideways onto unrelated
            // desktop space still dismisses the preview promptly.
            let clampedMinX = max(minX, icon.minX - margin * 3)
            let clampedMaxX = min(maxX, icon.maxX + margin * 3)
            return CGRect(x: clampedMinX, y: minY, width: max(0, clampedMaxX - clampedMinX), height: max(0, maxY - minY))
        }
        // Left or right Dock: horizontal gap between icon and panel.
        let minX = min(icon.minX, panel.minX)
        let maxX = max(icon.maxX, panel.maxX)
        let minY = max(min(icon.minY, panel.minY) - margin, icon.minY - margin * 3)
        let maxY = min(max(icon.maxY, panel.maxY) + margin, icon.maxY + margin * 3)
        return CGRect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, maxY - minY))
    }
}
