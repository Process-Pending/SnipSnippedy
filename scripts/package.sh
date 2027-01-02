#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
root="$PWD"
dist="$root/dist"
identity="${SIGNING_IDENTITY:--}"
profile="${NOTARY_PROFILE:-}"

if [[ "$identity" = "-" && -n "$profile" ]]; then
    echo "Set SIGNING_IDENTITY to a Developer ID Application identity to notarize." >&2
    exit 2
fi

if [[ "$identity" != "-" && -z "$profile" && "${ALLOW_UNNOTARIZED_SIGNING:-}" != "1" ]]; then
    echo "Set NOTARY_PROFILE for distribution. Use ALLOW_UNNOTARIZED_SIGNING=1 only for local signing checks." >&2
    exit 2
fi
if [[ -n "$profile" ]]; then
    xcrun notarytool history --keychain-profile "$profile" --output-format json >/dev/null
    if [[ "$identity" = "-" ]]; then
        echo "A Developer ID Application identity is required." >&2
        exit 2
    fi
fi

# Keep intermediate bundles off synced folders and publish only signed packages.
temp="$(mktemp -d "${TMPDIR:-/private/tmp}/SnipSnippedy-package.XXXXXXXX")"
trap 'rm -rf "$temp"' EXIT
build_dir="$temp/build"
built_app="$build_dir/Build/Products/Release/SnipSnippedy.app"

if [[ -z "${SNIP_TOOLCHAIN:-}" ]] && xcodebuild -version 2>/dev/null; then
    xcodebuild -project SnipSnippedy.xcodeproj -scheme SnipSnippedy -configuration Release \
        -destination 'platform=macOS,arch=arm64' -derivedDataPath "$build_dir" \
        CODE_SIGNING_ALLOWED=NO build
    lipo_command=(xcrun lipo)
