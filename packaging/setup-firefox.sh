#!/bin/bash
# Runs as root (from install.sh or from the app's "Podesi automatski" button).
# Installs Firefox if missing, copies the bundled srb-id-pkcs11 module and
# registers it in Firefox through a system-wide enterprise policy.
set -euo pipefail

[ "$(id -u)" = "0" ] || { echo "Pokrenite kao administrator (sudo)." >&2; exit 1; }

HERE="$(cd "$(dirname "$0")" && pwd)"
MODULE_NAME="Licna karta"
INSTALL_DIR="/Library/Application Support/srb-id-pkcs11"
MODULE_PATH="$INSTALL_DIR/libsrb-id-pkcs11.dylib"
POLICY_DOMAIN="/Library/Preferences/org.mozilla.firefox"
FIREFOX_APP="/Applications/Firefox.app"
FIREFOX_DMG_URL="https://download.mozilla.org/?product=firefox-latest-ssl&os=osx&lang=en-US"

case "$(uname -m)" in
  arm64)  SRC="$HERE/srb-id-pkcs11/libsrb-id-pkcs11.arm.dylib" ;;
  x86_64) SRC="$HERE/srb-id-pkcs11/libsrb-id-pkcs11.x64.dylib" ;;
  *)      echo "Nepoznat procesor: $(uname -m)" >&2; exit 1 ;;
esac
[ -f "$SRC" ] || { echo "Modul nije pronadjen u aplikaciji." >&2; exit 1; }

TMP="$(mktemp -d)"
trap 'hdiutil detach "$TMP/mnt" -quiet 2>/dev/null || true; rm -rf "$TMP"' EXIT

# 1. Firefox
if [ ! -d "$FIREFOX_APP" ]; then
  echo "Preuzimam Firefox sa mozilla.org..."
  curl -fL --progress-bar -o "$TMP/firefox.dmg" "$FIREFOX_DMG_URL"
  mkdir "$TMP/mnt"
  hdiutil attach "$TMP/firefox.dmg" -nobrowse -readonly -mountpoint "$TMP/mnt" -quiet
  codesign --verify --deep --strict "$TMP/mnt/Firefox.app" \
    || { echo "Potpis preuzetog Firefox-a nije ispravan." >&2; exit 1; }
  ditto "$TMP/mnt/Firefox.app" "$FIREFOX_APP"
  hdiutil detach "$TMP/mnt" -quiet
fi

# 2. PKCS#11 module
mkdir -p "$INSTALL_DIR"
install -m 755 -o root -g wheel "$SRC" "$MODULE_PATH"

# 3. Firefox enterprise policy, merged with existing policies
PLIST="$TMP/policy.plist"
if ! defaults export "$POLICY_DOMAIN" "$PLIST" 2>/dev/null; then
  printf '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict/></plist>\n' > "$PLIST"
fi
plutil -replace EnterprisePoliciesEnabled -bool YES "$PLIST"
plutil -replace SecurityDevices -json "{\"Add\":{\"$MODULE_NAME\":\"$MODULE_PATH\"}}" "$PLIST"
defaults import "$POLICY_DOMAIN" "$PLIST"
echo "Firefox je podesen."
