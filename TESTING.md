# Validation record

## Local validation on 19 December 2026

Tested on Apple Silicon with Swift 6.4.4 in Swift 5 language mode, the installed macOS 26.5 SDK and a macOS 14 deployment target. The default SwiftPM build could not generate debug symbols in the restricted shell. The direct Swift compiler produced the optimized release. To reproduce this particular environment, use the following commands on a Mac with the matching SDK installed.

```sh
export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
export MACOSX_DEPLOYMENT_TARGET=14.0
VIEWER_COMPILER=swiftc bash Scripts/build-app.sh release
bash Scripts/verify-release.sh
bash Scripts/test.sh
bash Scripts/visual-check.sh /tmp/Viewer-VisualChecks
```

## Final observed result

- The standalone suite passed **74 cases with zero failures**.
- The Xcode project, Info.plist and sandbox entitlements passed syntax validation.
- The extracted ZIP passed strict signature verification. The app retained sandbox, user-selected read/write and app-scoped bookmark permissions. Desktop sync adds Finder metadata to unpacked bundles, so verify a fresh extraction outside the synced directory.
- In the signed app, Library search opened the sample PDF. Markup appeared with its keyboard shortcut. Find returned three matches and Next Match selected page 2. A saved-access warning appeared for the existing fixture. Selecting it again through Open and using Resume restored page 2 without a new warning.
- The offscreen harness rendered the Library, grid, empty states, compact and wide toolbars, ink, Markdown and Word. The headless Core Image renderer skipped the dark-page raster. Physical pen input, real sharing extensions and the full Xcode XCTest run remain unverified for this build.

## Automated checks

The standalone runner and XCTest target share the same 74 test methods. Coverage includes the following workflows.

- Library folder search, focus routing, tab recency, character-based text restoration across window sizes and persistent history after moving a file.
- Superseded PDF searches, case-sensitive text matches, bookmark removal, idle checkpoints, Markup visibility and sharing after saving a copy.
- Access renewal failure after a path change, including protection against reusing the previous file’s bookmark.
- Case-insensitive format detection and unsupported extensions.
- Markdown headings, nesting, fences, lists, tables, inline font traits, links, raw source and unsafe URL schemes.
- A long Markdown fixture with over 1,000 headings and 300,000 rendered characters.
- DOCX headings, bold/italic text, links, numbering, tables and embedded image attachments.
- Stored/deflated ZIP, corrupt/truncated archives, CRC mismatch, unsafe paths, missing body, malformed XML and entity declarations.
- Missing files, invalid text encoding, denied file permissions and size limits.
- Searchable PDFs, a 500-page PDF, an image-only scanned PDF and a password-protected PDF.
- An independently generated three-chapter PDF outline, page bounds, view mode and zoom behavior.
- Unicode/diacritic-aware text search and correct UTF-16 ranges.
- Multiple tabs, deduplication, retained reader views, closing the final tab and closing during loading.
- Recent-file deduplication/pinning and stored font/theme preferences.
- Actual NSTextView layout at wide/narrow sizes, heading positions, asynchronous search and source/rendered switching.

The tests use generated public sample content, never personal documents. The test runner reports assertions and returns a nonzero exit code on failure.

## Visual checks

`./Scripts/visual-check.sh` renders the actual AppKit Markdown and DOCX reading views offscreen in light and dark appearance. The resulting PNGs are for inspection, not mockups. These checks caught and fixed a TextKit noncontiguous-layout issue around Markdown tables. The reader uses contiguous layout to preserve correct glyph placement.

The native app was launched, and the empty workspace, toolbar, sidebar and native open panel were inspected through the macOS accessibility/UI surface. Offscreen reader renderings and controller tests are explicitly separate from end-to-end UI interaction.

PDFKit asynchronous tile rasterization in the restricted headless runner can emit Vision/WindowServer errors and produced one framework-level crash during an early run. The standalone runner performs its PDF view-navigation check last; parser/page/text/outline assertions run independently of that rendering service. Smooth scrolling and tile rendering under sustained load still need hardware checks. Do not interpret the portable test result as full graphics or sandbox validation.

## Fixture regeneration

```sh
python3 Scripts/generate-fixtures.py
swift Scripts/generate-pdfs.swift "$PWD/Fixtures"
```

The password for `Fixtures/Locked.pdf` is `folio`. `Outlined.pdf` is generated independently of PDFKit's writer because outline serialization did not persist on the supplied OS/toolchain.

## Remaining manual release checks

Run these in a normal macOS login session with full Xcode:

