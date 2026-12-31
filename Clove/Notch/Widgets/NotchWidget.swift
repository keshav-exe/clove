import AppKit
import SwiftUI

/// Light pooled along the island's bottom edge. It fades in once the island
/// has opened and then holds still, so it costs nothing while it's up.
struct IslandGlow: View {
    let colors: [Color]
    let isCard: Bool

    var body: some View {
        LinearGradient(colors: colors + colors.prefix(1), startPoint: .leading, endPoint: .trailing)
            // A board has text down to the edge, so its light is fainter and taller.
            .opacity(isCard ? 0.5 : 0.34)
            .mask {
                EllipticalGradient(colors: [.black, .clear], center: .bottom, startRadiusFraction: 0, endRadiusFraction: 0.75)
            }
            .frame(height: isCard ? 64 : 130)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The island's light takes the colour of what's live: the agent on the card
/// or at work, then the app that's playing, then Clove's own.
struct LiveIslandGlow: View {
    @Environment(NotchModel.self) private var notch

    var body: some View {
        IslandGlow(colors: colors, isCard: notch.phase == .moment)
            .animation(.easeOut(duration: 0.25), value: colors)
    }

    private var colors: [Color] {
        if notch.phase == .moment, let moment = notch.moment {
            switch moment.tone {
            case .warning: return [Palette.Vivid.yellow, Palette.Vivid.orange]
            case .done, .neutral: return moment.session?.glowColors ?? Self.resting
            }
        }
        guard notch.tab == .now else { return Self.resting }
        if let session = notch.agents.working.first { return session.glowColors }
        if let track = NowPlayingStore.shared.track, track.isPlaying, let app = track.app,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app),
           case let found = IconPalette.colors(forApp: url.path(percentEncoded: false)), !found.isEmpty {
            return found
        }
        return Self.resting
    }

    static let resting = [Palette.accent, Palette.mint]
}

/// The colours an app's icon is made of: its two strongest hues, brightened
/// to read on the dark island. Grey icons get nothing, and fall back.
@MainActor
enum IconPalette {
    private static var cache: [String: [Color]] = [:]

    static func colors(forApp path: String) -> [Color] {
        if let cached = cache[path] { return cached }
        let found = colors(of: NSWorkspace.shared.icon(forFile: path))
        cache[path] = found
        return found
    }

    nonisolated static func colors(of image: NSImage) -> [Color] {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return [] }
        let side = 28
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(
            data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return [] }
        context.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))

        // Twelve hue buckets, each weighted by how colourful its pixels are.
        struct Bucket { var weight = 0.0; var r = 0.0; var g = 0.0; var b = 0.0 }
        var buckets = [Bucket](repeating: Bucket(), count: 12)
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Double(pixels[index + 3]) / 255
            guard alpha > 0.6 else { continue }
            let r = Double(pixels[index]) / 255 / alpha, g = Double(pixels[index + 1]) / 255 / alpha, b = Double(pixels[index + 2]) / 255 / alpha
            let high = max(r, g, b), low = min(r, g, b)
            let saturation = high > 0 ? (high - low) / high : 0
            guard saturation > 0.28, high > 0.25 else { continue }
            var hue: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
            NSColor(srgbRed: r, green: g, blue: b, alpha: 1).getHue(&hue, saturation: &s, brightness: &v, alpha: &a)
            let slot = min(Int(hue * 12), 11)
            buckets[slot].weight += saturation
            buckets[slot].r += r * saturation
            buckets[slot].g += g * saturation
            buckets[slot].b += b * saturation
        }
        let total = buckets.reduce(0) { $0 + $1.weight }
        guard total > 6 else { return [] }
        return buckets
            .filter { $0.weight > total * 0.12 }
            .sorted { $0.weight > $1.weight }
            .prefix(2)
            .map { bucket in
                let colour = NSColor(srgbRed: bucket.r / bucket.weight, green: bucket.g / bucket.weight, blue: bucket.b / bucket.weight, alpha: 1)
                var hue: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
                colour.getHue(&hue, saturation: &s, brightness: &v, alpha: &a)
                return Color(hue: hue, saturation: min(max(s, 0.5), 0.85), brightness: max(v, 0.85))
            }
    }
}

extension AgentSession {
    /// The colours its card glows in: the host app's icon, or the agent's own.
    @MainActor
    var glowColors: [Color] {
        if let host, case let found = IconPalette.colors(forApp: host.bundlePath), !found.isEmpty {
            return found
        }
        switch agent {
        case .claude: return [Color(hue: 0.04, saturation: 0.62, brightness: 0.92), Color(hue: 0.08, saturation: 0.5, brightness: 0.95)]
        case .codex: return [Color(hue: 0.6, saturation: 0.55, brightness: 0.95), Color(hue: 0.75, saturation: 0.45, brightness: 0.9)]
        }
    }
}
