import Carbon
import Foundation

final class GlobalHotkeyManager {
    private var handlers: [UInt32: () -> Void] = [:]
    private var refs: [EventHotKeyRef?] = []
    private var eventHandler: EventHandlerUPP?

    init() {
        installHandler()
    }

    deinit {
        for ref in refs {
            if let ref {
                UnregisterEventHotKey(ref)
            }
        }
    }

    func registerDefaults(startStop: @escaping () -> Void, presentation: @escaping () -> Void) {
        register(keyCode: 49, modifiers: UInt32(cmdKey | optionKey), id: 1, handler: startStop)
        register(keyCode: 35, modifiers: UInt32(cmdKey | optionKey), id: 2, handler: presentation)
    }

    private func register(keyCode: UInt32, modifiers: UInt32, id: UInt32, handler: @escaping () -> Void) {
        handlers[id] = handler
        let hotKeyID = EventHotKeyID(signature: fourCharCode("TLFL"), id: id)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        if status == noErr {
            refs.append(ref)
        }
    }

    private func installHandler() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: OSType(kEventHotKeyPressed))
        eventHandler = { _, event, userData in
            guard let event, let userData else { return noErr }
            let manager = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            if status == noErr, let handler = manager.handlers[hotKeyID.id] {
                DispatchQueue.main.async(execute: handler)
            }
            return noErr
        }
        if let eventHandler {
            InstallEventHandler(
                GetApplicationEventTarget(),
                eventHandler,
                1,
                &eventType,
                UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque()),
                nil
            )
        }
    }

    private func fourCharCode(_ string: String) -> OSType {
        var result: OSType = 0
        for scalar in string.unicodeScalars.prefix(4) {
            result = (result << 8) + OSType(scalar.value)
        }
        return result
    }
}
