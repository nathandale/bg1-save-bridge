#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"
mkdir -p .build/module-cache dist
staging="$(mktemp -d .build/app.XXXXXX)"
trap 'rm -rf -- "$staging"' EXIT

app="$staging/BG1 Save Bridge.app"
binary="$app/Contents/MacOS/BG1SaveBridge"
mkdir -p "$app/Contents/MacOS"
cp Support/Info.plist "$app/Contents/Info.plist"

sdk="$(xcrun --sdk macosx --show-sdk-path)"
for arch in x86_64 arm64; do
    xcrun --sdk macosx swiftc \
        -target "$arch-apple-macosx12.0" -sdk "$sdk" \
        -module-cache-path "$PWD/.build/module-cache" \
        -I Support/CZlib -O Sources/App/*.swift Sources/Conversion/*.swift -o "$staging/$arch"
done

xcrun lipo -create "$staging/x86_64" "$staging/arm64" -output "$binary"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
ditto "$app" "dist/BG1 Save Bridge.app"
printf '%s\n' "$PWD/dist/BG1 Save Bridge.app"
