#!/bin/sh
# Keep the signing key stable across installs and outside the checkout.
set -eu
cd "$(dirname "$0")"
umask 077
keys="$HOME/.android/quick-translator"
tools="${ANDROID_HOME:?Set ANDROID_HOME}/build-tools/36.0.0"
mkdir -p "$keys"
if [ ! -e "$keys/release.p12" ] && [ ! -e "$keys/password" ]; then
  openssl rand -hex 32 > "$keys/password"
  keytool -genkeypair -alias quick-translator -keystore "$keys/release.p12" \
    -storetype PKCS12 -keyalg RSA -keysize 3072 -validity 10000 \
    -storepass:file "$keys/password" -dname "CN=Quick Translator"
fi
./gradlew test lintDebug assembleRelease
dir=app/build/outputs/apk/release
apk="$dir/QuickTranslator.apk"
"$tools/apksigner" sign --ks "$keys/release.p12" --ks-pass "file:$keys/password" \
  --out "$apk" "$dir/app-release-unsigned.apk"
"$tools/apksigner" verify --verbose "$apk"
printf '%s\n' "$PWD/$apk"
