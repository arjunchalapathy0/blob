import AppKit
import Carbon

/// A system-wide shortcut. Uses a Carbon hot key so it works without Accessibility access.
/// Each instance owns one shortcut and lets the others' presses pass by.
final class HotKey {
    struct Combo: Equatable {
        let keyCode: UInt32
        let modifiers: UInt32

        /// ⌃⌥B opens and closes the notch.
        static let toggleNotch = Combo(keyCode: UInt32(kVK_ANSI_B), modifiers: UInt32(controlKey | optionKey))
    }

    var onPressed: () -> Void = {}

    private static let signature = OSType(0x424C4F42) // 'BLOB'
    private static var nextID: UInt32 = 1

    private let id: UInt32
    private var combo: Combo?
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    init() {
        id = HotKey.nextID
        HotKey.nextID += 1
    }

    /// Sets the shortcut, or turns it off with nil. Calling it again with the same combo does nothing.
    func register(_ new: Combo?) {
        if new == combo, (new == nil) == (hotKey == nil) { return }
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        combo = new
        guard let new else { return }
        installHandler()
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        RegisterEventHotKey(new.keyCode, new.modifiers, hotKeyID, GetApplicationEventTarget(), 0, &hotKey)
    }

    private func installHandler() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var pressed = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &pressed)
            let me = Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue()
            guard status == noErr, pressed.signature == HotKey.signature, pressed.id == me.id else {
                return OSStatus(eventNotHandledErr) // someone else's shortcut
            }
            me.fire()
            return noErr
        }, 1, &spec, pointer, &handler)
    }

    private func fire() {
        DispatchQueue.main.async { [weak self] in self?.onPressed() }
    }

    deinit {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
    }
}

/// The shortcut that starts Circle. A few safe choices rather than a key recorder.
enum CircleShortcut: String, CaseIterable, Identifiable {
    case shiftCommandSpace, optionSpace, controlOptionSpace, shiftCommand2, off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .shiftCommandSpace: "⇧⌘Space"
        case .optionSpace: "⌥Space"
        case .controlOptionSpace: "⌃⌥Space"
        case .shiftCommand2: "⇧⌘2"
        case .off: "Off"
        }
    }

    var combo: HotKey.Combo? {
        switch self {
        case .shiftCommandSpace: HotKey.Combo(keyCode: UInt32(kVK_Space), modifiers: UInt32(cmdKey | shiftKey))
        case .optionSpace: HotKey.Combo(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey))
        case .controlOptionSpace: HotKey.Combo(keyCode: UInt32(kVK_Space), modifiers: UInt32(controlKey | optionKey))
        case .shiftCommand2: HotKey.Combo(keyCode: UInt32(kVK_ANSI_2), modifiers: UInt32(cmdKey | shiftKey))
        case .off: nil
        }
    }

    static var current: CircleShortcut {
        CircleShortcut(rawValue: UserDefaults.standard.string(forKey: Prefs.circleShortcut) ?? "") ?? .shiftCommandSpace
    }
}
