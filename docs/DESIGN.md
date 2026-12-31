I couldn't save the spec: writing to `docs/DESIGN.md` (currently empty) wasn't permitted. Here it is in full, under 100 lines. Allow the write if you want it saved there.

```markdown
# KoAutocorrectKeyboard — UI/UX Spec

## 0. Global
- Total keyboard height **256pt** = Toolbar 40 + Grid 216 (portrait). Landscape: 32 + 162.
- Light/dark mode follows the system keyboard via `traitCollection.userInterfaceStyle`:
  - Background `#D1D3D9`/`#2B2B2D` · Letter key `#FFFFFF`/`#6B6B6B` · Function key `#ABB0BA`/`#474747` · Key shadow 1pt `#898A8D`/`#000`
- Key radius 5pt · Hangul label SF Pro 22pt · function labels 16pt · gaps 6pt horizontal / 11pt between rows · side inset 3pt.
- Haptics: `UIImpactFeedbackGenerator(.light)` on key-down (needs Full Access). Click sound: `UIDevice.current.playInputClick()`.

## 1. Top Toolbar (40pt)
| Zone | Element | Spec |
|---|---|---|
| Left | **Status pill** | 24pt high, radius 12, 8pt h-padding, 6pt dot + 12pt semibold label |
| Left | **Preview** | 12pt secondary, 1 line, truncated in the middle, fills remaining width |
| Right | **되돌리기** | Only shown when undo is available. Highlighted capsule (accent bg 15%, accent text) |
| Right | **교정** | 28pt capsule, `wand.and.stars` icon + "교정", 13pt medium |

| State | Dot | Pill label | Preview |
|---|---|---|---|
| idle | gray | `자동` / `수동` | Last correction, or `문장 끝에서 자동 교정` |
| correcting | blue, pulsing | `교정 중...` | Current sentence, dimmed. 교정 button disabled |
| done | green (back to idle after 2.5s) | `교정 완료` | `됬어 → 됐어` (old → new, changes in accent color) |
| unsupported | orange | `Apple Intelligence 미지원` | `교정 기능을 사용할 수 없습니다`. 교정 hidden; typing still works |
- Undo puts the original text back via `textDocumentProxy`. It expires after 10s or on the next key other than ⌫. Fades/slides in and out over 0.2s.
- Tapping the pill or preview in the done state shows a popover comparing the old and new text (max 3 lines).

## 2. Main Grid (216pt = 4 rows)
### 2.1 Hangul 두벌식
R1: ㅂ ㅈ ㄷ ㄱ ㅅ ㅛ ㅕ ㅑ ㅐ ㅔ      (Shift: ㅃ ㅉ ㄸ ㄲ ㅆ ㅛ ㅕ ㅑ ㅒ ㅖ)
R2:   ㅁ ㄴ ㅇ ㄹ ㅎ ㅗ ㅓ ㅏ ㅣ       (indented ½ key)
R3: [⇧] ㅋ ㅌ ㅊ ㅍ ㅠ ㅜ ㅡ [⌫]       (⇧/⌫ = 1.4× width, function color)
R4: [123][🌐][   한글 (space)   ][return]
- 🌐 only when `needsInputModeSwitchKey`. Long-press it → `handleInputModeList`. If 🌐 is hidden, a `한/A` key takes its spot. Long-press space also switches 한글/English.
- Return label follows `returnKeyType` (검색/이동/완료…). Blue for `.search/.go/.send`.
- `HangulComposer` builds syllables (initial/medial/final consonants, double finals). While a syllable is still being typed, ⌫ removes one jamo at a time.

### 2.2 English QWERTY
- `QWERTYUIOP / ASDFGHJKL / ⇧ ZXCVBNM ⌫ / 123 🌐 space return`. Labels are lowercase when shift is off.
- Auto-capitalize per `autocapitalizationType` (start of a field, after `. ? !` + space).

