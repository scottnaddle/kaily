import AppKit
import ApplicationServices
import CoreGraphics
import HAIlyMacCore

struct FocusedElementContext {
    let element: AXUIElement
    let snapshot: FocusedTextSnapshot
    let appName: String?
}

@MainActor
final class AccessibilityService {
    private let markedTextRangeAttribute: CFString = "AXMarkedTextRange" as CFString

    func isAccessibilityTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    func isInputMonitoringGranted() -> Bool {
        CGPreflightListenEventAccess()
    }

    func permissionStatus() -> MacPermissionStatus {
        MacPermissionStatus(
            isAccessibilityTrusted: isAccessibilityTrusted(),
            isInputMonitoringGranted: isInputMonitoringGranted()
        )
    }

    func promptForAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    @discardableResult
    func promptForInputMonitoring() -> Bool {
        CGRequestListenEventAccess()
    }

    func openAccessibilitySettings() {
        openSettingsURL(MacPermission.accessibility.settingsURLString)
    }

    func openInputMonitoringSettings() {
        openSettingsURL(MacPermission.inputMonitoring.settingsURLString)
    }

    func openSettings(for permission: MacPermission) {
        switch permission {
        case .accessibility:
            openAccessibilitySettings()
        case .inputMonitoring:
            openInputMonitoringSettings()
        }
    }

    func frontmostAppInfo() -> (bundleID: String?, localizedName: String?) {
        let app = NSWorkspace.shared.frontmostApplication
        return (app?.bundleIdentifier, app?.localizedName)
    }

    func readFocusedContext(lightweight: Bool = false) -> FocusedElementContext? {
        guard AXIsProcessTrusted(),
              let element = focusedElement() else {
            return nil
        }

        _ = AXUIElementSetMessagingTimeout(element, 0.5)
        defer { _ = AXUIElementSetMessagingTimeout(element, 0) }

        var pid: pid_t = 0
        let pidStatus = AXUIElementGetPid(element, &pid)
        let resolvedPID = pidStatus == .success ? Int32(pid) : 0
        let runningApp = resolvedPID > 0 ? NSRunningApplication(processIdentifier: pid) : nil

        let role = stringAttribute(element, kAXRoleAttribute as CFString)
        let subrole = stringAttribute(element, kAXSubroleAttribute as CFString)
        let value = lightweight ? "" : readValue(element)
        let selection = rangeAttribute(element, kAXSelectedTextRangeAttribute as CFString)
            ?? UTF16Range(location: value.utf16.count, length: 0)
        let marked = rangeAttribute(element, markedTextRangeAttribute)

        let snapshot = FocusedTextSnapshot(
            bundleID: runningApp?.bundleIdentifier,
            pid: resolvedPID,
            role: role,
            subrole: subrole,
            value: value,
            selection: selection,
            markedRange: marked,
            elementToken: elementToken(for: element)
        )

        return FocusedElementContext(
            element: element,
            snapshot: snapshot,
            appName: runningApp?.localizedName
        )
    }

    func readValueString(element: AXUIElement) -> String? {
        guard let value = copyAttribute(element, kAXValueAttribute as CFString) else {
            return nil
        }
        return stringValue(from: value)
    }

    func readSelection(element: AXUIElement) -> UTF16Range? {
        rangeAttribute(element, kAXSelectedTextRangeAttribute as CFString)
    }

    func readTextNearCaret(
        element: AXUIElement,
        maxUTF16: Int = 200,
        timeout: Float = 0.5
    ) -> String? {
        _ = AXUIElementSetMessagingTimeout(element, timeout)
        defer { _ = AXUIElementSetMessagingTimeout(element, 0) }
        let selection = rangeAttribute(element, kAXSelectedTextRangeAttribute as CFString)
        let resolvedCaret = selection.map { max(0, $0.end) }
        if let caret = resolvedCaret {
            let start = max(0, caret - max(0, maxUTF16))
            let length = max(0, caret - start)
            if length == 0 {
                return ""
            }
            var cfRange = CFRange(location: start, length: length)
            if let rangeValue = AXValueCreate(.cfRange, &cfRange) {
                var raw: CFTypeRef?
                let status = AXUIElementCopyParameterizedAttributeValue(
                    element,
                    kAXStringForRangeParameterizedAttribute as CFString,
                    rangeValue,
                    &raw
                )
                if status == .success, let raw, let text = stringValue(from: raw) {
                    return text
                }
            }
        }

        guard let fullValue = readValueString(element: element) else {
            return nil
        }
        let units = Array(fullValue.utf16)
        let caret = min(resolvedCaret ?? units.count, units.count)
        let clampedStart = max(0, caret - max(0, maxUTF16))
        return String(decoding: units[clampedStart..<caret], as: UTF16.self)
    }

