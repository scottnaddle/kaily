import Foundation

public enum AssistTriggerKind: Equatable, Sendable {
    case automatic(TriggerKind)
    case manualHotkey

    public var extractionMode: ExtractionMode {
        switch self {
        case .automatic:
            return .auto
        case .manualHotkey:
            return .manual
        }
    }

    public var triggerKind: TriggerKind? {
        switch self {
        case .automatic(let kind):
            return kind
        case .manualHotkey:
            return nil
        }
    }
}

public enum HUDState: Equatable, Sendable {
    case hidden
    case working
    case translating
    case done(undo: Bool)
    case restored
    case error(String)

    public var isVisible: Bool {
        self != .hidden
    }

    public var isWorking: Bool {
        switch self {
        case .working, .translating:
            return true
        case .hidden, .done, .restored, .error:
            return false
        }
    }

    public var message: String? {
        switch self {
        case .error(let message):
            return message
        case .hidden, .working, .translating, .done, .restored:
            return nil
        }
    }
}

public struct MacPermissionStatus: Equatable, Sendable {
    public var isAccessibilityTrusted: Bool
    public var isInputMonitoringGranted: Bool

    public init(
        isAccessibilityTrusted: Bool = false,
        isInputMonitoringGranted: Bool = false
    ) {
        self.isAccessibilityTrusted = isAccessibilityTrusted
        self.isInputMonitoringGranted = isInputMonitoringGranted
    }

    public var isReady: Bool {
        isAccessibilityTrusted
    }

    public var hasAllPermissions: Bool {
        isAccessibilityTrusted && isInputMonitoringGranted
    }

    public var missingPermissions: [MacPermission] {
        var result: [MacPermission] = []
        if !isAccessibilityTrusted {
            result.append(.accessibility)
        }
        if !isInputMonitoringGranted {
            result.append(.inputMonitoring)
        }
        return result
    }
}

public enum MacPermission: String, Equatable, Hashable, CaseIterable, Sendable {
    case accessibility
    case inputMonitoring

    public var displayName: String {
        switch self {
        case .accessibility:
            return "손쉬운 사용"
        case .inputMonitoring:
            return "입력 모니터링"
        }
    }

    public var settingsURLString: String {
        switch self {
        case .accessibility:
            return "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        case .inputMonitoring:
            return "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
        }
    }
}
