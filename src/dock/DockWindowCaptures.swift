import Cocoa
import ScreenCaptureKit

/// A captured window thumbnail: the image plus the window's logical size, which the layout needs to
/// keep thumbnails aspect-correct.
struct DockCapturedWindow {
    let image: CGImage
    let size: CGSize
    /// Window title when the WindowServer or ScreenCaptureKit reports one; falls back to app name.
    let title: String?
    let appName: String?
    let icon: NSImage?
    /// The app's frontmost window: `CGWindowListCopyWindowInfo` lists windows front-to-back, so the
    /// first match per pid is the focused one — the thumbnail that gets the selection indicator.
    let isFrontmost: Bool
    /// Identity for click-to-focus: the owning app and the window's CGWindowID, matched back to the
    /// app's AX window element when a thumbnail is clicked.
    let pid: pid_t
    let windowID: CGWindowID
}

/// Screenshots of one app's windows for the Dock hover preview: layer-0 real windows of the pid,
/// captured off-main inside one `ActiveWindowCaptures` slot — using `CGWindowListCreateImage` for
/// current-Space windows and falling back cleanly to `ScreenCaptureKit` (`SCScreenshotManager` on
/// macOS 14+, single-frame `SCStream` with proper teardown on macOS 13) for off-Space, hidden, or
/// otherwise uncapturable windows (e.g., Edge/Chromium across Spaces).
enum DockWindowCaptures {
    private static let maxThumbnailPixel = 720
    /// Filter out Chromium/Electron invisible helper strips (e.g., Edge's 1920x30 top bar and 64x64
    /// icon windows) that share layer 0 and alpha 1.0 with real browser windows.
    private static let minWindowWidth: CGFloat = 100
    private static let minWindowHeight: CGFloat = 60

    fileprivate struct WindowCandidate {
        let wid: CGWindowID
        let bounds: CGRect
        let title: String?
        let isOnScreen: Bool
    }

