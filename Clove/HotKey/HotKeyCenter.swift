import Carbon
import Foundation

final class HotKeyCenter: @unchecked Sendable {
    enum Key: UInt32, CaseIterable, Sendable {
        case panel = 1
        case search = 2
        case snap = 3
        // Taken only while the snap shortcut is held down.
        case snapUp = 10, snapDown, snapLeft, snapRight, snapCancel, snapPutBack
        case snapLastLayout, snapNextLayout, snapSmaller, snapBigger, snapDisplay

        /// The ones with a shortcut of their own, that you can change.
        static let permanent: [Key] = [.panel, .search, .snap]
        static let whileSnapping: [(key: Key, code: UInt32)] = [
            (.snapUp, 126), (.snapDown, 125), (.snapLeft, 123), (.snapRight, 124), (.snapCancel, 53), (.snapPutBack, 6),
            (.snapLastLayout, 33), (.snapNextLayout, 30), (.snapSmaller, 27), (.snapBigger, 24), (.snapDisplay, 2),
        ]
    }

    var handler: (@MainActor (Key) -> Void)?

    private var hotKeyRefs: [Key: EventHotKeyRef] = [:]
    private var handlerRef: EventHandlerRef?

    deinit {
        Key.allCases.forEach(unregister)
        if let handlerRef {
            RemoveEventHandler(handlerRef)
        }
    }

    @discardableResult
    func register(_ chord: KeyChord, for key: Key) -> Bool {
        unregister(key)
        installHandlerIfNeeded()

        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: 0x434C5645, id: key.rawValue)
        let status = RegisterEventHotKey(
            chord.keyCode,
            chord.modifiers.carbonFlags,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        guard status == noErr else { return false }
        hotKeyRefs[key] = ref
        return true
    }

    func unregister(_ key: Key) {
        if let ref = hotKeyRefs.removeValue(forKey: key) {
            UnregisterEventHotKey(ref)
        }
    }

    fileprivate func pressed(_ key: Key) {
        Task { @MainActor in
            self.handler?(key)
        }
    }

    private func installHandlerIfNeeded() {
        guard handlerRef == nil else { return }
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let userData = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            cloveHotKeyHandler,
            1,
            &spec,
            userData,
            &handlerRef
        )
        if status != noErr {
            handlerRef = nil
        }
    }
}

private func cloveHotKeyHandler(
    _: EventHandlerCallRef?,
    event: EventRef?,
    userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let userData else { return noErr }
    var id = EventHotKeyID()
    let status = GetEventParameter(
        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
        nil, MemoryLayout<EventHotKeyID>.size, nil, &id
    )
    guard status == noErr, let key = HotKeyCenter.Key(rawValue: id.id) else { return noErr }
    Unmanaged<HotKeyCenter>.fromOpaque(userData).takeUnretainedValue().pressed(key)
    return noErr
}
