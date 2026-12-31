#!/bin/bash
set -euo pipefail

IDENTITY="${HAILY_SIGN_IDENTITY:-HAIly Local Signing}"
BUNDLE_ID="com.ubion.haily.mac"
EXPECTED_SHORT_VERSION="0.3"
EXPECTED_BUILD_VERSION="3"
XCODEGEN_FALLBACK="/Volumes/PMS_Repository/macstudio-offload/ko-autocorrect-keyboard/tools/xcodegen/bin/xcodegen"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
MAC_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD_DIR="$MAC_DIR/build"
DERIVED_DATA="$BUILD_DIR/DerivedData"
PRODUCTS_DIR="$DERIVED_DATA/Build/Products"
APP="$PRODUCTS_DIR/Release/HAIly.app"
EXECUTABLE="$APP/Contents/MacOS/HAIly"
ZIP_PATH="$BUILD_DIR/HAIly-${EXPECTED_SHORT_VERSION}-${EXPECTED_BUILD_VERSION}.zip"
BUILD_STAMP="$BUILD_DIR/.build-started"

fail() {
    echo "error: $*" >&2
    exit 1
}

mkdir -p "$BUILD_DIR"
rm -f "$ZIP_PATH"

if [ -n "${XCODEGEN:-}" ]; then
    XCODEGEN_BIN="$XCODEGEN"
elif [ -x "$XCODEGEN_FALLBACK" ]; then
    XCODEGEN_BIN="$XCODEGEN_FALLBACK"
elif command -v xcodegen >/dev/null 2>&1; then
    XCODEGEN_BIN="$(command -v xcodegen)"
else
    fail "xcodegen not found. Set XCODEGEN or install xcodegen."
fi
if [ ! -x "$XCODEGEN_BIN" ]; then
    fail "xcodegen is not executable: $XCODEGEN_BIN"
fi

IDENTITIES_RAW="$(security find-identity -p codesigning 2>&1 || true)"
MATCHES="$(printf '%s\n' "$IDENTITIES_RAW" | awk -v quoted="\"$IDENTITY\"" '
    index($0, quoted) > 0 {
        for (i = 1; i <= NF; i++) {
            if ($i ~ /^[0-9A-Fa-f]+$/ && length($i) == 40) {
                print $i
                break
            }
        }
    }
' | sort -u)"
MATCH_COUNT="$(printf '%s\n' "$MATCHES" | grep -c . || true)"
if [ "$MATCH_COUNT" -eq 0 ]; then
    printf '%s\n' "$IDENTITIES_RAW" >&2
    fail "no code-signing identity named \"$IDENTITY\". Refusing to fall back to ad-hoc."
fi
if [ "$MATCH_COUNT" -gt 1 ]; then
    printf '%s\n' "$MATCHES" >&2
    fail "multiple code-signing identities match \"$IDENTITY\". Refusing to guess."
fi
SHA1="$MATCHES"
SHA1_UPPER="$(printf '%s' "$SHA1" | tr '[:lower:]' '[:upper:]')"

rm -rf "$PRODUCTS_DIR"
mkdir -p "$BUILD_DIR"
touch "$BUILD_STAMP"

(
    cd "$MAC_DIR"
    "$XCODEGEN_BIN" generate
)

xcodebuild \
    -project "$MAC_DIR/HAIlyMac.xcodeproj" \
    -scheme HAIly \
    -configuration Release \
    -derivedDataPath "$DERIVED_DATA" \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    build

if [ ! -d "$APP" ]; then
    fail "built app not found at $APP"
fi
if [ ! -x "$EXECUTABLE" ]; then
    fail "built executable not found at $EXECUTABLE"
fi
if [ ! "$EXECUTABLE" -nt "$BUILD_STAMP" ]; then
    fail "built executable is not newer than the build start; refusing to package a stale app"
fi
rm -f "$BUILD_STAMP"

REQUIREMENT="designated => identifier \"$BUNDLE_ID\" and certificate leaf = H\"$SHA1_UPPER\""

print_signing_hint() {
    echo "hint: if the login keychain is locked (for example over SSH), run:" >&2
    echo "      security unlock-keychain ~/Library/Keychains/login.keychain-db" >&2
}

sign_code() {
    local target="$1"
    shift
    local output
    if ! output="$(codesign --force --timestamp=none --sign "$SHA1" "$@" "$target" 2>&1)"; then
        printf '%s\n' "$output" >&2
        case "$output" in
            *errSecInternalComponent*|*"User interaction is not allowed"*)
                print_signing_hint
                ;;
        esac
        fail "codesign failed for $target"
    fi
}

NESTED_CODE="$(find "$APP/Contents" -mindepth 1 \
    \( -type d \( -name '*.framework' -o -name '*.app' -o -name '*.appex' -o -name '*.xpc' -o -name '*.bundle' \) \
       -o -type f -name '*.dylib' \) \
    -print | awk '{ print length($0) "\t" $0 }' | sort -rn | cut -f2- || true)"
if [ -n "$NESTED_CODE" ]; then
    while IFS= read -r nested; do
        [ -n "$nested" ] || continue
        sign_code "$nested"
    done <<< "$NESTED_CODE"
