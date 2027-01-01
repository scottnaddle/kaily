# KAILY — AI 키보드 · 자동 교정/번역

KAILY는 한국어 사용자를 위해 먼저 만든 AI 키보드입니다. 문장을 끝내면 오타, 띄어쓰기, 맞춤법을 문맥에 맞게 고쳐 줍니다. 번역 모드에서는 방금 쓴 문장을 다른 언어로 바꿔 줍니다.

- **플랫폼**: iOS 키보드 · Android 키보드 · Mac 메뉴 막대 앱
- **무료 + 내 API 키 사용(BYOK)**: Gemini, OpenAI, Claude 중 하나를 골라 본인 API 키를 넣어 씁니다. KAILY는 무료입니다. API 사용 요금은 각 제공자(Google, OpenAI, Anthropic)의 요금 정책에 따라 본인 계정에 청구됩니다.
- **라이선스**: [MIT](LICENSE)
- **구독 기능 비활성화(iOS)**: 저장소에 남아 있는 구독(간편 구독) 코드는 `HAILY_SUBSCRIPTIONS` 컴파일 플래그 안에 있으며, 이 플래그는 기본으로 꺼져 있습니다. 기본 빌드에는 결제나 구독이 없고 서버도 필요 없습니다. (Android 앱에는 아직 '간편구독' 선택지가 남아 있습니다.)

