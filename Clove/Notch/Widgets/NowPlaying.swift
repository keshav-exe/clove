import AppKit
import SwiftUI

/// What's playing on the Mac, from any app or website.
struct NowPlayingTrack: Codable, Equatable, Sendable {
    let title: String
    var artist: String?
    /// The app to show and open: the browser, for a website.
    var app: String?
    var isPlaying: Bool

    /// One line from the helper. Anything without a title is nothing playing.
    static func parse(_ line: String) -> NowPlayingTrack? {
        guard let track = try? JSONDecoder().decode(Self.self, from: Data(line.utf8)),
              !track.title.isEmpty else { return nil }
        return track
    }
}

/// Follows the current track only while the Now board is on screen.
///
/// macOS answers this question only for its own programs, so the reading runs
/// in `osascript`, which is one. It prints a line when something changes and
/// ends with the board, or with Clove.
@MainActor
@Observable
final class NowPlayingStore {
    static let shared = NowPlayingStore()

    /// MediaRemote's own numbers for these.
    enum Command: Int32 {
        case togglePlayPause = 2
        case next = 4
        case previous = 5
    }

    private(set) var track: NowPlayingTrack?

    func watch() async {
        for await line in Self.lines() {
            track = NowPlayingTrack.parse(line)
        }
        track = nil
    }

    func send(_ command: Command) {
        guard Self.sendCommand?(command.rawValue, nil) == true else { return }
        // The helper confirms within a second; don't make the button wait for it.
        if command == .togglePlayPause { track?.isPlaying.toggle() }
    }

    private typealias SendCommand = @convention(c) (Int32, CFDictionary?) -> Bool

    private static let sendCommand: SendCommand? = {
        guard let library = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY),
              let symbol = dlsym(library, "MRMediaRemoteSendCommand") else { return nil }
        return unsafeBitCast(symbol, to: SendCommand.self)
    }()

    private nonisolated static func lines() -> AsyncStream<String> {
        AsyncStream { continuation in
            let process = Process()
            process.executableURL = URL(filePath: "/usr/bin/osascript")
            process.arguments = ["-l", "JavaScript", "-e", script]
            let output = Pipe()
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            let reader = Task.detached {
                do {
                    try process.run()
                    for try await line in output.fileHandleForReading.bytes.lines { continuation.yield(line) }
                } catch {}
                continuation.finish()
            }
            continuation.onTermination = { _ in
                reader.cancel()
                // It can inherit a thread's blocked signals and sleep through
                // a polite one. It holds nothing worth saving.
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
        }
    }

    /// Something paused for ten minutes counts as over.
    private nonisolated static let script = """
    ObjC.import('Foundation'); ObjC.import('unistd');
    $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
    const request = $.NSClassFromString('MRNowPlayingRequest');
    const output = $.NSFileHandle.fileHandleWithStandardOutput;
    function read() {
      const item = request.localNowPlayingItem;
      if (item.isNil() || item.nowPlayingInfo.isNil()) return '{}';
      const value = key => item.nowPlayingInfo.objectForKey('kMRMediaRemoteNowPlayingInfo' + key);
      const text = object => object.isNil() ? null : String(ObjC.unwrap(object));
      const playing = Boolean(request.localIsPlaying), changed = value('Timestamp');
      if (!playing && !changed.isNil() && changed.timeIntervalSinceNow < -600) return '{}';
      const path = request.localNowPlayingPlayerPath;
      const app = path.isNil() ? null : text(path.client.parentApplicationBundleIdentifier) || text(path.client.bundleIdentifier);
      return JSON.stringify({ title: text(value('Title')) || '', artist: text(value('Artist')), app: app, isPlaying: playing });
    }
    let last = '';
    while ($.getppid() != 1) {
      const line = read();
      if (line !== last) { last = line; output.writeData($(line + '\\n').dataUsingEncoding(4)); }
      $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(0.8));
    }
    """
}

/// The track, whose it is, and the three controls you reach for.
struct NowPlayingRow: View {
    @Environment(\.closePanel) private var closePanel
    let track: NowPlayingTrack
    var send: (NowPlayingStore.Command) -> Void = { NowPlayingStore.shared.send($0) }

    var body: some View {
        let app = track.app.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
        HStack(spacing: 8) {
            Button {
                guard let app else { return }
                closePanel()
                NSWorkspace.shared.openApplication(at: app, configuration: .init())
            } label: {
                HStack(spacing: 10) {
                    Group {
                        if let app {
                            Image(nsImage: AppIconCache.icon(app.path(percentEncoded: false))).resizable().interpolation(.high)
                        } else {
                            Image(systemName: "music.note").font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 30, height: 30)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(track.title).display(13)
                        Text(track.artist.flatMap { $0.isEmpty ? nil : $0 } ?? (track.isPlaying ? "Playing" : "Paused"))
                            .prose(11.5)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .lineLimit(1)
                .frame(height: 34)
            }
            .buttonStyle(NowButtonStyle())
            .disabled(app == nil)
            .help(app.map { "Open \($0.deletingPathExtension().lastPathComponent)" } ?? track.title)
            .accessibilityLabel([track.title, track.artist, track.isPlaying ? "Playing" : "Paused"].compactMap(\.self).joined(separator: ", "))

            HStack(spacing: 2) {
                control("Previous", "backward.fill", .previous)
                control(track.isPlaying ? "Pause" : "Play", track.isPlaying ? "pause.fill" : "play.fill", .togglePlayPause, size: 15)
                control("Next", "forward.fill", .next)
            }
            // The last symbol, not its hover circle, ends at the inset.
            .padding(.trailing, -6)
        }
    }

    private func control(_ title: String, _ symbol: String, _ command: NowPlayingStore.Command, size: CGFloat = 11.5) -> some View {
        Button { send(command) } label: {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .frame(width: 30, height: 30)
                .contentShape(.rect)
        }
        .buttonStyle(NowControlStyle())
        .help(title)
        .accessibilityLabel(title)
    }
}

private struct NowControlStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.primary.opacity(hovered ? 1 : 0.75))
            .background(.primary.opacity(configuration.isPressed ? 0.14 : hovered ? 0.08 : 0), in: .circle)
            .onHover { hovered = $0 }
    }
}
