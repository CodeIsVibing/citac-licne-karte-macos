#!/bin/bash
# Development: installs the dist/ build into /Applications and restarts it,
# so this Mac always runs the latest version. No password: the app is user-owned.
# Usage: ./build.sh X.Y.Z && ./deploy-local.sh
set -euo pipefail
cd "$(dirname "$0")"

SRC="dist/Čitač lične karte.app"
DEST="/Applications/Čitač lične karte.app"
[ -d "$SRC" ] || { echo "Prvo pokrenite ./build.sh <verzija>"; exit 1; }

WAS_RUNNING=0
if pgrep -x CitacLicneKarte >/dev/null; then
  WAS_RUNNING=1
  osascript -e 'quit app id "rs.codeisvibing.citac-licne-karte"' 2>/dev/null || true
  for _ in 1 2 3 4 5; do pgrep -x CitacLicneKarte >/dev/null || break; sleep 1; done
  pkill -x CitacLicneKarte 2>/dev/null || true
fi

rm -rf "$DEST"
ditto "$SRC" "$DEST"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST"
pluginkit -a "$DEST/Contents/PlugIns/CitacToken.appex" || true

echo "Instalirano: $(defaults read "$DEST/Contents/Info" CFBundleShortVersionString)"
[ $WAS_RUNNING = 1 ] && open "$DEST" || true
