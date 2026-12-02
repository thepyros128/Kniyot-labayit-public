#!/usr/bin/env bash
# Android build of "קניות לבית"; readable log in ci-out/
# Run from the repository root.
set -u
mkdir -p ci-out
LOG=ci-out/android.log
SUM=ci-out/summary.txt
: > "$LOG"; : > "$SUM"
FAILED=0
step() {
  local name="$1"; shift
  if [ "$FAILED" = 1 ]; then echo "SKIP $name" >> "$SUM"; return; fi
  echo "################ $name" >> "$LOG"
  if "$@" >> "$LOG" 2>&1; then echo "OK   $name" >> "$SUM"; else echo "FAIL $name" >> "$SUM"; FAILED=1; fi
}
flutter --version >> "$LOG" 2>&1
step "flutter create" flutter create --platforms=android --org com.example --project-name courses_mobile .
rm -f test/widget_test.dart
step "pub get" flutter pub get
step "patch android" python3 tool/patch_android.py
step "icons" dart run flutter_launcher_icons
step "analyze" flutter analyze --no-fatal-infos --no-fatal-warnings
step "tests" flutter test
DEFINES=()
if [ -n "${GEMINI_API_KEY:-}" ]; then DEFINES+=(--dart-define=GEMINI_API_KEY="$GEMINI_API_KEY"); fi
step "build apk" flutter build apk --release --build-number="$((100 + ${GITHUB_RUN_NUMBER:-1}))" "${DEFINES[@]}"
if [ "$FAILED" = 0 ]; then
  cp build/app/outputs/flutter-apk/app-release.apk /tmp/Kniyot-LaBayit.apk
  grep '^version:' pubspec.yaml | sed 's/version: *//; s/+.*//' > /tmp/courses-version.txt
fi
echo "$FAILED" > ci-out/failed
cat "$SUM"
