//
//  Takes Gulp's pictures: the real app, with made-up history, in front of a
//  painting. Run it through scripts/shots.sh, which builds the app and passes:
//
//      shots <Gulp.app> <backdrop image> <work folder> <output folder>
//
//  Glass shows whatever is behind the window, so the painting is a window of our
//  own, and pictures are taken of the screen rather than of Gulp's window.
//

import AppKit
import ApplicationServices
import ScreenCaptureKit

struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

let arguments = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
guard arguments.count == 4 else { print("Run scripts/shots.sh instead."); exit(2) }
let (app, backdrop, home, out) = (arguments[0], arguments[1], arguments[2], arguments[3])
let historyURL = home.appending(path: "Library/Application Support/GalleryDL/history.json")

// MARK: - Made-up history

/// Encoded like Gulp's own `DownloadRun` (Models/DownloadRun.swift).
struct Run: Encodable {
    struct Log: Encodable {
        let id = UUID()
        let timestamp: Date
        let message: String
        let type: String
    }

    let id = UUID()
    let url: String
    let timestamp: Date
    let outputDirectory: String
    let status: String
    let fileCount: Int
    let logs: [Log]
    let totalBytes: Int64?

    /// A finished download. Gulp takes the row's title from the folder the files
    /// share, or from the link itself for a single `directlink` file.
    static func done(_ url: String, _ folder: String, _ ago: TimeInterval, files: Int, skipped: Int = 0, mb: Double) -> Run {
        let date = Date(timeIntervalSinceNow: -ago)
        let output = home.appending(path: "Downloads").path
        let logs = (1...files).map { n in
            let path = "\(output)/\(folder)/\(n).jpg"
            return n <= skipped ? Log(timestamp: date, message: "# \(path)", type: "skip")
                                : Log(timestamp: date, message: path, type: "download")
        }
        return Run(url: url, timestamp: date, outputDirectory: output, status: "completed",
                   fileCount: files, logs: logs, totalBytes: Int64(mb * 1e6))
    }

    static func failed(_ url: String, _ ago: TimeInterval, error: String) -> Run {
        let date = Date(timeIntervalSinceNow: -ago)
        return Run(url: url, timestamp: date, outputDirectory: home.appending(path: "Downloads").path, status: "failed",
                   fileCount: 0, logs: [Log(timestamp: date, message: "Starting download...", type: "info"),
                                        Log(timestamp: date + 2, message: error, type: "error")], totalBytes: nil)
    }
}

let minute = 60.0, hour = 3600.0, day = 86400.0

/// Five, so the window is exactly full once the new download joins them.
@MainActor let feed: [Run] = [
    .done("https://www.flickr.com/photos/harbour/albums/lighthouses", "flickr/Lighthouses", 6 * minute, files: 212, mb: 684.3),
    .done("https://www.pinterest.com/studio/linen-shirts", "pinterest/Linen shirts", 42 * minute, files: 38, skipped: 12, mb: 9.4),
    .done("https://www.wikiart.org/en/utagawa-hiroshige", "wikiart/Utagawa Hiroshige", 5 * hour, files: 96, mb: 71.8),
    .done("https://imgur.com/a/cabins", "imgur/Cabins in the snow", 26 * hour, files: 14, mb: 22.6),
    .done("https://upload.wikimedia.org/moon-map-1647.jpg", "directlink", 27 * hour, files: 1, mb: 3.1),
]

@MainActor let failure: [Run] = [
    .failed("https://www.pinterest.com/studio/kitchens/", 4 * minute,
            error: "[pinterest][error] HttpError: '403 Forbidden' for 'https://www.pinterest.com/studio/kitchens/'"),
    .done("https://www.flickr.com/photos/harbour/albums/cranes", "flickr/Paper cranes", 2 * day, files: 64, mb: 118.5),
    .done("https://imgur.com/a/tram-tickets", "imgur/Tram tickets", 3 * day, files: 21, mb: 30.2),
    .done("https://www.wikiart.org/en/utagawa-hiroshige", "wikiart/Utagawa Hiroshige", 4 * day, files: 96, mb: 71.8),
    .done("https://www.tumblr.com/tinytrains", "tumblr/tinytrains", 5 * day, files: 120, mb: 96.7),
    .done("https://upload.wikimedia.org/moon-map-1647.jpg", "directlink", 6 * day, files: 1, mb: 3.1),
    .done("https://www.flickr.com/photos/harbour/albums/lighthouses", "flickr/Lighthouses", 7 * day, files: 212, mb: 684.3),
    .done("https://imgur.com/a/cabins", "imgur/Cabins in the snow", 8 * day, files: 14, mb: 22.6),
]

