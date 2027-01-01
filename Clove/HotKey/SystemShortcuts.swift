import Carbon

/// The shortcuts macOS has for itself right now, from System Settings.
/// Siri's ⇧⌘Space and ⇧⌘6 are in here too.
enum SystemShortcuts {
    static func current() -> Set<KeyChord> {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let entries = list?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return Set(entries.compactMap { entry in
            guard entry[kHISymbolicHotKeyEnabled as String] as? Bool == true,
                  let code = entry[kHISymbolicHotKeyCode as String] as? Int, (0..<0xFFFF).contains(code),
                  let flags = entry[kHISymbolicHotKeyModifiers as String] as? Int else { return nil }
            let modifiers = KeyModifiers(carbon: flags)
            return modifiers.isEmpty ? nil : KeyChord(keyCode: UInt32(code), modifiers: modifiers)
        })
    }

    /// The first of these that macOS would answer to as well.
    static func clash(with chords: [KeyChord], in taken: Set<KeyChord> = current()) -> KeyChord? {
        // ⇧⌘` only walks an app's windows backwards, and Clove's comes first.
        chords.first { $0 != .defaultSnap && taken.contains($0) }
    }

    /// The snap shortcut and every key that goes with it while it's held.
    static func snapping(_ chord: KeyChord) -> [KeyChord] {
        [chord] + HotKeyCenter.Key.whileSnapping.map { KeyChord(keyCode: $0.code, modifiers: chord.modifiers) }
    }
}
