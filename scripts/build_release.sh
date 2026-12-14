#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if [[ ! -f android/key.properties ]]; then
    echo "ERROR: android/key.properties is required for a release build." >&2
    echo "Copy android/key.properties.example, fill it from the protected upload-key record, and retry." >&2
    exit 1
fi

for required_key in storeFile storePassword keyAlias keyPassword; do
    if ! grep -Eq "^${required_key}=[^[:space:]]+" android/key.properties; then
        echo "ERROR: android/key.properties is missing a non-empty ${required_key}." >&2
        exit 1
    fi
done

read_property() {
    sed -n "s/^$1=//p" android/key.properties | head -n 1
}

store_file="$(read_property storeFile)"
store_password="$(read_property storePassword)"
key_alias="$(read_property keyAlias)"
if [[ "$store_file" != /* ]]; then
    store_file="android/$store_file"
fi
if [[ ! -f "$store_file" ]]; then
    echo "ERROR: configured upload keystore does not exist: $store_file" >&2
    exit 1
fi

flutter analyze --no-pub
flutter test --no-pub
flutter build apk --release --no-pub

artifact="build/app/outputs/flutter-apk/app-release.apk"
if [[ ! -s "$artifact" ]]; then
    echo "ERROR: release APK was not produced: $artifact" >&2
    exit 1
fi

merged_manifest="$(
    find build/app/intermediates -type f -name AndroidManifest.xml -print 2>/dev/null |
        grep -Ei 'release' |
        head -n 1 || true
)"
if [[ -z "$merged_manifest" ]]; then
    echo "ERROR: no release AndroidManifest.xml was found under build/app/intermediates." >&2
    exit 1
fi
echo "Release manifest: $merged_manifest"
if ! grep -q 'android.permission.CAMERA' "$merged_manifest"; then
    echo "ERROR: release APK manifest does not declare camera permission: $merged_manifest" >&2
    exit 1
fi
if grep -q 'android:usesCleartextTraffic="true"' "$merged_manifest"; then
    echo "ERROR: release APK enables app-wide cleartext traffic." >&2
    exit 1
fi
echo "Release manifest security checks: PASS"

apksigner=""
if command -v apksigner >/dev/null 2>&1; then
    apksigner="$(command -v apksigner)"
elif [[ -n "${ANDROID_HOME:-}" ]]; then
    apksigner="$(find "$ANDROID_HOME/build-tools" -name apksigner -type f -perm -111 2>/dev/null | sort -V | tail -n 1)"
fi
if [[ -z "$apksigner" || ! -x "$apksigner" ]]; then
    echo "ERROR: Android apksigner is required to verify the release APK." >&2
    exit 1
fi
verify_status=0
verify_output="$("$apksigner" verify --verbose "$artifact" 2>&1)" || verify_status=$?
printf '%s\n' "$verify_output"
if ! grep -q '^Verifies$' <<< "$verify_output" ||
   ! grep -Eq 'Verified using v(2|3|3\.1|3\.2) scheme.*: true' <<< "$verify_output"; then
    echo "ERROR: APK does not have a valid modern Android signature (v2 or newer)." >&2
    exit "${verify_status:-1}"
fi

expected_certificate="$(keytool -list -v -keystore "$store_file" -storepass "$store_password" -alias "$key_alias" 2>/dev/null | awk -F': ' '/^[[:space:]]*SHA256:/{print $2; exit}')"
actual_certificate="$("$apksigner" verify --print-certs "$artifact" 2>/dev/null | awk -F': ' '/SHA-256 digest:/{print $2; exit}')"
normalize_certificate() { printf '%s' "$1" | tr -d ':[:space:]' | tr '[:lower:]' '[:upper:]'; }
if [[ -z "$expected_certificate" || -z "$actual_certificate" ]] ||
   [[ "$(normalize_certificate "$expected_certificate")" != "$(normalize_certificate "$actual_certificate")" ]]; then
    echo "ERROR: APK certificate does not match the configured upload keystore." >&2
    exit 1
fi
echo "Release certificate identity: PASS"

echo "Release artifact: $ROOT_DIR/$artifact"
if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$artifact"
else
    shasum -a 256 "$artifact"
fi
