import Cocoa

/// Windows-style Dock hover preview: resting the pointer on a running app's Dock icon opens a panel
/// with that app's on-screen window thumbnails above the icon.
///
/// NSEvent mouse monitors feed `DockHoverKernel` (the hover-delay state machine); `DockGeometry` keeps
/// the icons' screen rectangles cached; a show runs `DockWindowCaptures` off-main and floats the result
/// in `DockPreviewPanel`. Gated on the `dockPreviewEnabled` preference, screen-recording permission
/// (checked inside the capture path), the switcher being closed, screen lock and Mission Control.
/// `showToken` invalidates captures whose hover already moved on.
enum DockHoverPreview {
    private static var hoverDelayInMs: Int { Preferences.dockPreviewDelay.milliseconds }
    /// Inside the Dock band the cache must stay this fresh: the Dock can appear, reflow or move between
    /// pointer samples. Anywhere else the looser budget applies.
    private static let geometryMaxAgeInS = 1.0
    private static let geometryHardMaxAgeInS = 5.0
    private static let bandMargin: CGFloat = 4
    private static let dockEdgeZone: CGFloat = 24

    private static var kernel: DockHoverKernel?
    private static var monitors: [Any] = []
    private static var workspaceObservers: [NSObjectProtocol] = []
    private static var pendingShow: DispatchWorkItem?
    private static let showTokenLock = NSLock()
    private static var showToken: UInt64 = 0

    private static func currentShowToken() -> UInt64 {
        showTokenLock.lock()
        defer { showTokenLock.unlock() }
        return showToken
    }

    @discardableResult
    private static func bumpShowToken() -> UInt64 {
        showTokenLock.lock()
        defer { showTokenLock.unlock() }
        showToken &+= 1
        return showToken
    }

