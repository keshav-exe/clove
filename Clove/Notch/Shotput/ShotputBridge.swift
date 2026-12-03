import AppKit
import ImageIO
import Observation
import UniformTypeIdentifiers

/// One of Shotput's pins, as Shotput keeps it in its index.
struct ShotputPin: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let date: Date
    let appName: String?
    let scale: CGFloat
    /// A dropped file's own name. Nil for a capture, which Shotput keeps as a PNG.
    var name: String?
    var source: String?

    var isCapture: Bool { name == nil }

    var type: UTType {
        guard let name else { return .png }
        return UTType(filenameExtension: (name as NSString).pathExtension) ?? .data
    }

    var isImage: Bool { isCapture || type.conforms(to: .image) }

    /// "Screenshot · Safari", or the file's own name.
    var title: String {
        if let name { return (name as NSString).deletingPathExtension }
        return appName.map { "Screenshot · \($0)" } ?? "Screenshot"
    }
}

/// Shotput, living in Clove's island as a tab. Shotput is the smaller app, so
/// when both are here it moves in: Clove draws its pins and takes its drops,
/// and Shotput stops drawing an island of its own over the same notch.
///
/// Clove reads the pins straight out of Shotput's container (same team, so
/// macOS allows it) and leaves dropped files in an inbox there. Everything
/// else is asked of Shotput by distributed notification: a sandboxed app
/// hears only a notification's name and its `object` string, so that's all
/// either side sends. The other half is `CloveHost` in Shotput.
@MainActor
@Observable
final class ShotputBridge {
    static let shared = ShotputBridge()

    static let bundleID = "app.shotput.Shotput"
    static let website = URL(string: "https://shotput.kshv.me")!

    // Posted by Clove.
    static let host = Notification.Name("com.kshvbgde.clove.shotput.host")
    static let command = Notification.Name("com.kshvbgde.clove.shotput.command")
    // Posted by Shotput.
    static let hello = Notification.Name("app.shotput.ext.hello")
    static let state = Notification.Name("app.shotput.ext.state")
    static let pinsDidChange = Notification.Name("app.shotput.ext.pinsDidChange")
    static let didPin = Notification.Name("app.shotput.ext.didPin")
    static let dragCapture = Notification.Name("app.shotput.ext.dragCapture")
    static let showPins = Notification.Name("app.shotput.ext.showPins")
    /// Shotput's icon changed between Gradient and Flat; the object is which.
    static let iconStyle = Notification.Name("app.shotput.ext.iconStyle")

    /// Where Shotput is installed, if it is.
    private(set) var appURL: URL?
    /// Its icon, looked up once per install rather than on every render.
    private(set) var appIcon: NSImage?
    private(set) var isRunning = false
    /// What a running Shotput last said it takes at the notch: nil until it
    /// says, "notch:files", "notch" (only its own previews) or "menuBar".
    private(set) var dropState: String?
    private(set) var pins: [ShotputPin] = []

    var isInstalled: Bool { appURL != nil }

    /// Something pinned while the island was closed: shown as a moment.
    @ObservationIgnored var onPinned: (ShotputPin) -> Void = { _ in }
    /// Shotput's menu bar icon was clicked: open its tab.
    @ObservationIgnored var onShowPins: () -> Void = {}
    /// A Shotput preview started being dragged.
    @ObservationIgnored var onDragCapture: (UUID) -> Void = { _ in }

    /// Decoded off the main thread when the pins load; views only read it.
    private var thumbnails: [UUID: NSImage] = [:]
    @ObservationIgnored private var icons: [UUID: NSImage] = [:]
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var pending: [String] = []
    @ObservationIgnored private var isHosting = false
    @ObservationIgnored private var launchTask: Task<Void, Never>?

    private init() {}

    // MARK: - Where Shotput keeps things

    private static var container: URL {
        URL.homeDirectory.appending(path: "Library/Containers/\(bundleID)/Data/Library/Application Support/Pins", directoryHint: .isDirectory)
    }

    private var indexURL: URL { Self.container.appending(path: "index.json") }
    private var inboxURL: URL { Self.container.appending(path: "Inbox", directoryHint: .isDirectory) }

