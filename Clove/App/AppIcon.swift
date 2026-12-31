import AppKit

/// Which icon Clove wears: Gradient, the one built into the app (`clove.icon`), or Flat.
///
/// macOS has no alternate icons for Mac apps, so Flat is set on the Dock while Clove runs, from
/// the AppIconFlat and AppIconFlatDark images: `clove-flat.icon` rendered by Icon Composer's
/// `ictool` (Default and Dark renditions at 824 points, padded to 1024). The bundle itself is
/// never touched: a custom icon on it would break the code signature. Gradient hands the Dock
/// back to the built-in icon, so macOS draws its Default, Dark, Clear and Tinted looks itself.
@MainActor
@Observable
final class AppIcon {
    enum Style: String, CaseIterable, Identifiable {
        case gradient, flat

        var id: Self { self }

        var title: String {
            switch self {
            case .gradient: "Gradient"
            case .flat: "Flat"
            }
        }
    }

    static let shared = AppIcon()
    private static let key = "appIconStyle"

    var style: Style {
        didSet {
            guard style != oldValue else { return }
            UserDefaults.standard.set(style.rawValue, forKey: Self.key)
            apply()
        }
    }

    /// The icon as it looks now, for Settings and the like to show.
    private(set) var image: NSImage

    @ObservationIgnored private let flat = (light: NSImage(named: "AppIconFlat"), dark: NSImage(named: "AppIconFlatDark"))
    @ObservationIgnored private var observers: [Any] = []
    /// Held on to because it's observed: AppKit makes a new one each time it's
    /// asked, and crashes the app if an observed one has gone away.
    @ObservationIgnored private let process = NSRunningApplication.current

    private init() {
        style = Style(rawValue: UserDefaults.standard.string(forKey: Self.key) ?? "") ?? .gradient
        // Not NSApp's: development tools render Settings before there is one.
        image = NSImage(named: NSImage.applicationIconName) ?? NSImage()
    }

    /// Puts the chosen icon on the Dock, and keeps Flat in step with Light and Dark.
    func start() {
        apply()
        guard observers.isEmpty else { return }
        // A Dock icon set while the app has no Dock tile is dropped when it gets one, so it's set
        // again each time a window brings the tile back.
        observers.append(process.observe(\.activationPolicy) { _, _ in
            Task { @MainActor in AppIcon.shared.apply() }
        })
        observers.append(NSApp.observe(\.effectiveAppearance) { _, _ in
            Task { @MainActor in AppIcon.shared.appearanceDidChange() }
        })
        // Icon & widget style can change without Light or Dark changing.
        for name in ["AppleInterfaceThemeChangedNotification", "AppleIconAppearanceThemeChangedNotification"] {
            observers.append(DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name(name), object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { AppIcon.shared.appearanceDidChange() }
            })
        }
    }

    /// How each style looks, for the picker.
    func preview(of style: Style) -> NSImage {
        flatImage(for: style) ?? NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
    }

    private func flatImage(for style: Style) -> NSImage? {
        guard style == .flat else { return nil }
        return Self.wantsDarkIcons ? flat.dark : flat.light
    }

    private func appearanceDidChange() {
        apply()
        ShotputBridge.shared.refreshIcon()
    }

    private func apply() {
        let icon = flatImage(for: style)
        // nil gives the Dock back to the bundle's icon, every look of it.
        NSApp.applicationIconImage = icon
        image = icon ?? NSApp.applicationIconImage
    }

    /// Whether macOS draws icons dark. Icon & widget style is Regular, Clear or Tinted, each
    /// Light, Dark or Automatic (following Dark Mode). Never set, it's Default: light icons,
    /// even in Dark Mode. Clear and Tinted get the Flat render of the same brightness.
    static var wantsDarkIcons: Bool {
        let theme = UserDefaults.standard.string(forKey: "AppleIconAppearanceTheme") ?? ""
        if theme.hasSuffix("Dark") { return true }
        if theme.hasSuffix("Automatic") {
            let appearance: NSAppearance? = NSApp?.effectiveAppearance ?? .currentDrawing()
            return appearance?.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        }
        return false
    }
}
