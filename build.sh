#!/bin/bash
# Builds "Čitač lične karte.app" (universal: Apple Silicon + Intel), signs it
# ad-hoc (no Apple Developer account needed) and zips it for a GitHub release.
# Usage: ./build.sh 2.0.0
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${1:?Usage: ./build.sh <version>}"
MODULE_VERSION="v0.6.0"
SHA_ARM="34def9b1c138148e9d27d948baa9aedb34eeaf2e19bc808a0305bd20459eaa09"
SHA_X64="8c71d4696fd275582a4b8ba4c4678019cf490ddb10eb83956575228b20551e2e"
APP="dist/Čitač lične karte.app"
ZIP="dist/Citac-licne-karte-$VERSION.zip"

swift build -c release --arch arm64 --arch x86_64
.build/apple/Products/Release/CitacLicneKarte --self-test

rm -rf dist && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/srb-id-pkcs11"
cp .build/apple/Products/Release/CitacLicneKarte "$APP/Contents/MacOS/"
sed "s/__VERSION__/$VERSION/g" packaging/Info.plist > "$APP/Contents/Info.plist"
cp packaging/setup-firefox.sh LICENSE-THIRD-PARTY.txt "$APP/Contents/Resources/"

# Module from upstream, pinned by SHA-256
for arch in arm x64; do
  f="$APP/Contents/Resources/srb-id-pkcs11/libsrb-id-pkcs11.$arch.dylib"
  curl -fsSL -o "$f" "https://github.com/ubavic/srb-id-pkcs11/releases/download/$MODULE_VERSION/libsrb-id-pkcs11.$arch.dylib"
  want=$([ $arch = arm ] && echo $SHA_ARM || echo $SHA_X64)
  [ "$(shasum -a 256 "$f" | awk '{print $1}')" = "$want" ] || { echo "SHA mismatch: $arch"; exit 1; }
done

# Icon
ICONSET="$(mktemp -d)/AppIcon.iconset"; mkdir -p "$ICONSET"
swift packaging/make-icon.swift "$ICONSET/icon_512x512@2x.png"
for s in 16 32 128 256 512; do
  sips -z $s $s "$ICONSET/icon_512x512@2x.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$ICONSET/icon_512x512@2x.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$(dirname "$ICONSET")"

# CryptoTokenKit driver (Safari, Chrome, Brave login), built as an app extension
APPEX="$APP/Contents/PlugIns/CitacToken.appex"
mkdir -p "$APPEX/Contents/MacOS"
for arch in arm64 x86_64; do
  swiftc -O -parse-as-library -module-name CitacToken -target $arch-apple-macos14 \
    -Xlinker -e -Xlinker _NSExtensionMain -framework CryptoTokenKit \
    Extension/Token.swift -o ".build/CitacToken-$arch"
done
lipo -create .build/CitacToken-arm64 .build/CitacToken-x86_64 -output "$APPEX/Contents/MacOS/CitacToken"
sed "s/__VERSION__/$VERSION/g" Extension/Info.plist > "$APPEX/Contents/Info.plist"

# Card watcher: opens the app when a card is inserted (LaunchAgent, see CardWatcherAgent)
HELPER="$APP/Contents/Helpers/citac-licne-karte-macos-card-watcher"
mkdir -p "$APP/Contents/Helpers"
for arch in arm64 x86_64; do
  swiftc -O -target $arch-apple-macos14 -framework CryptoTokenKit -framework AppKit \
    Helper/CardWatcher.swift -o ".build/card-watcher-$arch"
done
lipo -create .build/card-watcher-arm64 .build/card-watcher-x86_64 -output "$HELPER"
codesign --force --sign - --identifier rs.citac-licne-karte-macos.card-watcher \
  --entitlements packaging/entitlements.plist "$HELPER"

# Sign inside out: the extension keeps its own sandbox entitlements
codesign --force --sign - --entitlements Extension/entitlements.plist "$APPEX"
# Ad-hoc signatures change with every build, and keychain items remember the app by its
# designated requirement. An identifier-based requirement stays the same across versions,
# so updates do not trigger keychain password prompts (Safari identity preference).
codesign --force --sign - -r='designated => identifier "rs.codeisvibing.citac-licne-karte"' \
  --entitlements packaging/entitlements.plist "$APP"
codesign --verify --deep --strict "$APP"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "ZIP: $ZIP"
echo "SHA-256: $(shasum -a 256 "$ZIP" | awk '{print $1}')"
