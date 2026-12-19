# Testing report

## Process Pending 1.2

The branded release builds on the macOS 26.5 SDK. All 14 automated tests passed, including selection, hotkeys, markup and export. The disk image was built with an ad hoc app signature and without notarisation.

## Initial release

**8 December 2026** · Apple Silicon · macOS 27.3 host · Apple Swift 6.3.2 and macOS 26.5 SDK

## Build and installation checks

The release executable compiled and linked with Apple's Command Line Tools, using an arm64 target and a minimum deployment version of macOS 26.0. The Xcode project, shared scheme, bundle metadata and entitlements passed structural validation. Full Xcode was unavailable on this host, so an Xcode Run or Test was not exercised.

The distribution script built the DMG and app archive. The DMG checksum, a read-only mount, the Applications link, the bundled app's strict code signature and its arm64 Mach-O header were checked. The standalone ZIP was extracted and checked independently. Its app passed strict signature verification, and its executable matched the one in the DMG byte for byte. The package has an ad hoc local signature. Developer ID signing and notarisation require the release owner's certificate and Apple notary credentials.

A live build completed launch as a macOS accessory process. An independent process verified that macOS rejected a second exclusive registration for its default **⌘⇧S** shortcut.

## Automated checks

**14 tests passed.** The suite ran with normal macOS desktop services available.

Run `./scripts/test.sh` from a logged-in macOS desktop session. The system tests use the operating system's global shortcut, pasteboard, image encoding and Core Image services. The pasteboard test creates a private pasteboard and leaves the user's clipboard alone.

| Area | Checks |
| --- | --- |
| Geometry | Reverse drag, integral Retina boundaries, independent X/Y scaling, clipping, bounded movement, eight resize handles |
| Selection UI | AppKit drag, reposition, corner resize, contextual-toolbar placement and Escape routing using local synthetic input |
| Shortcut | Registration conflict, modifier normalisation and rejection of bare keys |
| Markup | Image-space hit testing, undo and redo after deletion, top-left pixel alignment, solid coverage and flattened blur and pixelation |
| Export | PNG, JPEG and HEIC decoding at original dimensions, timestamp naming and a PNG pasteboard round trip |

## Interactive checks still pending

Computer Use was unavailable on the host. Tests that require a visible app and a user-granted Screen Recording session remain open.

| Area | Completion check |
| --- | --- |
| Screen Recording | Deny, grant and revoke permission. Verify useful recovery and capture again after reopening. |
| Live capture | Capture a known pixel-grid test window. Compare the exported crop to the expected coordinates and confirm the toolbar, overlay and pointer are absent. |
| Display configurations | Run on a 1× display, a Retina display and two displays with mixed scaling. Test different display origins, a full-screen app, separate Spaces and monitor disconnect. |
| Global dispatch | While another app is active, trigger the default shortcut and a changed shortcut. Check behaviour when the foreground app or macOS reserves the same combination. |
| Export and settings | Save each supported format with the native dialog, cancel an export, reopen the app to verify the folder bookmark and format, and check launch at login. |
| Repeated capture and lifecycle | Run at least 50 capture and cancellation cycles, close Markup windows, and check allocation growth with Instruments. Test sleep during a selection and capture again after wake. |
| Appearance and accessibility | Verify Light and Dark Mode, Reduce Motion, Reduce Transparency, VoiceOver, keyboard-only navigation and focus at each toolbar action. |
