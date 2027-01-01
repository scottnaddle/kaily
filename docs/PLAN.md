I checked the repo first. It has no code yet, and `docs/PLAN.md` and `docs/DESIGN.md` are both empty. Here is the plan; I haven't written it to a file.

# KoAutocorrectKeyboard: Architecture Plan

## 1. Repository and module layout
```
kaily/
├── project.yml                                  # XcodeGen: app + extension, local SPM pkg
├── Packages/HangulKeyboardCore/
│   ├── Package.swift                            # platforms: iOS 17, macOS 14; dep: Meapri/libhangul-swift → "LibHangul"
│   ├── Sources/HangulKeyboardCore/
│   │   ├── Composer/HangulComposer.swift        # + ComposerDelta.swift
│   │   ├── Sentence/SentenceExtractor.swift     # + ExtractedSentence.swift
│   │   ├── Correction/SentenceCorrector.swift   # protocol, CorrectorAvailability, CorrectionError
│   │   ├── Correction/FoundationModelsSentenceCorrector.swift
│   │   ├── Correction/UnavailableSentenceCorrector.swift   # fallback (always throws .unavailable)
│   │   ├── Coordinator/CorrectionCoordinator.swift
│   │   ├── Coordinator/TextDocumentProxying.swift # protocol mirroring UITextDocumentProxy (testable on macOS)
│   │   ├── Coordinator/Sleeper.swift              # injectable debounce clock (TaskSleeper / ImmediateSleeper)
│   │   ├── Coordinator/UndoEntry.swift
│   │   └── Settings/SharedSettings.swift          # + AppGroup.swift (reads Info.plist AppGroupIdentifier)
│   └── Tests/HangulKeyboardCoreTests/            # see §4
├── KoAutocorrectKeyboard/                         # iOS app target
│   ├── App/KoAutocorrectKeyboardApp.swift
│   ├── Views/{SettingsView,SetupGuideView,AvailabilityBadge,PlaygroundView}.swift
│   ├── Info.plist                                 # AppGroupIdentifier = $(APP_GROUP_ID)
│   └── KoAutocorrectKeyboard.entitlements         # com.apple.security.application-groups
└── KoAutocorrectKeyboardExtension/                # keyboard extension target
    ├── KeyboardViewController.swift
    ├── UIKitTextDocumentProxyAdapter.swift        # UITextDocumentProxy → TextDocumentProxying
    ├── Layout/{KeyboardLayout,KeyDefinition,HangulLayout,QwertyLayout,SymbolLayout}.swift
    ├── Views/{KeyboardView,KeyButton,TopBarView}.swift
    ├── Info.plist                                 # NSExtension: com.apple.keyboard-service, PrimaryLanguage=ko-KR,
    │                                              # RequestsOpenAccess=true (App Group read), IsASCIICapable=false
    └── KoAutocorrectKeyboardExtension.entitlements
```
- **`project.yml`:** defines the shared setting `APP_GROUP_ID: group.com.ubion.koautocorrectkeyboard`, which both Info.plists and both entitlements files reference. The app embeds the extension (`embed: true`). Bundle IDs are `com.ubion.koautocorrectkeyboard` and `.keyboard`. Base SDK is iOS 26 with a deployment target of iOS 17.
- **App Group lookup:** `AppGroup.identifier` reads `Bundle.main.object(forInfoDictionaryKey: "AppGroupIdentifier")` and falls back to the default ID.

## 2. Core engine (HangulKeyboardCore)
**`HangulComposer`** (`final class`, `@unchecked Sendable`, protected by `OSAllocatedUnfairLock`)
- Wraps `HangulInputContext(keyboard: "2")`. I'll confirm libhangul-swift's exact API names when it's first integrated.
- `process(_ ascii: Character) -> ComposerDelta`
  - Feeds the key to libhangul and reads its commit and preedit strings.
  - Builds a delta against the previous preedit that was shown: `ComposerDelta { deleteCount: Int; insertText: String }`, based on the shared prefix of `oldPreedit` and `commit + newPreedit`.
- `backspace() -> ComposerDelta?`
  - Undoes one jamo at a time (`ㅎ+ㅏ+ㄴ` → `하` → `ㅎ`).
  - Returns `nil` when there is no preedit, so the caller does a raw `deleteBackward()`.
