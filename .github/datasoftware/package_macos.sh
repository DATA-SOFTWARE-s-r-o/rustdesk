#!/usr/bin/env bash
# ===========================================================================
# DataSoftware Remote - turn upstream's RustDesk.app into the branded,
# signed DataSoftware-Remote.app and pack it as rustdesk-<version>-<arch>.dmg
# ===========================================================================
#
#   package_macos.sh <built RustDesk.app> <version> <arch> <signing identity> <out dir>
#
# Environment: APP_NAME, BUNDLE_ID, CERT_SHA1 (see datasoftware-windows.yml).
#
# Why a rename after the build instead of changing the Xcode project: upstream
# derives everything on macOS from the app name at run time, exactly as for its
# own custom clients. src/platform/macos.rs expects
#   /Applications/<APP_NAME>.app/Contents/MacOS/<APP_NAME>   the GUI / --server
#   /Applications/<APP_NAME>.app/Contents/MacOS/service      the root daemon
# (is_installed(), the plists it writes, and update_from_dmg_as_root(), which
# refuses a staged bundle without both), and reads the bundle identifier back
# from Info.plist (get_bundle_id()). Flutter's project and build.py stay
# untouched, so upstream merges do not conflict here.
#
# Signing: there is no Apple Developer ID, so the bundle is signed with our own
# self-signed certificate (secret DATASOFTWARE_MACOS_P12_BASE64). Gatekeeper
# does not trust it, so the FIRST install needs "Open Anyway" once. What it
# buys is a designated requirement that names the certificate instead of the
# per-build code hash: macOS keeps Screen Recording / Accessibility granted to
# "identifier <BUNDLE_ID> signed by this certificate", so the grants survive
# every auto-update. Ad-hoc signing would lose them on each update and leave a
# customer's Mac unreachable until someone on site grants them again.
#
# No hardened runtime: it is only needed for notarisation, which we cannot do,
# and its library validation would refuse frameworks signed without a Team ID.
# CFBundleShortVersionString is set to the release version because the root
# updater compares the staged bundle's value with the signed metadata's
# version (update_from_dmg_as_root) and refuses a mismatch.

set -euo pipefail

src_app=$1
version=$2
arch=$3
identity=$4
out_dir=$5

: "${APP_NAME:?}" "${BUNDLE_ID:?}" "${CERT_SHA1:?}"

case "$APP_NAME" in
  *[!A-Za-z0-9-]*) echo "APP_NAME must be alphanumeric and hyphen: $APP_NAME" >&2; exit 1 ;;
esac
test -d "$src_app/Contents/MacOS"
test -f "$src_app/Contents/MacOS/RustDesk"
test -f "$src_app/Contents/MacOS/service"

work=$(mktemp -d)
app="$work/$APP_NAME.app"
ditto "$src_app" "$app"

mv "$app/Contents/MacOS/RustDesk" "$app/Contents/MacOS/$APP_NAME"

plist="$app/Contents/Info.plist"
pb() { /usr/libexec/PlistBuddy -c "$1" "$plist"; }
pb "Set :CFBundleExecutable $APP_NAME"
pb "Set :CFBundleName $APP_NAME"
pb "Delete :CFBundleDisplayName" 2>/dev/null || true
pb "Add :CFBundleDisplayName string $APP_NAME"
pb "Set :CFBundleIdentifier $BUNDLE_ID"
pb "Set :CFBundleShortVersionString $version"

# --- sign, innermost first -------------------------------------------------
sign() { codesign --force --sign "$identity" "$@"; }

frameworks="$app/Contents/Frameworks"
if [[ -d "$frameworks" ]]; then
  while IFS= read -r -d '' code; do
    if file -b "$code" | grep -q 'Mach-O'; then
      sign "$code"
    fi
  done < <(find "$frameworks" -type f -print0)
  while IFS= read -r -d '' framework; do
    sign "$framework"
  done < <(find "$frameworks" -depth -type d -name '*.framework' -print0)
fi
sign --identifier "$BUNDLE_ID.service" "$app/Contents/MacOS/service"

# The designated requirement is written out rather than left to codesign, so
# it is the same for every build: our bundle identifier and our certificate.
cert_sha1=$(echo "$CERT_SHA1" | tr -d ':' | tr 'A-F' 'a-f')
requirement="designated => identifier \"$BUNDLE_ID\" and certificate leaf = H\"$cert_sha1\""
sign --generate-entitlement-der \
  --entitlements ./flutter/macos/Runner/Release.entitlements \
  --requirements "=$requirement" \
  "$app"

# --- verify what we are about to ship ---------------------------------------
codesign --verify --deep --strict --verbose=2 "$app"

# Compared case-insensitively: codesign prints the hash as H"<lowercase hex>".
lower() { tr '[:upper:]' '[:lower:]'; }
actual_requirement=$(codesign -d -r- "$app" 2>&1 | sed -n 's/^designated => //p' | lower)
expected_requirement=$(echo "identifier \"$BUNDLE_ID\" and certificate leaf = H\"$cert_sha1\"" | lower)
if [[ "$actual_requirement" != "$expected_requirement" ]]; then
  echo "Unexpected designated requirement: $actual_requirement" >&2
  echo "Expected:                          $expected_requirement" >&2
  exit 1
fi

actual_id=$(codesign -d -v "$app" 2>&1 | sed -n 's/^Identifier=//p')
test "$actual_id" = "$BUNDLE_ID" || { echo "Identifier is $actual_id, expected $BUNDLE_ID" >&2; exit 1; }

entitlements=$(codesign -d --entitlements :- "$app" 2>/dev/null)
audio_input=$(plutil -extract 'com\.apple\.security\.device\.audio-input' raw - <<<"$entitlements")
test "$audio_input" = "true" || { echo "Missing the audio-input entitlement" >&2; exit 1; }

reported=$("$app/Contents/MacOS/$APP_NAME" --version)
test "$reported" = "$version" || { echo "The app reports '$reported', expected '$version'" >&2; exit 1; }

test "$(pb 'Print :CFBundleShortVersionString')" = "$version"
test "$(pb 'Print :CFBundleIdentifier')" = "$BUNDLE_ID"

# --- dmg ----------------------------------------------------------------------
# The root updater mounts this and copies "<APP_NAME>.app" from its top level.
mkdir -p "$out_dir"
dmg="$out_dir/rustdesk-$version-$arch.dmg"
rm -f "$dmg"
create_dmg=$(readlink -f "$(command -v create-dmg)")
sed -i -e 's/MAXIMUM_UNMOUNTING_ATTEMPTS=3/MAXIMUM_UNMOUNTING_ATTEMPTS=7/' "$create_dmg"
create-dmg \
  --volname "DataSoftware Remote" \
  --icon "$APP_NAME.app" 200 190 \
  --hide-extension "$APP_NAME.app" \
  --window-size 800 400 \
  --app-drop-link 600 185 \
  "$dmg" "$app"

# Prove the image holds what update_from_dmg_as_root() looks for.
mnt=$(mktemp -d)
hdiutil attach -nobrowse -readonly -mountpoint "$mnt" "$dmg" >/dev/null
trap 'hdiutil detach "$mnt" >/dev/null 2>&1 || true' EXIT
test -f "$mnt/$APP_NAME.app/Contents/MacOS/$APP_NAME"
test -f "$mnt/$APP_NAME.app/Contents/MacOS/service"
codesign --verify --deep --strict "$mnt/$APP_NAME.app"
hdiutil detach "$mnt" >/dev/null
trap - EXIT

echo "Packaged $dmg"
shasum -a 256 "$dmg"