    func url(for pin: ShotputPin) -> URL {
        guard let name = pin.name else { return Self.container.appending(path: "\(pin.id.uuidString).png") }
        return Self.container.appending(path: pin.id.uuidString, directoryHint: .isDirectory).appending(path: name)
    }

    private func thumbnailURL(for pin: ShotputPin) -> URL {
        Self.container.appending(path: "Thumbnails/\(pin.id.uuidString).png")
    }

    // MARK: - Listening

    func start() {
        guard observers.isEmpty else { return }
        refreshInstall()
        reload()
        let center = DistributedNotificationCenter.default()
        observers = [
            center.addObserver(forName: Self.hello, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.isRunning = true
                    self.post(Self.host, self.isHosting ? "on" : "off")
                    self.flush()
                }
            },
            center.addObserver(forName: Self.state, object: nil, queue: .main) { [weak self] note in
                let state = note.object as? String
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.isRunning = true
                    self.dropState = state
                    self.flush()
                }
            },
            center.addObserver(forName: Self.pinsDidChange, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reload() }
            },
            center.addObserver(forName: Self.didPin, object: nil, queue: .main) { [weak self] note in
                let id = (note.object as? String).flatMap(UUID.init(uuidString:))
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.reload()
                    if let pin = self.pins.first(where: { $0.id == id }) { self.onPinned(pin) }
                }
            },
            center.addObserver(forName: Self.dragCapture, object: nil, queue: .main) { [weak self] note in
                let id = (note.object as? String).flatMap(UUID.init(uuidString:))
                MainActor.assumeIsolated { if let id { self?.onDragCapture(id) } }
            },
            center.addObserver(forName: Self.showPins, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onShowPins() }
            },
            center.addObserver(forName: Self.iconStyle, object: nil, queue: .main) { [weak self] note in
                let style = note.object as? String
                MainActor.assumeIsolated { self?.refreshIcon(style: style) }
            },
        ]
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == Self.bundleID else { return }
                let quit = name == NSWorkspace.didTerminateApplicationNotification
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if quit {
                        self.isRunning = false
                        self.dropState = nil
                    }
                    self.refreshInstall()
                }
            })
        }
        isRunning = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == Self.bundleID }
    }

    /// Installed or removed since we last looked. Cheap: a Launch Services lookup.
    func refreshInstall() {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID)
        guard url != appURL else { return }
        appURL = url
        refreshIcon()
    }

    /// Shotput's icon as you chose it there. Flat is the art Shotput puts on its own Dock icon,
    /// read from its bundle; Gradient is the bundle's icon, as macOS draws it.
    /// - Parameter style: what Shotput just said it changed to, or nil to read its preferences.
    func refreshIcon(style: String? = nil) {
        guard let appURL else {
            appIcon = nil
            return
        }
        if (style ?? Self.savedIconStyle) == "flat" {
            let name = AppIcon.wantsDarkIcons ? "AppIcon-Flat-Dark" : "AppIcon-Flat"
            let url = appURL.appending(path: "Contents/Resources/\(name).png")
            if let flat = NSImage(contentsOf: url) {
                appIcon = flat
                return
            }
        }
        appIcon = NSWorkspace.shared.icon(forFile: appURL.path(percentEncoded: false))
    }

    /// Read from the file: Shotput is sandboxed, so its preferences live in its container.
    private static var savedIconStyle: String? {
        let url = URL.homeDirectory.appending(path: "Library/Containers/\(bundleID)/Data/Library/Preferences/\(bundleID).plist")
        return NSDictionary(contentsOf: url)?["appIconStyle"] as? String
    }

    /// Tells Shotput whether Clove's island is its home now. Repeated only
    /// when it changes, or when Shotput asks.
    func setHosting(_ hosting: Bool) {
        guard hosting != isHosting else { return }
        isHosting = hosting
        post(Self.host, hosting ? "on" : "off")
    }

    // MARK: - Pins

    func reload() {
        guard let data = try? Data(contentsOf: indexURL),
              let saved = try? JSONDecoder().decode([ShotputPin].self, from: data) else {
            if !pins.isEmpty { pins = [] }
            return
        }
        let present = saved.filter { FileManager.default.fileExists(atPath: url(for: $0).path(percentEncoded: false)) }
        guard present != pins else { return }
        let ids = Set(present.map(\.id))
        thumbnails = thumbnails.filter { ids.contains($0.key) }
        icons = icons.filter { ids.contains($0.key) }
        pins = present
        decodeThumbnails()
    }

    @ObservationIgnored private var decoding: Task<Void, Never>?

    /// Decodes the pins' pictures that aren't cached yet, off the main
    /// thread, and hands them over in one go.
    private func decodeThumbnails() {
        let missing = pins.filter { thumbnails[$0.id] == nil }
            .map { pin in (pin.id, pin.isImage ? [url(for: pin), thumbnailURL(for: pin)] : [thumbnailURL(for: pin)]) }
        guard !missing.isEmpty else { return }
        decoding?.cancel()
        decoding = Task { [weak self] in
            let decoded = await Task.detached(priority: .userInitiated) {
                missing.reduce(into: [UUID: NSImage]()) { result, item in
                    if let image = Self.decode(item.1) { result[item.0] = image }
                }
            }.value
            guard let self, !Task.isCancelled, !decoded.isEmpty else { return }
            self.thumbnails.merge(decoded) { $1 }
        }
    }

    private nonisolated static func decode(_ sources: [URL]) -> NSImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 320,
        ]
        for source in sources {
            guard let imageSource = CGImageSourceCreateWithURL(source as CFURL, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, options as CFDictionary) else { continue }
            return NSImage(cgImage: image, size: CGSize(width: image.width, height: image.height))
        }
        return nil
    }

    /// Decoded at the size the tab shows it. A picture is its own thumbnail;
    /// any other file uses the one Quick Look made for Shotput, if it has
    /// made one yet.
    func picture(for pin: ShotputPin) -> NSImage? {
        thumbnails[pin.id]
    }

    func icon(for pin: ShotputPin) -> NSImage {
        if let cached = icons[pin.id] { return cached }
        let icon = NSWorkspace.shared.icon(forFile: url(for: pin).path(percentEncoded: false))
        icons[pin.id] = icon
        return icon
    }

    /// A capture goes as its image, a file as the file, the way Shotput copies them.
    func copy(_ pin: ShotputPin) {
        let item = NSPasteboardItem()
        if pin.isCapture {
            guard let data = try? Data(contentsOf: url(for: pin)) else { return }
            item.setData(data, forType: .png)
        } else {
            item.setString(url(for: pin).absoluteString, forType: .fileURL)
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([item])
    }

    // MARK: - Asking Shotput

    enum Capture: String {
        case area, window, text
    }

    func capture(_ kind: Capture) { send(kind.rawValue) }
    func open(_ pin: ShotputPin) { send("open:\(pin.id.uuidString)") }
    func remove(_ pin: ShotputPin) {
        // Gone from the tab at once; Shotput confirms by changing its index.
        pins.removeAll { $0.id == pin.id }
        send("remove:\(pin.id.uuidString)")
    }
    func removeAll() {
        pins = []
        send("removeAll")
    }
    func openSettings() { send("settings") }
    func pinCapture(_ id: UUID) { send("pinCapture:\(id.uuidString)") }

    func isPinned(_ id: UUID) -> Bool { pins.contains { $0.id == id } }

    /// Sends at once to a running Shotput; otherwise opens it, out of sight,
    /// and sends once it says hello.
    private func send(_ command: String) {
        if isRunning {
            post(Self.command, command)
            return
        }
        pending.append(command)
        guard launchTask == nil, let appURL else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        NSWorkspace.shared.openApplication(at: appURL, configuration: configuration)
        // A Shotput that never answers doesn't hold commands forever.
        launchTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            self?.pending.removeAll()
            self?.launchTask = nil
        }
    }

    private func flush() {
        launchTask?.cancel()
        launchTask = nil
        let commands = pending
        pending.removeAll()
        commands.forEach { post(Self.command, $0) }
    }

    private func post(_ name: Notification.Name, _ object: String?) {
        DistributedNotificationCenter.default().postNotificationName(name, object: object, userInfo: nil, deliverImmediately: true)
    }

    // MARK: - Dropping

    /// What a drop holds, read off its pasteboard while the drop is still happening.
    enum DropItems {
        case files([URL])
        /// Promised by apps like Photos and Mail: written once they're dropped.
        case promises([NSFilePromiseReceiver])
        /// A picture with no file behind it, such as one from a web page.
        case image(Data)
    }

    static func items(from pasteboard: NSPasteboard) -> DropItems? {
        let urls = (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        if !urls.isEmpty { return .files(Array(urls.prefix(15))) }
        let promises = (pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver]) ?? []
        if !promises.isEmpty { return .promises(Array(promises.prefix(15))) }
        if let image = NSImage(pasteboard: pasteboard), let tiff = image.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            return .image(png)
        }
        return nil
    }

    /// Copies what was dropped into Shotput's inbox, then asks Shotput to pin it.
    /// - Returns: How many went in.
    func pin(_ items: DropItems) async -> Int {
        let inbox = inboxURL
        var count = 0
        switch items {
        case let .files(urls):
            count = await Task.detached(priority: .userInitiated) {
                urls.enumerated().reduce(0) { count, item in
                    count + (Self.deliver(item.element, to: inbox, order: item.offset, source: item.element.path(percentEncoded: false)) ? 1 : 0)
                }
            }.value
        case let .promises(promises):
            for (order, promise) in promises.enumerated() {
                guard let folder = Self.makeSlot(in: inbox, order: order) else { continue }
                let received: Bool = await withCheckedContinuation { continuation in
                    promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: .main) { _, error in
                        continuation.resume(returning: error == nil)
                    }
                }
                if received { count += 1 } else { try? FileManager.default.removeItem(at: folder) }
            }
        case let .image(png):
            let stamp = Date().formatted(.iso8601.year().month().day().dateSeparator(.dash).time(includingFractionalSeconds: false).timeSeparator(.omitted))
            if let folder = Self.makeSlot(in: inbox, order: 0),
               (try? png.write(to: folder.appending(path: "Image \(stamp).png"))) != nil {
                count = 1
            }
        }
        if count > 0 { send("import") }
        return count
    }

    /// One folder per file, named to sort in the order they were dragged.
    private nonisolated static func makeSlot(in inbox: URL, order: Int) -> URL? {
        let stamp = String(format: "%013d-%03d", Int(Date().timeIntervalSince1970 * 1000), order)
        let folder = inbox.appending(path: "\(stamp)-\(UUID().uuidString)", directoryHint: .isDirectory)
        return (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil ? folder : nil
    }

    /// A clone on APFS, so even a large file goes in at once and takes no space.
    private nonisolated static func deliver(_ file: URL, to inbox: URL, order: Int, source: String) -> Bool {
        guard let folder = makeSlot(in: inbox, order: order) else { return false }
        do {
            try FileManager.default.copyItem(at: file, to: folder.appending(path: file.lastPathComponent))
            try? source.write(to: folder.appending(path: ".source"), atomically: true, encoding: .utf8)
            return true
        } catch {
            try? FileManager.default.removeItem(at: folder)
            return false
        }
    }

    // MARK: - What a drag carries

    struct Payload: Equatable {
        var count = 0
        /// A single file's name.
        var name: String?
        /// A Shotput preview being dragged: pinned as a capture, not a file.
        var capture: UUID?
    }

    /// What a drag holds, if any of it can be pinned.
    static func payload(from pasteboard: NSPasteboard) -> Payload? {
        let urls = (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        if !urls.isEmpty {
            return Payload(count: urls.count, name: urls.count == 1 ? FileManager.default.displayName(atPath: urls[0].path(percentEncoded: false)) : nil)
        }
        let promises = (pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver]) ?? []
        if !promises.isEmpty { return Payload(count: promises.count) }
        if NSImage.canInit(with: pasteboard) { return Payload(count: 1) }
        return nil
    }

    /// Shotput is running and wants the notch's drops: files from anywhere,
    /// or only its own previews.
    var takesFileDrops: Bool { dropState == "notch:files" }
    var takesCaptureDrops: Bool { dropState?.hasPrefix("notch") == true }
}
