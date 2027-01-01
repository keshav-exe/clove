<div align="center">

<img src="Clove/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" alt="" width="96" />

# Clove

**Your agents' skills and your Mac's upkeep, in one native app.**

Every skill across Claude Code, Cursor, and Codex in one place. Find new ones on [skills.sh](https://skills.sh), clean out what you don't use, see what your agents left running, and see what's filling your disk.

```bash
curl -fsSL https://github.com/keshav-exe/clove/releases/latest/download/install.sh | bash
```

[**Download for Mac**](https://github.com/keshav-exe/clove/releases/latest) · [Website](https://clove.kshv.me) · [What's new in 4.4](https://github.com/keshav-exe/clove/releases/tag/v4.4)

Open source · MIT · Free · No account · macOS 26

<img src="docs/screenshots/framed/home.png" alt="Clove's Home: what needs a look, and cards for skills, running agents, and cleanup" />

</div>

## Home

One page with your key numbers, live processor and memory graphs, what needs a look right now, and what fills your disk. Every part opens its page.

## Quick access panel

<img src="docs/product-preview.png" alt="Clove quick access panel searching agent skills" width="420" align="right" />

Skills live in `~/.cursor`, `~/.claude`, plugins, and project folders. Clove finds every `SKILL.md` on your Mac, including skills linked in from a dotfiles repo, and puts them one shortcut away.

- Search names, descriptions, and groups
- Copy prompt-ready references like `/animations` or `@nextjs`, not file paths
- Pin the panel beside your editor (`⌘⇧K`), or drag a skill straight into a prompt
- Group skills and copy a whole stack at once

<br clear="right" />

## Discover

<img src="docs/screenshots/framed/discover.png" alt="A skill from skills.sh with its installs, stars, security audits, highlights, and SKILL.md" />

- Browse the skills.sh Top, Trending, and Hot lists, or search all of them
- Read a skill's SKILL.md, highlights, and security audits before installing
- Install in one click, everywhere or into one project. Clove puts one copy in `.agents/skills` and links it into the agents you pick, the same layout as `npx skills add`
- Check installed skills for updates and update them in place

## Running

<img src="docs/screenshots/framed/running.png" alt="Running agent sessions and MCP servers, with the folder, memory, and command for each" />

Live agent sessions, the MCP servers they start, and the dev servers they leave behind. See what started each one, where it runs, and how much memory it holds. Stop the ones you're done with.

Your Docker containers are listed here too, from Docker Desktop, OrbStack, Colima, or Rancher Desktop. Start, stop, or restart one, or open it in your browser.

## Cleanup

<img src="docs/screenshots/framed/cleanup.png" alt="Cleanup listing unused skills and the tokens they cost every session" />

- See which skills, commands, and subagents your agents haven't used in 30 days, 90 days, or 6 months, read from Claude Code, Codex, and Cursor history on your Mac
- See what they cost: every installed skill's description loads into each agent session
- Find leftovers like old Chrome for Testing builds, idle `npx` installs, and unused Claude Code versions
- Move it all to the Trash in one click, with undo

## Storage

<img src="docs/screenshots/framed/storage.png" alt="Storage: the disk as one bar by kind, with the biggest folders listed below" />

Your disk as one bar, drawn to scale: apps, code and toolchains, photos, movies, documents, music, system data, caches, and the Trash, each in its own colour.

- Click a kind to list its biggest items, like old simulators, `node_modules`, or agent history under Developer
- Clear caches in one step. They go to the Trash first, and Recently cleared puts any of it back until you empty the Trash. Caches for open apps and for macOS itself are left alone
- Mark a folder Always Keep and it's never cleared or suggested again, in any future scan. Skills and commands in Cleanup work the same way
- Empty the Trash, or move a big folder there from the list. Everything asks first, and whole agent folders like `~/.claude` are never offered
- Scans run at low priority, and a finished scan is remembered for 30 minutes

## This Mac

- **Health:** a score, and live graphs of the processor, memory, network and disk over the last three minutes, with every core, battery wear and uptime
- **Explore Disk:** any folder as a map, where a bigger tile takes more space
- **Clean:** caches, logs and build output that are safe to clear, found first and cleared when you say so
- **Apps:** what each app takes, when you last used it, and everything to remove along with it
- **Optimize:** macOS's own maintenance, for the tasks you pick

## Menu bar panel

Pick the blocks your menu bar panel holds: Skills, Storage, Running, Cleanup, and Trending. Their tiles sit along the bottom of the panel, `⌘1` to `⌘5` switch between them, and Settings → General lists them too. The Storage block is the same live bar, at panel width. Click the menu bar icon for a short menu: search, the panel, your tools, and everything else under More.

Settings → Menu Bar tidies the rest of your menu bar. Turn on the arrow and you see your own icons in two rows: click one to tuck it behind the arrow, or to bring it back. Apple's own, like Wi‑Fi and the battery, are there too. Click the arrow, or the empty part of the menu bar, to see what's tucked away; it hides again once you're done. You can also give Clove's own tools, like Storage or Activity, an icon each.

Press `⇧⌥Space` anywhere for the search bar. Type to find a skill, a group, a page or an action like Empty Trash, then press Return. `⌘1` to `⌘9` run a result directly, and `⌥Return` copies a skill instead of inserting it. Change the shortcut in Settings → Shortcuts.

The notch also shows what's playing in any app or website, with play and skip. On macOS 27.3 and later, the same pane links to the System Settings switch that hides the Now Playing pill from the menu bar.

Close the window with `⌘W` and Clove leaves the Dock and keeps running in the notch or menu bar. `⌘Q` quits it.

To see a number at a glance, Settings → General → Beside the icon shows free space, dev servers, all servers, or containers next to the icon.

## Windows

Press ``⌘⇧` `` and your next window slides into the space beside the one you're in. Press again for the window after that. Your window keeps the keyboard.

Keep `⌘⇧` held to choose: `[` `]` for the layout, `↑` `↓` for the window, `←` `→` for the side, `-` `+` for the size, `D` for the next display, `Z` to put everything back, `esc` to leave it. Let go and it snaps. Each spot on screen shows the app that will land there. Minimized windows are in the list too.

Drag the edge between snapped windows and they resize together. In Settings → Windows you can save an arrangement, turn off resizing together, and change the shortcut. Snapping needs the Accessibility permission.

``⌘` `` and `⌘Tab` are left alone. ``⌘⇧` `` is macOS's shortcut for cycling an app's windows backwards, so clear or change Clove's if you use that.

## Write

- Edit any SKILL.md with a live preview and checks against the Agent Skills format (`⌘E`)
- Start a new skill from a guide, workflow, or review template (`⌘N`)

## Install

Needs macOS 26 or later, on Apple silicon or Intel.

From Terminal:

```bash
curl -fsSL https://github.com/keshav-exe/clove/releases/latest/download/install.sh | bash
```

The script downloads the latest release and checks it against the release's checksums, Clove's Developer ID team, and Apple's notarization before it copies anything into Applications. After that, Clove updates itself. Add `bash -s -- --version 3.0` to pin a version, or `bash -s -- --uninstall` to remove the app (settings and groups stay).

Or download `Clove-<version>.dmg` from [Releases](https://github.com/keshav-exe/clove/releases/latest), open it, and drag Clove to Applications. Releases are signed and notarized, so it opens like any other app.

Clove is free, with no license key or account.

## Build from source

```bash
git clone git@github.com:keshav-exe/clove.git
cd clove
open Clove.xcodeproj
```

Or from the command line:

```bash
xcodebuild -scheme Clove -configuration Release -destination 'platform=macOS' build
```

Xcode 26 and the macOS 26 SDK.

To ship a release from a Mac with the Developer ID certificate:

```bash
./tools/release.sh 4.4 docs/release-notes/4.4.md
```

It bumps the version, builds and signs the app, notarizes the `.dmg`, tags the version, and publishes the GitHub release with the `.dmg`, `checksums.txt`, and `install.sh` attached, which is what the `curl` line above fetches. It needs `gh`, `create-dmg`, and a notary profile saved with `xcrun notarytool store-credentials AC_PASSWORD`.

## Privacy

Skills never leave your Mac. Cleanup reads agent transcripts on your Mac only to find skill names, and keeps nothing but those names and dates. Clove changes skill files only when you install, edit, or remove one, and anything it replaces goes to the Trash. Groups are saved in one JSON file inside Application Support. Storage keeps its last scan, sizes and the names of your biggest folders, in a file only you can read inside Clove's own cache folder, left out of backups. It deletes only when you clear caches or empty the Trash, and checks each path at the moment it deletes.

Clove shares `~/.agents/.skill-lock.json` with the [skills CLI](https://github.com/vercel-labs/skills), so skills installed either way show where they came from and can be updated by both.

Network calls: skills.sh and GitHub while you use Discover or install and update a skill, and optional app update checks. Installing from Clove sends no telemetry, so those installs don't count toward the skills.sh leaderboard. No analytics. No account.

## Credits

Clean, Apps, Optimize, Health and Explore Disk took inspiration from [Mole](https://github.com/tw93/Mole) by tw93. Thank you.

Several 2.0 features came from [Ram (@ramxcodes)](https://x.com/ramxcodes/status/2113292890294423802), among them installing skills into one project. Thank you.

<a href="https://x.com/ramxcodes/status/2113292890294423802"><img src="docs/ram-tweet.png" alt="Ram's post with feature suggestions for Clove" width="420" /></a>

## License

The source is [MIT](LICENSE): read it, build it, fork it.
