import AppKit
import SwiftUI

struct AboutSettingsPane: View {
    @Environment(AppModel.self) private var model
    @Environment(UpdateService.self) private var updates
    @State private var whatsNewRelease: WhatsNewRelease?

    var body: some View {
        SettingsPage {
            Section {
                HStack(spacing: 14) {
                    Image(nsImage: AppIcon.shared.image)
                        .resizable()
                        .frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Clove")
                            .font(.title2.weight(.semibold))
                        Text("Version \(AppVersion.display)")
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                        Text("Your agents' skills, and your Mac, in the notch.")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                    Button("Check for Updates") { updates.checkNow() }
                        .disabled(!updates.canCheck)
                }
                .padding(.vertical, 6)
            }

            Section {
                SettingsToggle(
                    title: "Install updates automatically",
                    subtitle: "Downloads in the background and installs when you quit. Every update is signed.",
                    symbol: "arrow.down.circle.fill", tint: Palette.Vivid.blue,
                    isOn: Binding { updates.isAutomatic } set: { updates.isAutomatic = $0 }
                )
                SettingsRow(title: "What's new", subtitle: "What changed in this version", symbol: "sparkles", tint: Palette.Vivid.violet) {
                    Button("Show") { whatsNewRelease = WhatsNewCatalog.latest }
                }
            } header: {
                // The banner rides in this header, not a row of its own, so it
                // brings its own surface with no grouped box around it.
                VStack(alignment: .leading, spacing: 22) {
                    SiblingBanner.shotput
                        .textCase(nil)
                        .padding(.horizontal, -10)
                    Text("Updates")
                }
            }

            Section("On This Mac") {
                LabeledContent("Skills indexed") {
                    Text(model.catalog.count.formatted())
                }
                LabeledContent("Groups") {
                    Text(model.allGroups.count.formatted())
                }
            }
        }
        .sheet(item: $whatsNewRelease) { release in
            WhatsNewSheet(release: release) {
                model.settings.lastSeenWhatsNewVersion = release.version
            }
        }
    }
}