    func caretRect(for element: AXUIElement, range: UTF16Range) -> CGRect? {
        guard let axRect = axBounds(for: element, range: range),
              isUsableAXRect(axRect) else {
            return nil
        }
        return cocoaRect(fromAXRect: axRect)
    }

    func hudAnchor(
        element: AXUIElement,
        caret: Int,
        sentenceStart: Int
    ) -> HUDAnchor {
        _ = AXUIElementSetMessagingTimeout(element, 0.2)
        defer { _ = AXUIElementSetMessagingTimeout(element, 0) }
        let resolvedCaret = max(0, caret)
        let resolvedSentenceStart = max(0, sentenceStart)

        var candidateRanges = [
            UTF16Range(location: resolvedCaret, length: 0)
        ]
        if resolvedCaret > 0 {
            candidateRanges.append(
                UTF16Range(location: resolvedCaret - 1, length: 1)
            )
        }
        candidateRanges.append(
            UTF16Range(location: resolvedCaret, length: 1)
        )

        var lineAX: CGRect?
        for range in candidateRanges {
            if let bounds = axBounds(for: element, range: range),
               isUsableAXRect(bounds) {
                lineAX = bounds
                break
            }
        }

        let primaryMaxY = NSScreen.screens.first?.frame.maxY ?? 0
        let caretLine = lineAX.map {
            HUDPlacement.cocoaRect(fromAX: $0, primaryScreenMaxY: primaryMaxY)
        }

        var sentenceStartPoint: CGPoint?
        if let startAX = axBounds(
            for: element,
            range: UTF16Range(location: resolvedSentenceStart, length: 1)
        ), isUsableAXRect(startAX) {
            let startRect = HUDPlacement.cocoaRect(
                fromAX: startAX,
                primaryScreenMaxY: primaryMaxY
            )
            sentenceStartPoint = CGPoint(x: startRect.minX, y: startRect.midY)
        }

        let focusedWindow = caretLine == nil
            ? focusedWindowRect(for: element)
            : nil

        return HUDAnchor(
            caretLine: caretLine,
            sentenceStart: sentenceStartPoint,
            focusedWindow: focusedWindow
        )
    }

    func focusedWindowAnchor() -> HUDAnchor? {
        var windowRect: CGRect?
        if let element = focusedElement() {
            windowRect = focusedWindowRect(for: element)
        }
        if windowRect == nil, let app = NSWorkspace.shared.frontmostApplication {
            let appElement = AXUIElementCreateApplication(app.processIdentifier)
            windowRect = focusedWindowRect(forApplicationElement: appElement)
        }
        guard let windowRect else { return nil }
        return HUDAnchor(focusedWindow: windowRect)
    }

    private func isUsableAXRect(_ rect: CGRect) -> Bool {
        guard !rect.isNull, !rect.isInfinite else { return false }
        let isEntirelyZero = rect.origin == .zero
            && rect.width == 0 && rect.height == 0
        return !isEntirelyZero && rect.height > 0 && rect.width >= 0
    }

    private func axBounds(for element: AXUIElement, range: UTF16Range) -> CGRect? {
        var cfRange = CFRange(location: range.location, length: range.length)
        guard let rangeValue = AXValueCreate(.cfRange, &cfRange) else {
            return nil
        }

        var boundsValue: CFTypeRef?
        let status = AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            rangeValue,
            &boundsValue
        )
        guard status == .success,
              let boundsValue,
              CFGetTypeID(boundsValue) == AXValueGetTypeID() else {
            return nil
        }

