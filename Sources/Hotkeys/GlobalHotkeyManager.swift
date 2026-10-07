import AppKit
import Carbon

/// Registers the global shortcut that briefly opens every notch.
@MainActor
final class GlobalHotkeyManager {
    private var eventHandler: EventHandlerRef?
    private var hotKeyRef: EventHotKeyRef?
    private var action: (() -> Void)?
    private(set) var isRegistered = false

    func start(action: @escaping () -> Void) {
        self.action = action
    }

    func setEnabled(_ enabled: Bool) {
        if enabled {
            registerHotkey()
        } else {
            unregisterHotkey()
        }
    }

    func stop() {
        unregisterHotkey()
        action = nil
    }

    private func registerHotkey() {
        guard eventHandler == nil, hotKeyRef == nil else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let handlerBlock: EventHandlerUPP = { _, _, userData in
            guard let userData else { return noErr }
            let manager = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
            Task { @MainActor in manager.action?() }
            return noErr
        }
        let selfPointer = Unmanaged.passUnretained(self).toOpaque()
        guard InstallEventHandler(
            GetApplicationEventTarget(), handlerBlock, 1, &eventType, selfPointer, &eventHandler
        ) == noErr else { return }

        let hotKeyID = EventHotKeyID(signature: OSType(0x434E5448), id: 1)
        let modifiers = UInt32(controlKey | optionKey)
        let status = RegisterEventHotKey(
            UInt32(kVK_Space), modifiers, hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef
        )
        guard status == noErr else {
            if let eventHandler { RemoveEventHandler(eventHandler) }
            eventHandler = nil
            return
        }
        isRegistered = true
    }

    private func unregisterHotkey() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let eventHandler {
            RemoveEventHandler(eventHandler)
            self.eventHandler = nil
        }
        isRegistered = false
    }
}
