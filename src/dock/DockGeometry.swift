import Cocoa

/// One running app's Dock icon: its hit rectangle in screen coordinates and the identity used to find
/// its windows.
struct DockIcon {
    let id: DockItemId
    let rect: CGRect
    let pid: pid_t?
}

/// Dock icon geometry for hover hit-testing, read from the Dock process's accessibility tree and cached.
///
/// The Dock's AX children hold one AXList whose children are the icons (subrole `AXApplicationDockItem`);
/// `Applications.refreshBadgesAsync` reads the same tree for Dock badges. Positions arrive in AX space
/// (primary display top-left origin, y growing downward) and are converted to screen coordinates here.
/// The cache goes stale when the Dock reflows — an app launches, quits, or the Dock moves — so callers
/// invalidate on those events and `refreshIfStale` re-reads off-main through `AXCallScheduler`.
enum DockGeometry {
    private struct RawIcon {
        let bundleIdentifier: String?
        let label: String?
        let pid: pid_t?
        let position: CGPoint
        let size: CGSize
    }

    private static let lock = NSLock()
    private static var icons: [DockIcon] = []
    private static var fetchedAt = 0.0
    private static var inFlight = false

    /// Cached icons. Main thread only, like every other read of the switcher's model state.
    static var current: [DockIcon] {
        lock.lock()
        defer { lock.unlock() }
        return icons
    }

    static func isStale(beyond maxAge: Double) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return fetchedAt == 0 || CFAbsoluteTimeGetCurrent() - fetchedAt > maxAge
    }

    static func invalidate() {
        lock.lock()
        fetchedAt = 0
        lock.unlock()
    }

    static func icon(matching id: DockItemId) -> DockIcon? {
        current.first { $0.id == id }
    }

    /// Re-read the Dock unless the cache is younger than `maxAge`. One query at a time; `completion`
    /// runs on the main thread after a refresh and is skipped when the cache is fresh or a query is
    /// already in flight.
    static func refreshIfStale(maxAge: Double, completion: (([DockIcon]) -> Void)? = nil) {
        lock.lock()
        let stale = fetchedAt == 0 || CFAbsoluteTimeGetCurrent() - fetchedAt > maxAge
        let shouldStart = stale && !inFlight
        if shouldStart { inFlight = true }
        lock.unlock()
        guard shouldStart else { return }
        guard let dockPid = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "com.apple.dock" })?.processIdentifier else {
            markFetched()
            return
        }
        AXCallScheduler.shared.schedule(key: "dock-geometry", context: "dock-geometry", pid: dockPid) {
            let raw = queryIcons(dockPid: dockPid)
            DispatchQueue.main.async {
                let converted = raw.compactMap { toScreenIcon($0) }
                lock.lock()
                inFlight = false
                fetchedAt = CFAbsoluteTimeGetCurrent()
                icons = converted
                lock.unlock()
                completion?(converted)
            }
        }
    }

    private static func markFetched() {
        lock.lock()
        inFlight = false
        fetchedAt = CFAbsoluteTimeGetCurrent()
        lock.unlock()
    }

    /// The AX read, off-main. `NSRunningApplication` lookups are LaunchServices reads and safe off-main
    /// (see `main-thread-ipc.md`); the coordinate conversion needs `NSScreen` and waits for main.
    private static func queryIcons(dockPid: pid_t) -> [RawIcon] {
        guard let axDockChildren = try? AXUIElementCreateApplication(dockPid).attributes([kAXChildrenAttribute]).children,
              let axListAttrs = axDockChildren.lazy.compactMap({ try? $0.attributes([kAXRoleAttribute, kAXChildrenAttribute]) }).first(where: { $0.role == kAXListRole }),
              let axListChildren = axListAttrs.children else { return [] }
        return axListChildren.compactMap { element in
            guard let attrs = try? element.attributes([kAXSubroleAttribute, kAXIsApplicationRunningAttribute, kAXURLAttribute, kAXTitleAttribute, kAXPositionAttribute, kAXSizeAttribute]),
                  attrs.subrole == kAXApplicationDockItemSubrole, attrs.appIsRunning ?? false,
                  let position = attrs.position, let size = attrs.size else { return nil }
            let app = resolveApplication(attrs)
            let label = attrs.title ?? app?.localizedName
            return RawIcon(bundleIdentifier: app?.bundleIdentifier, label: label, pid: app?.processIdentifier, position: position, size: size)
        }
    }

    private static func resolveApplication(_ attrs: AXAttributes) -> NSRunningApplication? {
        let running = NSWorkspace.shared.runningApplications
        if let url = attrs.url?.standardizedFileURL.resolvingSymlinksInPath() {
            if let match = running.first(where: { $0.bundleURL?.standardizedFileURL.resolvingSymlinksInPath() == url }) {
                return match
            }
        }
        if let title = attrs.title, !title.isEmpty {
            if let match = running.first(where: { $0.localizedName == title }) {
                return match
            }
        }
        return nil
    }

    /// Main thread: AX space is anchored at the primary display's top-left with y growing down; screen
    /// space is anchored at its bottom-left with y growing up.
    private static func toScreenIcon(_ raw: RawIcon) -> DockIcon? {
        guard raw.size.width > 0, raw.size.height > 0, let primary = NSScreen.screens.first else { return nil }
        let frame = primary.frame
        let rect = CGRect(x: frame.minX + raw.position.x,
                         y: frame.maxY - raw.position.y - raw.size.height,
                         width: raw.size.width,
                         height: raw.size.height)
        return DockIcon(id: DockItemId(bundleIdentifier: raw.bundleIdentifier, label: raw.label), rect: rect, pid: raw.pid)
    }
}