/// Four, as many as fit whole above the edge of the picture.
@MainActor let again: [Run] = [
    .done("https://www.flickr.com/photos/harbour/albums/lighthouses", "flickr/Lighthouses", 20, files: 226, skipped: 212, mb: 41.2),
    .done("https://www.flickr.com/photos/harbour/albums/lighthouses", "flickr/Lighthouses", 7 * day, files: 212, mb: 684.3),
    .done("https://www.tumblr.com/tinytrains", "tumblr/tinytrains", 8 * day, files: 120, mb: 96.7),
    .done("https://imgur.com/a/cabins", "imgur/Cabins in the snow", 9 * day, files: 14, mb: 22.6),
]

// MARK: - The stage

/// The painting, in a window just big enough to be all the camera sees.
@MainActor final class Stage {
    let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
    /// What the camera sees, from the screen's top left as Accessibility and capture count it.
    private(set) var frame = CGRect.zero
    private let painting: NSImage

    init(painting: NSImage) {
        self.painting = painting
        window.isReleasedWhenClosed = false
        // On whichever Space Gulp opens in.
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
    }

    /// `look` is the part of the painting to show, 0...1 from its top left.
    func set(_ size: CGSize, look: CGPoint) {
        let screen = NSScreen.screens[0].frame
        frame = CGRect(x: ((screen.width - size.width) / 2).rounded(), y: ((screen.height - size.height) / 2).rounded(),
                       width: size.width, height: size.height)
        // A little over the edges, so blurred glass never samples the desktop.
        let outer = frame.insetBy(dx: -60, dy: -60)
        window.setFrame(CGRect(x: outer.minX, y: screen.height - outer.maxY, width: outer.width, height: outer.height), display: false)

        let scale = max(outer.width / painting.size.width, outer.height / painting.size.height)
        let drawn = CGSize(width: painting.size.width * scale, height: painting.size.height * scale)
        let view = NSView(frame: CGRect(origin: .zero, size: outer.size))
        let image = NSImageView(frame: CGRect(x: (outer.width - drawn.width) * look.x, y: (outer.height - drawn.height) * (1 - look.y),
                                              width: drawn.width, height: drawn.height))
        image.image = painting
        image.imageScaling = .scaleAxesIndependently
        view.addSubview(image)
        window.contentView = view
        window.orderFrontRegardless()
    }

    /// Throws unless the camera sees only Gulp and, right behind it, the painting:
    /// anything else would put your desktop in a public picture.
    func check(_ gulp: Gulp) throws {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for info in windows {   // front to back
            guard let bounds = CGRect(dictionaryRepresentation: info[kCGWindowBounds as String] as! CFDictionary),
                  bounds.intersects(frame), info[kCGWindowAlpha as String] as? Double != 0,
                  // The menu bar's own layer, which is clear but covers the whole screen.
                  info[kCGWindowOwnerName as String] as? String != "MenuBarAgent" else { continue }
            if info[kCGWindowNumber as String] as? Int == window.windowNumber, bounds.contains(frame) { return }
            guard info[kCGWindowOwnerPID as String] as? pid_t == gulp.pid else {
                throw Failure("\(info[kCGWindowOwnerName as String] ?? "Another app") got in the picture. Try again without touching anything.")
            }
        }
        throw Failure("The painting isn't on screen, so your desktop would be in the picture. Try again without switching Spaces.")
    }
}

// MARK: - The app

/// One launch of Gulp, in a home folder of its own, driven through Accessibility.
@MainActor final class Gulp {
    private let process = Process()
    private let element: AXUIElement
    var pid: pid_t { process.processIdentifier }

    init(app: URL, runs: [Run]) throws {
        try JSONEncoder().encode(["runs": runs]).withVersion().write(to: historyURL)
        process.executableURL = app.appending(path: "Contents/MacOS/Gulp")
        process.environment = ProcessInfo.processInfo.environment.merging(
            ["HOME": home.path, "CFFIXED_USER_HOME": home.path]) { $1 }
        process.arguments = ["-outputDirectory", home.appending(path: "Downloads").path,
                             "-showNotifications", "NO", "-AppleInterfaceStyle", "Dark", "-ApplePersistenceIgnoreState", "YES"]
        try process.run()
        element = AXUIElementCreateApplication(process.processIdentifier)
        Self.open = self
    }

    /// The one that's open, so a failure doesn't leave it running.
    static var open: Gulp?

    func quit() async throws {
        process.terminate()
        while process.isRunning { try await Task.sleep(for: .milliseconds(50)) }
    }

