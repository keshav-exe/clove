import SwiftUI

enum Metrics {
    /// Quick-access panel. Deliberately short: it is a launcher, not a browser.
    static let panelWidth: Double = 340
    static let panelHeight: Double = 418
    static let panelMinWidth: Double = 300
    static let panelMaxWidth: Double = 420
    static let panelMinHeight: Double = 260
    static let panelMaxHeight: Double = 560

    static let windowMinWidth: Double = 960
    static let windowMinHeight: Double = 560
    static let sidebarMinWidth: Double = 200
    static let sidebarIdealWidth: Double = 224
    /// Wide enough for a skill name, two lines of description, and badges
    /// without truncating the common case.
    static let listMinWidth: Double = 300
    static let detailMinWidth: Double = 380
    /// The page beside the sidebar, before an inspector opens.
    static let pageMinWidth: Double = 440
    /// Overview pages read at this width and centre past it.
    static let pageMaxWidth: Double = 800

    static let settingsWidth: Double = 580
    static let settingsHeight: Double = 520
    static let settingsSidebarWidth: Double = 196

    static let onboardingWidth: Double = 640
    static let onboardingHeight: Double = 580

    /// The island's sides and bottom edge, clear of its round corners.
    static let islandInset: Double = 18
    /// Under the tab strip, and on both sides of every hairline in the island.
    static let islandGap: Double = 12
    static let panelRadius: Double = 16
    static let tileRadius: Double = 6
    static let controlRadius: Double = 8
    static let suggestionMenuMaxHeight: Double = 196

    static let tileIcon: Double = 20
    static let detailIcon: Double = 34

    static let spacingXS: Double = 4
    static let spacingS: Double = 8
    static let spacingM: Double = 12
    static let spacingL: Double = 16
    static let spacingXL: Double = 24
    /// Between a page's cards.
    static let sectionSpacing: Double = 32

    static let rowPaddingHorizontal: Double = 8
    static let rowPaddingVertical: Double = 5
}
