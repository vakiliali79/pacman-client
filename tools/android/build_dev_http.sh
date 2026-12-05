#!/usr/bin/env bash
# Builds the development-only Android APK that may use plain HTTP to the
# development server (Phase 5): preset "Android Dev HTTP", package
# dev.codename.pacmanarena.proto.devhttp, feature tag dev_http, default server
# http://193.5.44.49. Cleartext is allowed only to that IP (network security
# config); the production preset "Android" stays HTTPS-only and does not use
# the Gradle template.
#
#   tools/android/build_dev_http.sh [output.apk]
#
# Needs: Godot 4.7.2 (GODOT=...), its export templates, the Android SDK and
# Java 17+, network access to the Gradle and Maven repositories.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
GODOT="${GODOT:-/opt/godot/Godot_v4.7.2-stable_linux.x86_64}"
OUT="${1:-build/android/pacman-arena-0.5.0-dev-http.apk}"
PRESET="Android Dev HTTP"
MANIFEST=android/build/src/main/AndroidManifest.xml
mkdir -p "$(dirname "$OUT")"

if [ ! -f "$MANIFEST" ]; then
	# First run: install the Gradle build template (android/, not committed).
	"$GODOT" --headless --install-android-build-template --export-debug "$PRESET" "$OUT" </dev/null
fi

mkdir -p android/build/res/xml
cp tools/android/dev_http/network_security_config.xml android/build/res/xml/network_security_config.xml
if ! grep -q 'networkSecurityConfig' "$MANIFEST"; then
	sed -i 's|<application|<application\n        android:networkSecurityConfig="@xml/network_security_config"|' "$MANIFEST"
fi
grep -q 'android:networkSecurityConfig="@xml/network_security_config"' "$MANIFEST"

"$GODOT" --headless --export-debug "$PRESET" "$OUT" </dev/null
echo "built $OUT"
sha256sum "$OUT"