        var axRect = CGRect.zero
        guard AXValueGetValue(boundsValue as! AXValue, .cgRect, &axRect) else {
            return nil
        }
        return axRect
    }

    private func focusedWindowRect(for element: AXUIElement) -> CGRect? {
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success, pid > 0 else {
            return nil
        }
        let app = AXUIElementCreateApplication(pid)
        return focusedWindowRect(forApplicationElement: app)
    }

    private func focusedWindowRect(
        forApplicationElement app: AXUIElement
    ) -> CGRect? {
        _ = AXUIElementSetMessagingTimeout(app, 0.2)
        defer { _ = AXUIElementSetMessagingTimeout(app, 0) }
        guard let window = focusedWindowElement(of: app) else { return nil }
        _ = AXUIElementSetMessagingTimeout(window, 0.2)
        defer { _ = AXUIElementSetMessagingTimeout(window, 0) }
        guard let axFrame = axFrame(of: window),
              isUsableAXRect(axFrame) else {
            return nil
        }
        let primaryMaxY = NSScreen.screens.first?.frame.maxY ?? 0
        return HUDPlacement.cocoaRect(
            fromAX: axFrame,
            primaryScreenMaxY: primaryMaxY
        )
    }

    private func focusedWindowElement(of app: AXUIElement) -> AXUIElement? {
        guard let windowValue = copyAttribute(
            app,
            kAXFocusedWindowAttribute as CFString
        ), CFGetTypeID(windowValue) == AXUIElementGetTypeID() else {
            return nil
        }
        return unsafeBitCast(windowValue, to: AXUIElement.self)
    }

    private func axFrame(of element: AXUIElement) -> CGRect? {
        guard let positionValue = copyAttribute(
            element,
            kAXPositionAttribute as CFString
        ), CFGetTypeID(positionValue) == AXValueGetTypeID(),
        let sizeValue = copyAttribute(
            element,
            kAXSizeAttribute as CFString
        ), CFGetTypeID(sizeValue) == AXValueGetTypeID() else {
            return nil
        }
        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &position),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else {
            return nil
        }
        return CGRect(origin: position, size: size)
    }

    private func focusedElement() -> AXUIElement? {
        let systemWide = AXUIElementCreateSystemWide()
        guard let value = copyAttribute(systemWide, kAXFocusedUIElementAttribute as CFString),
              CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return unsafeBitCast(value, to: AXUIElement.self)
    }

    private func copyAttribute(_ element: AXUIElement, _ attribute: CFString) -> CFTypeRef? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, attribute, &value)
        return status == .success ? value : nil
    }

    private func stringAttribute(_ element: AXUIElement, _ attribute: CFString) -> String? {
        guard let value = copyAttribute(element, attribute) else {
            return nil
        }
        return stringValue(from: value)
    }

    private func stringValue(from raw: CFTypeRef) -> String? {
        if let string = raw as? String {
            return string
        }
        if let attributed = raw as? NSAttributedString {
            return attributed.string
        }
        return nil
    }

    private func readValue(_ element: AXUIElement) -> String {
        readValueString(element: element) ?? ""
    }

    private func rangeAttribute(_ element: AXUIElement, _ attribute: CFString) -> UTF16Range? {
        guard let value = copyAttribute(element, attribute),
              CFGetTypeID(value) == AXValueGetTypeID() else {
            return nil
        }
        var range = CFRange()
        guard AXValueGetValue(value as! AXValue, .cfRange, &range) else {
            return nil
        }
        return UTF16Range(location: range.location, length: range.length)
    }

    private func elementToken(for element: AXUIElement) -> Int {
        Int(CFHash(element))
    }

    private func cocoaRect(fromAXRect rect: CGRect) -> CGRect {
        let primaryMaxY = NSScreen.screens.first?.frame.maxY ?? 0
        return HUDPlacement.cocoaRect(fromAX: rect, primaryScreenMaxY: primaryMaxY)
    }

    private func openSettingsURL(_ string: String) {
        guard let url = URL(string: string) else { return }
        NSWorkspace.shared.open(url)
    }
}
