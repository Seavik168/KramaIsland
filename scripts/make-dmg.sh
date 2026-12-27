#!/bin/zsh
# Builds KramaIsland.app (release, Apple silicon) and wraps it in dist/KramaIsland.dmg.
# Usage: scripts/make-dmg.sh [version] [--app-only]
# --app-only builds a fresh signed bundle under .build, leaving dist untouched.
#
# Signing, best available first:
#   1. A "Developer ID Application" identity in the login keychain (paid Apple Developer Program):
#      hardened runtime + timestamp, and with NOTARY_PROFILE=<notarytool keychain profile> the app and
#      the DMG are notarized and stapled, so Gatekeeper opens them without the "could not verify" dialog.
#   2. The project's self-signed "KramaIsland Developer" identity (scripts/signing-identity.sh):
#      stable across builds so permission grants survive updates; Gatekeeper still asks on first launch.
#   3. Ad-hoc, only with ALLOW_ADHOC=1: every ad-hoc build is a new app to macOS, so users lose
#      every permission grant on each update (that is what happened between 1.0.0 and 1.0.1).
#
# Resources/release-identity.sha1 holds the SHA-1 of the certificate the released builds are signed
# with. macOS stores that hash with every permission grant, so a build signed with any other
# certificate (a recreated keychain, another Mac) makes users grant everything again. The script
# refuses such a build unless NEW_IDENTITY=1, which also records the new hash.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_ONLY=0
if (( $# > 0 )) && [[ "${argv[-1]}" == "--app-only" ]]; then
  APP_ONLY=1
  argv[-1]=()
fi
if (( $# > 1 )) || [[ "${1:-}" == -* ]]; then
  echo "Usage: scripts/make-dmg.sh [version] [--app-only]" >&2
  exit 2
fi
VERSION="${1:-1.6.34}"
BUILD="$(date +%Y%m%d%H%M)"
APP="dist/KramaIsland.app"
DMG_ROOT="dist/dmg-root"
DMG="dist/KramaIsland.dmg"
if (( APP_ONLY )); then
  mkdir -p .build
  APP="$(mktemp -d .build/local-XXXXXXXX)/KramaIsland.app"
fi

echo "▸ swift build -c release"
# SwiftPM's Swift link step can otherwise record the deployment target as
# the SDK too. Supply both versions to ld for the packaged executables.
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
MIN_VERSION="$(plutil -extract LSMinimumSystemVersion raw Resources/Info.plist)"
swift build -c release -Xlinker -platform_version -Xlinker macos \
  -Xlinker "$MIN_VERSION" -Xlinker "$SDK_VERSION"
BIN="$(swift build -c release --show-bin-path)/KramaIsland"
[[ -x "$BIN" ]] || { echo "release binary not found at $BIN"; exit 1; }
# The MediaRemote adapter (system Now Playing feed) is a dylib loaded by /usr/bin/perl, not by the
# app; see Sources/MediaRemoteAdapter/adapter.m. SwiftPM builds it as a dynamic library product.
ADAPTER="$(dirname "$BIN")/libMediaRemoteAdapter.dylib"
[[ -f "$ADAPTER" ]] || swift build -c release --product MediaRemoteAdapter 2>&1 | grep -E "error" || true
[[ -f "$ADAPTER" ]] || { echo "adapter not found at $ADAPTER"; exit 1; }

echo "▸ assembling $APP ($VERSION, build $BUILD)"
if (( ! APP_ONLY )); then
  rm -rf "$APP" "$DMG_ROOT"
fi
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN" "$APP/Contents/MacOS/KramaIsland"
cp "$ADAPTER" "$APP/Contents/Frameworks/libMediaRemoteAdapter.dylib"
cp Resources/SwiftTerm-LICENSE.txt "$APP/Contents/Resources/SwiftTerm-LICENSE.txt"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Resources/Info.plist > "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# SwiftPM provides the host executable. WidgetKit needs a separate, sandboxed
# app extension with a higher minimum OS than the Mac app.
WIDGET="$APP/Contents/PlugIns/KramaTimerWidget.appex"
autoload -Uz is-at-least
if is-at-least 27.3 "$SDK_VERSION"; then
  ARCH="$(uname -m)"
  SDK_ROOT="$(xcrun --sdk macosx --show-sdk-path)"
  DEV_DIR="$(xcode-select -p)"
  TOOLCHAIN="$DEV_DIR/Toolchains/XcodeDefault.xctoolchain"
  XCODE_BUILD="$(xcodebuild -version 2>/dev/null | awk '/Build version/ {print $3}' || echo 27C47)"
  META_TMP="$(mktemp -d)"
  trap 'rm -rf "$META_TMP"' EXIT

  echo "▸ building Live Activities widget extension (Timer & Downloads)"
  mkdir -p "$WIDGET/Contents/MacOS" "$WIDGET/Contents/Resources"
  sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Resources/KramaTimerWidget-Info.plist > "$WIDGET/Contents/Info.plist"

  HOST_CONST_LIST="$META_TMP/host-const.txt"
  find .build -path "*/Release/KramaIsland-p.build/Objects-normal/${ARCH}/*.swiftconstvalues" > "$HOST_CONST_LIST"
  CONST_PROTOCOLS="$(find .build -path "*/Release/KramaIsland-p.build/Objects-normal/${ARCH}/*_const_extract_protocols.json" | head -n 1)"

  WIDGET_CONST_FLAGS=()
  if [[ -n "$CONST_PROTOCOLS" ]]; then
    WIDGET_CONST_FLAGS=(-Xfrontend -const-gather-protocols-file -Xfrontend "$CONST_PROTOCOLS" -Xfrontend -emit-const-values-path -Xfrontend "$META_TMP/widget.swiftconstvalues")
  fi
  xcrun --sdk macosx swiftc -target "${ARCH}-apple-macosx27.3" -O -whole-module-optimization \
    -application-extension -parse-as-library -module-name KramaTimerWidget \
    "${WIDGET_CONST_FLAGS[@]}" \
    Sources/KramaIsland/TimerActivityAttributes.swift Sources/KramaTimerWidget/KramaTimerWidget.swift \
    -o "$WIDGET/Contents/MacOS/KramaTimerWidget"

  META_PROC="$TOOLCHAIN/usr/bin/appintentsmetadataprocessor"
  SKILLS_PROC="$TOOLCHAIN/usr/bin/appintentsskillsprocessor"
  if [[ -x "$META_PROC" && -s "$HOST_CONST_LIST" ]]; then
    echo "▸ extracting AppIntents metadata & Siri AI App Skills"
    ls Sources/KramaIsland/*.swift > "$META_TMP/host-sources.txt"
    "$META_PROC" \
      --output "$APP/Contents/Resources" \
      --toolchain-dir "$TOOLCHAIN" \
      --module-name KramaIsland \
      --sdk-root "$SDK_ROOT" \
      --xcode-version "$XCODE_BUILD" \
      --platform-family macOS \
      --deployment-target "$MIN_VERSION" \
      --target-triple "${ARCH}-apple-macos${MIN_VERSION}" \
      --source-file-list "$META_TMP/host-sources.txt" \
      --swift-const-vals-list "$HOST_CONST_LIST" \
      --deployment-aware-processing \
      --no-app-shortcuts-localization \
      --force >/dev/null

    if [[ -s "$META_TMP/widget.swiftconstvalues" ]]; then
      printf '%s\n' Sources/KramaIsland/TimerActivityAttributes.swift Sources/KramaTimerWidget/KramaTimerWidget.swift > "$META_TMP/widget-sources.txt"
      printf '%s\n' "$META_TMP/widget.swiftconstvalues" > "$META_TMP/widget-const.txt"
      "$META_PROC" \
        --output "$WIDGET/Contents/Resources" \
        --toolchain-dir "$TOOLCHAIN" \
        --module-name KramaTimerWidget \
        --sdk-root "$SDK_ROOT" \
        --xcode-version "$XCODE_BUILD" \
        --platform-family macOS \
        --deployment-target 27.3 \
        --target-triple "${ARCH}-apple-macosx27.3" \
        --source-file-list "$META_TMP/widget-sources.txt" \
        --swift-const-vals-list "$META_TMP/widget-const.txt" \
        --deployment-aware-processing \
        --no-app-shortcuts-localization \
        --force >/dev/null
    fi

    if [[ -x "$SKILLS_PROC" && -d Resources/KramaIsland.skillsbundle ]]; then
      "$SKILLS_PROC" \
        --skillsbundle Resources/KramaIsland.skillsbundle \
        --metadata-file "$APP/Contents/Resources/Metadata.appintents/extract.actionsdata" \
        --output "$APP/Contents/Resources/Metadata.appintents" >/dev/null
    fi
  fi
else
  plutil -remove NSSupportsLiveActivities "$APP/Contents/Info.plist"
  echo "  macOS 27.3 SDK unavailable, building with the in-app timer only"
fi

sign_widget() {
  if [[ -d "$WIDGET" ]]; then
    codesign --force "$@" --entitlements Resources/KramaTimerWidget.entitlements "$WIDGET"
  fi
}

echo "▸ codesign"
ENTITLEMENTS="Resources/KramaIsland.entitlements"
IDENTITY_FILE="Resources/release-identity.sha1"
EXPECTED_ROOT="$(tr -d '[:space:]' < "$IDENTITY_FILE" 2>/dev/null || true)"
DEVID="$(security find-identity -v -p codesigning 2>/dev/null | grep -o '"Developer ID Application: [^"]*"' | head -1 | tr -d '"' || true)"
NOTARIZE=0
DMG_SIGN_ARGS=()
if [[ -n "$DEVID" ]]; then
  DMG_SIGN_ARGS=(--timestamp --sign "$DEVID")
  sign_widget --options runtime --timestamp --sign "$DEVID"
  codesign --force --options runtime --timestamp --sign "$DEVID" "$APP/Contents/Frameworks/libMediaRemoteAdapter.dylib"
  codesign --force --options runtime --timestamp --entitlements "$ENTITLEMENTS" --sign "$DEVID" "$APP"
  echo "  signed with \"$DEVID\" (hardened runtime)"
  if [[ -n "$EXPECTED_ROOT" ]]; then
    echo "  note: releases so far were signed with certificate $EXPECTED_ROOT; the Developer ID is a new"
    echo "  identity, so users grant permissions once more after this release (the app repairs stale"
    echo "  entries on its first launch). Clear $IDENTITY_FILE once this is the released identity."
  fi
  if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    NOTARIZE=1
    echo "▸ notarizing $APP (profile $NOTARY_PROFILE)"
    ditto -c -k --keepParent "$APP" dist/KramaIsland-notarize.zip
    xcrun notarytool submit dist/KramaIsland-notarize.zip --keychain-profile "$NOTARY_PROFILE" --wait
    rm -f dist/KramaIsland-notarize.zip
    xcrun stapler staple "$APP"
  else
    echo "  NOTARY_PROFILE not set, skipping notarization (README ▸ Notarized builds)"
  fi
elif KEYCHAIN="$(scripts/signing-identity.sh --unlock 2>/dev/null)"; then
  sign_widget --sign "KramaIsland Developer" --keychain "$KEYCHAIN"
  codesign --force --sign "KramaIsland Developer" --keychain "$KEYCHAIN" "$APP/Contents/Frameworks/libMediaRemoteAdapter.dylib"
  codesign --force --sign "KramaIsland Developer" --keychain "$KEYCHAIN" "$APP"
  DMG_SIGN_ARGS=(--timestamp=none --sign "KramaIsland Developer" --keychain "$KEYCHAIN")
  echo "  signed with \"KramaIsland Developer\" (stable identity, permission grants survive updates)"
  ROOT="$(codesign -dr - "$APP" 2>&1 | sed -n 's/.*certificate root = H"\([0-9a-f]*\)".*/\1/p')"
  if [[ -z "$ROOT" ]]; then
    echo "✗ could not read the certificate hash from the signature"; exit 1
  elif [[ -z "$EXPECTED_ROOT" ]]; then
    print -r -- "$ROOT" > "$IDENTITY_FILE"
    echo "  recorded certificate $ROOT in $IDENTITY_FILE"
  elif [[ "$ROOT" != "$EXPECTED_ROOT" ]]; then
    echo "✗ this build is signed with certificate $ROOT, but releases use $EXPECTED_ROOT ($IDENTITY_FILE)."
    echo "  macOS ties every permission grant to that hash: shipping this build makes every user grant"
    echo "  Accessibility, Full Disk Access, Calendar and Automation again."
    echo "  Restore ~/Library/Keychains/kramaisland-signing.keychain-db from backup, or if the change is"
    echo "  deliberate run NEW_IDENTITY=1 scripts/make-dmg.sh $VERSION and say so in the release notes."
    [[ "${NEW_IDENTITY:-0}" == 1 ]] || exit 1
    print -r -- "$ROOT" > "$IDENTITY_FILE"
    echo "  NEW_IDENTITY=1: recorded $ROOT in $IDENTITY_FILE"
  else
    echo "  certificate $ROOT matches $IDENTITY_FILE"
  fi
elif [[ "${ALLOW_ADHOC:-0}" == 1 ]]; then
  sign_widget --sign -
  codesign --force --sign - "$APP/Contents/Frameworks/libMediaRemoteAdapter.dylib"
  codesign --force --sign - "$APP"
  echo "  signed ad-hoc (ALLOW_ADHOC=1): fine for a local test, never for a release"
else
  echo "✗ no signing identity. An ad-hoc build is a different app to macOS on every compile, so every"
  echo "  permission grant is lost with each update. Run scripts/signing-identity.sh (and restore the"
  echo "  keychain it names if you had one), or ALLOW_ADHOC=1 scripts/make-dmg.sh for a throwaway build."
  exit 1
fi
codesign --verify --deep --strict --verbose=1 "$APP"
codesign -dr - "$APP" 2>&1 | grep designated
touch "$APP"
if (( APP_ONLY )); then
  echo "✓ $APP"
  exit 0
fi

echo "▸ building $DMG"
mkdir -p "$DMG_ROOT"
cp -R "$APP" "$DMG_ROOT/"
ln -s /Applications "$DMG_ROOT/Applications"
cp Resources/dmg-readme.txt "$DMG_ROOT/Read me first.txt"
rm -f "$DMG"
hdiutil create -volname "KramaIsland" -srcfolder "$DMG_ROOT" -ov -format UDZO -fs HFS+ -quiet "$DMG"
rm -rf "$DMG_ROOT"
if (( ${#DMG_SIGN_ARGS[@]} )); then
  codesign --force "${DMG_SIGN_ARGS[@]}" "$DMG"
  codesign --verify --verbose=1 "$DMG"
fi
if [[ "$NOTARIZE" == 1 ]]; then
  echo "▸ notarizing $DMG"
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG"
fi
echo "✓ $(du -h "$DMG" | cut -f1) $DMG"