1. Build and run the **Viewer** scheme, then run **⌘U**. Repeat on macOS 14 and the intended current deployment OS, and on Intel if distributing an Intel build.
2. Open each sample through **⌘O**; confirm PDF text selection/copy, continuous/single-page mode, page entry, zoom, fit width and fit page. Resize while in fit-width mode. Unlock the protected PDF and check failed passwords.
3. Search PDF text, move forward/backward through matches, change the query rapidly, clear the search and close a searching tab. Confirm the scanned PDF opens but yields no text matches.
4. Drag files from Finder, including multiple files. Test Finder **Open With → Viewer**, a launch with file URLs, and multiple existing app tabs.
5. Confirm **⌘W** closes a tab rather than unexpectedly closing the workspace; test all README shortcuts and repeated **⌘F** focus.
6. Read the Markdown and Word fixtures at narrow/wide window sizes and in both themes; inspect code, native tables, links and responsive embedded images. Scroll far down, switch tabs and return.
7. Pin a recent document, quit/relaunch, and reopen it. Repeat with the file renamed, moved, deleted, on a disconnected volume, and with access revoked. Confirm the app requests reselection when needed.
8. Exercise VoiceOver, keyboard-only sidebar navigation and high-contrast/reduced-motion system settings.
9. Test representative real-world Word documents with custom styles, nested numbering, tracked changes, equations, charts and image-heavy content. Check that the reading notes are adequate.
10. Archive with an Apple Developer signing identity, notarize/staple, and validate Gatekeeper installation on a clean Mac before public distribution.

## Advanced reading validation

The expanded suite covers reopening an on-disk SwiftData store and comparing every reading field; stable history identity after moved-file reauthorization; duplicate merging; legacy history migration; missing-file recovery without losing metadata; ink/highlight export; original-file byte preservation and overwrite rejection; undo/redo dirty-state tracking; locked-PDF annotation permissions; page bookmarks; all display layouts; and scroll/zoom restoration in a laid-out native window.

Annotation regressions cover tap dots, final mouse-up coordinates, cancellation without changing the PDF, separate segments after leaving a page, a 2,000-event gesture, zoom cancellation, exported dot rasterization, and per-document stroke widths. The long gesture checks behavior, not a measured performance target. Navigation also checks Int.min/Int.max page input to prevent subtraction overflow.

On 2026-10-27, the original 32 cases passed. Three newly added gesture cases reproduced five failed assertions before the repair. The expanded 38-case suite passed after repair and again after the page-input fix. Gesture tests send synthetic AppKit mouse events directly to the actual reader in a native window; they do not verify physical mouse, trackpad, or Sidecar delivery. Live strokes now extend an AppKit preview and create a PDF annotation only on mouse-up.

Home is additionally rendered offscreen in light and dark appearances. These are layout checks, not proof of live user interaction. The restricted runner emits service warnings from PDFKit and Core Data; assertions and exit status are recorded separately.

Additional manual gates: draw with mouse/trackpad and Apple Pencil through Sidecar; inspect annotations on rotated/cropped pages and reopened exports; verify native close/quit Save/Discard/Cancel dialogs and cancelled save panels; test minimization, maximization and full screen; run VoiceOver and keyboard-only navigation through thumbnails, history menus and the annotation bar; validate resume after normal termination on macOS 14 and the target release OS. Hardware pressure/tilt and a native iPadOS build are not implemented.

## Eraser validation

Five additional cases pass for accurate ink hit testing (including blank space inside bounds), locked/link protection, swept drag detection across multiple strokes, grouped undo/redo and dirty-state restoration, Escape rollback and empty clicks, rotated-page highlight removal, exported deletions, unchanged original files, and reopened ink geometry. The complete suite reports 43 cases and 0 failures. These use synthetic AppKit events and PDFKit export, not physical input hardware. The annotation toolbar is also rendered offscreen in both appearances for visual inspection.

## Resume regression validation

The 49-case suite passes. Six additional tests cover reuse of an already-open PDF without resolving an invalid bookmark; fallback to an accessible file for missing/invalid bookmark data; stale bookmark renewal and moved-path persistence without losing pins or reading state; reauthorization of an already-open history entry; distinguishing missing files from denied access while keeping history; and closing a PDF, constructing a new workspace from the persisted store, and resuming with the same page, zoom and bookmarks. The last case uses actual Foundation bookmark operations (or the permitted-path fallback in this unsandboxed runner), rather than an injected resolver. Stale/invalid bookmark tests inject controlled Foundation-operation outcomes and use actual local files and SwiftData stores. They do not demonstrate sandbox grants surviving a rebuilt app or a certificate change.

Manual gate: in the signed GUI app, open a PDF through the native file panel, close the tab, quit/relaunch the same build, and Resume. Repeat after moving the file and after an app update signed with the same developer certificate. If testing successive ad-hoc builds, expect that Locate File may be required again because the signing identity changes. Full GUI reauthorization testing remains pending.


## Home, sharing, ink, and appearance update — 3 November 2026

