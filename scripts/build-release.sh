#!/usr/bin/env bash
# Builds the Play Store bundle (and an APK to try on a phone) with the production settings.
#   1. android/key.properties + the upload keystore  (STORE_CHECKLIST.md → "Signing")
#   2. release.env                                    (copy release.env.example)
#   3. bash scripts/build-release.sh  [--apk]
# Bump `version:` in pubspec.yaml before every upload (the +N build number must grow).
set -euo pipefail
cd "$(dirname "$0")/.."

[ -f release.env ] || { echo "Missing release.env — copy release.env.example and fill it in."; exit 1; }
if [ ! -f android/key.properties ]; then
  echo "Missing android/key.properties — the build would be signed with the DEBUG key, which Play rejects."
  echo "See STORE_CHECKLIST.md → Signing. (Set ALLOW_DEBUG_SIGNING=1 to build anyway for a local test.)"
  [ "${ALLOW_DEBUG_SIGNING:-}" = "1" ] || exit 1
fi

defines=()
while IFS='=' read -r key value; do
  [[ -z "$key" || "$key" == \#* ]] && continue
  value="${value%$'\r'}"
  [ -n "$value" ] && defines+=("--dart-define=$key=$value")
done < release.env

grep -q '^API_URL=https://' release.env || { echo "API_URL in release.env must be an https:// address"; exit 1; }
# without these the app would ship the placeholder address: support mail and the privacy links would go nowhere
for key in LEGAL_BASE_URL SUPPORT_EMAIL PLAY_STORE_URL; do
  grep -q "^$key=..*" release.env || { echo "$key is missing in release.env"; exit 1; }
done
if grep -qE '^(API_URL|LEGAL_BASE_URL|SUPPORT_EMAIL)=.*(example\.com|yourdomain)' release.env; then
  echo "release.env still has a placeholder address (example.com / yourdomain)"; exit 1
fi
# SENTRY_DSN (optional) travels with the other dart-defines above; without it crash reporting stays off.
grep -q '^SENTRY_DSN=..*' release.env || echo "Note: SENTRY_DSN is empty in release.env — crash reporting is off in this build."

echo "==> Checks"
flutter analyze
flutter test

echo "==> Bundle"
flutter build appbundle --release --obfuscate --split-debug-info=build/symbols "${defines[@]}"
if [ "${1:-}" = "--apk" ]; then
  flutter build apk --release --obfuscate --split-debug-info=build/symbols "${defines[@]}"
fi

version=$(grep '^version:' pubspec.yaml | awk '{print $2}')
echo
echo "Built version $version:"
echo "  build/app/outputs/bundle/release/app-release.aab   ← upload this to Play Console"
[ "${1:-}" = "--apk" ] && echo "  build/app/outputs/flutter-apk/app-release.apk      ← install on a phone to try"
echo "  build/symbols/                                      ← keep: needed to read crash stack traces"
echo "                                                         (with Sentry: upload them, e.g. sentry-cli debug-files upload build/symbols)"