    /// Puts the window at its place on the stage and gives the icons time to load.
    func place(_ frame: CGRect) async throws {
        let window = try await find("a window") { Self.value($0, kAXRoleAttribute) as? String == kAXWindowRole }
        AXUIElementSetAttributeValue(element, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        func move(to frame: CGRect) async throws {
            var origin = frame.origin, size = frame.size
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &origin)!)
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &size)!)
            try await Task.sleep(for: .milliseconds(300))
        }
        try await move(to: frame)
        try await Task.sleep(for: .seconds(2.5))
        // Grey text starts out too bright on the glass, and settles once the field
        // has had something in it.
        try await paste("https://")
        try await Task.sleep(for: .milliseconds(400))
        try await paste("")
        try await Task.sleep(for: .seconds(1))
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == process.processIdentifier else {
            throw Failure("Gulp isn't in front, and its glass goes flat when it's inactive.")
        }
    }

    /// Fills the link field, as a paste does.
    func paste(_ link: String) async throws {
        let field = try await find("the link field") { Self.value($0, kAXRoleAttribute) as? String == kAXTextFieldRole }
        AXUIElementSetAttributeValue(field, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, link as CFString)
    }

    func pressReturn() {
        for down in [true, false] {
            CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: down)?.postToPid(process.processIdentifier)
        }
    }

    /// Performs an accessibility action that a row offers by name, like "Show Log".
    func perform(_ name: String) async throws {
        let row = try await find("“\(name)”") { Self.action(named: name, on: $0) != nil }
        AXUIElementPerformAction(row, Self.action(named: name, on: row)! as CFString)
    }

    /// Until the newest run is no longer in progress.
    func finishDownload() async throws {
        struct History: Decodable { struct Run: Decodable { let status: String }; let runs: [Run] }
        for _ in 1...600 {
            try await Task.sleep(for: .milliseconds(100))
            let history = try JSONDecoder().decode(History.self, from: Data(contentsOf: historyURL))
            if let status = history.runs.first?.status, history.runs.count > feed.count, status != "inProgress" {
                guard status == "completed" else { throw Failure("The download ended as “\(status)”.") }
                return
            }
        }
        throw Failure("The download never finished.")
    }

    private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, name as CFString, &value)
        return value
    }

    /// Custom actions are listed as "Name:Show Log\nTarget:…".
    private static func action(named name: String, on element: AXUIElement) -> String? {
        var names: CFArray?
        AXUIElementCopyActionNames(element, &names)
        return (names as? [String])?.first { $0 == name || $0.hasPrefix("Name:\(name)\n") }
    }

    private func find(_ what: String, where matches: (AXUIElement) -> Bool) async throws -> AXUIElement {
        func search(_ element: AXUIElement) -> AXUIElement? {
            if matches(element) { return element }
            for child in Self.value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
                if let found = search(child) { return found }
            }
            return nil
        }
        for _ in 1...50 {
            if let found = search(element) { return found }
            try await Task.sleep(for: .milliseconds(200))
        }
        throw Failure("Couldn't find \(what) in Gulp.")
    }
}

extension Data {
    /// `{"runs":…}` with the schema version Gulp expects beside it.
    func withVersion() throws -> Data {
        var file = try JSONSerialization.jsonObject(with: self) as! [String: Any]
        file["version"] = 1
        return try JSONSerialization.data(withJSONObject: file)
    }
}

// MARK: - The camera

@MainActor final class Camera: NSObject, SCStreamDelegate, SCRecordingOutputDelegate {
    private var stream: SCStream?
    private var finished: CheckedContinuation<Void, Never>?

    private func setup(_ frame: CGRect) async throws -> (SCContentFilter, SCStreamConfiguration) {
        let content = try await SCShareableContent.current
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else { throw Failure("No display.") }
        let config = SCStreamConfiguration()
        config.sourceRect = frame
        config.width = Int(frame.width) * 2
        config.height = Int(frame.height) * 2
        config.showsCursor = false
        config.colorSpaceName = CGColorSpace.sRGB
        config.captureResolution = .best
        return (SCContentFilter(display: display, excludingWindows: []), config)
    }