else
    if [[ -n "${SNIP_TOOLCHAIN:-}" ]]; then
        swiftc="$SNIP_TOOLCHAIN/usr/bin/swiftc"
        sdk="${SNIP_SDK:?Set SNIP_SDK to the macOS 26 or newer SDK directory.}"
        lipo_command=("$SNIP_TOOLCHAIN/usr/bin/lipo")
    else
        swiftc="$(xcrun --find swiftc 2>/dev/null)" || {
            echo "Install Xcode or Apple Command Line Tools with a macOS 26 or newer SDK." >&2
            exit 1
        }
        toolchain="$(cd "$(dirname "$swiftc")/../.." && pwd)"
        sdk="$toolchain/SDKs/MacOSX26.sdk"
        if [[ ! -d "$sdk" ]]; then
            sdk="$(xcrun --sdk macosx --show-sdk-path)"
        fi
        lipo_command=(xcrun lipo)
    fi

    contents="$built_app/Contents"
    module_cache="$root/build/ModuleCache"
    mkdir -p "$contents/MacOS" "$contents/Resources" "$module_cache"
    "$swiftc" -swift-version 5 -O -whole-module-optimization \
        -target arm64-apple-macosx26.0 -sdk "$sdk" -module-cache-path "$module_cache" -module-name SnipSnippedy \
        SnipSnippedy/*.swift -o "$contents/MacOS/SnipSnippedy"
    cp SnipSnippedy/AppIcon.icns "$contents/Resources/"
    cp SnipSnippedy/Info.plist "$contents/"
    # Read release settings from the app target in the Xcode project.
    project="SnipSnippedy.xcodeproj/project.pbxproj"
    setting() { /usr/bin/plutil -extract "$1" raw -o - "$project"; }
    root_id="$(setting rootObject)"
    app_id="$(setting "objects.$root_id.targets.0")"
    config_list="$(setting "objects.$app_id.buildConfigurationList")"
    release_id="$(setting "objects.$config_list.buildConfigurations.1")"
    [ "$(setting "objects.$release_id.name")" = Release ]
    settings="objects.$release_id.buildSettings"
    version="$(setting "$settings.MARKETING_VERSION")"
    build="$(setting "$settings.CURRENT_PROJECT_VERSION")"
    bundle_id="$(setting "$settings.PRODUCT_BUNDLE_IDENTIFIER")"
    plutil -replace CFBundleDevelopmentRegion -string en "$contents/Info.plist"
    plutil -replace CFBundleExecutable -string SnipSnippedy "$contents/Info.plist"
    plutil -replace CFBundleIdentifier -string "$bundle_id" "$contents/Info.plist"
    plutil -replace CFBundleName -string SnipSnippedy "$contents/Info.plist"
    plutil -replace CFBundleShortVersionString -string "$version" "$contents/Info.plist"
    plutil -replace CFBundleVersion -string "$build" "$contents/Info.plist"
    plutil -replace LSMinimumSystemVersion -string 26.0 "$contents/Info.plist"
fi

mkdir "$temp/volume"
app="$temp/volume/SnipSnippedy.app"
mv "$built_app" "$app"
for attribute in com.apple.FinderInfo com.apple.ResourceFork; do
    /usr/bin/xattr -dr "$attribute" "$app" 2>/dev/null || true
done
signature_options=(--options runtime)
if [[ "$identity" = "-" ]]; then
    signature_options+=(--timestamp=none)
else
    signature_options+=(--timestamp)
fi
/usr/bin/codesign --force --sign "$identity" "${signature_options[@]}" \
    --entitlements SnipSnippedy/SnipSnippedy.entitlements "$app"
/usr/bin/codesign --verify --deep --strict "$app"
if [[ "$identity" != "-" ]]; then
    if ! /usr/bin/codesign -dv --verbose=4 "$app" 2>&1 | grep '^Authority=Developer ID Application:' >/dev/null; then
        echo "Distribution signing requires a Developer ID Application certificate." >&2
        exit 2
    fi
fi
if [[ "$("${lipo_command[@]}" -archs "$app/Contents/MacOS/SnipSnippedy")" != "arm64" ]]; then
    echo "The executable is not an arm64-only build." >&2
    exit 1
fi

notarize() {
    local artifact="$1" response="$temp/notary-response.json"
    xcrun notarytool submit "$artifact" --keychain-profile "$profile" --wait --output-format json > "$response"
    python3 - "$response" <<'PYNOTARY'
import json, sys
result = json.load(open(sys.argv[1]))
print("Notary submission:", result.get("id"), result.get("status"))
if result.get("status") != "Accepted":
    raise SystemExit("Notarisation was not accepted. Check the submission log before publishing.")
PYNOTARY
}
if [[ -n "$profile" ]]; then
    /usr/bin/ditto -c -k --keepParent "$app" "$temp/notary-app.zip"
    notarize "$temp/notary-app.zip"
    xcrun stapler staple "$app"
    xcrun stapler validate "$app"
    /usr/sbin/spctl --assess --type execute "$app"
fi

mkdir -p "$dist"
ln -s /Applications "$temp/volume/Applications"
/usr/bin/hdiutil create -srcfolder "$temp/volume" -volname SnipSnippedy -format UDZO \
    -fs HFS+ "$temp/SnipSnippedy.dmg"

if [[ "$identity" != "-" ]]; then
    /usr/bin/codesign --force --sign "$identity" --timestamp "$temp/SnipSnippedy.dmg"
fi
if [[ -n "$profile" ]]; then
    notarize "$temp/SnipSnippedy.dmg"
    xcrun stapler staple "$temp/SnipSnippedy.dmg"
    xcrun stapler validate "$temp/SnipSnippedy.dmg"
    /usr/sbin/spctl --assess --type open --context context:primary-signature "$temp/SnipSnippedy.dmg"
fi
/usr/bin/hdiutil verify "$temp/SnipSnippedy.dmg"
/usr/bin/ditto -c -k --norsrc --noextattr --keepParent "$temp/volume/SnipSnippedy.app" "$temp/SnipSnippedy-app.zip"
mv -f "$temp/SnipSnippedy.dmg" "$dist/SnipSnippedy.dmg"
mv -f "$temp/SnipSnippedy-app.zip" "$dist/SnipSnippedy-app.zip"
printf 'Application archive: %s\nDisk image: %s\n' "$dist/SnipSnippedy-app.zip" "$dist/SnipSnippedy.dmg"