    static func capture(appPid: pid_t, isCancelled: @escaping () -> Bool = { false }, completion: @escaping ([DockCapturedWindow]) -> Void) {
        guard ScreenRecordingPermission.status == .granted else {
            completion([])
            return
        }
        var windows = onScreenWindows(pid: appPid)
        let usedOffSpaceFallback = windows.isEmpty
        if windows.isEmpty {
            // The app's windows live on another Space, are minimized, or belong to a hidden app.
            windows = offSpaceWindows(pid: appPid)
        }
        guard !windows.isEmpty else {
            Logger.debug { "DockPreview: no candidate windows for pid \(appPid)" }
            completion([])
            return
        }
        let app = NSRunningApplication(processIdentifier: appPid)
        let appIcon = app?.icon
        let appName = app?.localizedName
        ActiveWindowCaptures.run { finish in
            var captured: [DockCapturedWindow] = []
            captured.reserveCapacity(windows.count)

            // Lazily fetched once per hover capture if any window needs ScreenCaptureKit.
            var shareableByID: [CGWindowID: Any]?

            for (index, entry) in windows.enumerated() {
                guard !ActiveWindowCaptures.isTerminating, !isCancelled() else { break }
                var image: CGImage?
                var resolvedTitle = entry.title

                if !usedOffSpaceFallback && entry.isOnScreen {
                    image = captureImage(wid: entry.wid, bounds: entry.bounds)
                }
                if image == nil, #available(macOS 13.0, *) {
                    guard !ActiveWindowCaptures.isTerminating, !isCancelled() else { break }
                    if shareableByID == nil {
                        shareableByID = fetchShareableWindows(pid: appPid)
                    }
                    guard !ActiveWindowCaptures.isTerminating, !isCancelled() else { break }
                    if let scWindow = shareableByID?[entry.wid] as? SCWindow {
                        if resolvedTitle == nil, let t = scWindow.title, !t.isEmpty {
                            resolvedTitle = t
                        }
                        image = captureWithScreenCaptureKit(window: scWindow, bounds: entry.bounds).flatMap { downscaled($0) }
                    }
                }
                if let image {
                    captured.append(DockCapturedWindow(image: image, size: entry.bounds.size,
                                                       title: resolvedTitle, appName: appName, icon: appIcon,
                                                       isFrontmost: index == 0,
                                                       pid: appPid, windowID: entry.wid))
                }
            }
            if isCancelled() {
                finish()
                completion([])
                return
            }
            // Drop untitled solid-color helper windows (e.g. 64Gram/Qt's hidden 500x500 grey box)
            // when the app also has at least one real titled or non-solid window.
            let hasRealContentWindow = captured.contains { ($0.title != nil) || !isNearlySolidColor($0.image) }
            if captured.count > 1 && hasRealContentWindow {
                captured.removeAll { $0.title == nil && isNearlySolidColor($0.image) }
                // Re-mark frontmost if the ghost window sat at index 0.
                if !captured.contains(where: { $0.isFrontmost }), let first = captured.first {
                    captured[0] = DockCapturedWindow(
                        image: first.image, size: first.size,
                        title: first.title, appName: first.appName, icon: first.icon,
                        isFrontmost: true, pid: first.pid, windowID: first.windowID
                    )
                }
            }
            if captured.isEmpty {
                Logger.debug { "DockPreview: captured 0/\(windows.count) windows for \(appName ?? "pid \(appPid)") (offSpace=\(usedOffSpaceFallback))" }
            }
            finish()
            completion(captured)
        }
    }

    /// Windows of the app that the on-screen-only list misses because they sit on another Space,
    /// are minimized, or belong to a hidden app. Prefers AX-reported window IDs to exclude internal
    /// helper windows; falls back to all real-sized layer-0 CGWindows when AX yields none (which
    /// happens with Chromium/Edge windows parked on another Space).
    private static func offSpaceWindows(pid: pid_t) -> [WindowCandidate] {
        let axApp = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        var axKeep = Set<CGWindowID>()
        if AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &value) == .success,
           let elements = value as? [AXUIElement] {
            for element in elements {
                var minimizedRef: CFTypeRef?
                AXUIElementCopyAttributeValue(element, kAXMinimizedAttribute as CFString, &minimizedRef)
                if let flag = minimizedRef as? NSNumber, flag.boolValue { continue }
                if let wid = try? element.cgWindowId() { axKeep.insert(wid) }
            }
        }
        var results: [WindowCandidate] = []
        for window in CGWindow.windows([]) {
            guard window.layer() == 0,
                  window.ownerPID() == pid,
                  let alpha = window.alpha(), alpha > 0.01,
                  let bounds = window.bounds(),
                  isRealWindowSize(bounds.size),
                  let wid = window.id() else { continue }
            if !axKeep.isEmpty && !axKeep.contains(wid) { continue }
            let title = (window[kCGWindowName] as? String).flatMap { $0.isEmpty ? nil : $0 }
            results.append(WindowCandidate(wid: wid, bounds: bounds, title: title, isOnScreen: false))
        }
        return results
    }

    /// On-screen, layer-0 windows of the app with a real size. Preserves front-to-back order so
    /// the first entry is the app's focused window.
    private static func onScreenWindows(pid: pid_t) -> [WindowCandidate] {
        var results: [WindowCandidate] = []
        for window in CGWindow.windows(.optionOnScreenOnly) {
            guard window.ownerPID() == pid,
                  window.layer() == 0,
                  let alpha = window.alpha(), alpha > 0.01,
                  let bounds = window.bounds(),
                  isRealWindowSize(bounds.size),
                  let wid = window.id() else { continue }
            let title = (window[kCGWindowName] as? String).flatMap { $0.isEmpty ? nil : $0 }
            results.append(WindowCandidate(wid: wid, bounds: bounds, title: title, isOnScreen: true))
        }
        return results
    }

    private static func isRealWindowSize(_ size: CGSize) -> Bool {
        size.width >= minWindowWidth && size.height >= minWindowHeight
    }

    private static func captureImage(wid: CGWindowID, bounds: CGRect) -> CGImage? {
        guard let image = CGWindowListCreateImage(bounds, .optionIncludingWindow, wid, [.boundsIgnoreFraming]) else {
            return nil
        }
        return downscaled(image)
    }

    @available(macOS 13.0, *)
    private static func fetchShareableWindows(pid: pid_t) -> [CGWindowID: SCWindow] {
        let done = DispatchSemaphore(value: 0)
        var map: [CGWindowID: SCWindow] = [:]
        Task.detached(priority: .userInitiated) {
            defer { done.signal() }
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
                for window in content.windows where window.owningApplication?.processID == pid {
                    map[window.windowID] = window
                }
            } catch {
                Logger.warning { "DockPreview: SCShareableContent failed for pid \(pid): \(error)" }
            }
        }
        _ = done.wait(timeout: .now() + 2.5)
        return map
    }

    /// Captures a single window image via ScreenCaptureKit. Uses `SCScreenshotManager` on macOS 14+
    /// (fast, no persistent stream) and falls back to a properly torn-down single-frame `SCStream`
    /// on macOS 13.
    @available(macOS 13.0, *)
    private static func captureWithScreenCaptureKit(window: SCWindow, bounds: CGRect) -> CGImage? {
        let target = targetCaptureSize(for: bounds.size)
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        config.width = Int(target.width)
        config.height = Int(target.height)
        config.showsCursor = false

        let done = DispatchSemaphore(value: 0)
        var result: CGImage?

        if #available(macOS 14.0, *) {
            Task.detached(priority: .userInitiated) {
                defer { done.signal() }
                do {
                    result = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                } catch {
                    Logger.debug { "DockPreview: SCScreenshotManager failed for wid \(window.windowID): \(error)" }
                }
            }
            _ = done.wait(timeout: .now() + 2.5)
            return result
        }

        let grabber = SingleFrameGrabber()
        Task.detached(priority: .userInitiated) {
            defer { done.signal() }
            do {
                let stream = SCStream(filter: filter, configuration: config, delegate: nil)
                try stream.addStreamOutput(grabber, type: .screen, sampleHandlerQueue: .global(qos: .userInitiated))
                try await stream.startCapture()
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    DispatchQueue.global(qos: .userInitiated).async {
                        _ = grabber.done.wait(timeout: .now() + 2.0)
                        continuation.resume()
                    }
                }
                try? await stream.stopCapture()
                result = grabber.image
            } catch {
                Logger.debug { "DockPreview: SCStream capture failed for wid \(window.windowID): \(error)" }
            }
        }
        _ = done.wait(timeout: .now() + 3.0)
        return result
    }

    private static func targetCaptureSize(for bounds: CGSize) -> CGSize {
        let w = max(2, bounds.width)
        let h = max(2, bounds.height)
        let longest = max(w, h)
        let scale = longest > CGFloat(maxThumbnailPixel) ? CGFloat(maxThumbnailPixel) / longest : 1
        let scaledW = max(2, Int((w * scale).rounded()) & ~1)
        let scaledH = max(2, Int((h * scale).rounded()) & ~1)
        return CGSize(width: scaledW, height: scaledH)
    }

    private static let ciContext = CIContext()

    @available(macOS 12.3, *)
    private final class SingleFrameGrabber: NSObject, SCStreamOutput {
        let done = DispatchSemaphore(value: 0)
        private(set) var image: CGImage?

        func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
            guard image == nil, type == .screen,
                  let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
            let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
            image = ciContext.createCGImage(ciImage, from: ciImage.extent)
            done.signal()
        }
    }

    /// Captures come back at the window's backing resolution; a 5K window would otherwise pin tens of
    /// megabytes per thumbnail. Redrawing into a smaller context is one off-main pass.
    private static func downscaled(_ image: CGImage) -> CGImage {
        let longest = max(image.width, image.height)
        guard longest > maxThumbnailPixel else {
            return image
        }
        let scale = CGFloat(maxThumbnailPixel) / CGFloat(longest)
        let size = CGSize(width: max(1, (CGFloat(image.width) * scale).rounded()), height: max(1, (CGFloat(image.height) * scale).rounded()))
        guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return image
        }
        context.draw(image, in: CGRect(origin: .zero, size: size))
        return context.makeImage() ?? image
    }

    /// Samples an image into a tiny 8x8 bitmap to detect blank/solid-color ghost windows (like Qt's
    /// grey placeholder windows) without scanning full resolution pixels.
    private static func isNearlySolidColor(_ image: CGImage) -> Bool {
        let sampleSide = 8
        var buf = [UInt8](repeating: 0, count: sampleSide * sampleSide * 4)
        guard let ctx = CGContext(
            data: &buf, width: sampleSide, height: sampleSide,
            bitsPerComponent: 8, bytesPerRow: sampleSide * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return false }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: sampleSide, height: sampleSide))
        var minR = 255, maxR = 0, minG = 255, maxG = 0, minB = 255, maxB = 0
        for i in 0..<(sampleSide * sampleSide) {
            let p = i * 4
            let r = Int(buf[p]), g = Int(buf[p + 1]), b = Int(buf[p + 2])
            if r < minR { minR = r }; if r > maxR { maxR = r }
            if g < minG { minG = g }; if g > maxG { maxG = g }
            if b < minB { minB = b }; if b > maxB { maxB = b }
        }
        return (maxR - minR) <= 8 && (maxG - minG) <= 8 && (maxB - minB) <= 8
    }
}
