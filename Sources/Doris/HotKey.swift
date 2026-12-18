import Carbon
import Foundation

/// A system-wide keyboard shortcut. Uses the Carbon hot key API, which needs no Accessibility permission.
final class HotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let action: () -> Void
    private let id: UInt32

    /// Each hot key in the app needs its own `id`.
    init?(id: UInt32, keyCode: Int, modifiers: Int, action: @escaping () -> Void) {
        self.action = action
        self.id = id

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPointer = Unmanaged.passUnretained(self).toOpaque()

        let installStatus = InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let userData, let event else { return OSStatus(eventNotHandledErr) }
            let hotKey = Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue()
            var pressed = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &pressed)
            // Every hot key's handler sees every press; pass on the ones that aren't ours.
            guard status == noErr, pressed.id == hotKey.id else { return OSStatus(eventNotHandledErr) }
            DispatchQueue.main.async { hotKey.action() }
            return noErr
        }, 1, &eventType, selfPointer, &handlerRef)

        let hotKeyID = EventHotKeyID(signature: OSType(0x5459_4148), id: id) // "TYAH"
        let registerStatus = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), hotKeyID,
                                                 GetApplicationEventTarget(), 0, &hotKeyRef)

        if installStatus != noErr || registerStatus != noErr {
            NSLog("Doris: could not register global hot key (\(installStatus), \(registerStatus))")
            return nil
        }
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}
