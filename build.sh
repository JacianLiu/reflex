#!/bin/bash
# Compile, sign and package the native macOS app and its read-only USB helper.
set -euo pipefail
cd "$(dirname "$0")"
if [[ $# -gt 2 || ( $# -gt 0 && "$1" != "--install" ) ||
      ( $# -eq 2 && "$2" != "--allow-signing-change" ) ]]; then
  echo "Usage: $0 [--install [--allow-signing-change]]" >&2
  exit 2
fi
SWIFT_BIN="${SWIFT_BIN:-swift}"
CARGO_BIN="${CARGO_BIN:-cargo}"
export SDKROOT="${SDKROOT:-$(xcrun --show-sdk-path)}"
export MACOSX_DEPLOYMENT_TARGET=14.0
command -v "$CARGO_BIN" >/dev/null || { echo "Rust and Cargo are required when building from source." >&2; exit 1; }

mkdir -p dist .build
stage=$(mktemp -d "$PWD/dist/.build.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/Reflex.app"
mkdir -p "$app/Contents/"{MacOS,Resources/Licenses}
app_slices=()
helper_slices=()
arches="${ARCHS:-$(uname -m)}"
for arch in $arches; do
  case "$arch" in
    arm64) rust_target=aarch64-apple-darwin ;;
    x86_64) rust_target=x86_64-apple-darwin ;;
    *) echo "Unknown architecture: $arch" >&2; exit 2 ;;
  esac
  triple="$arch-apple-macosx14.0"
  scratch=".build/reflex-$arch"
  "$SWIFT_BIN" build -c release --triple "$triple" --scratch-path "$scratch"
  swift_dir=$("$SWIFT_BIN" build -c release --triple "$triple" --scratch-path "$scratch" --show-bin-path)
  "$CARGO_BIN" build --locked --release --target-dir target --target "$rust_target" -p dji-link-monitor
  app_slices+=("$swift_dir/Reflex")
  helper_slices+=("target/$rust_target/release/dji-link-monitor")
done
ditto "$swift_dir/Reflex_Reflex.bundle" "$app/Contents/Resources/Reflex_Reflex.bundle"
if [[ ${#app_slices[@]} -eq 1 ]]; then
  cp "${app_slices[0]}" "$app/Contents/MacOS/Reflex"
  cp "${helper_slices[0]}" "$app/Contents/MacOS/dji-link-monitor"
else
  xcrun lipo -create "${app_slices[@]}" -output "$app/Contents/MacOS/Reflex"
  xcrun lipo -create "${helper_slices[@]}" -output "$app/Contents/MacOS/dji-link-monitor"
fi

cp Info.plist "$app/Contents/Info.plist"
plist="$app/Contents/Info.plist"
if [[ -n "${REFLEX_VERSION:-}" ]]; then
  [[ "$REFLEX_VERSION" =~ ^[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}$ ]] || { echo "Use a three-part release version." >&2; exit 2; }
  plutil -replace CFBundleShortVersionString -string "$REFLEX_VERSION" "$plist"
fi
if [[ -n "${REFLEX_BUILD_NUMBER:-}" ]]; then
  [[ "$REFLEX_BUILD_NUMBER" =~ ^[0-9]+$ ]] || { echo "Use a numeric build number." >&2; exit 2; }
  plutil -replace CFBundleVersion -string "$REFLEX_BUILD_NUMBER" "$plist"
fi
if [[ -n "${REFLEX_UPDATE_MANIFEST:-}${REFLEX_UPDATE_PUBLIC_KEY:-}" ]]; then
  [[ "${REFLEX_UPDATE_MANIFEST:-}" == https://* && "${REFLEX_UPDATE_PUBLIC_KEY:-}" =~ ^[A-Za-z0-9+/]{43}=$ ]] ||
    { echo "Provide an HTTPS update manifest and a base64 32-byte Ed25519 public key." >&2; exit 2; }
  plutil -insert ReflexUpdateManifest -string "$REFLEX_UPDATE_MANIFEST" "$plist"
  plutil -insert ReflexUpdatePublicKey -string "$REFLEX_UPDATE_PUBLIC_KEY" "$plist"
fi
plutil -lint "$plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
cp LICENSE THIRD_PARTY_NOTICES.md Vendor/MicShift-LICENSE "$app/Contents/Resources/Licenses/"
cp Vendor/dji-mic-control/LICENSE "$app/Contents/Resources/Licenses/DJI-Mic-Control-LICENSE"
"$CARGO_BIN" metadata --locked --format-version 1 --filter-platform aarch64-apple-darwin |
  python3 scripts/copy-rust-licenses.py "$app/Contents/Resources/Licenses/Rust"

identity() { security find-identity -v -p codesigning | awk -v search="$1" 'index($0, search) && !found { print $2; found=1 }'; }
signer="${SIGN_IDENTITY:-$(identity 'Developer ID Application')}"
signer="${signer:-$(identity 'Apple Development')}"
signer="${signer:--}"
timestamp="--timestamp"
if [[ "$signer" == "-" ]]; then timestamp="--timestamp=none"; fi
if [[ "${REFLEX_LOCAL_SIGNING:-0}" == 1 ]]; then
  [[ -n "${SIGN_IDENTITY:-}" && "$SIGN_IDENTITY" != "-" ]] || {
    echo 'Local signing requires an explicit certificate in SIGN_IDENTITY.' >&2
    exit 2
  }
  timestamp="--timestamp=none"
fi
codesign --force --options runtime "$timestamp" --sign "$signer" "$app/Contents/MacOS/dji-link-monitor"
codesign --force --options runtime "$timestamp" --sign "$signer" "$app"
codesign --verify --deep --strict "$app"
rm -rf dist/Reflex.app
mv "$app" dist/Reflex.app
echo "Built dist/Reflex.app ($arches)"

if [[ "${1:-}" == "--install" ]]; then
  dest=/Applications/Reflex.app
  if [[ -e "$dest" ]]; then
    installed_id=$(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist")
    candidate_id=$(plutil -extract CFBundleIdentifier raw dist/Reflex.app/Contents/Info.plist)
    [[ "$installed_id" == "$candidate_id" ]] || {
      echo 'The installed app has a different bundle identifier.' >&2
      exit 1
    }
    if [[ "${2:-}" != "--allow-signing-change" ]] &&
       ! bash scripts/check-upgrade-identity.sh "$dest" dist/Reflex.app; then
      echo 'Kept the installed app. Use the same signer, or pass --allow-signing-change for a deliberate migration.' >&2
      exit 1
    fi
  fi
  install_stage=$(mktemp -d /Applications/.reflex-install.XXXXXX)
  trap 'rm -rf "$stage" "$install_stage"' EXIT
  ditto dist/Reflex.app "$install_stage/Reflex.app"
  pkill -U "$UID" -x Reflex || true
  for attempt in {1..50}; do
    if ! pgrep -U "$UID" -x Reflex >/dev/null; then break; fi
    sleep 0.1
  done
  if pgrep -U "$UID" -x Reflex >/dev/null; then
    echo 'Reflex is still running. Kept the installed app.' >&2
    exit 1
  fi
  if [[ -e "$dest" ]]; then mv "$dest" "$install_stage/Previous.app"; fi
  if ! mv "$install_stage/Reflex.app" "$dest"; then
    if [[ -e "$install_stage/Previous.app" ]]; then mv "$install_stage/Previous.app" "$dest"; fi
    exit 1
  fi
  open "$dest"
  echo "Installed $dest"
fi
