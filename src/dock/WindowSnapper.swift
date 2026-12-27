import Carbon.HIToolbox.Events
import Cocoa

/// Lightweight Rectangle-style window snapping and cross-display moves built into WinTab:
/// - Left Half:        ⌃⌥←
/// - Right Half:       ⌃⌥→
/// - Maximize:         ⌃⌥↩
/// - Top Left:         ⌃⌥U
/// - Top Right:        ⌃⌥I
/// - Bottom Left:      ⌃⌥J
/// - Bottom Right:     ⌃⌥K
/// - Next Display:     ⌃⌥⌘→
/// - Previous Display: ⌃⌥⌘←
/// - Minimize Window:  ⌥Q
///
/// Uses Carbon `RegisterEventHotKey` with its own signature (`wntp`) so it never interferes with
/// WinTab's switcher shortcuts (`altt`). Manipulates the frontmost app's focused window via
/// Accessibility (`kAXPositionAttribute` / `kAXSizeAttribute` / `kAXMinimizedAttribute`).
enum WindowSnapper {
    enum Action: UInt32, CaseIterable {
        case leftHalf = 1
        case rightHalf = 2
        case maximize = 6
        case topLeftQuarter = 7
        case topRightQuarter = 8
        case bottomLeftQuarter = 9
        case bottomRightQuarter = 10
        case nextDisplay = 3
        case previousDisplay = 4
        case minimize = 5

        var keyCode: UInt32 {
            switch self {
            case .leftHalf, .previousDisplay: return UInt32(kVK_LeftArrow)
            case .rightHalf, .nextDisplay: return UInt32(kVK_RightArrow)
            case .maximize: return UInt32(kVK_Return)
            case .topLeftQuarter: return UInt32(kVK_ANSI_U)
            case .topRightQuarter: return UInt32(kVK_ANSI_I)
            case .bottomLeftQuarter: return UInt32(kVK_ANSI_J)
            case .bottomRightQuarter: return UInt32(kVK_ANSI_K)
            case .minimize: return UInt32(kVK_ANSI_Q)
            }
        }

        var modifiers: UInt32 {
            switch self {
            case .leftHalf, .rightHalf, .maximize,
                 .topLeftQuarter, .topRightQuarter, .bottomLeftQuarter, .bottomRightQuarter:
                return UInt32(controlKey | optionKey)
            case .nextDisplay, .previousDisplay:
                return UInt32(controlKey | optionKey | cmdKey)
            case .minimize:
                return UInt32(optionKey)
            }
        }

        var preferenceKey: String {
            switch self {
            case .leftHalf: return "windowSnapLeftHalf"
            case .rightHalf: return "windowSnapRightHalf"
            case .maximize: return "windowSnapMaximize"
            case .topLeftQuarter: return "windowSnapTopLeftQuarter"
            case .topRightQuarter: return "windowSnapTopRightQuarter"
            case .bottomLeftQuarter: return "windowSnapBottomLeftQuarter"
            case .bottomRightQuarter: return "windowSnapBottomRightQuarter"
            case .nextDisplay: return "windowSnapNextDisplay"
            case .previousDisplay: return "windowSnapPreviousDisplay"
            case .minimize: return "windowSnapMinimize"
            }
        }

        var isEnabled: Bool {
            Preferences.windowSnapEnabled && CachedUserDefaults.bool(preferenceKey)
        }
    }

    private static let signature: OSType = "wntp".utf16.reduce(0) { ($0 << 8) + OSType($1) }
    private static var eventHandler: EventHandlerRef?
    private static var hotKeyRefs: [EventHotKeyRef] = []
    private static var isArmed = false
    /// Remembers each window's pre-maximize frame so repeating Maximize toggles back cleanly.
    private static var preMaximizeFrames: [CGWindowID: CGRect] = [:]

    static func observe() {
        guard !isArmed else { return }
        isArmed = true
        installHandler()
        reloadHotKeys()
    }

    /// Re-registers Carbon hotkeys to match the current master and per-action switches in real time.
    static func reloadHotKeys() {
        guard isArmed else { return }
        for ref in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        guard Preferences.windowSnapEnabled else {
            Logger.info { "WindowSnapper global hotkeys disabled" }
            return
        }
        let target = GetEventDispatcherTarget()
        var armedCount = 0
        for action in Action.allCases where action.isEnabled {
            var ref: EventHotKeyRef?
            let hotKeyID = EventHotKeyID(signature: signature, id: action.rawValue)
            let status = RegisterEventHotKey(action.keyCode, action.modifiers, hotKeyID, target, 0, &ref)
            if status == noErr, let ref {
                hotKeyRefs.append(ref)
                armedCount += 1
            } else {
                Logger.warning { "WindowSnapper: RegisterEventHotKey failed for \(action) status=\(status)" }
            }
        }
        Logger.info { "WindowSnapper global hotkeys armed (\(armedCount)/\(Action.allCases.count))" }
    }

