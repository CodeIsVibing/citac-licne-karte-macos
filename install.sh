#!/bin/bash
# Installs or updates "eIsprava" (until 2.31 "Čitač lične karte") for macOS from GitHub:
# the app (reads and prints Serbian ID, medical and vehicle cards), the card
# driver for Safari/Chrome/Brave and the Firefox setup for eUprava login.
# Usage: curl -fsSL https://raw.githubusercontent.com/CodeIsVibing/citac-licne-karte-macos/main/install.sh | bash
#
# The administrator password is asked only when it is needed: the first
# Firefox setup, a new Firefox module, or an app folder this user cannot write.
# Without a terminal (update started from the app) the script exits with
# code 3 in that case, and the app repeats it through the macOS password dialog.
set -euo pipefail

APP_VERSION="2.32.1"
APP_SHA="b08c4caa09f263e4d95dedf245255a91feaf7fd7378191cfde06784c20d682b5"
REPO="CodeIsVibing/citac-licne-karte-macos"
ZIP_URL="https://github.com/$REPO/releases/download/v$APP_VERSION/eIsprava-$APP_VERSION.zip"
APP_NAME="eIsprava.app"
APP_PATH="/Applications/$APP_NAME"
# Name until 2.31. An update started from such a version reopens this path when it is done,
# so it becomes a link to the new app; the new app removes the link on its first launch.
LEGACY_PATH="/Applications/Čitač lične karte.app"
LEGACY_AGENT="rs.citac-licne-karte-macos.card-watcher"
MODULE_PATH="/Library/Application Support/srb-id-pkcs11/libsrb-id-pkcs11.dylib"
DRIVER_ID="rs.codeisvibing.citac-licne-karte.token"
NEEDS_ADMIN_EXIT=3

say()  { printf '\n\033[1m%s\033[0m\n' "$*"; }
fail() { printf '\n\033[31mGreska: %s\033[0m\n' "$*" >&2; exit 1; }

[ "$(uname -s)" = "Darwin" ] || fail "Ova skripta radi samo na macOS-u."
MACOS_MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
[ "$MACOS_MAJOR" -ge 13 ] || fail "Potreban je macOS 13 (Ventura) ili noviji."

IS_ROOT=0; [ "$(id -u)" = "0" ] && IS_ROOT=1
# The person at the Mac owns the app, also when the app runs this script as root.
OWNER="$(stat -f %Su /dev/console)"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

say "eIsprava $APP_VERSION"

say "1/3 Preuzimam aplikaciju sa GitHub-a..."
curl -fL --progress-bar -o "$TMP/app.zip" "$ZIP_URL"
GOT="$(shasum -a 256 "$TMP/app.zip" | awk '{print $1}')"
[ "$GOT" = "$APP_SHA" ] || fail "SHA-256 otisak preuzete aplikacije se ne poklapa. Nista nije instalirano."
ditto -x -k "$TMP/app.zip" "$TMP/unzipped"
NEW_APP="$TMP/unzipped/$APP_NAME"
codesign --verify --deep --strict "$NEW_APP" || fail "Aplikacija je ostecena. Nista nije instalirano."

# Does this run need administrator rights?
case "$(uname -m)" in arm64) BUNDLED_MODULE="$NEW_APP/Contents/Resources/srb-id-pkcs11/libsrb-id-pkcs11.arm.dylib" ;;
                      *)     BUNDLED_MODULE="$NEW_APP/Contents/Resources/srb-id-pkcs11/libsrb-id-pkcs11.x64.dylib" ;; esac
FIREFOX_OK=1
[ -d /Applications/Firefox.app ] || FIREFOX_OK=0
cmp -s "$BUNDLED_MODULE" "$MODULE_PATH" || FIREFOX_OK=0
defaults read /Library/Preferences/org.mozilla.firefox SecurityDevices 2>/dev/null | grep -F "$MODULE_PATH" >/dev/null || FIREFOX_OK=0

APP_WRITABLE=1
[ -w /Applications ] || APP_WRITABLE=0
if [ -e "$APP_PATH" ] && [ -n "$(find "$APP_PATH" ! -user "$(id -un)" -print -quit)" ]; then APP_WRITABLE=0; fi
if [ -d "$LEGACY_PATH" ] && [ ! -L "$LEGACY_PATH" ] && [ -n "$(find "$LEGACY_PATH" ! -user "$(id -un)" -print -quit)" ]; then APP_WRITABLE=0; fi