### 2.3 Numbers / Symbols
- **123**: `1234567890` / `- / : ; ( ) ₩ & @ "` / `[#+=] . , ? ! ' [⌫]` / `[한글|ABC] 🌐 space return`
- **#+=**: `[ ] { } # % ^ * + =` / `_ \ | ~ < > $ € £ ·` / `[123] . , ? ! ' [⌫]`
- The bottom-left key goes back to whichever letter layout was used last.

### 2.4 Interaction
| Behavior | Spec |
|---|---|
| Touch feedback | Letter keys: a 1.5× popup above the key on key-down, kept inside the keyboard on edge keys. Function keys: background darkens. Text is entered on touch-up. |
| Hit area | Gaps count toward the nearest key (no dead zones). Multi-touch supports fast typing with both thumbs. |
| Shift | off → tap → **once** (filled ⇧, back to off after 1 char) → double-tap <0.3s → **locked** (`capslock.fill`) → tap → off |
| Backspace | Tap = 1 char. Hold 0.5s → repeat every 0.1s. After 2s, deletes a whole word each step. |
| Space | Double-tap types `. `. Dragging moves the cursor 1 char per 8pt. |
| Auto trigger | Enabled trigger (`. ? !` / return) → debounce → correct the current sentence → toolbar shows done. |

## 3. Companion App (SwiftUI · `NavigationStack` + `List(.insetGrouped)`)
### 3.1 Header Card
- Row: 48pt app icon, `KoAutocorrect` title, one-line subtitle.
- `Apple Intelligence`: ✅ 사용 가능 / ⚠️ 기기 미지원 / ⏳ 모델 준비 중 (`SystemLanguageModel.default.availability`).
- `키보드 활성화`: ✅/❌ + `설정 열기` (`openSettingsURLString`). Detected from `UITextInputMode.activeInputModes`, or from a timestamp the keyboard writes to the App Group.

### 3.2 설정 (App Group `UserDefaults`)
| Control | Key | Default |
|---|---|---|
| `Toggle("자동 교정")` | `autoCorrectEnabled` | ON |
| Toggles: 마침표(.) · 물음표(?) · 느낌표(!) · 엔터 | `triggers: Set<String>` | all ON |
| `Slider` 디바운스 0.2–2.0s, step 0.1, shows e.g. "0.6초" | `debounceSeconds` | 0.6 |
- Trigger rows are dimmed when 자동 교정 is OFF. Footer: `수동 교정은 키보드의 '교정' 버튼으로 언제든 가능합니다.`

### 3.3 테스트 Playground
- `TextEditor` (min 160pt, radius 12) with placeholder; focused on appear so the keyboard opens right away. `초기화` button clears it.
- Horizontal chips: tap inserts the sentence, long-press copies it:
  `오늘 날씨가 너무 조아서 산책을 갔다` · `회의가 몇시 인지 알려주세여` · `그거 됬어? 아직 않됬으면 말해줘` · `감사합니닼 좋은 하루 되세요`
- Hint: `KoAutocorrect 키보드로 전환 후 문장 끝에 . 을 입력하세요`

### 3.4 설정 가이드
1. **설정 > 일반 > 키보드 > 키보드**
2. **새로운 키보드 추가…** → `KoAutocorrect`
3. 🌐 길게 눌러 `KoAutocorrect` 선택 *(전체 접근: optional, only for haptics/sync; no network use)*
- Each step: 24pt numbered circle + text, with a `설정 열기` button underneath. Once the keyboard is detected, the section shrinks to a single `✅ 설정 완료` row.

## 4. Accessibility
- Every key's `accessibilityLabel` is the jamo name ("기역", "쌍비읍"). Toolbar state changes are read out with `UIAccessibility.post(.announcement)`.
- App supports Dynamic Type up to XL; keyboard labels grow at most 1.2×. Contrast is at least 4.5:1 in both modes.
```

Some choices I made that you might want to change:
- **Undo** expires after 10s or on the next non-⌫ key.
- **Done state** returns to idle after 2.5s.
- **Debounce** defaults to 0.6s.
- **Language switch:** when 🌐 is hidden, a `한/A` key takes its spot.
- **Full Access** is optional and only used for haptics and syncing settings with the keyboard.
