import AppKit
import SwiftUI

extension Notification.Name {
    static let libraryWindowVisibilityDidChange = Notification.Name("libraryWindowVisibilityDidChange")
}

/// Closing Clove's window puts it away; Clove itself keeps running in the
/// notch or menu bar, the way Raycast does. The window is hidden rather than
/// closed, so it comes back at once, where you left it.
@MainActor
final class LibraryWindowTracker: NSObject, NSWindowDelegate {
    static let shared = LibraryWindowTracker()

    private(set) var isLibraryVisible = false
    private weak var window: NSWindow?
    /// SwiftUI's own delegate. It still hears everything but the close.
    private weak var sceneDelegate: (any NSWindowDelegate)?
    private var openWindow: (() -> Void)?

    private override init() {
        super.init()
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(windowChanged), name: name, object: nil)
        }
    }

    func registerOpenWindow(_ action: @escaping () -> Void) {
        openWindow = action
    }

    func bind(window: NSWindow) {
        guard window !== self.window else { return }
        self.window = window
        sceneDelegate = window.delegate
        window.delegate = self
        window.title = "Clove"
        window.isReleasedWhenClosed = false
        update()
    }

    func showLibraryWindow() {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        if let window {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            update()
        } else {
            openWindow?()
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        update()
        return false
    }

    // MARK: - SwiftUI's delegate

    override func responds(to selector: Selector!) -> Bool {
        super.responds(to: selector) || sceneDelegate?.responds(to: selector) == true
    }

    override func forwardingTarget(for selector: Selector!) -> Any? {
        sceneDelegate?.responds(to: selector) == true ? sceneDelegate : super.forwardingTarget(for: selector)
    }

    // MARK: - Visibility

    @objc private func windowChanged(_ notification: Notification) {
        if notification.object as? NSWindow === window { update() }
    }

    private func update() {
        let isVisible = window.map { $0.isVisible && !$0.isMiniaturized } ?? false
        guard isLibraryVisible != isVisible else { return }
        isLibraryVisible = isVisible
        NotificationCenter.default.post(name: .libraryWindowVisibilityDidChange, object: nil)
    }
}

struct LibraryWindowAccessor: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async {
            if let window = view.window {
                LibraryWindowTracker.shared.bind(window: window)
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            if let window = nsView.window {
                LibraryWindowTracker.shared.bind(window: window)
            }
        }
    }
}

/// Runs a page's live work only while Clove's window is on screen. Closing the
/// window only hides it, so a plain `.task` would keep polling forever.
private struct WhileWindowVisible: ViewModifier {
    let work: @MainActor @Sendable () async -> Void
    @State private var isVisible = LibraryWindowTracker.shared.isLibraryVisible

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .libraryWindowVisibilityDidChange)) { _ in
                isVisible = LibraryWindowTracker.shared.isLibraryVisible
            }
            .task(id: isVisible) {
                guard isVisible else { return }
                await work()
            }
    }
}

extension View {
    func whileWindowVisible(_ work: @escaping @MainActor @Sendable () async -> Void) -> some View {
        modifier(WhileWindowVisible(work: work))
    }
}
