# KoAutocorrectKeyboard (Android)

한국어 문맥 기반 자동 교정 키보드(IME)의 Android 버전입니다. iOS 버전과 동일한 두벌식 한글 조합, 문단 단위 문장 추출, Gemini / OpenAI 문맥 교정 프롬프트 및 키보드 UX를 제공합니다.

## 주요 기능

- **두벌식 한글 조합기 (`HangulComposer`)**: 초성 19, 중성 21(복합모음 포함), 종성 27(겹받침 포함), 쌍자음/쌍모음(Shift 및 길게 누르기), 단계별 백스페이스 분해
- **문단 단위 문맥 교정 (`SentenceExtractor`, `CorrectionCoordinator`)**: 직전 줄바꿈 이후 현재 문단 전체를 교정 대상으로 추출 (자동 교정 최대 300자, 수동 교정 최대 500자, 문장 경계 스냅), 디바운스, 1탭 되돌리기
- **AI 제공자**:
  - **Gemini**: `gemini-3.5-flash-lite` (`thinkingLevel: "minimal"`, `temperature: 0`)
  - **OpenAI**: `gpt-6-luna` (`reasoning_effort: "none"`, `temperature: 0`), `gpt-6.1-terra`, `gpt-4o-mini` (구 `gpt-4.1-nano` 자동 마이그레이션)
- **키보드 UX**: 한/영/123·기호 레이아웃, 스페이스바 두 번 누르기(`. `) 자동 교정, 스페이스바 길게 눌러 커서 트랙패드 이동, 백스페이스 길게 눌러 연속·단어 가속 삭제, 영문 자동 대문자 및 Shift 두 번 탭 Caps Lock, 키 프리뷰 팝업 및 햅틱 피드백, 키보드 내 빠른 설정 패널
- **컴패니언 앱 (`MainActivity`)**: 설정 안내(키보드 설정/전환 바로가기), AI 설정 및 라이브 연결 테스트, 테스트 플레이그라운드

## 빌드 및 테스트

필수 환경: JDK 17+, Android SDK (API 35, Build-Tools 35.0.0)

```bash
cd android
./gradlew testDebugUnitTest assembleDebug
```

빌드된 디버그 APK 위치:
- `android/app/build/outputs/apk/debug/app-debug.apk`

## 기기 설치 (ADB)

```bash
adb install -r android/app/build/outputs/apk/debug/app-debug.apk
```

설치 후 **한글 교정 키보드** 앱을 열어 **설정 안내** 탭에서 키보드를 활성화하고, **AI 설정** 탭에서 Gemini 또는 OpenAI API 키를 저장한 뒤 **연결 테스트**로 동작을 확인하세요.