    static func perform(_ action: Action) {
        if action == .minimize {
            minimizeFocusedWindow()
            return
        }
        guard let (axWindow, currentFrame) = focusedWindow() else {
            Logger.debug { "WindowSnapper: no focused window for \(action)" }
            return
        }
        let screens = sortedScreens()
        guard !screens.isEmpty else { return }
        guard let currentScreen = screenContaining(currentFrame, in: screens) else { return }
        let windowID = try? axWindow.cgWindowId()

        let targetCocoaRect: CGRect
        switch action {
        case .leftHalf:
            if let windowID { preMaximizeFrames.removeValue(forKey: windowID) }
            let v = currentScreen.visibleFrame
            let w = floor(v.width / 2)
            targetCocoaRect = CGRect(x: v.minX, y: v.minY, width: w, height: v.height)
        case .rightHalf:
            if let windowID { preMaximizeFrames.removeValue(forKey: windowID) }
            let v = currentScreen.visibleFrame
            let w = floor(v.width / 2)
            targetCocoaRect = CGRect(x: v.maxX - w, y: v.minY, width: w, height: v.height)
        case .maximize:
            let v = currentScreen.visibleFrame
            if let windowID,
               isApproximatelyEqual(currentFrame, v, tolerance: 24),
               let saved = preMaximizeFrames.removeValue(forKey: windowID) {
                targetCocoaRect = clampedFrame(saved, to: v)
            } else {
                if let windowID, !isApproximatelyEqual(currentFrame, v, tolerance: 24) {
                    if preMaximizeFrames.count >= 64 { preMaximizeFrames.removeAll() }
                    preMaximizeFrames[windowID] = currentFrame
                }
                targetCocoaRect = v
            }
        case .topLeftQuarter:
            if let windowID { preMaximizeFrames.removeValue(forKey: windowID) }
            let v = currentScreen.visibleFrame
            let w = floor(v.width / 2)
            let h = floor(v.height / 2)
            targetCocoaRect = CGRect(x: v.minX, y: v.maxY - h, width: w, height: h)
        case .topRightQuarter:
            if let windowID { preMaximizeFrames.removeValue(forKey: windowID) }
            let v = currentScreen.visibleFrame
            let w = floor(v.width / 2)
            let h = floor(v.height / 2)
            targetCocoaRect = CGRect(x: v.maxX - w, y: v.maxY - h, width: w, height: h)
        case .bottomLeftQuarter:
            if let windowID { preMaximizeFrames.removeValue(forKey: windowID) }
            let v = currentScreen.visibleFrame
            let w = floor(v.width / 2)
            let h = floor(v.height / 2)
            targetCocoaRect = CGRect(x: v.minX, y: v.minY, width: w, height: h)
        case .bottomRightQuarter:
            if let windowID { preMaximizeFrames.removeValue(forKey: windowID) }
            let v = currentScreen.visibleFrame
            let w = floor(v.width / 2)
            let h = floor(v.height / 2)
            targetCocoaRect = CGRect(x: v.maxX - w, y: v.minY, width: w, height: h)
        case .nextDisplay:
            if let windowID { preMaximizeFrames.removeValue(forKey: windowID) }
            guard screens.count > 1,
                  let idx = screens.firstIndex(of: currentScreen) else { return }
            let targetScreen = screens[(idx + 1) % screens.count]
            targetCocoaRect = mappedFrame(currentFrame, from: currentScreen, to: targetScreen)
        case .previousDisplay:
            if let windowID { preMaximizeFrames.removeValue(forKey: windowID) }
            guard screens.count > 1,
                  let idx = screens.firstIndex(of: currentScreen) else { return }
            let targetScreen = screens[(idx - 1 + screens.count) % screens.count]
            targetCocoaRect = mappedFrame(currentFrame, from: currentScreen, to: targetScreen)
        case .minimize:
            return
        }
        applyFrame(targetCocoaRect, to: axWindow)
    }

