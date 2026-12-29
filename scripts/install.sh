#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
swift build -c release
binary="$(swift build -c release --show-bin-path)/quick-translator"
applications=/Applications
if [[ ! -w "$applications" ]]; then
    applications="$HOME/Applications"
    mkdir -p "$applications"
fi
app="$applications/Quick Translator.app"
identifier=io.github.nagy135.quick-translator
if [[ -e "$app" ]] && [[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" != "$identifier" ]]; then
    echo "Refusing to overwrite an unrelated app at $app" >&2
    exit 1
fi

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
contents="$stage/Quick Translator.app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
install -m 755 "$binary" "$contents/MacOS/quick-translator"
plist="$contents/Info.plist"
plutil -create xml1 "$plist"
plutil -insert CFBundleIdentifier -string "$identifier" "$plist"
plutil -insert CFBundleName -string "Quick Translator" "$plist"
plutil -insert CFBundleExecutable -string quick-translator "$plist"
plutil -insert CFBundlePackageType -string APPL "$plist"
plutil -insert CFBundleShortVersionString -string 0.2.0 "$plist"
plutil -insert CFBundleVersion -string 2 "$plist"
plutil -insert LSMinimumSystemVersion -string 14.0 "$plist"
plutil -insert LSUIElement -bool true "$plist"
plutil -insert CFBundleIconFile -string quick-translator.icns "$plist"
swift scripts/icon.swift "$stage/quick-translator.iconset"
iconutil -c icns "$stage/quick-translator.iconset" -o "$contents/Resources/quick-translator.icns"
codesign --force --sign - "$stage/Quick Translator.app"
if [[ -d "$app" ]]; then
    swift -e 'import AppKit
      for app in NSRunningApplication.runningApplications(withBundleIdentifier: "io.github.nagy135.quick-translator") {
        app.terminate()
      }'
fi
ditto "$stage/Quick Translator.app" "$app"
codesign --verify --strict "$app"
echo "Installed $app"
