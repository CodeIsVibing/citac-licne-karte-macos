#!/bin/bash
# Installs "Čitač lične karte" for macOS from GitHub:
# the app (reads and prints Serbian ID and medical cards) and the Firefox
# setup for eUprava/eFaktura login with the ID card.
# Usage: curl -fsSL https://raw.githubusercontent.com/CodeIsVibing/citac-licne-karte-macos/main/install.sh | bash
set -euo pipefail

APP_VERSION="2.3.0"
APP_SHA="2bb074be6728f3d8c8563104a71c0559bab3ac3cf5275ee171e3f28d2b6d7152"
REPO="CodeIsVibing/citac-licne-karte-macos"
ZIP_URL="https://github.com/$REPO/releases/download/v$APP_VERSION/Citac-licne-karte-$APP_VERSION.zip"
APP_NAME="Čitač lične karte.app"
APP_PATH="/Applications/$APP_NAME"

say()  { printf '\n\033[1m%s\033[0m\n' "$*"; }
fail() { printf '\n\033[31mGreska: %s\033[0m\n' "$*" >&2; exit 1; }

[ "$(uname -s)" = "Darwin" ] || fail "Ova skripta radi samo na macOS-u."
MACOS_MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
[ "$MACOS_MAJOR" -ge 14 ] || fail "Potreban je macOS 14 (Sonoma) ili noviji."

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

say "Citac licne karte $APP_VERSION"
echo "Skripta trazi lozinku ovog Mac-a jednom, za upis u folder Applications i podesavanje Firefox-a."
sudo -v || fail "Potrebna je lozinka administratora."

say "1/3 Preuzimam aplikaciju sa GitHub-a..."
curl -fL --progress-bar -o "$TMP/app.zip" "$ZIP_URL"
GOT="$(shasum -a 256 "$TMP/app.zip" | awk '{print $1}')"
[ "$GOT" = "$APP_SHA" ] || fail "SHA-256 otisak preuzete aplikacije se ne poklapa. Nista nije instalirano."
ditto -x -k "$TMP/app.zip" "$TMP/unzipped"
codesign --verify --deep --strict "$TMP/unzipped/$APP_NAME" || fail "Aplikacija je ostecena. Nista nije instalirano."

say "2/3 Instaliram u Applications..."
# The app updates itself with CITAC_NO_OPEN set and relaunches on its own
[ -n "${CITAC_NO_OPEN:-}" ] || pkill -x CitacLicneKarte 2>/dev/null || true
sudo rm -rf "$APP_PATH"
sudo ditto "$TMP/unzipped/$APP_NAME" "$APP_PATH"

say "3/3 Podesavam Firefox za prijavu licnom kartom..."
sudo /bin/bash "$APP_PATH/Contents/Resources/setup-firefox.sh"

# Card driver for Safari, Chrome and Brave: register it for this user
if [ "$(id -u)" != "0" ]; then
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP_PATH" || true
  pluginkit -a "$APP_PATH/Contents/PlugIns/CitacToken.appex" || true
  pluginkit -e use -i rs.codeisvibing.citac-licne-karte.token || true
fi

say "Gotovo."
cat <<'MSG'
Aplikacija "Čitač lične karte" je u folderu Applications i u Launchpad-u.
  - Za citanje i stampu: otvorite aplikaciju i ubacite karticu u citac.
  - Za eUpravu i eFakturu: izvadite i ponovo ubacite licnu kartu, pa se
    prijavite u Safari-ju, Chrome-u, Brave-u ili Firefox-u. Ako je Firefox
    bio otvoren, zatvorite ga (Cmd + Q) i otvorite ponovo.
MSG

if [ -z "${CITAC_NO_OPEN:-}" ] && [ "$(id -u)" != "0" ]; then
  open "$APP_PATH"
fi
