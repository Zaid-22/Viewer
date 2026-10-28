# Viewer release preparation

## Local validation

```sh
bash Scripts/test.sh
bash Scripts/build-app.sh release
bash Scripts/verify-release.sh
```

The build produces `build/Viewer.app`, a signed `build/Viewer.zip`, and (after verification) a SHA-256 checksum. Signing occurs outside synced Desktop folders, where Finder metadata can invalidate signatures. Validate the archive after extracting it outside a synced folder. GitHub Actions repeats tests, release compilation, archive checks, and artifact upload when this repository is connected to GitHub; the workflow has not yet run remotely.

## Public release gates

- Full Xcode: run the Viewer scheme and XCTest target on the minimum macOS 14 and the intended current macOS release. Add Intel builds and run on Intel hardware if distributing for Intel; the local CLI package uses the host architecture.
- Instruments: measure cold launch, opening/scrolling the 500-page fixture, large scans, long annotation gestures, and sustained history updates. Verify bounded memory growth, event responsiveness, and no excessive disk writes. No measured latency or memory SLA is claimed yet.
- Accessibility: VoiceOver, keyboard focus order, increased contrast, large text where supported, light/dark appearance, and native window actions.
- Functional: original preservation; Save Copy cancellation/failure; per-tab undo; locked and permissions-restricted PDFs; history/database failure; moved/deleted/replaced files; checkpoint restoration on differently sized displays; app/window termination with unsaved ink.
- Apple Pencil: supported Mac + iPad + Pencil via Sidecar. Verify drawing, selection and two-finger scrolling. Native iPadOS/PencilKit and pressure/tilt/squeeze are outside this macOS build.
- Signing: select the developer's Apple Developer team in Xcode. Archive a Release build with Developer ID Application signing, App Sandbox and hardened runtime. Do not ship the ad-hoc developer archive as a notarized installer.
- Notarization: submit the Developer ID signed archive with `xcrun notarytool submit <archive.zip> --keychain-profile <profile> --wait`, staple the resulting app, repackage it, and validate with `spctl --assess --type execute --verbose <Viewer.app>` on a clean Mac.
- Bump Info.plist build/version, record tested OS/architecture and commit, retain dSYMs, and publish checksums and release notes. Preserve bundle identifier `com.zaid.Folio` and the SwiftData schema identity to retain existing history.

Public signing/notarization credentials and real-device validation are still required. They are not performed by the local build script.

## Stable identity for document bookmarks

The default local ad-hoc signature has a designated requirement based on the executable hash. Rebuilding changes it. App-scoped security bookmarks are tied to the creating app’s signing identity, so previous local builds can require users to select documents again. Retaining the bundle ID alone does not fix this. Do not weaken the designated requirement or disable the sandbox to avoid the prompt.

When a suitable signing certificate is installed, use the same identity for successive releases:

```sh
VIEWER_SIGNING_IDENTITY="Developer ID Application: Your Name (TEAMID)" bash Scripts/build-app.sh release
```

The script enables hardened runtime and requests a timestamp for certificate-signed builds. This option is implemented but was not exercised here; no signing credentials or notarization were available. The default ad-hoc build and archive verification were exercised.

Apple references: [security-scoped bookmark identity](https://developer.apple.com/documentation/foundation/nsurl/bookmarkdata(options:includingresourcevaluesforkeys:relativeto:)) and [stale bookmark renewal](https://developer.apple.com/documentation/foundation/url/init(resolvingbookmarkdata:options:relativeto:bookmarkdataisstale:)).
