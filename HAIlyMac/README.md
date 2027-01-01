# KAILY macOS

## Development build

`HAIlyMac/project.yml` keeps ad-hoc signing so Xcode debug runs work without a certificate.

```sh
cd HAIlyMac
xcodegen generate
open HAIlyMac.xcodeproj
```

Core package tests:

```sh
swift test --package-path Packages/HAIlyMacCore
```

## Release build

The release script builds unsigned into `HAIlyMac/build/DerivedData`, signs the app with a local code-signing identity, verifies the signature, and writes a checked zip to `HAIlyMac/build/HAIly-0.3-3.zip`.

```sh
HAIlyMac/scripts/build_release.sh
```

The signing identity defaults to `HAIly Local Signing`. Override it with `HAILY_SIGN_IDENTITY`, and optionally point at a specific XcodeGen binary with `XCODEGEN`:

```sh
HAILY_SIGN_IDENTITY="HAIly Local Signing" XCODEGEN=/path/to/xcodegen HAIlyMac/scripts/build_release.sh
```

The script fails if the identity is missing or ambiguous. It never falls back to ad-hoc signing. If the login keychain is locked (for example over SSH), unlock it first:

```sh
security unlock-keychain ~/Library/Keychains/login.keychain-db
```

The signing certificate must already exist in the login keychain; the script does not create certificates or read/store secrets.

## One-time permission re-grant for v0.3

Builds before v0.3 were ad-hoc signed, so macOS tied their 손쉬운 사용 and 입력 모니터링 permissions to a changing CDHash. After installing the v0.3 build signed by `HAIly Local Signing`, reset any old entries once:

```sh
tccutil reset Accessibility com.ubion.haily.mac
tccutil reset ListenEvent com.ubion.haily.mac
```

Then open KAILY (`HAIly.app`) and grant 손쉬운 사용 and 입력 모니터링 again. Later builds signed with the same certificate keep those permissions across rebuilds and reinstalls.

The menu footer shows the bundle version from `Info.plist`; v0.3 shows `v0.3 (3)`.
