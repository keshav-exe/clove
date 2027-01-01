import Foundation

/// Something only you can switch on, in System Settings. `PermissionGuide`
/// walks you through it.
enum MacPermission: String {
    case accessibility, fullDisk

    var title: String {
        switch self {
        case .accessibility: "Accessibility"
        case .fullDisk: "Full Disk Access"
        }
    }

    /// macOS 27.3 rebuilt both lists. They no longer take an app dropped onto
    /// them: apps are added with the + button, and only the window it opens
    /// for choosing one still takes a drop.
    static let listsTakeDrops = if #available(macOS 27.3, *) { false } else { true }

    var settingsURL: URL {
        let list = switch self {
        case .accessibility: "Privacy_Accessibility"
        case .fullDisk: "Privacy_AllFiles"
        }
        return URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?\(list)")!
    }

    var isGranted: Bool {
        switch self {
        case .accessibility: AccessibilityAccess.isGranted
        case .fullDisk: Self.canReadTrash
        }
    }

    /// There's no asking about Full Disk Access, only trying something that needs it.
    private static var canReadTrash: Bool {
        let trash = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".Trash")
        return (try? FileManager.default.contentsOfDirectory(atPath: trash.path(percentEncoded: false))) != nil
    }
}
