import AppKit
import SwiftUI

/// The other app from the same maker, at the top of About. A pane of glass
/// lit from behind by the app's own icon: the glow takes its colours from
/// the icon itself, so it changes when the icon does. Settings only; the
/// island stays the user's.
struct SiblingBanner: View {
    let name: String
    let pitch: String
    let bundleID: String
    let website: URL
    /// The icon's colours, for when it isn't installed and can't be read.
    let fallbackGlow: [Color]
    /// Stands in for the icon until the app is installed.
    let symbol: String

    static let twitter = URL(string: "https://x.com/kshvbgde")!

    @State private var appURL: URL?
    @State private var icon: NSImage?
    @State private var glow: [Color] = []
    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    private let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

    var body: some View {
        HStack(spacing: 14) {
            iconView
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(name)
                        .font(.system(size: 15, weight: .semibold))
                    MakerLink()
                }
                Text(pitch)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Button(appURL == nil ? "Get \(name)" : "Open", action: openApp)
                .buttonStyle(.glass)
        }
        .padding(.leading, 14)
        .padding(.trailing, 16)
        .padding(.vertical, 14)
        .background { pane }
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.3), value: isHovered)
        .task { load() }
    }

    @ViewBuilder
    private var iconView: some View {
        Group {
            if let icon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(
                        LinearGradient(colors: fallbackGlow, startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: .rect(cornerRadius: 11, style: .continuous)
                    )
                    .padding(4)
            }
        }
        .frame(width: 52, height: 52)
        .accessibilityHidden(true)
    }

    /// A pane of glass lit from the icon's side, the way the island is tinted:
    /// each colour thins out on an eased curve, so the light fades into the
    /// pane with no edge anywhere.
    private var pane: some View {
        let colors = glow.isEmpty ? fallbackGlow : glow
        let strength = (colorScheme == .dark ? 0.62 : 0.42) * (isHovered ? 1.15 : 1)
        return ZStack {
            Color.primary.opacity(0.04)
            LinearGradient(stops: Self.falloff(colors[0], strength: strength, reach: 0.75), startPoint: .leading, endPoint: .trailing)
            if colors.count > 1 {
                LinearGradient(stops: Self.falloff(colors[1], strength: strength * 0.7, reach: 0.6), startPoint: .bottomLeading, endPoint: .topTrailing)
            }
            Color.clear
                .glassEffect(.regular, in: shape)
                .opacity(0.5)
            // A lit rim, brightest along the top, the way the island's is.
            shape
                .strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.05), .white.opacity(0.1)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 1
                )
        }
        .clipShape(shape)
    }

    /// Full colour at the start, gone by `reach`, easing out on the way: a
    /// straight ramp leaves a visible line where it meets the clear.
    private static func falloff(_ color: Color, strength: Double, reach: Double) -> [Gradient.Stop] {
        stride(from: 0.0, through: 1.0, by: 0.05).map { location in
            let eased = pow(max(0, 1 - location / reach), 2.4)
            return .init(color: color.opacity(strength * eased), location: location)
        }
    }

    private func load() {
        appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        guard let appURL else { return }
        // Shotput's comes from the bridge, which knows which icon it was given.
        var shotput: NSImage?
        if bundleID == ShotputBridge.bundleID {
            ShotputBridge.shared.refreshInstall()
            shotput = ShotputBridge.shared.appIcon
        }
        let image = shotput ?? NSWorkspace.shared.icon(forFile: appURL.path(percentEncoded: false))
        icon = image
        glow = Self.dominantColors(of: image)
    }

    /// The icon's two strongest hues, by how much vivid colour each covers.
    /// White, black and grey parts don't count: they'd glow as fog.
    private static func dominantColors(of image: NSImage) -> [Color] {
        let side = 24
        var rect = CGRect(x: 0, y: 0, width: side, height: side)
        guard let cgImage = image.cgImage(forProposedRect: &rect, context: nil, hints: nil),
              let context = CGContext(
                  data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return [] }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return [] }

        struct Bucket { var weight = 0.0, r = 0.0, g = 0.0, b = 0.0 }
        var buckets = Array(repeating: Bucket(), count: 12)
        for pixel in 0 ..< side * side {
            let alpha = Double(data[pixel * 4 + 3]) / 255
            guard alpha > 0.6 else { continue }
            let color = NSColor(
                srgbRed: Double(data[pixel * 4]) / 255 / alpha,
                green: Double(data[pixel * 4 + 1]) / 255 / alpha,
                blue: Double(data[pixel * 4 + 2]) / 255 / alpha,
                alpha: 1
            )
            let saturation = color.saturationComponent, brightness = color.brightnessComponent
            guard saturation > 0.3, brightness > 0.25 else { continue }
            let weight = saturation * brightness
            let index = min(11, Int(color.hueComponent * 12))
            buckets[index].weight += weight
            buckets[index].r += color.redComponent * weight
            buckets[index].g += color.greenComponent * weight
            buckets[index].b += color.blueComponent * weight
        }
        return buckets
            .filter { $0.weight > 0.5 }
            .sorted { $0.weight > $1.weight }
            .prefix(2)
            .map { Color(.sRGB, red: $0.r / $0.weight, green: $0.g / $0.weight, blue: $0.b / $0.weight) }
    }

    private func openApp() {
        if let appURL {
            NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(website)
        }
    }
}

/// "by @kshvbgde", quiet until pointed at.
private struct MakerLink: View {
    @State private var isHovered = false

    var body: some View {
        Button {
            NSWorkspace.shared.open(SiblingBanner.twitter)
        } label: {
            Text("by @kshvbgde")
                .font(.system(size: 12))
                .foregroundStyle(isHovered ? .secondary : .tertiary)
                .underline(isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("Follow on X")
    }
}

extension SiblingBanner {
    static var shotput: SiblingBanner {
        SiblingBanner(
            name: "Shotput",
            pitch: "Screenshots to mark up, pin, and hand to your agent.",
            bundleID: ShotputBridge.bundleID,
            website: ShotputBridge.website,
            fallbackGlow: [Color(hex: 0xFF7A1A), Color(hex: 0xD6246E)],
            symbol: "bolt.fill"
        )
    }
}

#Preview {
    SiblingBanner.shotput
        .padding(30)
        .frame(width: 620)
}
