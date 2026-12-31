import Foundation

public struct CursorTrackpad: Equatable, Sendable {
    public static let defaultStepSize: CGFloat = 11

    public let stepSize: CGFloat
    private var accumulatedTranslation: CGFloat = 0

    public init(stepSize: CGFloat = defaultStepSize) {
        self.stepSize = stepSize > 0 ? stepSize : Self.defaultStepSize
    }

    public mutating func consume(translationX: CGFloat) -> Int {
        accumulatedTranslation += translationX
        let steps = Int(accumulatedTranslation / stepSize)
        accumulatedTranslation -= CGFloat(steps) * stepSize
        return steps
    }

    public mutating func reset() {
        accumulatedTranslation = 0
    }
}