    static func observe() {
        guard kernel == nil else { return }
        kernel = DockHoverKernel(delay: Double(hoverDelayInMs) / 1000)
        let global = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { _ in handlePointerMove() }
        if let global { monitors.append(global) }
        let local = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { event in
            handlePointerMove()
            return event
        }
        if let local { monitors.append(local) }
        // Clicking a Dock icon opens its preview immediately (without pinning); clicking elsewhere
        // dismisses it. Global sees clicks destined to other processes (the Dock, other apps),
        // local sees ours — the panel's own clicks are left to the thumbnails' catchers.
        let globalDown = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { _ in
            handleDockClick(point: NSEvent.mouseLocation)
        }
        if let globalDown { monitors.append(globalDown) }
        // Right-clicking a Dock icon opens macOS's context menu; dismiss the preview immediately so
        // it never overlaps or covers the system menu.
        let globalRightDown = NSEvent.addGlobalMonitorForEvents(matching: .rightMouseDown) { _ in
            dismissPreview()
        }
        if let globalRightDown { monitors.append(globalRightDown) }
        let localRightDown = NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { event in
            dismissPreview()
            return event
        }
        if let localRightDown { monitors.append(localRightDown) }
        let localDown = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            if let panel = DockPreviewPanel.shared, panel.isVisible, panel.frame.contains(NSEvent.mouseLocation) {
                return event
            }
            dismissPreview()
            return event
        }
        if let localDown { monitors.append(localDown) }
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { _ in DockGeometry.invalidate() })
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { _ in DockGeometry.invalidate() })
        DockGeometry.refreshIfStale(maxAge: 0)
        Logger.info { "Dock hover preview armed" }
    }

    /// The General-tab switch flipped: drop any pending show and the open panel. The next pointer
    /// sample re-arms everything when the preference is on again.
    static func preferenceChanged() {
        invalidatePending()
        kernel = DockHoverKernel(delay: Double(hoverDelayInMs) / 1000)
        DockPreviewPanel.shared?.hide()
    }

    private static func handlePointerMove() {
        guard let kernel else { return }
        guard Preferences.dockPreviewEnabled else {
            hideEverything(kernel: kernel)
            return
        }
        guard !SwitcherSession.isActive, !ScreenLockEvents.isScreenLocked, MissionControl.state() == .inactive else {
            hideEverything(kernel: kernel)
            return
        }
        let point = NSEvent.mouseLocation
        let icons = DockGeometry.current
        let items = icons.map { DockHitItem(id: $0.id, rect: $0.rect) }
        let band = boundingBand(items)
        refreshGeometryIfNeeded(point: point, icons: icons, band: band)
        guard !icons.isEmpty else { return }
        let keepRect = DockPreviewPanel.shared?.isVisible == true ? DockPreviewPanel.shared?.frame : nil
        let action = kernel.pointerMoved(point, band: band, items: items, keepRect: keepRect, now: CFAbsoluteTimeGetCurrent())
        switch action {
        case .none:
            break
        case .hide:
            invalidatePending()
            DockPreviewPanel.shared?.hide()
        case .scheduleShow(let id):
            // Moving from one icon to another drops the previous preview at once; Windows hides the old
            // preview the same way before the new icon's delay runs.
            bumpShowToken()
            cancelPendingShow()
            if DockPreviewPanel.shared?.isVisible == true {
                DockPreviewPanel.shared?.hide()
            }
            scheduleShow(id: id)
        case .show(let id):
            showPreview(for: id)
        }
    }

    private static func hideEverything(kernel: DockHoverKernel) {
        invalidatePending()
        kernel.reset()
        DockPreviewPanel.shared?.hide()
    }

    /// A click on a Dock icon opens that icon's preview immediately (no hover delay) without
    /// pinning it, so moving the pointer off the icon and panel dismisses it automatically.
    /// Clicking the same icon while its preview is already visible, or clicking anywhere outside
    /// the Dock icons, dismisses it. Uses a small vertical slop so clicks hitting a magnified Dock
    /// icon still resolve accurately.
    private static func handleDockClick(point: CGPoint) {
        guard Preferences.dockPreviewEnabled else { return }
        let icons = DockGeometry.current
        guard let icon = icons.first(where: { $0.rect.insetBy(dx: -4, dy: -16).contains(point) }), icon.pid != nil else {
            dismissPreview()
            return
        }
        if DockPreviewPanel.shared?.isVisible == true, kernel?.hovered == icon.id {
            dismissPreview()
            return
        }
        invalidatePending()
        kernel?.setShown(icon.id)
        showPreview(for: icon.id)
    }

    private static func dismissPreview() {
        invalidatePending()
        kernel?.reset()
        DockPreviewPanel.shared?.hide()
    }

    /// Keeps the icon cache fresh: an empty cache refreshes anywhere; inside the Dock band, and within
    /// `dockEdgeZone` of any screen border (where an auto-hidden Dock appears and where a moved Dock
    /// lives), the budget is tight; elsewhere the hard budget recovers drift on the next samples. The
    /// completion re-runs the pointer handler so fresh rectangles are evaluated without a polling timer.
    private static func refreshGeometryIfNeeded(point: CGPoint, icons: [DockIcon], band: CGRect?) {
        let needsRefresh: Bool
        if icons.isEmpty {
            needsRefresh = true
        } else if let band, band.contains(point) {
            needsRefresh = DockGeometry.isStale(beyond: geometryMaxAgeInS)
        } else if nearScreenEdge(point) {
            needsRefresh = DockGeometry.isStale(beyond: geometryMaxAgeInS)
        } else {
            needsRefresh = DockGeometry.isStale(beyond: geometryHardMaxAgeInS)
        }
        guard needsRefresh else { return }
        DockGeometry.refreshIfStale(maxAge: geometryMaxAgeInS) { _ in
            guard Preferences.dockPreviewEnabled else { return }
            handlePointerMove()
        }
    }

    /// True when the pointer sits within `dockEdgeZone` of any screen's outer border. A stale cache
    /// there would swallow the first hover after an auto-hidden Dock shows up at the edge.
    private static func nearScreenEdge(_ point: CGPoint) -> Bool {
        for screen in NSScreen.screens {
            let frame = screen.frame
            let insideOuter = frame.insetBy(dx: -dockEdgeZone, dy: -dockEdgeZone).contains(point)
            let insideInner = frame.insetBy(dx: dockEdgeZone, dy: dockEdgeZone).contains(point)
            if insideOuter, !insideInner { return true }
        }
        return false
    }

    private static func scheduleShow(id: DockItemId) {
        let work = DispatchWorkItem {
            guard let kernel else { return }
            guard case .show(let shownId) = kernel.timerFired(now: CFAbsoluteTimeGetCurrent()) else { return }
            showPreview(for: shownId)
        }
        pendingShow = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(hoverDelayInMs) / 1000, execute: work)
    }

    private static func showPreview(for id: DockItemId) {
        guard let icon = DockGeometry.icon(matching: id), let pid = icon.pid else { return }
        let token = bumpShowToken()
        DockWindowCaptures.capture(appPid: pid, isCancelled: { currentShowToken() != token }) { captured in
            DispatchQueue.main.async {
                guard token == currentShowToken(), Preferences.dockPreviewEnabled else { return }
                present(captured, iconId: id)
            }
        }
    }

    private static func present(_ captured: [DockCapturedWindow], iconId: DockItemId) {
        // No on-screen windows: nothing to preview. The kernel keeps the hover state, so leaving and
        // re-entering the icon retries.
        guard !captured.isEmpty, let icon = DockGeometry.icon(matching: iconId) else { return }
        let center = CGPoint(x: icon.rect.midX, y: icon.rect.midY)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? NSScreen.screens.first else { return }
        let panel = ensurePanel()
        var options = DockPreviewLayout.Options()
        options.thumbnailHeight = Preferences.dockPreviewSize.thumbnailHeight
        let layout = DockPreviewLayout.frames(windowSizes: captured.map { $0.size }, dockItem: icon.rect, screen: screen.frame, options: options)
        guard let layout else { return }
        let thumbnails = zip(captured, layout.thumbnails).map { (window: $0, frame: $1) }
        panel.onThumbnailClick = { pid, wid in
            focusClickedWindow(pid: pid, wid: wid)
            dismissPreview()
        }
        panel.onCloseClick = { pid, wid in
            let closed = closeClickedWindow(pid: pid, wid: wid)
            Logger.debug { "DockPreview: close clicked pid=\(pid) wid=\(wid) dispatched=\(closed)" }
            // Immediately remove the card from the preview so closing feels instant (even when
            // WindowServer lags before destroying the backing CGWindow).
            panel.removeCard(pid: pid, wid: wid)
        }
        panel.setAnchor(dockIconRect: icon.rect, screenFrame: screen.frame)
        panel.show(panelFrame: layout.panel, thumbnails: thumbnails)
    }

    /// Click-to-focus on a preview thumbnail: activate the owning app, unminimize if needed, then
    /// raise and key the exact window — matched by CGWindowID against the app's AX window list.
    /// Falls back to a plain activation when the window element cannot be resolved (stale capture).
    private static func focusClickedWindow(pid: pid_t, wid: CGWindowID) {
        guard let running = NSRunningApplication(processIdentifier: pid) else { return }
        running.activate(options: [.activateIgnoringOtherApps])
        let axApp = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &value) == .success,
           let elements = value as? [AXUIElement] {
            for element in elements {
                guard let number = try? element.cgWindowId(), number == wid else { continue }
                var minimizedRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(element, kAXMinimizedAttribute as CFString, &minimizedRef) == .success,
                   let flag = minimizedRef as? NSNumber, flag.boolValue {
                    AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse!)
                }
                element.raiseWindow()
                AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue!)
                AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue!)
                return
            }
        }
    }

    /// Closes the exact window matched by CGWindowID: tries the AX close button first (exiting
    /// fullscreen if needed), and falls back to posting Cmd+W directly to the app pid for Qt /
    /// custom-chrome windows that omit `kAXCloseButtonAttribute`.
    @discardableResult
    private static func closeClickedWindow(pid: pid_t, wid: CGWindowID) -> Bool {
        let axApp = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &value) == .success,
           let elements = value as? [AXUIElement] {
            for element in elements {
                guard let number = try? element.cgWindowId(), number == wid else { continue }
                var fsRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(element, kAXFullscreenAttribute as CFString, &fsRef) == .success,
                   let isFs = fsRef as? NSNumber, isFs.boolValue {
                    AXUIElementSetAttributeValue(element, kAXFullscreenAttribute as CFString, kCFBooleanFalse!)
                    DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.9) {
                        var delayedClose: CFTypeRef?
                        if AXUIElementCopyAttributeValue(element, kAXCloseButtonAttribute as CFString, &delayedClose) == .success,
                           let btn = delayedClose {
                            AXUIElementPerformAction(btn as! AXUIElement, kAXPressAction as CFString)
                        }
                    }
                    return true
                }
                var closeRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(element, kAXCloseButtonAttribute as CFString, &closeRef) == .success,
                   let closeButton = closeRef {
                    let result = AXUIElementPerformAction(closeButton as! AXUIElement, kAXPressAction as CFString)
                    if result == .success { return true }
                }
                // Fallback for apps without a standard close button (e.g., Qt / borderless windows).
                element.raiseWindow()
                postCloseShortcut(to: pid)
                return true
            }
        }
        return false
    }

    private static func postCloseShortcut(to pid: pid_t) {
        let src = CGEventSource(stateID: .hidSystemState)
        // Virtual key code 13 = 'W'.
        guard let down = CGEvent(keyboardEventSource: src, virtualKey: 13, keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: 13, keyDown: false) else { return }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.postToPid(pid)
        up.postToPid(pid)
    }

    private static func ensurePanel() -> DockPreviewPanel {
        if let shared = DockPreviewPanel.shared { return shared }
        let panel = DockPreviewPanel()
        DockPreviewPanel.shared = panel
        return panel
    }

    private static func invalidatePending() {
        bumpShowToken()
        cancelPendingShow()
    }

    private static func cancelPendingShow() {
        pendingShow?.cancel()
        pendingShow = nil
    }

    private static func boundingBand(_ items: [DockHitItem]) -> CGRect? {
        guard let first = items.first else { return nil }
        var band = first.rect
        for item in items.dropFirst() {
            band = band.union(item.rect)
        }
        return band.insetBy(dx: -bandMargin, dy: -bandMargin)
    }
}