    static func minimizeFocusedWindow() {
        guard let app = NSWorkspace.shared.frontmostApplication else { return }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        var winRef: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &winRef)
        guard status == .success, let axWin = winRef else { return }
        AXUIElementSetAttributeValue(axWin as! AXUIElement, kAXMinimizedAttribute as CFString, kCFBooleanTrue!)
    }

    static func snapLeftHalf() { perform(.leftHalf) }
    static func snapRightHalf() { perform(.rightHalf) }
    static func maximizeFocusedWindow() { perform(.maximize) }
    static func snapTopLeftQuarter() { perform(.topLeftQuarter) }
    static func snapTopRightQuarter() { perform(.topRightQuarter) }
    static func snapBottomLeftQuarter() { perform(.bottomLeftQuarter) }
    static func snapBottomRightQuarter() { perform(.bottomRightQuarter) }
    static func moveToNextDisplay() { perform(.nextDisplay) }
    static func moveToPreviousDisplay() { perform(.previousDisplay) }

    // MARK: - Carbon Hotkeys

    private static func installHandler() {
        var eventSpec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { nextHandler, event, _ in
            guard let event else { return CallNextEventHandler(nextHandler, event) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard status == noErr,
                  hotKeyID.signature == WindowSnapper.signature,
                  let action = Action(rawValue: hotKeyID.id) else {
                // Must forward non-wntp hotkeys (e.g., WinTab's own Option+Tab "altt" handler).
                return CallNextEventHandler(nextHandler, event)
            }
            DispatchQueue.main.async {
                guard action.isEnabled else { return }
                WindowSnapper.perform(action)
            }
            return noErr
        }
        InstallEventHandler(GetEventDispatcherTarget(), callback, 1, &eventSpec, nil, &eventHandler)
    }

    // MARK: - AX Window Geometry

    /// Returns the frontmost application's focused window element and its current Cocoa frame.
    private static func focusedWindow() -> (AXUIElement, CGRect)? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let primary = NSScreen.screens.first else { return nil }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        var winRef: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &winRef)
        guard status == .success, let axWin = winRef else { return nil }
        let element = axWin as! AXUIElement
        // Skip native macOS fullscreen windows; AX frame mutations on them are ignored or glitchy.
        var fsRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXFullscreenAttribute as CFString, &fsRef) == .success,
           let isFullscreen = fsRef as? NSNumber, isFullscreen.boolValue {
            return nil
        }

        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posVal = posRef, let sizeVal = sizeRef else { return nil }
        var axPos = CGPoint.zero
        var axSize = CGSize.zero
        guard AXValueGetValue(posVal as! AXValue, .cgPoint, &axPos),
              AXValueGetValue(sizeVal as! AXValue, .cgSize, &axSize) else { return nil }

        let cocoaY = primary.frame.maxY - axPos.y - axSize.height
        return (element, CGRect(x: axPos.x, y: cocoaY, width: axSize.width, height: axSize.height))
    }

    /// Applies a Cocoa-space frame to an AX window using the standard macOS resize -> move -> resize
    /// sequence so cross-display resolution differences never clamp the window incorrectly.
    private static func applyFrame(_ cocoaRect: CGRect, to element: AXUIElement) {
        guard let primary = NSScreen.screens.first else { return }
        var targetSize = cocoaRect.size
        var targetPos = CGPoint(x: cocoaRect.minX, y: primary.frame.maxY - cocoaRect.maxY)

        if let sizeValue = AXValueCreate(.cgSize, &targetSize) {
            AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, sizeValue)
        }
        if let posValue = AXValueCreate(.cgPoint, &targetPos) {
            AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, posValue)
        }
        if let sizeValue = AXValueCreate(.cgSize, &targetSize) {
            AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, sizeValue)
        }
    }

    // MARK: - Display Mapping

    private static func sortedScreens() -> [NSScreen] {
        NSScreen.screens.sorted {
            if $0.frame.minX != $1.frame.minX { return $0.frame.minX < $1.frame.minX }
            return $0.frame.minY < $1.frame.minY
        }
    }

    private static func screenContaining(_ rect: CGRect, in screens: [NSScreen]) -> NSScreen? {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        if let exact = screens.first(where: { $0.frame.contains(center) }) {
            return exact
        }
        // Pick the screen with the largest overlap area when the window straddles displays.
        return screens.max { a, b in
            let ia = a.frame.intersection(rect)
            let ib = b.frame.intersection(rect)
            let areaA = ia.isNull ? 0 : ia.width * ia.height
            let areaB = ib.isNull ? 0 : ib.width * ib.height
            return areaA < areaB
        } ?? screens.first
    }

    /// Maps a window proportionally from `source`'s visibleFrame into `target`'s visibleFrame,
    /// clamping size to fit when moving to a smaller screen.
    private static func mappedFrame(_ frame: CGRect, from source: NSScreen, to target: NSScreen) -> CGRect {
        let sv = source.visibleFrame
        let tv = target.visibleFrame
        guard sv.width > 0, sv.height > 0 else { return tv }

        let relX = (frame.minX - sv.minX) / sv.width
        let relTop = (sv.maxY - frame.maxY) / sv.height
        let width = min(frame.width, tv.width)
        let height = min(frame.height, tv.height)

        var x = tv.minX + relX * tv.width
        var y = tv.maxY - relTop * tv.height - height

        // Clamp cleanly inside target visibleFrame.
        x = min(max(x, tv.minX), tv.maxX - width)
        y = min(max(y, tv.minY), tv.maxY - height)
        return CGRect(x: x.rounded(), y: y.rounded(), width: width.rounded(), height: height.rounded())
    }

    private static func isApproximatelyEqual(_ a: CGRect, _ b: CGRect, tolerance: CGFloat) -> Bool {
        abs(a.minX - b.minX) <= tolerance
            && abs(a.minY - b.minY) <= tolerance
            && abs(a.width - b.width) <= tolerance
            && abs(a.height - b.height) <= tolerance
    }

    private static func clampedFrame(_ frame: CGRect, to visible: CGRect) -> CGRect {
        let width = min(frame.width, visible.width)
        let height = min(frame.height, visible.height)
        let x = min(max(frame.minX, visible.minX), visible.maxX - width)
        let y = min(max(frame.minY, visible.minY), visible.maxY - height)
        return CGRect(x: x.rounded(), y: y.rounded(), width: width.rounded(), height: height.rounded())
    }
}
