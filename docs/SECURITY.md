# Security and permissions

## Screen recording and keyboard access

SnipSnippedy asks ScreenCaptureKit for available displays when you request a capture. Once macOS grants access, the shortcut opens the region overlay directly. To manage access, open **System Settings → Privacy & Security → Screen & System Audio Recording**. macOS may ask you to quit and reopen the app after changing the setting.

An ad hoc local build has a signing identity tied to its binary. Installing an updated local build can require a fresh permission grant. An Apple-issued signing identity provides continuity across builds signed with the same identity and bundle identifier.

The app registers only the configured global shortcut with the system. The shortcut recorder receives keys while its own control has focus. SnipSnippedy asks for no Accessibility, Input Monitoring, microphone or camera permission.

## Image handling

Capture is on demand through ScreenCaptureKit, with audio and the pointer disabled. The app creates a crop in memory, releases its reference to the full frame, and keeps the crop only for the active export or open editor. Markup holds the original crop and a bounded edit history in memory. Closing the editor ends that editing session.

Copy places a flattened PNG on the macOS clipboard. Save writes a flattened image to the URL granted by the native Save panel. The app retains the selected default folder as an app-scoped bookmark. **Reset** in Settings removes the bookmark. The app does not create a screenshot history or a stash of temporary screenshots. No component connects to the network or collects analytics.

Blur and pixelation replace pixels in the delivered image, but their visual patterns can still give clues about the source. Use **Solid Redaction** for passwords, identifying text or material that must be concealed. Cover the whole sensitive area, including a margin around it. The flattened file contains no original image layer, source image attachment or undo data.

## Signing and distribution

The app has App Sandbox enabled. Its entitlements cover user-selected file access and app-scoped bookmarks. It has no network entitlement. The release packaging script signs with Hardened Runtime and checks the signature and arm64 architecture.

The published 1.2.1 release uses an ad hoc signature without an Apple notarisation ticket. macOS may request an individual security review on first launch. For a public Developer ID release, provide `SIGNING_IDENTITY` and `NOTARY_PROFILE` to `scripts/package.sh`. The script checks the identity and notarisation status, staples the app and disk image, and assesses the app with Gatekeeper. Credentials stay in the keychain. Screen recording permission remains necessary after installation.

[Apple Support: Safely open apps on your Mac](https://support.apple.com/en-gb/102445)
