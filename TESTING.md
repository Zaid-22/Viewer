# Validation record

## Environment

Tested on the provided Apple Silicon Mac using Swift 6.3.2 in Swift 5 language mode. Full Xcode and XCTest are not installed. The Xcode project and property lists pass `plutil` validation; the application is compiled through Swift Package Manager and packaged as an ad-hoc signed sandboxed app.

## Final observed result

- Release SwiftPM build: passed.
- Shared standalone test suite: **49 cases, 0 failures**.
- Xcode project and app plist syntax validation: passed.
- Packaged app extracted from `build/Viewer.zip`: strict code-signature verification passed; sandbox/user-selected read-write file/bookmark entitlements confirmed.
- Markdown and DOCX light/dark offscreen reader renderings: visually inspected.
- Full Xcode/XCTest and remaining GUI workflows: not completed in this environment.

## Automated checks

`./Scripts/test.sh` runs 49 shared test methods covering:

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

The native app was launched, and the empty workspace, toolbar, sidebar and native open panel were inspected through the macOS accessibility/UI surface. Full interactive reader verification was interrupted when computer-use tools became unavailable. Offscreen reader renderings and controller tests are explicitly separate from end-to-end UI interaction.

PDFKit asynchronous tile rasterization in the restricted headless runner can emit Vision/WindowServer errors and produced one framework-level crash during an early run. The standalone runner performs its PDF view-navigation check last; parser/page/text/outline assertions run independently of that rendering service. Smooth PDF scrolling, tile rendering and asynchronous PDF search still need verification in the normal signed GUI app. Do not interpret the portable test result as full graphics or sandbox validation.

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
