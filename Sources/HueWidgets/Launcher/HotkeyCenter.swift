import AppKit
import Carbon.HIToolbox
import HueCore

/// One global shortcut through Carbon's RegisterEventHotKey: works in every app without the Accessibility
/// permission (unlike watching all key presses).
@MainActor
public final class HotkeyCenter {
    public static let shared = HotkeyCenter()
    public var onPress: (() -> Void)?
    public private(set) var registered: Hotkey?
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// Registers `hotkey`, replacing the previous one. Returns `.unavailable` when macOS refuses it.
    @discardableResult
    public func register(_ hotkey: Hotkey) -> HotkeyProblem? {
        unregister()
        installHandler()
        let id = EventHotKeyID(signature: OSType(0x4855_4548), id: 1)  // "HUEH"
        var newRef: EventHotKeyRef?
        let status = RegisterEventHotKey(hotkey.keyCode, hotkey.modifiers.carbon, id, GetEventDispatcherTarget(), 0, &newRef)
        guard status == noErr, let newRef else { return .unavailable }
        ref = newRef
        registered = hotkey
        return nil
    }

    public func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        registered = nil
    }

    private func installHandler() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), { _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { HotkeyCenter.shared.onPress?() } }
            return noErr
        }, 1, &spec, nil, &handler)
    }

    /// The shortcuts in System Settings › Keyboard › Keyboard Shortcuts (read only).
    public static func systemShortcuts() -> [SystemShortcut] {
        var array: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&array) == noErr, let list = array?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return SystemShortcut.fromSymbolicHotKeys(list)
    }
}