- Portable test harness: 56 cases, zero failures. Added mixed-format Home filtering/sorting, clamped progress, shared-copy contents and cleanup, annotation-preserving sharing, smooth-path raster fidelity after PDF export, Reading Mode tool/color retention, and appearance persistence/fallback.
- Release app built with the command-line toolchain. Native sharing picker was opened in the signed app using Searchable.pdf: AirDrop and installed extensions were present. No document was sent externally. Actual recipient delivery and third-party extensions remain manual checks.
- Home light/dark, empty, and 780-point-wide layouts and the two-row color palette were rendered for visual inspection. PDF page colors are intentionally preserved; the surrounding UI and native text readers follow appearance.
- Remaining hardware checks: pen feel with a physical trackpad/mouse and Sidecar/Apple Pencil, and end-to-end AirDrop transfer to a second device.


### Separate Dark PDF pages option

- Added an independent, persisted Dark PDF pages setting in Appearance, the PDF View menu, and PDF settings. The compositor filters the PDF reader and its live pen overlay together. No PDF or annotation data is modified.
- Portable harness: 57 tests pass, including independent preference restoration, filter attachment/removal, original-file preservation, unchanged reading position and undo state, and exported text/annotation color/bounds preservation.
- Core Image raster rendering is unavailable in this restricted execution environment (even an unfiltered solid image produces no output). The visual harness reports a skip for the dark-page image. On-screen verification of filtered PDF pages, images, and live ink remains a manual check on the Mac.

### Original saving and retained pen preview

- Portable harness: **62 cases, 0 failed cases**. New coverage exercises repeated original saves, reopening saved annotations, undo/redo relative to the saved state, symbolic-link targets, external modifications with unchanged file size/date, missing files, and preservation of unsaved edits after failure. Save Copy's original-file protection remains covered.
- Native Save and ⌘S target the original. Save Copy remains on ⇧⌘S and in the annotation bar menu. Close/quit use the same save paths. Renewed write access is retained for the session and persisted in history.
- Original writes use NSFileCoordinator, a comparison against the loaded/last-written SHA-256 digest, and an atomic replacement. The restricted command-line sandbox denies filecoordinationd (Cocoa error 512). Portable tests inject only that service boundary; native XCTest uses the production coordinator. Actual sandbox grant renewal, Save panel cancellation, close/quit dialogs, and coordinated saves must still be exercised in the signed app.
- Pen tests confirm retained CAShapeLayer identity across pointer-up, no redundant published UI state on subsequent strokes, complete tile coverage before retiring a preview, and protection against an earlier frame retiring a newer stroke. These are input/state tests, not proof of frame timing.
- Each portable case runs in a fresh process because deferred PDFKit GPU tile teardown crashes in this restricted offscreen environment (`PDFTileSurface releaseSurface`, `CFRelease(NULL)`). No cases are skipped. The isolated suite passes.
- The visual harness supports `bash Scripts/visual-check.sh /tmp/Viewer-Chrome --chrome-only` for Home and toolbar layout without invoking PDF tile rendering. Full on-screen pen/marker smoothness, rapid strokes, scrolling during handoff, and dark-PDF compositing remain manual hardware checks.

- Updated release build passed; Home and annotation-toolbar offscreen snapshots were inspected in light/dark appearance. Save and the adjacent copy menu fit in the toolbar. Xcode project, plist, and entitlements syntax checks passed.

### Retina pen preview

- User feedback confirms the previous pointer-up flicker is gone, but live strokes still appeared pixelated. The custom shape layer now explicitly follows the window backing scale when attached, when display properties change, and on layer updates. Bitmap raster caching remains disabled; path coordinates and stroke widths stay in points.
- Added a regression test using a window with simulated 2x → 1x → 2x display changes. It checks layer pixel density, unchanged geometry/width, retained layer identity, and absence of transition animations. This checks the lifecycle and rendering configuration, not the appearance of physical display pixels.

- Portable suite after the Retina change: **63 cases, 0 failed cases**, including the existing pen handoff and save regressions.

### Live ink publication and separate vector layer (build 2)

- Reproduced missing live ink by removing a forced `updateLayer()` call from the pointer-input test: the previous implementation left the shape path nil before mouse-up. The old test masked the defect by performing the redraw itself.
- Pointer-down/drag/up now publish the path directly in a transaction without implicit animations. A dedicated CAShapeLayer sublayer holds the stroke; AppKit owns a plain backing layer. This separates vector ink from the view's cached display contents while retaining the existing PDFKit handoff and Retina scale handling.
- All **64 tests pass**. Added an actual pixel test that renders the live layer before pointer-up at 1x and 2x, checks visible ink and partially covered edge pixels, and performs no forced view/layer update. Existing handoff, repeated-stroke, export, erase, undo, and original-save tests still pass.
- Inspected the generated 1x and 2x software-rendered live-stroke images. They show visible curves with antialiased edges. This validates the submitted layer contents; it does not replace on-screen testing of GPU composition, input latency, or PDF dark-page filters.
- To generate the diagnostic images: `VIEWER_INK_SNAPSHOT_DIR=/tmp/Viewer-Live-Ink bash Scripts/test.sh`. The source fixture is never modified.
