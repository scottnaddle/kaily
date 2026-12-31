import Foundation

public struct FocusedTextSnapshot: Equatable, Sendable {
    public var bundleID: String?
    public var pid: Int32
    public var role: String?
    public var subrole: String?
    public var value: String
    public var selection: UTF16Range
    public var markedRange: UTF16Range?
    public var elementToken: Int

    public init(
        bundleID: String? = nil,
        pid: Int32 = 0,
        role: String? = nil,
        subrole: String? = nil,
        value: String = "",
        selection: UTF16Range = .zero,
        markedRange: UTF16Range? = nil,
        elementToken: Int = 0
    ) {
        self.bundleID = bundleID
        self.pid = pid
        self.role = role
        self.subrole = subrole
        self.value = value
        self.selection = selection
        self.markedRange = markedRange
        self.elementToken = elementToken
    }

    public var caret: Int {
        selection.location + selection.length
    }

    public var selectedRange: UTF16Range {
        selection
    }

    public var markedTextRange: UTF16Range? {
        get { markedRange }
        set { markedRange = newValue }
    }

    public var hasMarkedText: Bool {
        guard let markedRange else { return false }
        return markedRange.length > 0
    }
}

public typealias TextSnapshot = FocusedTextSnapshot
