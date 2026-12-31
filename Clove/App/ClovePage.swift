/// Every page in Clove's window, as the menu and the launcher list them.
struct ClovePage: Identifiable, Sendable {
    let title: String
    let symbol: String
    let destination: SidebarItem
    /// Other words someone might type to find it.
    var keywords: [String] = []

    var id: String { title }

    static let all: [ClovePage] = [
        ClovePage(title: "Home", symbol: "house", destination: .home, keywords: ["overview"]),
        ClovePage(title: "Activity", symbol: "waveform.path.ecg", destination: .running, keywords: ["cpu", "memory", "running", "servers", "ports", "processes"]),
        ClovePage(title: "Storage", symbol: "internaldrive", destination: .storage, keywords: ["disk", "space"]),
        ClovePage(title: "Clean", symbol: "sparkles", destination: .clean, keywords: ["caches", "logs", "junk"]),
        ClovePage(title: "Skills", symbol: "square.stack.3d.up", destination: .library(.all), keywords: ["library"]),
        ClovePage(title: "Discover", symbol: "safari", destination: .discover, keywords: ["trending", "find", "install"]),
        ClovePage(title: "Apps", symbol: "app.badge", destination: .apps, keywords: ["uninstall", "remove"]),
        ClovePage(title: "Health", symbol: "heart.text.square", destination: .health, keywords: ["battery", "temperature"]),
        ClovePage(title: "Optimize", symbol: "gauge.with.dots.needle.67percent", destination: .optimize, keywords: ["maintenance", "speed"]),
        ClovePage(title: "Explore Disk", symbol: "chart.pie", destination: .explorer, keywords: ["folders", "large files", "space"]),
        ClovePage(title: "Worktrees", symbol: "arrow.triangle.branch", destination: .worktrees, keywords: ["git", "branches"]),
        ClovePage(title: "Cleanup", symbol: "leaf", destination: .cleanup, keywords: ["unused skills", "leftovers"]),
    ]

    /// The menu's top level: the tools you picked, or a few to start with.
    /// Everything else goes under More, so the menu stays short.
    static func menu(for shortcuts: [MenuBarShortcut]) -> (main: [ClovePage], more: [ClovePage]) {
        let chosen: [SidebarItem] = shortcuts.isEmpty
            ? [.running, .storage, .clean, .library(.all)]
            : shortcuts.map(\.section)
        let main = chosen.compactMap { item in all.first { $0.destination == item } }
        return (main, all.filter { !chosen.contains($0.destination) })
    }
}
