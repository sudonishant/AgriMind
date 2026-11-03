#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
command -v flutter >/dev/null || { echo 'Flutter SDK must be on PATH.' >&2; exit 1; }
if [[ ! -f android/key.properties ]]; then
  echo 'Missing android/key.properties. Restore your private signing backup; never use debug signing for release.' >&2
  exit 1
fi
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter build apk --release
printf '\nRelease APK: %s/build/app/outputs/flutter-apk/app-release.apk\n' "$PWD"
sha256sum build/app/outputs/flutter-apk/app-release.apk
