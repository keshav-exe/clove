import Foundation

struct WhatsNewRelease: Identifiable, Hashable, Sendable {
    var id: String { version }
    let version: String
    let title: String
    let subtitle: String
    let symbolName: String
    let features: [FeatureHighlight]
    /// Shown as a short, animated walkthrough instead of a list.
    var isNotchTutorial = false
}

enum WhatsNewCatalog {
    static let releases: [WhatsNewRelease] = [
        WhatsNewRelease(
            version: "0.1",
            title: "What's New in Clove",
            subtitle: "Groups, a cleaner panel, and a more native Mac experience.",
            symbolName: "sparkles",
            features: [
                FeatureHighlight(
                    symbolName: "folder",
                    title: "Groups",
                    detail: "Organize skills into groups, pin them to the panel, and copy an entire group at once."
                ),
                FeatureHighlight(
                    symbolName: "doc.on.doc",
                    title: "Copy Group",
                    detail: "Copy every skill reference in a group from the panel footer, a group pill, or ⌘⇧C."
                ),
                FeatureHighlight(
                    symbolName: "square.grid.2x2",
                    title: "Native Design",
                    detail: "Sidebars, settings, and sheets now follow the same patterns as Apple’s own Mac apps."
                ),
                FeatureHighlight(
                    symbolName: "pin",
                    title: "Pin Groups",
                    detail: "Keep your favorite groups one tap away in the quick access panel."
                ),
            ]
        ),
        WhatsNewRelease(
            version: "0.2",
            title: "What's New in Clove",
            subtitle: "One skill, every source it is installed in.",
            symbolName: "link",
            features: [
                FeatureHighlight(
                    symbolName: "link",
                    title: "Linked Skills",
                    detail: "The same skill in Cursor, Claude, and other folders now appears once, with every source listed."
                ),
                FeatureHighlight(
                    symbolName: "tag",
                    title: "Source Badges",
                    detail: "See which agents a skill is installed in without opening the file."
                ),
                FeatureHighlight(
                    symbolName: "folder",
                    title: "Installed In",
                    detail: "Reveal or open each copy of a linked skill from the detail pane."
                ),
            ]
        ),
        WhatsNewRelease(
            version: "1.0",
            title: "What's New in Clove",
            subtitle: "Clove is free and open source.",
            symbolName: "sparkles",
            features: [
                FeatureHighlight(
                    symbolName: "gift",
                    title: "Free",
                    detail: "Every feature is unlocked. No license key, no account, no purchase."
                ),
                FeatureHighlight(
                    symbolName: "chevron.left.forwardslash.chevron.right",
                    title: "Open Source",
                    detail: "Clove is MIT licensed. Use it, fork it, and change it."
                ),
                FeatureHighlight(
                    symbolName: "lock.shield",
                    title: "Still on-device",
                    detail: "Skills never leave your Mac. Optional update checks are the only network call."
                ),
            ]
        ),
        WhatsNewRelease(
            version: "1.1",
            title: "What's New in Clove",
            subtitle: "Insert skills on Return, and a cleaner detail view.",
            symbolName: "sparkles",
            features: [
                FeatureHighlight(
                    symbolName: "text.cursor",
                    title: "Insert on Return",
                    detail: "Return in the panel types the highlighted skill into the prompt you came from. Option+Return still copies."
                ),
                FeatureHighlight(
                    symbolName: "folder",
                    title: "Add to Group",
                    detail: "One field with suggestions — type to create a group or pick an existing one."
                ),
                FeatureHighlight(
                    symbolName: "doc.text",
                    title: "Skill Detail",
                    detail: "The detail pane is easier to scan, with copyable references and cleaner file info."
                ),
            ]
        ),
        WhatsNewRelease(
            version: "1.2",
            title: "What's New in Clove",
            subtitle: "Arrow keys in the panel stay on one skill at a time.",
            symbolName: "arrow.up.arrow.down",
            features: [
                FeatureHighlight(
                    symbolName: "arrow.up.arrow.down",
                    title: "Panel Navigation",
                    detail: "Down and Up move to the next skill on screen, in list order — not search rank, and not the next group."
                ),
                FeatureHighlight(
                    symbolName: "shift",
                    title: "Shift+Arrow",
                    detail: "Shift+Up extends the selection instead of getting stuck after one row."
                ),
            ]
        ),
        WhatsNewRelease(
            version: "1.3",
            title: "What's New in Clove",
            subtitle: "The library is a real Mac app again.",
            symbolName: "menubar.rectangle",
            features: [
                FeatureHighlight(
                    symbolName: "menubar.rectangle",
                    title: "Menu Bar",
                    detail: "Opening the library puts Clove in the menu bar, with Settings and shortcuts."
                ),
                FeatureHighlight(
                    symbolName: "gearshape",
                    title: "Settings",
                    detail: "Open Settings from Clove → Settings, ⌘,, or the gear in the sidebar."
                ),
            ]
        ),
        WhatsNewRelease(
            version: "2.0",
            title: "What's New in Clove",
            subtitle: "Everything your agents load, in one place.",
            symbolName: "leaf",
            features: [
                FeatureHighlight(
                    symbolName: "leaf",
                    title: "Cleanup",
                    detail: "See the skills and commands your agents never use and what they cost every session. Remove them in one click, with undo."
                ),
                FeatureHighlight(
                    symbolName: "text.document",
                    title: "Context and Tools",
                    detail: "CLAUDE.md and AGENTS.md files, rules, slash commands, subagents, MCP servers, and hooks for every agent. Share one across agents with a link."
                ),
                FeatureHighlight(
                    symbolName: "key",
                    title: "Secrets",
                    detail: "Move API keys out of ~/.zshenv and into your Keychain. Shells and MCP servers get them only after macOS asks."
                ),
                FeatureHighlight(
                    symbolName: "safari",
                    title: "Discover",
                    detail: "Browse skills.sh and install a skill for every project or just one."
                ),
            ]
        ),
        WhatsNewRelease(
            version: "3.0",
            title: "What's New in Clove",
            subtitle: "See what's filling your Mac, and keep any part of Clove in the menu bar.",
            symbolName: "internaldrive",
            features: [
                FeatureHighlight(
                    symbolName: "internaldrive",
                    title: "Storage",
                    detail: "Your disk as a live bar: apps, code, photos, caches, and the Trash. Rest on a part to see what's in it, and clear caches or empty the Trash in one step."
                ),
                FeatureHighlight(
                    symbolName: "square.grid.2x2",
                    title: "Menu Bar Blocks",
                    detail: "Pick the blocks your menu bar panel holds: Skills, Storage, Running, Cleanup, and Trending. ⌘1 to ⌘5 switch between them."
                ),
                FeatureHighlight(
                    symbolName: "sidebar.left",
                    title: "One Page per Section",
                    detail: "A sidebar and one page, with what you pick opening beside it. Every section reads the same way, in light and dark."
                ),
                FeatureHighlight(
                    symbolName: "bolt",
                    title: "Lighter",
                    detail: "Scans run gently in the background and are remembered for half an hour, and nothing animates once it settles."
                ),
            ]
        ),
        WhatsNewRelease(
            version: "3.1",
            title: "What's New in Clove",
            subtitle: "Your servers and containers, one glance from the menu bar.",
            symbolName: "shippingbox",
            features: [
                FeatureHighlight(
                    symbolName: "shippingbox",
                    title: "Containers",
                    detail: "Running lists your Docker containers from Docker Desktop, OrbStack, or Colima. Start, stop, restart, or open one in your browser."
                ),
                FeatureHighlight(
                    symbolName: "menubar.rectangle",
                    title: "A Number in the Menu Bar",
                    detail: "Show free space, dev servers, all servers, or containers beside the icon. Choose in Settings, General."
                ),
                FeatureHighlight(
                    symbolName: "arrow.uturn.backward",
                    title: "Nothing You Can't Get Back",
                    detail: "Cleared caches go to the Trash first, and Recently cleared puts them back. Folders you always keep are never touched."
                ),
                FeatureHighlight(
                    symbolName: "house",
                    title: "Home Starts with Your Mac",
                    detail: "The storage bar first, then anything that needs a look, like a permission Clove is missing or a disk that's nearly full."
                ),
            ]
        ),
        WhatsNewRelease(
            version: "3.2",
            title: "What's New in Clove",
            subtitle: "Clove now keeps itself up to date.",
            symbolName: "arrow.down.circle",
            features: [
                FeatureHighlight(
                    symbolName: "arrow.down.circle",
                    title: "Automatic Updates",
                    detail: "Clove checks once a day, downloads in the background, and installs when you quit. Settings, About turns it off or checks now."
                ),
                FeatureHighlight(
                    symbolName: "checkmark.seal",
                    title: "Signed Updates",
                    detail: "Every update is signed, and Clove won't install one that isn't."
                ),
            ]
        ),
        WhatsNewRelease(
            version: "3.3",
            title: "Clove Moved into the Notch",
            subtitle: "Your agents at work, a hover away.",
            symbolName: "rectangle.topthird.inset.filled",
            features: [],
            isNotchTutorial: true
        ),
        WhatsNewRelease(
            version: "3.4",
            title: "What's New in Clove",
            subtitle: "See what's using your Mac, and what's safe to delete.",
            symbolName: "waveform.path.ecg",
            features: [
                FeatureHighlight(
                    symbolName: "waveform.path.ecg",
                    title: "Activity",
                    detail: "What's running and what it costs, each app counted with its helpers. Quit or stop anything from the list, and see how warm your Mac is."
                ),
                FeatureHighlight(
                    symbolName: "trash",
                    title: "Safe to Delete",
                    detail: "Storage lists Xcode build files, old device support, package downloads, and more, with what each is and what happens after. It all goes to the Trash first."
                ),
                FeatureHighlight(
                    symbolName: "leaf",
                    title: "Lighter",
                    detail: "Clove reads processes straight from macOS and stops refreshing when its window is closed. Idle, it uses about a quarter of what it did."
                ),
                FeatureHighlight(
                    symbolName: "rectangle.topthird.inset.filled",
                    title: "A Smarter Notch",
                    detail: "The app each agent runs in, fanned out. Click one to open its chat, and hear about a task once, when it's actually done."
                ),
            ]
        ),
        WhatsNewRelease(
            version: "3.5",
            title: "What's New in Clove 3.5",
            subtitle: "Every port named, your plan limits at a glance, and a Now tab laid out your way.",
            symbolName: "network",
            features: [
                FeatureHighlight(
                    symbolName: "network",
                    title: "Every Port, Named",
                    detail: ":7265 is Raycast, :5000 is AirPlay Receiver. Choose which ports show in Settings › Now, or hover one in the notch and click Hide."
                ),
                FeatureHighlight(
                    symbolName: "gauge.with.dots.needle.67percent",
                    title: "Claude and Codex Limits",
                    detail: "How much of each plan's five-hour and weekly windows you've used, when each resets, and whether you're on pace. Off until you turn it on."
                ),
                FeatureHighlight(
                    symbolName: "slider.horizontal.3",
                    title: "Now, Your Way",
                    detail: "Show, hide and reorder Now's sections in Settings › Now, or right-click any of them in the notch."
                ),
                FeatureHighlight(
                    symbolName: "sparkles",
                    title: "A Glassier Notch",
                    detail: "Clearer glass, and an agent at work breathes a soft glow in the colours of the app it's running in."
                ),
            ]
        ),
        WhatsNewRelease(
            version: "3.6",
            title: "What's New in Clove 3.6",
            subtitle: "Agents at a glance in the notch, and Settings rebuilt from the ground up.",
            symbolName: "sparkles",
            features: [
                FeatureHighlight(
                    symbolName: "sparkles",
                    title: "Agents, at a Glance",
                    detail: "The notch opens for a moment when an agent starts or finishes a task, glowing in the colours of the app it's in."
                ),
                FeatureHighlight(
                    symbolName: "gearshape",
                    title: "Settings, Rebuilt",
                    detail: "Switches, icons, and a line on what each option does. Drag sections and tabs into your order, with a live drawing of the notch."
                ),
                FeatureHighlight(
                    symbolName: "key",
                    title: "No More Password Prompts",
                    detail: "Clove reads Claude Code's sign-in the way Claude Code saves it, so macOS stops asking each time it refreshes."
                ),
                FeatureHighlight(
                    symbolName: "app.badge.checkmark",
                    title: "The Right App",
                    detail: "Conversations keep their app's icon across restarts, even when two apps work in the same project."
                ),
            ]
        ),
        WhatsNewRelease(
            version: "3.7",
            title: "What's New in Clove 3.7",
            subtitle: "A Dynamic Island for displays without a notch.",
            symbolName: "capsule.fill",
            features: [
                FeatureHighlight(
                    symbolName: "capsule.fill",
                    title: "Dynamic Island",
                    detail: "On a display without a notch, Clove floats in the menu bar as a pill, out of sight until an agent is at work."
                ),
                FeatureHighlight(
                    symbolName: "display.2",
                    title: "On the Display You're Using",
                    detail: "Settings › General › Show on keeps the island on the built-in display, or on whichever one you're working in."
                ),
                FeatureHighlight(
                    symbolName: "rectangle.topthird.inset.filled",
                    title: "Slimmer Ears",
                    detail: "Less room beside the notch while agents work, or none: turn them off in Settings › General."
                ),
            ]
        ),
        WhatsNewRelease(
            version: "3.8",
            title: "What's New in Clove 3.8",
            subtitle: "Pick the mark beside the notch, and open it on hover.",
            symbolName: "circle.dotted.circle",
            features: [
                FeatureHighlight(
                    symbolName: "circle.dotted.circle",
                    title: "Working Mark",
                    detail: "Settings › General › Working mark: the still Dot, or Breathe, Orbit, Bars or Ripple while an agent works."
                ),
                FeatureHighlight(
                    symbolName: "cursorarrow.rays",
                    title: "Open on Hover",
                    detail: "When an agent starts or finishes and the notch grows a little, rest the pointer on it to open the rest."
                ),
                FeatureHighlight(
                    symbolName: "leaf",
                    title: "Lighter in the Background",
                    detail: "Clove sleeps more between checks, and the pictures in Settings stay still."
                ),
            ]
        ),
        WhatsNewRelease(
            version: "3.9",
            title: "What's New in Clove 3.9",
            subtitle: "A smoother notch, and glass you can tune.",
            symbolName: "drop.halffull",
            features: [
                FeatureHighlight(
                    symbolName: "rectangle.expand.vertical",
                    title: "Smoother Opening",
                    detail: "The notch grows as one clean shape, and what's inside fades in where it belongs instead of sliding in."
                ),
                FeatureHighlight(
                    symbolName: "drop.halffull",
                    title: "Clear to Tinted",
                    detail: "Settings › General › Liquid Glass follows your Mac's Clear or Tinted look, or pick your own spot on the slider."
                ),
                FeatureHighlight(
                    symbolName: "text.bubble",
                    title: "Clearer Settings",
                    detail: "Settings now say what each option does for you, in plain words."
                ),
            ]
        ),
        WhatsNewRelease(
            version: "4.0",
            title: "What's New in Clove 4.0",
            subtitle: "Shotput in the notch, and a new icon.",
            symbolName: "camera.viewfinder",
            features: [
                FeatureHighlight(
                    symbolName: "camera.viewfinder",
                    title: "Shotput, Built In",
                    detail: "With Shotput installed, your pins and captures live in a tab of the notch. Turn it on in Settings › General › Extensions."
                ),
                FeatureHighlight(
                    symbolName: "chevron.left.2",
                    title: "Room for More Tabs",
                    detail: "When the tabs don't all fit, the next one peeks in under a chevron. Swipe or click to move along."
                ),
                FeatureHighlight(
                    symbolName: "app.badge",
                    title: "A New Icon",
                    detail: "A Gradient icon that follows your Mac's look, or a Flat one, in Settings › General › App Icon."
                ),
            ]
        ),
        WhatsNewRelease(
            version: "4.1",
            title: "What's New in Clove 4.1",
            subtitle: "Clove is free.",
            symbolName: "gift",
            features: [
                FeatureHighlight(
                    symbolName: "gift",
                    title: "Free",
                    detail: "Every feature is unlocked. No license key, no purchase, no account."
                ),
            ]
        ),
        WhatsNewRelease(
            version: "4.2",
            title: "What's New in Clove 4.2",
            subtitle: "Your whole Mac, looked after.",
            symbolName: "heart.text.square",
            features: [
                FeatureHighlight(
                    symbolName: "chart.xyaxis.line",
                    title: "Live Graphs",
                    detail: "Health and Activity chart your processor, memory, network and disk. Hover to read any moment."
                ),
                FeatureHighlight(
                    symbolName: "sparkles",
                    title: "Clean, Apps, Optimize, Explore Disk",
                    detail: "Clear what's safe, remove apps with what they leave behind, and see any folder as a map by size."
                ),
                FeatureHighlight(
                    symbolName: "magnifyingglass",
                    title: "Search from Anywhere",
                    detail: "Press ⇧⌥Space for a skill, a page, or an action like Empty Trash."
                ),
                FeatureHighlight(
                    symbolName: "menubar.rectangle",
                    title: "A Tidier Menu Bar",
                    detail: "Hide icons behind an arrow, and give Clove's tools an icon each, in Settings › Menu Bar."
                ),
                FeatureHighlight(
                    symbolName: "key",
                    title: "Context and Keys Are Gone",
                    detail: "Keys you saved stay in your login Keychain, under dev.clove.secrets, and shell lines that read them keep working."
                ),
            ]
        ),
        WhatsNewRelease(
            version: "4.3",
            title: "What's New in Clove 4.3",
            subtitle: "Windows side by side, and less to read.",
            symbolName: "rectangle.split.2x1",
            features: [
                FeatureHighlight(
                    symbolName: "rectangle.split.2x1",
                    title: "Snap Windows",
                    detail: "Press ⌘⇧` and the next window slides in beside yours. Keep ⌘⇧ held to choose."
                ),
                FeatureHighlight(
                    symbolName: "menubar.rectangle",
                    title: "Tuck Icons with a Click",
                    detail: "See your menu bar icons in Settings › Menu Bar, and click one to hide it or bring it back."
                ),
                FeatureHighlight(
                    symbolName: "rectangle.topthird.inset.filled",
                    title: "A Glassier Notch",
                    detail: "It grows out of the camera, and lists melt away as they scroll."
                ),
                FeatureHighlight(
                    symbolName: "text.badge.minus",
                    title: "Less to Read",
                    detail: "Icons and pictures instead of paragraphs. Point at anything for the details."
                ),
            ]
        ),
        WhatsNewRelease(
            version: "4.4",
            title: "What's New in Clove 4.4",
            subtitle: "Every window in its place.",
            symbolName: "rectangle.3.group",
            features: [
                FeatureHighlight(
                    symbolName: "rectangle.3.group",
                    title: "Layouts",
                    detail: "Keep ⌘⇧ held after ⌘⇧`, then press [ or ] for stacks, columns, corners and more."
                ),
                FeatureHighlight(
                    symbolName: "macwindow.on.rectangle",
                    title: "See What Goes Where",
                    detail: "Every spot shows its app before you let go."
                ),
                FeatureHighlight(
                    symbolName: "arrow.left.and.right.square",
                    title: "Resize Together",
                    detail: "Drag an edge and the windows beside it make room."
                ),
                FeatureHighlight(
                    symbolName: "square.and.arrow.down",
                    title: "Saved Arrangements",
                    detail: "Save your windows in Settings › Windows, and bring them back from search."
                ),
                FeatureHighlight(
                    symbolName: "menubar.rectangle",
                    title: "Menu Bar Icons Hide Properly",
                    detail: "None left behind, and Wi‑Fi and the battery can hide too."
                ),
            ]
        ),
    ]

    static var latest: WhatsNewRelease? {
        releases.last
    }

    static func release(for version: String) -> WhatsNewRelease? {
        releases.first { $0.version == version }
    }

    static func unseenRelease(lastSeenVersion: String?) -> WhatsNewRelease? {
        guard let latest else { return nil }
        guard lastSeenVersion != latest.version else { return nil }
        return latest
    }
}
