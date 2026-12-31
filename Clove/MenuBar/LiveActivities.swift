import AppKit

/// The pills macOS 27.3 adds to the menu bar, like Now Playing. They aren't
/// menu bar icons, so the arrow can't hide them, and only System Settings may
/// turn them off.
enum LiveActivities {
    static let nowPlayingID = "com.apple.MediaRemoteUIService"

    static var areInMenuBar: Bool {
        if #available(macOS 27.3, *) { true } else { false }
    }

    /// Whether Now Playing was turned off. Read only: the switch itself needs
    /// an entitlement Apple keeps for System Settings.
    static func isNowPlayingHidden() -> Bool {
        let domain = "com.apple.liveactivitiesd" as CFString
        CFPreferencesAppSynchronize(domain)
        return isNowPlayingHidden(in: CFPreferencesCopyAppValue("AppAuthorizationRecords" as CFString, domain))
    }

    static func isNowPlayingHidden(in records: Any?) -> Bool {
        (records as? [String: Any])?[nowPlayingID] as? Int == 0
    }

    @MainActor
    static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}
