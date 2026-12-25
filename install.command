#!/bin/zsh
# Installs Blinkline on this Mac: builds it here, puts it in Applications and opens it. Run it again to update.
# Building it on your own Mac is why macOS opens it without a warning.
set -e
DIR=${0:A:h}; source $DIR/app.conf
(( ${$(sw_vers -productVersion)%%.*} >= 15 )) || { echo "$NAME needs macOS 15 or later."; exit 1; }
if ! xcode-select -p >/dev/null 2>&1 || ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "This needs Apple's free Command Line Tools. A window will open: press Install, wait for it to finish, then run this again."
  xcode-select --install 2>/dev/null || true; exit 1
fi
echo "Installing $NAME. This takes about a minute."
ARCHS=$(uname -m) DMG=no zsh $DIR/make-app.sh >/dev/null
WHERE=/Applications; [[ -w $WHERE ]] || { WHERE=$HOME/Applications; mkdir -p $WHERE; }
pkill -x "$NAME" 2>/dev/null && sleep 1
rm -rf "$WHERE/$NAME.app"; ditto "$DIR/dist/$NAME.app" "$WHERE/$NAME.app"; open "$WHERE/$NAME.app"
echo "Done. Look at the top of your screen."
