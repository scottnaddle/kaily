import Foundation

public enum CaretMath {
    /// 위치 `position`이 범위 `[range.location, range.end)`를 길이 `newLength`로
    /// 바꾼 뒤 어디로 가야 하는지 계산한다.
    public static func shift(
        _ position: Int,
        replacing range: UTF16Range,
        newLength: Int
    ) -> Int {
        let start = max(0, range.location)
        let oldLength = max(0, range.length)
        let end = start + oldLength
        let replacementLength = max(0, newLength)

        if position <= start {
            return position
        }
        if position >= end {
            return position + (replacementLength - oldLength)
        }
        return start + replacementLength
    }

    /// 선택 범위를 함께 이동한다. 범위 뒤에 있으면 위치만 이동하고 길이를 유지하며,
    /// 범위와 겹치면 교체 본문 끝으로 축소한다.
    public static func shift(
        _ selection: UTF16Range,
        replacing range: UTF16Range,
        newLength: Int
    ) -> UTF16Range {
        let start = max(0, range.location)
        let oldLength = max(0, range.length)
        let end = start + oldLength
        let replacementLength = max(0, newLength)

        let selectionStart = max(0, selection.location)
        let selectionLength = max(0, selection.length)
        let selectionEnd = selectionStart + selectionLength

        if selectionEnd <= start {
            return UTF16Range(location: selectionStart, length: selectionLength)
        }
        if selectionStart >= end {
            return UTF16Range(
                location: selectionStart + (replacementLength - oldLength),
                length: selectionLength
            )
        }
        return UTF16Range(location: start + replacementLength, length: 0)
    }
}
