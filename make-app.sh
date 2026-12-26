#!/bin/zsh
# Makes the app people download: one file to drag to Applications, for Apple and Intel Macs.
#   zsh make-app.sh                      builds dist/<name>.app and dist/<name>.dmg
#   SIGN_ID="Developer ID Application: …" NOTARY=profile zsh make-app.sh      also signs and notarizes, so macOS opens it without a warning
set -e
DIR=${0:A:h}; source $DIR/app.conf; OUT=$DIR/dist; APP="$OUT/$NAME.app"; R="$APP/Contents/Resources"; T=$(mktemp -d)
[[ $DMG == no ]] || zsh $DIR/release-notes.sh >/dev/null          # what people download has notes
rm -rf $OUT; mkdir -p "$APP/Contents/MacOS" $R
for a in ${=ARCHS:-arm64 x86_64}; do
  echo "Building for $a"
  swiftc -O -swift-version 5 -suppress-warnings -target $a-apple-macos15.0 -parse-as-library -o $T/app-$a $DIR/Sources/*.swift
done
lipo -create $T/app-*(N) -output "$APP/Contents/MacOS/$NAME"
clang -dynamiclib -O2 -fobjc-arc ${=${(j: :)${(@)${(s: :)${ARCHS:-arm64 x86_64}}/#/-arch }}} -mmacosx-version-min=15.0 -framework Foundation -install_name @rpath/blinkline-media.dylib $DIR/Helpers/media.m -o "$R/blinkline-media.dylib"
install -m 755 $DIR/Helpers/claude-hook $DIR/Helpers/blinkline $R/
[[ -f $DIR/icon.icns ]] && cp $DIR/icon.icns $R/icon.icns
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleExecutable</key><string>$NAME</string><key>CFBundleIdentifier</key><string>$ID</string>
<key>CFBundleName</key><string>$NAME</string><key>CFBundleDisplayName</key><string>$NAME</string><key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string><key>CFBundleVersion</key><string>$VERSION</string><key>CFBundleIconFile</key><string>icon</string>
<key>LSUIElement</key><true/><key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSCameraUsageDescription</key><string>Shows you in the mirror and behind the teleprompter. Nothing is recorded.</string>
<key>NSMicrophoneUsageDescription</key><string>Listens when you talk to Blinky or ask by voice.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Turns what you say into text.</string>
<key>NSAppleEventsUsageDescription</key><string>Switches dark mode, opens the tab that is playing, and empties the Trash when you ask.</string></dict></plist>
P
if [[ -n $SIGN_ID ]]; then
  cat > $T/ent.plist <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>com.apple.security.automation.apple-events</key><true/><key>com.apple.security.device.camera</key><true/><key>com.apple.security.device.audio-input</key><true/></dict></plist>
P
  codesign -s "$SIGN_ID" --force --timestamp --options runtime $R/blinkline-media.dylib
  codesign -s "$SIGN_ID" --force --timestamp --options runtime --entitlements $T/ent.plist "$APP"
else codesign -s - --force $R/blinkline-media.dylib 2>/dev/null; codesign -s - --force "$APP" 2>/dev/null; echo "Not signed with a Developer ID, so macOS will warn people who download it. Installing with install.command avoids that."; fi
codesign --verify --strict "$APP"
# Nothing about the Mac that built it may be in the app people download.
if grep -rqaF "$HOME" "$APP"; then echo "Stopped: the path of your home folder is inside the app."; exit 1; fi
if [[ $DMG == no ]]; then rm -rf $T; echo "Ready: $APP"; exit 0; fi
mkdir $T/dmg; ditto "$APP" "$T/dmg/$NAME.app"; ln -s /Applications $T/dmg/Applications; hdiutil create -quiet -volname "$NAME" -srcfolder $T/dmg -ov -format UDZO "$OUT/$NAME.dmg"
if [[ -n $SIGN_ID && -n $NOTARY ]]; then codesign -s "$SIGN_ID" --timestamp "$OUT/$NAME.dmg"; xcrun notarytool submit "$OUT/$NAME.dmg" --keychain-profile $NOTARY --wait; xcrun stapler staple "$OUT/$NAME.dmg"; fi
rm -rf $T; du -sh "$OUT/$NAME.dmg" | awk '{print "Ready: " $2 " (" $1 ")"}'
