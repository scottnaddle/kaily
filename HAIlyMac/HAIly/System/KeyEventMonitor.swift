import AppKit
import ApplicationServices
import CoreGraphics
import Dispatch
import HAIlyMacCore

private enum KeyEventExtraction {
    static func fromCGEvent(_ event: CGEvent) -> KeyEventInfo {
        let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags
        var modifiers: ModifierSet = []
        if flags.contains(.maskCommand) { modifiers.insert(.command) }
        if flags.contains(.maskControl) { modifiers.insert(.control) }
        if flags.contains(.maskAlternate) { modifiers.insert(.option) }
        if flags.contains(.maskShift) { modifiers.insert(.shift) }

        let synthetic = event.getIntegerValueField(.eventSourceUserData) == SyntheticEventMarker.userData
        let timestamp = Double(event.timestamp) / 1_000_000_000.0
        return KeyEventInfo(
            keyCode: keyCode,
            characters: nil,
            modifiers: modifiers,
            isSynthetic: synthetic,
            timestamp: timestamp
        )
    }

    @MainActor
    static func fromNSEvent(_ event: NSEvent) -> KeyEventInfo {
        let flags = event.modifierFlags
        var modifiers: ModifierSet = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }

        let marker = event.cgEvent?.getIntegerValueField(.eventSourceUserData) ?? 0
        return KeyEventInfo(
            keyCode: event.keyCode,
            characters: event.characters,
            modifiers: modifiers,
            isSynthetic: marker == SyntheticEventMarker.userData,
            timestamp: event.timestamp
        )
    }
}

private let hailyEventTapCallback: CGEventTapCallBack = { _, type, event, userInfo in
    guard let userInfo else {
        return Unmanaged.passUnretained(event)
    }
    let monitor = Unmanaged<KeyEventMonitor>.fromOpaque(userInfo).takeUnretainedValue()

    // install() attaches the source to CFRunLoopGetMain(), so this callback
    // already runs on the main run loop.
    dispatchPrecondition(condition: .onQueue(.main))
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        MainActor.assumeIsolated {
            monitor.handleTapDisabled()
        }
        return Unmanaged.passUnretained(event)
    }

    if type == .keyDown {
        let info = KeyEventExtraction.fromCGEvent(event)
        MainActor.assumeIsolated {
            monitor.handle(info)
        }
    }
    return Unmanaged.passUnretained(event)
}

@MainActor
final class KeyEventMonitor {
    var onTrigger: ((TriggerKind) -> Void)?
    var onKeyActivity: (() -> Void)?

    private var debounceInterval: TimeInterval = 0.4
    private var emitWordBoundary = false
    private var idleDelay: TimeInterval = 0
    private var detector = SentenceTriggerDetector(debounce: 0.4)
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var globalMonitor: Any?
    private var idleTask: Task<Void, Never>?
    private var lastKeyTime: TimeInterval = 0
    private var lastKeyIsCharacter = false
    private var lastTriggerTime: TimeInterval?
    private(set) var isUsingEventTap = false

    func start() {
        stop()
        detector = SentenceTriggerDetector(
            debounce: debounceInterval,
            emitWordBoundary: emitWordBoundary
        )
        if let tap = makeEventTap(), install(tap: tap) {
            isUsingEventTap = true
        } else {
            installGlobalMonitor()
            isUsingEventTap = false
        }
    }

    func configure(noPunctuation: Bool, idleDelay: TimeInterval) {
        emitWordBoundary = noPunctuation
        self.idleDelay = max(0, idleDelay)
        detector = SentenceTriggerDetector(
            debounce: debounceInterval,
            emitWordBoundary: emitWordBoundary
        )
        cancelIdleTask()
    }

    func stop() {
        cancelIdleTask()
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
            if let runLoopSource {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, CFRunLoopMode.commonModes)
            }
            CFMachPortInvalidate(eventTap)
        }
        eventTap = nil
        runLoopSource = nil

        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
        }
        globalMonitor = nil
        isUsingEventTap = false
    }

    func resetDetector(debounce: TimeInterval = 0.4) {
        debounceInterval = max(0, debounce)
        detector = SentenceTriggerDetector(
            debounce: debounceInterval,
            emitWordBoundary: emitWordBoundary
        )
    }

    private func makeEventTap() -> CFMachPort? {
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        return CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: hailyEventTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        )
    }

    private func install(tap: CFMachPort) -> Bool {
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            return false
        }
        eventTap = tap
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, CFRunLoopMode.commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    private func installGlobalMonitor() {
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated {
                let info = KeyEventExtraction.fromNSEvent(event)
                self?.handle(info)
            }
        }
    }

    fileprivate func handle(_ info: KeyEventInfo) {
        if info.isSynthetic {
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        lastKeyTime = now
        lastKeyIsCharacter = SentenceTriggerDetector.isCharacterKeyCode(info.keyCode)
            && info.modifiers.isDisjoint(with: .blocked)
        onKeyActivity?()

        if let trigger = detector.handle(info) {
            lastTriggerTime = now
            onTrigger?(trigger)
        }
        scheduleIdleCheck()
    }

    private func scheduleIdleCheck() {
        cancelIdleTask()
        guard emitWordBoundary, idleDelay > 0 else { return }
        let delay = idleDelay
        idleTask = Task { @MainActor [weak self] in
            let nanoseconds = UInt64(min(max(delay, 0), 3600) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanoseconds)
            guard !Task.isCancelled, let self else { return }
            self.fireIdleIfNeeded()
        }
    }

    private func fireIdleIfNeeded() {
        let now = ProcessInfo.processInfo.systemUptime
        guard IdleTriggerPolicy.shouldFire(
            delay: idleDelay,
            now: now,
            lastKeyTime: lastKeyTime,
            lastKeyIsCharacter: lastKeyIsCharacter,
            lastTriggerTime: lastTriggerTime
        ) else {
            return
        }
        lastTriggerTime = now
        onTrigger?(.idle)
    }

    private func cancelIdleTask() {
        idleTask?.cancel()
        idleTask = nil
    }

    fileprivate func handleTapDisabled() {
        guard let eventTap else {
            start()
            return
        }
        CGEvent.tapEnable(tap: eventTap, enable: true)
    }
}