- `flush() -> ComposerDelta`: commits the preedit on space, punctuation, layout switch or a correction.
- `reset()`: drops state after cursor jumps or text changes (`textDidChange`).
- `var preedit: String { get }`.
- The preedit is inserted as plain text, not marked text, so the delta model stays the single source of truth.

**`SentenceExtractor`** (`struct`, pure)
- `extract(from before: String?) -> ExtractedSentence?`
- `ExtractedSentence { leadingWhitespace, body, trailingWhitespace, range }`
- Algorithm:
  1. Strip trailing whitespace and remember it.
  2. If the text ends in `.?!`, include that terminator run (`?!`, `...`).
  3. Scan backward to the previous terminator (`.`, `?`, `!`, `\n`, or `。`).
  4. Split off leading spaces and tabs (indentation) so they are kept.
- Returns `nil` when the body is shorter than `minimumLength` (default 2 graphemes) or contains only punctuation or whitespace.

**`SentenceCorrector`** protocol (`Sendable`)
- `var availability: CorrectorAvailability { get }`
- `func correct(_ sentence: String) async throws -> String`
- `enum CorrectorAvailability { available, deviceNotEligible, appleIntelligenceNotEnabled, modelNotReady, unsupportedOS, unavailable(String) }`

**`FoundationModelsSentenceCorrector`** (`#if canImport(FoundationModels)`, `@available(iOS 26.0, macOS 26.0, *)`)
- `SystemLanguageModel.default.availability` maps onto the enum above. Older OSes report `.unsupportedOS` through `SentenceCorrectorFactory.make()`.
- Each request uses a fresh `LanguageModelSession(instructions:)`, so no context builds up.
- Instructions, in Korean, say to:
  - fix only typos and spacing (띄어쓰기),
  - keep meaning, tone, honorifics, punctuation and emoji,
  - return only the corrected sentence, with no quotes or explanations.
- Uses `GenerationOptions(temperature: 0)`.
- Post-validation rejects the output (returns the original) if:
  - it is empty, or
  - its length differs from the input by more than 30%, or
  - it contains a newline when the input had none.

**`CorrectionCoordinator`** (`@MainActor final class`, `ObservableObject`)
- Dependencies: `corrector`, `settings`, `sleeper`, `extractor`, `proxy: TextDocumentProxying`.
- State: `@Published var status: CoordinatorStatus` (`.idle`, `.waiting`, `.correcting`, `.corrected(preview)`, `.unchanged`, `.unavailable(reason)`, `.failed`).
- `keystroke(_:)`
  - Cancels `inFlight` on every keystroke.
  - If the key is a configured trigger (`.?!` when `triggerOnPunctuation`, Return when `triggerOnReturn`), calls `schedule()`.
- `requestManualCorrection()` skips the debounce.
- `schedule()`
  - `inFlight?.cancel()`, then `inFlight = Task { sleep(debounce); extract; correct; checkCancellation; apply }`.
  - Only one request runs at a time.
- `apply(original:corrected:)`: safe replacement
  1. Re-read `documentContextBeforeInput`.
  2. Abort with `.stale` unless the text still ends with `original + trailingWhitespace`.
  3. `deleteBackward()` × `(original + trailing).count`, then `insertText(corrected + trailing)`.
  4. Push an `UndoEntry(original:, corrected:, trailing:)`.
- `undo()`
  - Single-step: pops the entry only if the context suffix is still `corrected + trailing`, then swaps the text back.
  - Typing after a correction clears the undo entry.
- Counts use `Character` (grapheme) units, because each `deleteBackward()` removes one grapheme.

**`SharedSettings`** (`struct` over `UserDefaults(suiteName: AppGroup.identifier)`)

| Key | Default |
|---|---|
| `autoCorrectEnabled` | `true` |
| `triggerOnPunctuation` | `true` |
| `triggerOnReturn` | `true` |
| `debounceMilliseconds` | `250` (clamped to 0–2000) |

- Registered with `register(defaults:)`.
- Can be initialized with a custom `UserDefaults` for tests.