    /// With the system's own tool: ScreenCaptureKit's stills leave out window shadows.
    func still(_ frame: CGRect, to url: URL) throws {
        let region = [frame.minX, frame.minY, frame.width, frame.height].map { String(Int($0)) }.joined(separator: ",")
        let process = try Process.run(URL(fileURLWithPath: "/usr/sbin/screencapture"), arguments: ["-x", "-R", region, url.path])
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure("Couldn't take \(url.lastPathComponent).") }
        print("  \(url.lastPathComponent)")
    }

    func record(_ frame: CGRect, to url: URL) async throws {
        try? FileManager.default.removeItem(at: url)
        let (filter, config) = try await setup(frame)
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        let output = SCRecordingOutputConfiguration()
        output.outputURL = url
        output.outputFileType = .mov
        output.videoCodecType = .hevc
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addRecordingOutput(SCRecordingOutput(configuration: output, delegate: self))
        try await stream.startCapture()
        self.stream = stream
    }

    func stop() async throws {
        await withCheckedContinuation { continuation in
            finished = continuation
            Task { try? await stream?.stopCapture() }
        }
        stream = nil
    }

    nonisolated func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        Task { @MainActor in finished?.resume(); finished = nil }
    }

    nonisolated func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: any Error) {
        Task { @MainActor in print("Recording failed: \(error)"); finished?.resume(); finished = nil }
    }
}

// MARK: - The pictures

@MainActor func takePictures() async throws {
    guard AXIsProcessTrusted(), CGPreflightScreenCaptureAccess() else {
        throw Failure("Your terminal needs Accessibility and Screen Recording, in System Settings › Privacy & Security.")
    }
    guard let painting = NSImage(contentsOf: backdrop) else { throw Failure("Can't read \(backdrop.path).") }
    let stage = Stage(painting: painting), camera = Camera()

    // Gulp offers a link that's on the clipboard, which would put yours in the picture.
    let clipboard = (NSPasteboard.general.pasteboardItems ?? []).map { item in
        let copy = NSPasteboardItem()
        for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }
        return copy
    }
    NSPasteboard.general.clearContents()
    // The pointer would light up whatever row it's over.
    let pointer = CGEvent(source: nil)?.location ?? .zero
    CGWarpMouseCursorPosition(CGPoint(x: 2, y: NSScreen.screens[0].frame.height / 2))
    defer {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(clipboard)
        CGWarpMouseCursorPosition(pointer)
    }

    /// Sets the stage and opens Gulp on it, `inset` from the stage's top left.
    func open(_ runs: [Run], stage size: CGSize, look: CGPoint, window: CGSize, inset: CGPoint) async throws -> Gulp {
        stage.set(size, look: look)
        let gulp = try Gulp(app: app, runs: runs)
        do {
            try await gulp.place(CGRect(x: stage.frame.minX + inset.x, y: stage.frame.minY + inset.y, width: window.width, height: window.height))
        } catch {
            try await gulp.quit()
            throw error
        }
        return gulp
    }

    func shoot(_ gulp: Gulp, _ name: String) throws {
        try stage.check(gulp)
        try camera.still(stage.frame, to: out.appending(path: name))
        try stage.check(gulp)
    }

    // The window, and a download from paste to done.
    var gulp = try await open(feed, stage: CGSize(width: 720, height: 480), look: CGPoint(x: 0.5, y: 0.5),
                              window: CGSize(width: 560, height: 420), inset: CGPoint(x: 80, y: 30))
    do {
        try stage.check(gulp)
        try await camera.record(stage.frame, to: out.appending(path: "download.mov"))
        try await Task.sleep(for: .seconds(1.2))
        try await gulp.paste("https://www.wikiart.org/en/hilma-af-klint")
        try await Task.sleep(for: .seconds(1.2))
        gulp.pressReturn()
        try stage.check(gulp)
        try await gulp.finishDownload()
        try await Task.sleep(for: .seconds(2))
        try stage.check(gulp)
        try await camera.stop()
    } catch {
        try await gulp.quit()
        throw error
    }
    try await gulp.quit()

    // The close-ups, with the same strip of painting on every side. The site opens them 640 wide, so they're
    // taken at that size: any smaller and they'd be stretched.

    // A failed download with its log open.
    gulp = try await open(failure, stage: CGSize(width: 640, height: 752), look: CGPoint(x: 1, y: 0),
                          window: CGSize(width: 560, height: 672), inset: CGPoint(x: 40, y: 40))
    try await gulp.perform("Show Log")
    try await Task.sleep(for: .seconds(1))
    try shoot(gulp, "logs.png")
    try await gulp.quit()

    // The same link twice. The window runs off the bottom.
    gulp = try await open(again, stage: CGSize(width: 640, height: 320), look: CGPoint(x: 1, y: 1),
                          window: CGSize(width: 560, height: 420), inset: CGPoint(x: 40, y: 40))
    try shoot(gulp, "again.png")
    try await gulp.quit()
}

NSApplication.shared.setActivationPolicy(.accessory)
Task { @MainActor in
    do {
        try await takePictures()
        exit(0)
    } catch {
        print("Stopped: \(error.localizedDescription)")
        try? await Gulp.open?.quit()
        exit(1)
    }
}
NSApplication.shared.run()
