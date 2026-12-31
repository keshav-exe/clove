import AppKit
import Observation
import ServiceManagement

@MainActor
@Observable
final class LaunchAtLogin {
    var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            apply(isEnabled)
        }
    }

    var lastError: String?

    /// Whether macOS started Clove itself at login. Then it goes straight to
    /// the background; you didn't ask for a window. Only known while the app
    /// is launching.
    static var startedThisLaunch: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == kAEOpenApplication else { return false }
        return event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    init() {
        isEnabled = SMAppService.mainApp.status == .enabled
    }

    private func apply(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            lastError = nil
        } catch {
            lastError = error.localizedDescription
            isEnabled = SMAppService.mainApp.status == .enabled
        }
    }
}
