#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
LOG="$ROOT/vm-verify-result.txt"
{
  echo "=== DATE ==="
  date
  echo "=== ENV ==="
  sw_vers
  xcodebuild -version || true
  xcodebuild -showsdks || true
  swift --version || true
  which xcodegen || true
  echo "=== SWIFT TEST (HangulKeyboardCore) ==="
  cd "$ROOT/Packages/HangulKeyboardCore"
  swift test
  echo "=== XCODEGEN & XCODEBUILD (iOS Simulator) ==="
  cd "$ROOT"
  if command -v xcodegen >/dev/null 2>&1; then
    xcodegen generate
    xcodebuild -project KoAutocorrectKeyboard.xcodeproj -scheme KoAutocorrectKeyboard -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
  else
    echo "xcodegen not installed; install with: brew install xcodegen"
  fi
  echo "=== DONE ==="
} 2>&1 | tee "$LOG"
