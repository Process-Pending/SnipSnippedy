# SnipSnippedy

<img src="docs/AppIcon.png" width="112" alt="SnipSnippedy app icon">

SnipSnippedy is a native menu bar utility by **Process Pending** for **Apple Silicon Macs running macOS 26 or later**.

[Download SnipSnippedy.dmg](https://github.com/Process-Pending/SnipSnippedy/releases/latest/download/SnipSnippedy.dmg)

## Install and use

1. Open `SnipSnippedy.dmg` and drag **SnipSnippedy** to **Applications**.
2. Open SnipSnippedy from Applications. The viewfinder icon appears in the menu bar.
3. Press **⌘⇧S** or choose **Capture Region**. If macOS requests screen recording access on first use, approve SnipSnippedy and reopen it if prompted.
4. Drag a region on any connected display. Drag the interior to move it or drag a handle to resize it. Choose **Copy**, **Save**, or **Markup**. Press **Escape** to discard the selection.

Install from the DMG or the app ZIP. If macOS denies access even with the switch enabled, remove the old entry under **System Settings → Privacy & Security → Screen & System Audio Recording** and add the copy in Applications again. Then quit and reopen SnipSnippedy.

Use **Space** to start a centred selection from the keyboard. The arrow keys move it, **Shift** and the arrow keys resize it, and **Option** increases the step. Use **Tab** to reach the toolbar. **Return** copies, **⌘S** saves and **⌘M** opens Markup.

Markup includes drawing, highlighting, arrows, lines, rectangles, ellipses, text, blur, pixelation, and solid redaction. The annotation menu and Select tool let you select an annotation for deletion. **⌘Z** and **⇧⌘Z** undo and redo. **⇧⌘C** copies the rendered image and **⌘S** opens the Save dialog.

**Settings** controls the global shortcut, default export format and folder, and launch at login. The Save dialog also allows a different format for an individual export.

The About window includes a **Buy me a coffee** button. Set `CoffeePayPalURL` in `SnipSnippedy/Info.plist` to your public HTTPS PayPal.Me or PayPal donation URL before building. The button remains disabled when no valid link is configured. The link opens in the default browser.

## Build and test

Open [SnipSnippedy.xcodeproj](SnipSnippedy.xcodeproj) in Xcode with a macOS 26 or newer SDK. Select the shared **SnipSnippedy** scheme and **My Mac**. Use **Run** to launch or **Test** to run the suite.

On an Apple Silicon Mac with Xcode or the Apple Command Line Tools and a macOS 26 or newer SDK:

```bash
./scripts/test.sh
./scripts/package.sh
```

The packaging script outputs `dist/SnipSnippedy.dmg` for installation and `dist/SnipSnippedy-app.zip` containing the same app. The default command produces an ad hoc signed local build.

For a public release, use a Developer ID Application identity and an existing notarytool keychain profile.

```bash
SIGNING_IDENTITY="Developer ID Application: YOUR NAME (TEAMID)" \
NOTARY_PROFILE="YOUR_NOTARY_PROFILE" ./scripts/package.sh
```

The script verifies the identity, notarises and staples the app and disk image, and checks Gatekeeper before producing the archives. Keep credentials in the keychain. Never commit passwords, API keys or private signing keys. Use `ALLOW_UNNOTARIZED_SIGNING=1` with a signing identity only for a local signing check. Do not publish that output.

The previously published 1.2.1 download is ad hoc signed and may require a first-launch security review. A notarised release can open normally, subject to macOS security policy. Screen recording permission is still required.

For an extracted Apple toolchain, set `SNIP_TOOLCHAIN` to its `CommandLineTools` directory and `SNIP_SDK` to its `MacOSX*.sdk` directory before invoking either script.

## Design and limitations

- AppKit manages the menu bar, overlay panels, global shortcut, pasteboard and native save panel. SwiftUI provides Settings and the Markup controls.
- ScreenCaptureKit takes one frame on demand. The selection maps from display points to the captured frame's pixels, then the app copies the selected pixels into their own image.
- A single snip is confined to one display. Select a region separately on each display when capturing content across mixed-resolution monitors.
- For a selection that leaves insufficient room on its display, the toolbar uses the nearest available edge and can temporarily cover part of the selection. The capture path excludes and hides the overlay windows.
- Protected content, secure input and system-owned shortcuts are subject to macOS policy. A shortcut uses a physical key code and may need to be rerecorded after a keyboard layout change.
- The editor works with standard dynamic range images. PNG preserves the rendered pixels. JPEG and HEIC use lossy compression at high quality. Copy and export flatten annotations.

See [Security and permissions](docs/SECURITY.md) and the [Testing report](docs/TESTING.md).

## Licence

[MIT](LICENSE). You can use, change and share the code, including commercially, if you keep the copyright notice. The name, icon and Process Pending branding aren't part of that licence.

Developed by [Process Pending](https://processpending.co.uk).
