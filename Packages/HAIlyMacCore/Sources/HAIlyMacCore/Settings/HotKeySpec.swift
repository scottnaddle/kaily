import Foundation

public struct HotKeySpec: Codable, Equatable, Hashable, Sendable {
    public static let carbonCommand: UInt32 = 0x0100
    public static let carbonShift: UInt32 = 0x0200
    public static let carbonOption: UInt32 = 0x0800
    public static let carbonControl: UInt32 = 0x1000

    public static let defaultCorrect = HotKeySpec(
        keyCode: 49,
        carbonModifiers: carbonControl | carbonOption,
        display: "⌃⌥Space"
    )

    public static let defaultUndo = HotKeySpec(
        keyCode: 6,
        carbonModifiers: carbonControl | carbonOption,
        display: "⌃⌥Z"
    )

    public var keyCode: UInt32
    public var carbonModifiers: UInt32
    public var display: String

    public init(keyCode: UInt32, carbonModifiers: UInt32, display: String) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
        self.display = display
    }
}