## 3. Keyboard extension and companion app
**Keyboard extension**
- `KeyboardViewController: UIInputViewController` hosts `KeyboardView` (SwiftUI in a `UIHostingController`) and owns the `HangulComposer`, the `CorrectionCoordinator` and the `UIKitTextDocumentProxyAdapter`.
- `KeyboardState` (`@Observable`): `mode ∈ {hangul, english, symbols, numbers}` plus `shift`, `capsLock`.
- **Hangul (2-beolsik) layout:** Shift gives ㅃㅉㄸㄲㅆ and ㅒㅖ. Keys are sent to the composer as their ASCII equivalents (`q→ㅂ`, `Q→ㅃ`).
- **QWERTY layout:** Shift is one-shot, a double-tap turns on Caps Lock.
- **Symbols and numbers:** two pages.
- **Special keys:**
  - Space and Return flush the composer, then notify the coordinator.
  - Backspace tries the composer first, then falls back to proxy delete. Long-press repeats after 0.4 s, every 0.08 s, then speeds up.
  - The globe key uses `handleInputModeList(from:with:)` and only appears when `needsInputModeSwitchKey` is true.
- **`TopBarView`** shows:
  - a status or preview label,
  - a "교정" button (manual correction),
  - a "되돌리기" button (enabled when undo is possible),
  - an auto ON/OFF badge that toggles and writes to `SharedSettings`.
- If Full Access is off, the top bar shows a hint and the default settings are used.
- `textWillChange`/`textDidChange` → `composer.reset()` + `coordinator.cancel()` when the context changed from outside.

**Companion app**
- `SettingsView`: auto/manual toggle, the two trigger toggles, and a debounce slider (0–1000 ms).
- `SetupGuideView`: steps for Settings → General → Keyboard → Keyboards → Add, then Allow Full Access, plus an `openSettingsURLString` link.
- `AvailabilityBadge`: shows `CorrectorAvailability` with a color and Korean text explaining it.
- `PlaygroundView`: a `TextEditor` for testing the keyboard, with sample typo sentences and a "run corrector directly" button.

## 4. Test plan (`Packages/HangulKeyboardCore/Tests/HangulKeyboardCoreTests/`)
- **`HangulComposerTests`**
  - `rkskek`→`가나다` and `dkssudgktpdy`→`안녕하세요`.
  - Shift doubles: `Rk`→`까`, `ek`+`O`→`다ㅒ`.
  - Jamo moving to the next syllable (`ekfr` + `k` → `닭`→`달가`).
  - Compound vowels and finals (`ㅘ`, `ㄳ`).
  - Step-by-step backspace.
  - Exact `ComposerDelta` values, `flush`/`reset`, and concurrent `process` calls (`DispatchQueue.concurrentPerform`).
- **`SentenceExtractorTests`**
  - The three terminators, newline, multiple sentences, trailing spaces, preserved indentation.
  - `?!`/`...` endings, punctuation-only input, too-short input, `nil` or empty context.
- **`CorrectionCoordinatorTriggerTests`**
  - `.`, `?`, `!` and Return trigger a correction; each setting toggle switches its trigger off.
  - Nothing triggers when auto is off; manual correction still works.
- **`CorrectionCoordinatorDebounceTests`**
  - Uses `ControlledSleeper`.
  - A burst of triggers results in one corrector call.
  - A keystroke cancels the in-flight request, and a late result from it is discarded.
- **`SafeReplacementTests`**
  - Uses `MockTextDocumentProxy`.
  - Correct delete/insert sequence; abort when the suffix changed; trailing whitespace kept.
- **`UndoTests`**
  - Undo restores the original text; undo is refused when the suffix changed; the entry clears after typing; only one undo step is kept.
- **`FallbackTests`**
  - `UnavailableSentenceCorrector` and every `CorrectorAvailability` case lead to `.unavailable` with no text changes.
  - A corrector that throws leads to `.failed`.
- **`KoreanCorrectionScenarioTests`**
  - `MockSentenceCorrector` uses a fixed lookup table: `아버지가방에들어가신다.`→`아버지가 방에 들어가신다.` and `어의없네`→`어이없네`.
  - Also covers the output validator: it rejects explanations and over-long output.
- **`FoundationModelsIntegrationTests`**
  - `#if canImport(FoundationModels)`; uses `XCTSkipUnless` for macOS 26 or later and `.available`.
  - Checks that spacing gets fixed and that the output keeps the terminal punctuation.
- **Running the tests:** `swift test` on macOS for the package; `xcodebuild test` through the XcodeGen project for the targets.

**Risks to check early**
- Memory use of the FoundationModels session inside a keyboard extension (about 60 MB limit).
- Whether `UserDefaults` in the App Group can be read without Full Access.
- Unicode normalization of what libhangul outputs (precomposed NFC syllables expected).

Next I can save this to `docs/PLAN.md` and start setting up the scaffold.
