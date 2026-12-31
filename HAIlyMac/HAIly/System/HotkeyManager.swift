import AppKit
import Carbon
import HAIlyMacCore

private enum HailyHotKeyID {
    static let correct: UInt32 = 1
    static let undo: UInt32 = 2
    static let signature: OSType = 0x4841494C
}

private let hailyHotKeyCallback: EventHandlerUPP = { _, event, userInfo in
    guard let event, let userInfo else {
        return noErr
    }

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
    guard status == noErr else {
        return status
    }

    let manager = Unmanaged<HotkeyManager>.fromOpaque(userInfo).takeUnretainedValue()
    let id = hotKeyID.id
    Task { @MainActor in
        manager.handleHotKey(id: id)
    }
    return noErr
}

@MainActor
final class HotkeyManager {
    var onCorrect: (() -> Void)?
    var onUndo: (() -> Void)?

    private var eventHandler: EventHandlerRef?
    private var correctHotKey: EventHotKeyRef?
    private var undoHotKey: EventHotKeyRef?
    private(set) var isCorrectRegistered = false
    private(set) var isUndoRegistered = false

    func start(correct: HotKeySpec, undo: HotKeySpec) {
        stop()
        installEventHandlerIfNeeded()
        isCorrectRegistered = register(
            spec: correct,
            id: HailyHotKeyID.correct,
            ref: &correctHotKey
        )
        isUndoRegistered = register(
            spec: undo,
            id: HailyHotKeyID.undo,
            ref: &undoHotKey
        )
    }

    func stop() {
        if let correctHotKey {
            UnregisterEventHotKey(correctHotKey)
        }
        correctHotKey = nil
        isCorrectRegistered = false

        if let undoHotKey {
            UnregisterEventHotKey(undoHotKey)
        }
        undoHotKey = nil
        isUndoRegistered = false

        if let eventHandler {
            RemoveEventHandler(eventHandler)
        }
        eventHandler = nil
    }

    func handleHotKey(id: UInt32) {
        switch id {
        case HailyHotKeyID.correct:
            onCorrect?()
        case HailyHotKeyID.undo:
            onUndo?()
        default:
            break
        }
    }

    private func installEventHandlerIfNeeded() {
        guard eventHandler == nil else { return }
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(
            GetApplicationEventTarget(),
            hailyHotKeyCallback,
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandler
        )
    }

    private func register(
        spec: HotKeySpec,
        id: UInt32,
        ref: inout EventHotKeyRef?
    ) -> Bool {
        let hotKeyID = EventHotKeyID(
            signature: HailyHotKeyID.signature,
            id: id
        )
        var newRef: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(spec.keyCode),
            UInt32(spec.carbonModifiers),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &newRef
        )
        guard status == noErr else {
            newRef = nil
            ref = nil
            return false
        }
        ref = newRef
        return true
    }
}
