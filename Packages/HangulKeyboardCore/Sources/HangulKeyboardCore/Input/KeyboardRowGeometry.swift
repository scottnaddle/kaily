public enum KeyboardRowKeyKind: Equatable, Sendable {
    case character
    case shift
    case backspace
    case modeSwitch
    case globe
    case space
    case returnKey
}

public struct KeyboardRowKeyDescriptor: Equatable, Sendable {
    public let kind: KeyboardRowKeyKind
    public let widthMultiplier: Double

    public init(kind: KeyboardRowKeyKind, widthMultiplier: Double = 1.0) {
        self.kind = kind
        self.widthMultiplier = widthMultiplier
    }
}

public struct KeyboardRowKeyFrame: Equatable, Sendable {
    public let x: Double
    public let width: Double

    public init(x: Double, width: Double) {
        self.x = x
        self.width = width
    }
}

public enum KeyboardRowGeometry {
    public static let standardRowKeyCount = 10
    public static let sideKeyWidthMultiplier = 1.25

    public static func frames(
        rowWidth: Double,
        horizontalGap: Double,
        keys: [KeyboardRowKeyDescriptor]
    ) -> [KeyboardRowKeyFrame] {
        guard !keys.isEmpty else { return [] }

        let width = max(rowWidth, 0)
        let gap = max(horizontalGap, 0)
        let baseKeyWidth = (width - Double(standardRowKeyCount - 1) * gap)
            / Double(standardRowKeyCount)

        if baseKeyWidth > 0 {
            if keys.count == 9,
               keys.allSatisfy({ $0.kind == .character }) {
                let leadingInset = (width - (9 * baseKeyWidth + 8 * gap)) / 2
                return (0..<9).map { index in
                    KeyboardRowKeyFrame(
                        x: leadingInset + Double(index) * (baseKeyWidth + gap),
                        width: baseKeyWidth
                    )
                }
            }

            if keys.count == 9,
               keys.first?.kind == .shift,
               keys.last?.kind == .backspace {
                let middle = keys.dropFirst().dropLast()
                if middle.count == 7, middle.allSatisfy({ $0.kind == .character }) {
                    let letterBlockWidth = 7 * baseKeyWidth + 6 * gap
                    let sideArea = (width - letterBlockWidth) / 2
                    let maximumSideKeyWidth = sideArea - gap
                    if maximumSideKeyWidth > 0 {
                        let sideKeyWidth = min(
                            sideKeyWidthMultiplier * baseKeyWidth,
                            maximumSideKeyWidth
                        )
                        let blockStart = sideArea
                        var result: [KeyboardRowKeyFrame] = []
                        result.reserveCapacity(9)
                        result.append(KeyboardRowKeyFrame(x: 0, width: sideKeyWidth))
                        for index in 0..<7 {
                            result.append(KeyboardRowKeyFrame(
                                x: blockStart + Double(index) * (baseKeyWidth + gap),
                                width: baseKeyWidth
                            ))
                        }
                        result.append(KeyboardRowKeyFrame(
                            x: width - sideKeyWidth,
                            width: sideKeyWidth
                        ))
                        return result
                    }
                }
            }
        }

        return proportionalFrames(rowWidth: width, horizontalGap: gap, keys: keys)
    }

    private static func proportionalFrames(
        rowWidth: Double,
        horizontalGap gap: Double,
        keys: [KeyboardRowKeyDescriptor]
    ) -> [KeyboardRowKeyFrame] {
        let totalGaps = gap * Double(max(keys.count - 1, 0))
        let availableWidth = max(rowWidth - totalGaps, 0)
        let totalUnits = keys.reduce(0.0) { $0 + $1.widthMultiplier }
        var x = 0.0
        return keys.map { key in
            let keyWidth = totalUnits > 0
                ? availableWidth * key.widthMultiplier / totalUnits
                : 0
            defer { x += keyWidth + gap }
            return KeyboardRowKeyFrame(x: x, width: keyWidth)
        }
    }
}
