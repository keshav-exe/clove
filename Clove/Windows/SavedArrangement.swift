import AppKit

/// A set of windows and where they stood, to bring back by name.
struct SavedArrangement: Codable, Identifiable, Equatable, Sendable {
    struct Window: Codable, Equatable, Sendable {
        let app: String
        let appName: String
        let title: String
        /// In fractions of the screen's usable area, so it fits any screen.
        let frame: CGRect
        /// 0 is the main screen. One that isn't there falls back to it.
        let screen: Int
    }

    var id = UUID()
    var name: String
    /// Front to back.
    let windows: [Window]

    /// The apps in it, each once.
    var apps: [String] {
        windows.reduce(into: []) { if !$0.contains($1.appName) { $0.append($1.appName) } }
    }

    static func name(for apps: [String]) -> String {
        switch apps.count {
        case 0: "Windows"
        case 1...3: apps.formatted(.list(type: .and, width: .narrow))
        default: "\(apps[0]), \(apps[1]) + \(apps.count - 2)"
        }
    }

    /// The windows you can really see: not the ones buried under others.
    static func visible(_ windows: [DesktopWindow], most: Int = 12) -> [DesktopWindow] {
        var seen: [DesktopWindow] = []
        for window in windows where !window.isMinimized && !window.isFullScreen {
            let step = CGSize(width: window.frame.width / 12, height: window.frame.height / 12)
            var points: [CGPoint] = []
            for x in 0..<12 {
                for y in 0..<12 {
                    points.append(CGPoint(x: window.frame.minX + step.width * (CGFloat(x) + 0.5), y: window.frame.minY + step.height * (CGFloat(y) + 0.5)))
                }
            }
            let clear = points.count { point in !seen.contains { $0.frame.contains(point) } }
            if Double(clear) >= Double(points.count) * 0.3 { seen.append(window) }
            if seen.count == most { break }
        }
        return seen
    }

    static func fraction(_ frame: CGRect, of area: CGRect) -> CGRect {
        CGRect(x: (frame.minX - area.minX) / area.width, y: (frame.minY - area.minY) / area.height, width: frame.width / area.width, height: frame.height / area.height)
    }

    static func frame(_ fraction: CGRect, in area: CGRect) -> CGRect {
        let left = (area.minX + fraction.minX * area.width).rounded(), top = (area.minY + fraction.minY * area.height).rounded()
        return CGRect(
            x: left, y: top,
            width: (area.minX + fraction.maxX * area.width).rounded() - left, height: (area.minY + fraction.maxY * area.height).rounded() - top
        )
    }

    /// Which open window takes which place. The same title wins; otherwise any
    /// window of that app will do, the frontmost first.
    static func match(_ places: [Window], with open: [(app: String, title: String)]) -> [Int: Int] {
        var result: [Int: Int] = [:]
        var taken = Set<Int>()
        for exact in [true, false] {
            for (place, wanted) in places.enumerated() where result[place] == nil {
                guard let index = open.indices.first(where: {
                    !taken.contains($0) && open[$0].app == wanted.app && (!exact || open[$0].title == wanted.title)
                }) else { continue }
                result[place] = index
                taken.insert(index)
            }
        }
        return result
    }
}
