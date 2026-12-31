import CoreGraphics
import Foundation

public enum HUDPositionPreference: String, Codable, CaseIterable, Sendable {
    case aboveSentence
    case screenTopRight
}

public struct HUDScreen: Equatable, Sendable {
    public let frame: CGRect
    public let visibleFrame: CGRect

    public init(frame: CGRect, visibleFrame: CGRect) {
        self.frame = frame
        self.visibleFrame = visibleFrame
    }
}

public struct HUDAnchor: Equatable, Sendable {
    public let caretLine: CGRect?
    public let sentenceStart: CGPoint?
    public let focusedWindow: CGRect?

    public init(
        caretLine: CGRect? = nil,
        sentenceStart: CGPoint? = nil,
        focusedWindow: CGRect? = nil
    ) {
        self.caretLine = caretLine
        self.sentenceStart = sentenceStart
        self.focusedWindow = focusedWindow
    }
}

public enum HUDPlacementSource: Equatable, Sendable {
    case aboveLine
    case belowLine
    case windowTopRight
    case screenTopRight
}

public enum HUDPlacement {
    public static let gap: CGFloat = 7
    public static let margin: CGFloat = 8
    public static let fallbackLineHeight: CGFloat = 18

    private static let fallbackVisibleFrame = CGRect(
        x: 0,
        y: 0,
        width: 1440,
        height: 900
    )

    public static func place(
        size: CGSize,
        anchor: HUDAnchor?,
        preference: HUDPositionPreference,
        screens: [HUDScreen]
    ) -> (frame: CGRect, source: HUDPlacementSource) {
        let screen = selectScreen(anchor: anchor, screens: screens)

        if preference == .screenTopRight || anchor == nil {
            return (
                screenTopRightFrame(size: size, visible: screen.visibleFrame),
                .screenTopRight
            )
        }

        guard let anchor else {
            return (
                screenTopRightFrame(size: size, visible: screen.visibleFrame),
                .screenTopRight
            )
        }

        if let rawLine = anchor.caretLine {
            let line = normalizedLine(rawLine)
            return place(
                size: size,
                line: line,
                sentenceStart: anchor.sentenceStart,
                visible: screen.visibleFrame
            )
        }

        if let window = anchor.focusedWindow {
            return (
                windowTopRightFrame(
                    size: size,
                    window: window,
                    visible: screen.visibleFrame
                ),
                .windowTopRight
            )
        }

        return (
            screenTopRightFrame(size: size, visible: screen.visibleFrame),
            .screenTopRight
        )
    }

    public static func cocoaRect(
        fromAX rect: CGRect,
        primaryScreenMaxY: CGFloat
    ) -> CGRect {
        CGRect(
            x: rect.origin.x,
            y: primaryScreenMaxY - rect.origin.y - rect.height,
            width: rect.width,
            height: rect.height
        )
    }

    private static func place(
        size: CGSize,
        line: CGRect,
        sentenceStart: CGPoint?,
        visible: CGRect
    ) -> (frame: CGRect, source: HUDPlacementSource) {
        let minY = visible.minY + margin
        let maxY = max(minY, visible.maxY - margin - size.height)
        let topLimit = visible.maxY - margin
        let bottomLimit = visible.minY + margin

        let aboveY = line.maxY + gap
        let belowY = line.minY - gap - size.height
        let fitsAbove = aboveY >= bottomLimit && aboveY + size.height <= topLimit
        let fitsBelow = belowY >= bottomLimit && belowY + size.height <= topLimit

        var y: CGFloat
        let source: HUDPlacementSource
        if fitsAbove {
            y = aboveY
            source = .aboveLine
        } else if fitsBelow {
            y = belowY
            source = .belowLine
        } else {
            let roomAbove = topLimit - (line.maxY + gap)
            let roomBelow = (line.minY - gap) - bottomLimit
            if roomAbove >= roomBelow {
                y = aboveY
                source = .aboveLine
            } else {
                y = belowY
                source = .belowLine
            }

            let clamped = min(max(y, minY), maxY)
            let staysClearOfLine = clamped + size.height <= line.minY
                || clamped >= line.maxY
            if staysClearOfLine {
                y = clamped
            }
        }

        let minX = visible.minX + margin
        let maxX = max(minX, visible.maxX - size.width - margin)
        let caretX = line.maxX
        let sentenceX = sentenceStart?.x ?? line.minX
        var x = sentenceX
        if x + size.width > caretX {
            let shiftedX = caretX - size.width
            if shiftedX >= minX {
                x = shiftedX
            }
        }
        x = min(max(x, minX), maxX)

        return (
            CGRect(x: x, y: y, width: size.width, height: size.height),
            source
        )
    }

    private static func normalizedLine(_ rect: CGRect) -> CGRect {
        guard rect.height <= 0 else { return rect }
        return CGRect(
            x: rect.minX,
            y: rect.minY,
            width: rect.width,
            height: fallbackLineHeight
        )
    }

    private static func screenTopRightFrame(
        size: CGSize,
        visible: CGRect
    ) -> CGRect {
        let minX = visible.minX + margin
        let maxX = max(minX, visible.maxX - size.width - margin)
        let minY = visible.minY + margin
        let maxY = max(minY, visible.maxY - size.height - margin)
        return CGRect(
            x: maxX,
            y: maxY,
            width: size.width,
            height: size.height
        )
    }

    private static func windowTopRightFrame(
        size: CGSize,
        window: CGRect,
        visible: CGRect
    ) -> CGRect {
        let minX = visible.minX + margin
        let maxX = max(minX, visible.maxX - size.width - margin)
        let minY = visible.minY + margin
        let maxY = max(minY, visible.maxY - size.height - margin)
        let rawX = window.maxX - size.width - margin
        let rawY = window.maxY - size.height - margin
        return CGRect(
            x: min(max(rawX, minX), maxX),
            y: min(max(rawY, minY), maxY),
            width: size.width,
            height: size.height
        )
    }

    private static func selectScreen(
        anchor: HUDAnchor?,
        screens: [HUDScreen]
    ) -> HUDScreen {
        guard let first = screens.first else {
            return HUDScreen(
                frame: fallbackVisibleFrame,
                visibleFrame: fallbackVisibleFrame
            )
        }

        let reference: CGRect? = anchor?.caretLine ?? anchor?.focusedWindow
        guard let reference else { return first }

        let midpoint = CGPoint(x: reference.midX, y: reference.midY)
        if let containing = screens.first(where: { $0.frame.contains(midpoint) }) {
            return containing
        }

        let best = screens.max { lhs, rhs in
            overlapArea(lhs.frame, reference) < overlapArea(rhs.frame, reference)
        }
        if let best, overlapArea(best.frame, reference) > 0 {
            return best
        }
        return first
    }

    private static func overlapArea(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        let intersection = lhs.intersection(rhs)
        guard !intersection.isNull, !intersection.isEmpty else { return 0 }
        return max(0, intersection.width) * max(0, intersection.height)
    }
}