> English summary: see [English](#english) below.

## 주요 기능

- **두벌식 한글 입력**: 초성/중성/종성과 겹받침을 조합하고, 쌍자음·복합모음과 자모 단위 백스페이스를 지원합니다. 한/영/123·기호 레이아웃이 있습니다.
- **자동 교정**: 문장 끝에 `.`, `?`, `!` 또는 엔터를 입력하면 잠시 뒤 현재 문장(문단)을 교정합니다. 그 사이 문맥이 바뀌면 적용하지 않고, 한 번에 되돌릴 수 있습니다.
- **수동 교정 · AI 편집기**: 키보드 상단 `✨ AI`를 탭하면 바로 교정합니다. 길게 누르면 AI 편집기(문체 변경, 번역 등)가 열립니다.
- **자동 번역**: 번역 모드에서는 문장을 끝낼 때 마지막 문장을 번역해 바로 바꿉니다. `↩ 원문`으로 원래 문장을 되돌릴 수 있습니다.
- **키보드 UX**: 스페이스 두 번으로 `. ` 입력, 스페이스바 길게 눌러 커서 이동, 백스페이스 길게 눌러 빠르게 지우기, 영문 자동 대문자와 Caps Lock, 키 프리뷰와 햅틱, 키보드 안 빠른 설정 패널을 지원합니다.
- **Mac 메뉴 막대 앱**: 다른 앱의 입력칸에서 쓰고 있는 문장을 읽어 교정하고 결과를 그 자리에 반영합니다. 단축키로 바로 교정하거나 되돌릴 수 있습니다.

## API 키 발급

| 제공자 | 발급 페이지 |
| --- | --- |
| Google Gemini | https://aistudio.google.com/apikey |
| OpenAI | https://platform.openai.com/api-keys |
| Anthropic Claude | https://console.anthropic.com/settings/keys |

- 발급한 키는 각 앱의 설정 화면에 입력합니다. 키는 기기에만 저장됩니다(iOS·Mac: 키체인, Android: Android Keystore로 암호화).
- 교정·번역을 요청하면 해당 문장이 선택한 AI 제공자에게 전송됩니다. 요금과 데이터 처리는 각 제공자의 약관을 따릅니다.
- API 키를 코드, 이슈, PR, 스크린샷에 올리지 마세요.

## 저장소 구조

```text
.
├── project.yml                        # iOS 앱 + 키보드 확장 XcodeGen 정의
├── Config.xcconfig                    # iOS 빌드 설정 기본값(키 값은 비어 있음)
├── Secrets.xcconfig.example           # 로컬 개발용 Secrets.xcconfig 템플릿
├── KoAutocorrectKeyboard/             # iOS 컴패니언 앱(설정, 테스트, 설치 가이드)
├── KoAutocorrectKeyboardExtension/    # iOS 키보드 확장
├── Packages/
│   ├── HangulKeyboardCore/            # 공용 Swift 패키지: 한글 조합, 문장 추출, 교정, 번역, 설정
│   └── HAIlyMacCore/                  # Mac 앱 전용 Swift 패키지
├── HAIlyMac/                          # Mac 메뉴 막대 앱(XcodeGen 정의, 릴리스 스크립트)
├── android/                           # Android 키보드(IME) + 컴패니언 앱(Gradle)
├── backend/                           # Cloudflare Workers 프록시(구독용, 기본 비활성 · BYOK에는 불필요)
├── docs/                              # DESIGN.md, PLAN.md
└── scripts/
```

플랫폼별 문서: [android/README.md](android/README.md), [HAIlyMac/README.md](HAIlyMac/README.md), [backend/README.md](backend/README.md), [docs/DESIGN.md](docs/DESIGN.md)

`backend/`는 BYOK 사용에는 필요 없습니다. 서버를 직접 배포하려면 `npx wrangler kv namespace create QUOTA_KV`로 본인 KV 네임스페이스를 만들고, 받은 `id`로 `backend/wrangler.toml`의 `REPLACE_WITH_KV_NAMESPACE_ID`를 바꾸세요. 자세한 내용은 [backend/README.md](backend/README.md)를 참고하세요.

## iOS 키보드

### 요구 환경

- macOS + Xcode 16 이상(iOS 17 SDK 이상)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- 실기기 설치 시 Apple Developer 계정
- 배포 타깃 iOS 17.0, Swift 6.0
- 기기 내 Apple Intelligence 교정은 iOS 26 이상 지원 기기에서만 쓸 수 있습니다. Gemini/OpenAI/Claude 교정에는 API 키와 인터넷 연결이 필요합니다.

### 빌드

```bash
xcodegen generate
open KoAutocorrectKeyboard.xcodeproj
```

명령줄 빌드:

```bash
xcodegen generate
xcodebuild -project KoAutocorrectKeyboard.xcodeproj \
  -scheme KoAutocorrectKeyboard \
  -destination 'generic/platform=iOS' \
  build
```

코어 패키지 테스트(macOS):

```bash
swift test --package-path Packages/HangulKeyboardCore
```

### 서명과 App Group

번들 ID, App Group, 팀 설정은 모두 `project.yml`에 있습니다. 본인 계정으로 빌드하려면 아래 값을 바꾼 뒤 `xcodegen generate`를 다시 실행하세요.

- `options.bundleIdPrefix`와 두 타깃의 `PRODUCT_BUNDLE_IDENTIFIER`: 키보드 확장 번들 ID는 반드시 `앱 번들 ID + .keyboard` 형태를 유지해야 합니다.
- `settings.base.APP_GROUP_ID`: Apple Developer 계정에 같은 ID의 App Group을 만들어 두어야 합니다.
- `settings.base.DEVELOPMENT_TEAM`: 본인 팀 ID를 넣습니다. Xcode **Signing & Capabilities**에서 두 타깃 모두 팀을 골라도 됩니다.

두 entitlements 파일과 두 Info.plist의 `$(APP_GROUP_ID)`는 빌드 설정 값으로 치환됩니다. 앱과 키보드 확장은 이 App Group으로 설정과 API 키(키체인)를 공유하므로 두 타깃의 값이 같아야 합니다.

### 로컬 개발용 API 키(선택)

보통은 앱 설정에서 키를 입력하면 됩니다. 개발 중 기본 키를 빌드에 넣고 싶다면:

```bash
cp Secrets.xcconfig.example Secrets.xcconfig
```

`Secrets.xcconfig`는 `.gitignore`에 들어 있고, `Config.xcconfig`가 자동으로 불러옵니다. 이 값은 키보드 확장의 Info.plist에 그대로 들어갑니다. 따라서 **배포하거나 남에게 줄 빌드에는 절대 키를 넣지 마세요.** 기본 모델 이름도 `Config.xcconfig`에서 바꿀 수 있습니다.

### iPhone에 설치

1. iPhone을 연결하고 개발자 모드를 켭니다.
2. Xcode에서 `KoAutocorrectKeyboard` 스킴과 iPhone을 고르고 **Run**을 누릅니다. 키보드 확장은 앱에 포함되어 함께 설치됩니다.
3. 개인 팀으로 서명했다면 **설정 > 일반 > VPN 및 기기 관리**에서 개발자 앱을 신뢰해야 할 수 있습니다.

### 키보드 켜기

1. **설정 > 일반 > 키보드 > 키보드 > 새로운 키보드 추가**에서 KAILY를 선택합니다.
2. 추가한 KAILY 키보드에서 **전체 접근 허용**을 켭니다. AI 제공자와 통신하고 앱과 키보드가 설정·키를 공유하려면 필요합니다.
3. 입력칸에서 🌐 키를 길게 눌러 KAILY로 전환합니다.
4. KAILY 앱에서 AI 제공자를 고르고 API 키를 저장합니다. 앱의 테스트 탭에서 교정 결과를 미리 볼 수 있습니다.

### 문제 해결

- **키보드 목록에 안 보임**: 앱을 한 번 실행한 뒤 설정 앱을 완전히 종료했다가 다시 엽니다.
- **설정이나 키가 키보드에 반영되지 않음**: 두 타깃의 App Group ID와 entitlements가 같은지, 전체 접근이 켜져 있는지 확인합니다.
- **시뮬레이터에서 Apple Intelligence 교정 불가**: 실제 지원 기기가 필요합니다. 키 입력과 레이아웃은 시뮬레이터에서도 테스트할 수 있습니다.

## Android 키보드

### 요구 환경

- JDK 17 이상
- Android SDK(API 35, Build-Tools 35.0.0)
- Android 8.0(API 26) 이상 기기

### 빌드 · 테스트

```bash
cd android
./gradlew testDebugUnitTest assembleDebug
```

디버그 APK: `android/app/build/outputs/apk/debug/app-debug.apk`

SDK 경로는 `ANDROID_HOME` 환경 변수나 `android/local.properties`(커밋하지 않음)로 지정합니다.

### 기기에 설치

```bash
adb install -r android/app/build/outputs/apk/debug/app-debug.apk
```

### 키보드 켜기

1. KAILY 앱의 **설정 안내** 탭에서 **키보드 설정 열기**를 눌러 KAILY 키보드를 켭니다. 기기 설정에서 '키보드'를 검색해도 됩니다.
2. **키보드 선택** 버튼이나 입력 중 키보드 전환 버튼으로 KAILY를 고릅니다.
3. **AI 설정** 탭에서 제공자(Gemini / OpenAI / Claude)를 고르고 API 키를 저장한 뒤 **연결 테스트**로 확인합니다.

자세한 내용은 [android/README.md](android/README.md)를 참고하세요.

## Mac 메뉴 막대 앱

Dock 아이콘 없이 메뉴 막대에서 동작하는 앱입니다. 다른 앱의 입력칸에서 쓰는 문장을 교정하고, 단축키로 바로 교정하거나 되돌릴 수 있습니다. 기본 단축키는 교정 `⌃⌥Space`, 되돌리기 `⌃⌥Z`입니다.

### 요구 환경

- macOS 14.0 이상
- Xcode, [XcodeGen](https://github.com/yonaskolb/XcodeGen)

### 개발 빌드

```bash
cd HAIlyMac
xcodegen generate
open HAIlyMac.xcodeproj
```

Xcode에서 `HAIly` 스킴을 실행합니다. 개발 빌드는 인증서 없이 실행되도록 ad-hoc 서명을 씁니다.

Mac 코어 패키지 테스트(저장소 루트에서):

```bash
swift test --package-path Packages/HAIlyMacCore
```

### 릴리스 빌드

```bash
HAIlyMac/scripts/build_release.sh
```

로그인 키체인에 코드 서명 인증서가 미리 있어야 합니다. 기본 서명 ID는 `HAIly Local Signing`이고 `HAILY_SIGN_IDENTITY`로 바꿀 수 있습니다. 결과 zip은 `HAIlyMac/build/` 아래에 만들어집니다. 스크립트는 인증서를 만들지 않고 비밀 값도 읽지 않습니다. 자세한 옵션은 [HAIlyMac/README.md](HAIlyMac/README.md)를 참고하세요.

### 권한 허용

다른 앱의 입력칸을 읽고 고치려면 권한 두 가지가 필요합니다.

1. **시스템 설정 > 개인정보 보호 및 보안 > 손쉬운 사용**에서 KAILY(`HAIly.app`)를 켭니다.
2. **시스템 설정 > 개인정보 보호 및 보안 > 입력 모니터링**에서 KAILY(`HAIly.app`)를 켭니다.

권한이 없으면 메뉴 막대 팝오버에 안내 배너가 뜹니다. 배너에는 각 설정 화면을 여는 버튼과 **다시 확인** 버튼이 있습니다.

ad-hoc 서명 빌드는 다시 빌드할 때마다 서명이 바뀌어 권한이 풀릴 수 있습니다. 예전 권한 항목을 지우고 다시 허용하려면:

```bash
tccutil reset Accessibility com.ubion.haily.mac
tccutil reset ListenEvent com.ubion.haily.mac
```

같은 인증서로 서명한 빌드는 다시 빌드·설치해도 권한이 유지됩니다.

### API 키

메뉴 막대 팝오버에서 제공자를 고르고 API 키를 입력합니다. 키는 macOS 키체인에 저장되며, 팝오버에서 언제든 바꾸거나 지울 수 있습니다.

## 기여하기

- 이슈와 PR을 환영합니다. 큰 변경은 먼저 이슈로 의견을 나눠 주세요.
- API 키, 서명 인증서, 프로비저닝 프로파일, 키스토어, `.env`/`.dev.vars` 파일은 커밋하지 마세요. 대부분 `.gitignore`에 들어 있습니다.
- PR 전에 바꾼 플랫폼의 테스트를 실행해 주세요(`swift test ...`, `./gradlew testDebugUnitTest`).

## 개인정보처리방침 · 이용약관

- 개인정보처리방침: https://ko-autocorrect-proxy.scottnaddle.workers.dev/privacy
- 이용약관: https://ko-autocorrect-proxy.scottnaddle.workers.dev/terms

## 라이선스

[MIT License](LICENSE) © 2026 Inseak Yoo

---

## English

**KAILY: an AI keyboard with auto-correction and translation.** KAILY is an AI keyboard built for Korean first. When you finish a sentence, it fixes typos, spacing, and grammar in context. In translation mode, it translates the sentence you just typed.

- **Platforms**: iOS keyboard, Android keyboard, Mac menu bar app.
- **Free, bring your own API key**: choose Gemini, OpenAI, or Claude and enter your own key. KAILY is free; each provider bills API usage to your account at its own rates. Get keys at https://aistudio.google.com/apikey, https://platform.openai.com/api-keys, or https://console.anthropic.com/settings/keys.
- **Privacy**: keys stay on your device (Keychain on iOS/macOS, Android Keystore on Android). Text you ask KAILY to correct or translate is sent to the provider you chose.
- **Subscriptions disabled (iOS)**: the leftover managed-subscription code is behind the `HAILY_SUBSCRIPTIONS` compile flag, which is off by default. Default builds have no payments or subscriptions and need no server. (The Android app still shows the "간편구독" option.)

### Build

| Platform | Commands | Notes |
| --- | --- | --- |
| iOS | `xcodegen generate`, then open `KoAutocorrectKeyboard.xcodeproj` | Set your bundle IDs, `APP_GROUP_ID`, and team in `project.yml`. Add the keyboard in Settings > General > Keyboard > Keyboards and turn on **Allow Full Access**. |
| Android | `cd android && ./gradlew testDebugUnitTest assembleDebug` | Needs JDK 17+ and Android SDK 35. Install with `adb install -r android/app/build/outputs/apk/debug/app-debug.apk`, then enable KAILY from the companion app. |
| macOS | `cd HAIlyMac && xcodegen generate && open HAIlyMac.xcodeproj` | Needs macOS 14+. Grant Accessibility and Input Monitoring in System Settings > Privacy & Security. Default hotkeys: `⌃⌥Space` to correct, `⌃⌥Z` to undo. |

Core tests: `swift test --package-path Packages/HangulKeyboardCore` and `swift test --package-path Packages/HAIlyMacCore`.

Never commit API keys. `Secrets.xcconfig` (copied from `Secrets.xcconfig.example`) is for local development only, because its values are embedded in the iOS keyboard's Info.plist.

`backend/` is not needed for BYOK. To self-host it, create your own KV namespace with `npx wrangler kv namespace create QUOTA_KV` and put the returned `id` in place of `REPLACE_WITH_KV_NAMESPACE_ID` in `backend/wrangler.toml`. See [backend/README.md](backend/README.md).

[Privacy Policy](https://ko-autocorrect-proxy.scottnaddle.workers.dev/privacy) · [Terms](https://ko-autocorrect-proxy.scottnaddle.workers.dev/terms) · [MIT License](LICENSE)
