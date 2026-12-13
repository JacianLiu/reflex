#!/bin/bash
# Package the signed Reflex app and an Applications shortcut.
set -euo pipefail
cd "$(dirname "$0")/.."
APP=dist/Reflex.app
DMG=dist/Reflex.dmg
VOL=Reflex
[[ -d "$APP" ]] || { echo "Run ./build.sh first" >&2; exit 1; }
codesign --verify --deep --strict "$APP"
STAGE=$(mktemp -d)
DEV=""
cleanup() {
  if [[ -n "$DEV" ]]; then hdiutil detach "$DEV" -quiet || true; fi
  rm -rf "$STAGE"
}
trap cleanup EXIT

mkdir "$STAGE/files"
ditto "$APP" "$STAGE/files/Reflex.app"
ln -s /Applications "$STAGE/files/Applications"

if [[ "${DMG_FINDER_LAYOUT:-0}" == "1" ]]; then
  RW="$STAGE/stage.dmg"
  mkdir "$STAGE/files/.background"
  "${SWIFT_BIN:-swift}" scripts/dmg-background.swift "$STAGE/files/.background/background.tiff" "${DMG_LANGUAGE:-zh-Hans}"
  hdiutil create -volname "$VOL" -srcfolder "$STAGE/files" -fs HFS+ -format UDRW "$RW" >/dev/null
  DEV=$(hdiutil attach "$RW" -readwrite -noverify -noautoopen | awk '/Apple_HFS/{print $1}')
  osascript <<OSA || echo "Finder layout could not be applied."
tell application "Finder"
  tell disk "$VOL"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set bounds of container window to {200, 120, 840, 590}
    set opts to icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 112
    set background picture of opts to file ".background:background.tiff"
    set position of item "Reflex.app" of container window to {170, 200}
    set position of item "Applications" of container window to {470, 200}
    update without registering applications
    close
  end tell
end tell
OSA
  sync
  hdiutil detach "$DEV" -quiet
  DEV=""
  hdiutil convert "$RW" -format UDZO -imagekey zlib-level=9 -o "$STAGE/Reflex.dmg" >/dev/null
else
  hdiutil create -volname "$VOL" -srcfolder "$STAGE/files" -fs HFS+ -format UDZO \
    -imagekey zlib-level=9 "$STAGE/Reflex.dmg" >/dev/null
fi

identity() { security find-identity -v -p codesigning | awk -v search="$1" 'index($0, search) && !found { print $2; found=1 }'; }
signer="${SIGN_IDENTITY:-$(identity 'Developer ID Application')}"
if [[ -n "$signer" && "$signer" != "-" ]]; then
  codesign --timestamp --sign "$signer" "$STAGE/Reflex.dmg"
fi

if [[ -n "${NOTARY_PROFILE:-}${NOTARY_KEY:-}" ]]; then
  if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    xcrun notarytool submit "$STAGE/Reflex.dmg" --keychain-profile "$NOTARY_PROFILE" --wait
  else
    xcrun notarytool submit "$STAGE/Reflex.dmg" --key "$NOTARY_KEY" \
      --key-id "${NOTARY_KEY_ID:?}" --issuer "${NOTARY_ISSUER:?}" --wait
  fi
  xcrun stapler staple "$STAGE/Reflex.dmg"
fi

hdiutil verify "$STAGE/Reflex.dmg" >/dev/null
mv -f "$STAGE/Reflex.dmg" "$DMG"
echo "Built $DMG"
