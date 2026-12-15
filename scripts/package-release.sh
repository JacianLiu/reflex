#!/bin/bash
# Build and verify a versioned Universal release from the existing macOS package.
set -euo pipefail
cd "$(dirname "$0")/.."

version="${REFLEX_VERSION:-$(plutil -extract CFBundleShortVersionString raw Info.plist)}"
build_number="${REFLEX_BUILD_NUMBER:-$(plutil -extract CFBundleVersion raw Info.plist)}"
number='(0|[1-9][0-9]{0,5})'
[[ "$version" =~ ^$number\.$number\.$number$ && "$build_number" =~ ^[1-9][0-9]*$ ]] || {
  echo "Use a version such as 1.2.3 and a positive build number." >&2
  exit 2
}

export REFLEX_VERSION="$version" REFLEX_BUILD_NUMBER="$build_number"
export ARCHS="arm64 x86_64"
export SIGN_IDENTITY="${SIGN_IDENTITY:--}"
expected_team="${REFLEX_RELEASE_TEAM_ID:-}"
if [[ -n "$expected_team" && ( ! "$expected_team" =~ ^[A-Z0-9]{10}$ || "$SIGN_IDENTITY" == "-" ) ]]; then
  echo 'A pinned release team requires a 10-character Apple Team ID and Developer ID signing.' >&2
  exit 2
fi
swift="${SWIFT_BIN:-swift}"
filename="Reflex-${version}-macOS-universal.dmg"
release_dir="dist/release/$version"
update_key="${REFLEX_UPDATE_KEY_FILE:-}"

if [[ -n "$update_key" ]]; then
  [[ "$SIGN_IDENTITY" != "-" && "${GITHUB_REPOSITORY:-}" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || {
    echo "The GitHub update feed requires Developer ID signing and a GitHub repository name." >&2
    exit 2
  }
  release_url="https://github.com/$GITHUB_REPOSITORY/releases"
  export REFLEX_UPDATE_MANIFEST="$release_url/latest/download/update.json"
  REFLEX_UPDATE_PUBLIC_KEY=$("$swift" scripts/sign-update.swift --public-key "$update_key")
  export REFLEX_UPDATE_PUBLIC_KEY
fi

./build.sh
if [[ -n "$expected_team" ]]; then
  app_team=$(codesign --display --verbose=4 dist/Reflex.app 2>&1 | sed -n 's/^TeamIdentifier=//p')
  if [[ "$app_team" != "$expected_team" ]]; then
    echo 'The Reflex app signature does not use the pinned Apple Team ID.' >&2
    exit 1
  fi
fi
scripts/make-dmg.sh

image="dist/Reflex.dmg"
if [[ "$SIGN_IDENTITY" != "-" ]]; then
  xcrun stapler validate "$image"
  spctl --assess --type open --context context:primary-signature --verbose "$image"
fi

scratch=$(mktemp -d)
mount_dir="$scratch/volume"
mounted=false
cleanup() {
  if $mounted; then hdiutil detach "$mount_dir" -quiet || return; fi
  rm -rf "$scratch"
}
trap cleanup EXIT
mkdir "$mount_dir"
hdiutil attach "$image" -readonly -nobrowse -noautoopen -mountpoint "$mount_dir" >/dev/null
mounted=true
app="$mount_dir/Reflex.app"
test "$(readlink "$mount_dir/Applications")" = /Applications
test "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = "$version"
test "$(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")" = "$build_number"
codesign --verify --deep --strict "$app"
for executable in Reflex dji-link-monitor; do
  xcrun lipo "$app/Contents/MacOS/$executable" -verify_arch arm64 x86_64
done
hdiutil detach "$mount_dir" -quiet
mounted=false

cp "$image" "$scratch/$filename"
(cd "$scratch"; shasum -a 256 "$filename" > "$filename.sha256")
if [[ -n "$update_key" ]]; then
  "$swift" scripts/sign-update.swift --sign "$update_key" "$scratch/$filename" "$version" \
    "$release_url/download/v$version/$filename" "$scratch/update.json"
fi
mkdir -p "$release_dir"
mv "$scratch/$filename" "$scratch/$filename.sha256" "$release_dir/"
if [[ -n "$update_key" ]]; then
  mv "$scratch/update.json" "$release_dir/"
else
  rm -f "$release_dir/update.json"
fi
echo "Built $release_dir/$filename"
