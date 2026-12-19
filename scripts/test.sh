#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

if [[ -z "${SNIP_TOOLCHAIN:-}" ]] && xcodebuild -version 2>/dev/null; then
    exec xcodebuild -project SnipSnippedy.xcodeproj -scheme SnipSnippedy \
        -destination 'platform=macOS,arch=arm64' -derivedDataPath "$PWD/build" test
fi

if [[ -n "${SNIP_TOOLCHAIN:-}" ]]; then
    toolchain="$SNIP_TOOLCHAIN"
    sdk="${SNIP_SDK:?Set SNIP_SDK to the macOS 26 or newer SDK directory.}"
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
fi

frameworks="$toolchain/Library/Developer/Frameworks"
plugins="$toolchain/usr/lib/swift/host/plugins/testing"
build="$(mktemp -d "${TMPDIR:-/private/tmp}/SnipSnippedy-tests.XXXXXXXX")"
trap 'rm -rf "$build"' EXIT
module_cache="$PWD/build/TestRunner/ModuleCache"
mkdir -p "$module_cache"
cat > "$build/Runner.swift" <<'SWIFT'
import Testing

@main
struct Runner {
    static func main() async {
        await Testing.__swiftPMEntryPoint() as Never
    }
}
SWIFT

"$toolchain/usr/bin/swiftc" -swift-version 5 -target arm64-apple-macosx26.0 \
    -sdk "$sdk" -module-cache-path "$module_cache" -whole-module-optimization \
    -F "$frameworks" -plugin-path "$plugins" -framework Testing \
    -Xlinker -rpath -Xlinker "$frameworks" \
    -Xlinker -rpath -Xlinker "$toolchain/Library/Developer/usr/lib" \
    SnipSnippedy/Brand.swift SnipSnippedy/CaptureGeometry.swift SnipSnippedy/ScreenCapture.swift SnipSnippedy/Selection.swift \
    SnipSnippedy/Export.swift SnipSnippedy/MarkupRenderer.swift SnipSnippedy/MarkupEditor.swift SnipSnippedy/Shortcut.swift \
    Tests/CoreTests.swift "$build/Runner.swift" -o "$build/SnipSnippedyTests"
"$build/SnipSnippedyTests" "$@"
