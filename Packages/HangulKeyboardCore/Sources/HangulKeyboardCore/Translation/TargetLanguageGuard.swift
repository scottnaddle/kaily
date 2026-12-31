import Foundation

/// Lightweight script check used to skip auto-translation when the sentence
/// already appears to be in the configured target language.
public enum TargetLanguageGuard {
    public static func isAlreadyInTargetLanguage(
        _ text: String,
        target: TranslationLanguage
    ) -> Bool {
        let counts = ScriptCounts(text)
        guard counts.letterCount > 0 else { return true }

        switch target {
        case .korean:
            return counts.hangul > 0
                && counts.hangul >= counts.latin
                && counts.kana == 0
        case .english, .spanish:
            return counts.latin > 0
                && counts.hangul == 0
                && counts.kana == 0
                && counts.han == 0
        case .japanese:
            return counts.kana > 0 && counts.hangul == 0
        case .chinese:
            return counts.han > 0
                && counts.hangul == 0
                && counts.kana == 0
                && counts.latin == 0
        }
    }

    private struct ScriptCounts {
        var hangul = 0
        var latin = 0
        var kana = 0
        var han = 0

        var letterCount: Int {
            hangul + latin + kana + han
        }

        init(_ text: String) {
            for scalar in text.unicodeScalars {
                let value = scalar.value
                if (0xAC00...0xD7A3).contains(value)
                    || (0x1100...0x11FF).contains(value)
                    || (0x3130...0x318F).contains(value) {
                    hangul += 1
                } else if (0x3040...0x30FF).contains(value) {
                    kana += 1
                } else if (0x4E00...0x9FFF).contains(value) {
                    han += 1
                } else if (0x41...0x5A).contains(value)
                    || (0x61...0x7A).contains(value)
                    || (0xC0...0x024F).contains(value) {
                    latin += 1
                }
            }
        }
    }
}