if [ $IS_ROOT = 0 ] && { [ $FIREFOX_OK = 0 ] || [ $APP_WRITABLE = 0 ]; }; then
  if ( exec </dev/tty ) 2>/dev/null; then
    echo "Potrebna je lozinka ovog Mac-a (podesavanje Firefox-a ili upis u Applications)."
    sudo -v || fail "Potrebna je lozinka administratora."
  else
    echo "Potrebna su administratorska prava." >&2
    exit $NEEDS_ADMIN_EXIT
  fi
fi
as_admin() { if [ $IS_ROOT = 1 ]; then "$@"; else sudo "$@"; fi; }

say "2/3 Instaliram u Applications..."
# The app updates itself with CITAC_NO_OPEN set and relaunches on its own
[ -n "${CITAC_NO_OPEN:-}" ] || { pkill -x eIsprava 2>/dev/null; pkill -x CitacLicneKarte 2>/dev/null; true; }
if [ $APP_WRITABLE = 1 ] && [ $IS_ROOT = 0 ]; then
  rm -rf "$APP_PATH"
  ditto "$NEW_APP" "$APP_PATH"
else
  as_admin rm -rf "$APP_PATH"
  as_admin ditto "$NEW_APP" "$APP_PATH"
  # Keep the app owned by the user, so later updates need no password
  [ "$OWNER" = "root" ] || as_admin chown -R "$OWNER":staff "$APP_PATH"
fi

# Old name ("Čitač lične karte.app", until 2.31): remove it, the data stays and moves on first launch
if [ -d "$LEGACY_PATH" ] && [ ! -L "$LEGACY_PATH" ]; then
  [ $IS_ROOT = 1 ] || pluginkit -r "$LEGACY_PATH/Contents/PlugIns/CitacToken.appex" 2>/dev/null || true
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$LEGACY_PATH" 2>/dev/null || true
  if [ $APP_WRITABLE = 1 ] && [ $IS_ROOT = 0 ]; then rm -rf "$LEGACY_PATH"; else as_admin rm -rf "$LEGACY_PATH"; fi
  if [ -n "${CITAC_NO_OPEN:-}" ]; then
    if [ $APP_WRITABLE = 1 ] && [ $IS_ROOT = 0 ]; then ln -s "$APP_NAME" "$LEGACY_PATH"; else as_admin ln -s "$APP_NAME" "$LEGACY_PATH"; fi
  fi
  if [ $IS_ROOT = 0 ]; then
    launchctl bootout "gui/$(id -u)/$LEGACY_AGENT" 2>/dev/null || true
    rm -f "$HOME/Library/LaunchAgents/$LEGACY_AGENT.plist"
  fi
fi

say "3/3 Firefox za prijavu licnom kartom..."
if [ $FIREFOX_OK = 1 ]; then
  echo "Firefox je vec podesen."
else
  as_admin /bin/bash "$APP_PATH/Contents/Resources/setup-firefox.sh"
fi

# Card driver for Safari, Chrome and Brave: registered per user.
# As root the app registers it on its next launch.
if [ $IS_ROOT = 0 ]; then
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP_PATH" || true
  pluginkit -a "$APP_PATH/Contents/PlugIns/CitacToken.appex" || true
  pluginkit -e use -i "$DRIVER_ID" || true
fi

say "Gotovo."
cat <<'MSG'
Aplikacija "eIsprava" je u folderu Applications i u Launchpad-u.
  - Za citanje i stampu: otvorite aplikaciju i ubacite karticu u citac.
  - Za eUpravu i eFakturu: izvadite i ponovo ubacite licnu kartu, pa se
    prijavite u Safari-ju, Chrome-u, Brave-u ili Firefox-u. Ako je Firefox
    bio otvoren, zatvorite ga (Cmd + Q) i otvorite ponovo.
MSG

if [ -z "${CITAC_NO_OPEN:-}" ] && [ $IS_ROOT = 0 ]; then
  open "$APP_PATH"
fi