fi

sign_code "$APP" -i "$BUNDLE_ID" -r="$REQUIREMENT"

codesign --verify --strict "$APP" || fail "codesign --verify --strict failed for $APP"

SIGNATURE_REQUIREMENT="$(codesign -d -r- "$APP" 2>&1 || true)"
NORMALIZED_REQUIREMENT="$(printf '%s' "$SIGNATURE_REQUIREMENT" | tr '[:lower:]' '[:upper:]')"
case "$NORMALIZED_REQUIREMENT" in
    *"IDENTIFIER \"COM.UBION.HAILY.MAC\""*) ;;
    *) fail "designated requirement is missing the bundle identifier: $SIGNATURE_REQUIREMENT" ;;
esac
case "$NORMALIZED_REQUIREMENT" in
    *"CERTIFICATE LEAF = H\"$SHA1_UPPER\""*) ;;
    *) fail "designated requirement is missing the certificate leaf hash: $SIGNATURE_REQUIREMENT" ;;
esac

SIGNATURE_INFO="$(codesign -dvvv "$APP" 2>&1 || true)"
if ! printf '%s\n' "$SIGNATURE_INFO" | grep -F "Authority=$IDENTITY" >/dev/null; then
    fail "signature does not show Authority=$IDENTITY"
fi
if printf '%s\n' "$SIGNATURE_INFO" | grep -F "Signature=adhoc" >/dev/null; then
    fail "signature is ad-hoc"
fi

PLIST="$APP/Contents/Info.plist"
SHORT_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
BUILD_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")"
if [ "$SHORT_VERSION" != "$EXPECTED_SHORT_VERSION" ]; then
    fail "CFBundleShortVersionString is $SHORT_VERSION, expected $EXPECTED_SHORT_VERSION"
fi
if [ "$BUILD_VERSION" != "$EXPECTED_BUILD_VERSION" ]; then
    fail "CFBundleVersion is $BUILD_VERSION, expected $EXPECTED_BUILD_VERSION"
fi

BUILT_SHA256="$(shasum -a 256 "$EXECUTABLE" | awk '{print $1}')"
CDHASH="$(codesign -dvvv "$APP" 2>&1 | awk -F= '/^CDHash=/{print $2}' | sort || true)"
if [ -z "$CDHASH" ]; then
    fail "could not read CDHash from the built app"
fi

rm -f "$ZIP_PATH"
ditto -c -k --keepParent "$APP" "$ZIP_PATH"

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/haily-zip-check.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT

ditto -x -k "$ZIP_PATH" "$TMP_DIR"
UNZIPPED_APP="$TMP_DIR/$(basename "$APP")"
UNZIPPED_EXECUTABLE="$UNZIPPED_APP/Contents/MacOS/HAIly"

if [ ! -d "$UNZIPPED_APP" ]; then
    fail "unzipped app not found at $UNZIPPED_APP"
fi
codesign --verify --strict "$UNZIPPED_APP" || fail "unzipped app failed codesign verification"

UNZIPPED_SHA256="$(shasum -a 256 "$UNZIPPED_EXECUTABLE" | awk '{print $1}')"
if [ "$UNZIPPED_SHA256" != "$BUILT_SHA256" ]; then
    fail "unzipped executable SHA-256 does not match the built executable"
fi
UNZIPPED_CDHASH="$(codesign -dvvv "$UNZIPPED_APP" 2>&1 | awk -F= '/^CDHash=/{print $2}' | sort || true)"
if [ "$UNZIPPED_CDHASH" != "$CDHASH" ]; then
    fail "unzipped app CDHash does not match the built app"
fi

UNZIPPED_PLIST="$UNZIPPED_APP/Contents/Info.plist"
UNZIPPED_SHORT_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$UNZIPPED_PLIST")"
UNZIPPED_BUILD_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$UNZIPPED_PLIST")"
if [ "$UNZIPPED_SHORT_VERSION" != "$SHORT_VERSION" ] \
    || [ "$UNZIPPED_BUILD_VERSION" != "$BUILD_VERSION" ]; then
    fail "unzipped app version does not match the built app"
fi

UNZIPPED_REQUIREMENT="$(codesign -d -r- "$UNZIPPED_APP" 2>&1 || true)"
NORMALIZED_UNZIPPED="$(printf '%s' "$UNZIPPED_REQUIREMENT" | tr '[:lower:]' '[:upper:]')"
case "$NORMALIZED_UNZIPPED" in
    *"IDENTIFIER \"COM.UBION.HAILY.MAC\""*) ;;
    *) fail "unzipped designated requirement is missing the bundle identifier" ;;
esac
case "$NORMALIZED_UNZIPPED" in
    *"CERTIFICATE LEAF = H\"$SHA1_UPPER\""*) ;;
    *) fail "unzipped designated requirement is missing the certificate leaf hash" ;;
esac

echo ""
echo "Built:       $ZIP_PATH"
echo "Version:     v$SHORT_VERSION ($BUILD_VERSION)"
echo "CDHash:      $CDHASH"
echo "Requirement: $SIGNATURE_REQUIREMENT"
echo "SHA-1:       $SHA1"
