import AppKit
import Carbon
import Foundation

struct KeyModifiers: OptionSet, Codable, Hashable, Sendable {
    let rawValue: UInt

    static let control = KeyModifiers(rawValue: 1 << 0)
    static let option = KeyModifiers(rawValue: 1 << 1)
    static let shift = KeyModifiers(rawValue: 1 << 2)
    static let command = KeyModifiers(rawValue: 1 << 3)

    var carbonFlags: UInt32 {
        var flags: UInt32 = 0
        if contains(.control) { flags |= UInt32(controlKey) }
        if contains(.option) { flags |= UInt32(optionKey) }
        if contains(.shift) { flags |= UInt32(shiftKey) }
        if contains(.command) { flags |= UInt32(cmdKey) }
        return flags
    }

    init(carbon flags: Int) {
        var value: KeyModifiers = []
        if flags & controlKey != 0 { value.insert(.control) }
        if flags & optionKey != 0 { value.insert(.option) }
        if flags & shiftKey != 0 { value.insert(.shift) }
        if flags & cmdKey != 0 { value.insert(.command) }
        self = value
    }

    var symbols: String {
        var parts = ""
        if contains(.control) { parts += "⌃" }
        if contains(.option) { parts += "⌥" }
        if contains(.shift) { parts += "⇧" }
        if contains(.command) { parts += "⌘" }
        return parts
    }

    /// For menu items, whose shortcuts AppKit draws itself.
    var cocoaFlags: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if contains(.control) { flags.insert(.control) }
        if contains(.option) { flags.insert(.option) }
        if contains(.shift) { flags.insert(.shift) }
        if contains(.command) { flags.insert(.command) }
        return flags
    }

    init(rawValue: UInt) {
        self.rawValue = rawValue
    }

    init(cocoa flags: NSEvent.ModifierFlags) {
        var value: KeyModifiers = []
        if flags.contains(.control) { value.insert(.control) }
        if flags.contains(.option) { value.insert(.option) }
        if flags.contains(.shift) { value.insert(.shift) }
        if flags.contains(.command) { value.insert(.command) }
        self = value
    }
}
