# Viewer

A native macOS reader for PDF, Markdown, and Microsoft Word documents. Built with SwiftUI, AppKit, PDFKit, Foundation, ImageIO, and the system zlib library. No third-party packages, web views, accounts, or document uploads. The internal Swift module remains named `Folio` to keep source and test imports stable.

Requires **macOS 14 or later**. The included local app build is for Apple Silicon; Xcode can build for Intel or Apple Silicon.

## Open the app

The local build is at `build/Viewer.app`, with a signed archive at `build/Viewer.zip`. Open it in Finder, then press **⌘O** to choose a document. Use **⌘T** for another tab. You can also drop files onto the window.

On this Mac, the synced Desktop adds Finder metadata to app bundles. The build script therefore verifies the signature before copying and preserves that verified app in `build/Viewer.zip`. If the copied app fails signature validation, extract the archive into a non-synced folder and run it there.

This is an ad-hoc signed development build, not a notarized public release. Building locally is the supported path; distribution to other Macs requires your own Apple Developer signing identity and notarization.

## Build with Xcode

1. Install full Xcode with its macOS SDK (Xcode 16 or later is recommended).
2. Open `Viewer.xcodeproj`.
3. Select the **Viewer** scheme and **My Mac** destination.
4. Select your signing team under **Signing & Capabilities** if Xcode requests one.
5. Press **⌘R** to build and run. Press **⌘U** to run the XCTest target.

The app target enables App Sandbox, user-selected read/write file access (PDF exports require a Save panel), security-scoped bookmarks, and hardened runtime. There is no network entitlement. The test target includes its document fixtures as resources.

Command-line equivalents with full Xcode selected:

```sh
xcodebuild -project Viewer.xcodeproj -scheme Viewer -configuration Debug -destination 'platform=macOS' build
xcodebuild -project Viewer.xcodeproj -scheme Viewer -destination 'platform=macOS' test
```

## Build without full Xcode

Apple's Swift command-line tools are enough to build a local app:

```sh
git clone https://github.com/Zaid-22/Viewer.git
cd Viewer
./Scripts/build-app.sh
open build/Viewer.app
```

The script builds Release by default, creates the app bundle, adds its icon and file associations, and ad-hoc signs it with sandbox entitlements. Use `./Scripts/build-app.sh debug` for a debug build. No dependencies are downloaded. `--disable-sandbox` in this script affects SwiftPM's build subprocess sandbox; the resulting application still has App Sandbox enabled.

If SwiftPM cannot run `dsymutil` on a managed Mac, use the direct compiler option. It builds for the current Mac and uses the same signing and packaging steps.

```sh
VIEWER_COMPILER=swiftc ./Scripts/build-app.sh release
./Scripts/verify-release.sh
```

To run the portable test runner:

```sh
./Scripts/test.sh
```

This compiles and executes the same 74 test methods as the XCTest target using a small assertion adapter when XCTest is unavailable. On a full Xcode installation, `swift test` is also supported. The portable harness runs each test in a separate process to isolate AppKit/PDFKit state. Its saving tests substitute the unavailable system file-coordination service while still performing real PDF serialization and atomic disk writes. Native XCTest uses the production coordinator. The adapter is not a substitute for testing the signed app through Xcode.

## Supported reading workflows

| Format | Capabilities |
| --- | --- |
| PDF | PDFKit rendering; continuous or single-page display; page entry and previous/next controls; fit page/width; zoom; selectable/copyable text when permitted; asynchronous text search and highlighted matches; document outline navigation; password unlock; page thumbnails and bookmarks; four page layouts; pen, marker, eraser and text highlights; undo/redo; Save original and Save Annotated Copy |
| Markdown | Headings and table of contents; paragraphs; bold, italic, inline code, strikethrough and web links; fenced code blocks; blockquotes; ordered/unordered lists with indentation; pipe tables; horizontal rules; optional raw source |
| DOCX | Local OOXML parsing; headings and table of contents; paragraphs; bold/italic runs; lists; basic table grids; hyperlinks; embedded PNG/JPEG and other ImageIO-supported images; notices for simplified or omitted features |

Viewer opens to the Library. Search by file name or enclosing folder, filter by format or pinned status, and press Return to open the first result. List and grid layouts and your sort order persist between launches. The most recent document with a saved position appears once in Continue Reading. Other files are grouped into Pinned and Recent.

Markdown and Word files reopen near the last visible line. Viewer stores a character position so text can wrap to a different window or font size. Switching to Markdown source keeps the rendered reading position separate.

The PDF sidebar switches between pages, contents, bookmarks and recent files. You can remove a bookmark directly in the sidebar. Click the zoom percentage for presets or a fit mode. Reading Mode hides the tab strip, sidebar, navigation controls and status bar. The Markup button stays available in both modes. A dot on a tab indicates unsaved annotations.

The app supports multiple tabs, retained per-tab reading positions, a resizable/optional sidebar, recent files, pinning from the sidebar context menu, and persisted reading preferences. Files are deduplicated by standardized URL when opened again.

The **Appearance** menu in the window toolbar switches between System, Light, and Dark immediately and remembers the choice. Native Markdown and Word readers follow the selected appearance. **Settings (⌘,)** also provides System/Light/Dark appearance, system sans or serif fonts, text size, line spacing, the default PDF scrolling mode, and clearing unpinned recent files. PDFs keep their authored page colors by default. **Appearance → Dark PDF pages** separately darkens PDF paper and lightens text, including in Reading Mode. The setting persists across launches and is also available under PDF View and Settings → PDF. It adjusts image, highlight, and ink colors on screen; saved and shared copies retain their original colors. Turn it off for color-critical documents.

## Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| ⌘O | Open one or more documents |
| ⌘T | New empty tab |
| ⌘W | Close current tab; keep an empty tab when the last document closes |
| ⌘F | Search the Library or find text in the open document. Use Aa to match case. |
| Return in Find / ⌘G | Next match |
| ⇧⌘G | Previous match |
| Escape in Find | Close Find and clear highlights |
| ⌘+ or ⌘= | Zoom in / enlarge reading text |
| ⌘− | Zoom out / reduce reading text |
| ⌘0 | Fit PDF page / reset text zoom |
| ⌘9 | Fit PDF width |
| ⇧⌘M | Show or hide PDF Markup |
| ⇧⌘] / ⇧⌘[ | Next / previous tab |
| ⌃⌘S | Toggle sidebar |
| ⇧⌘H | Home |
| ⇧⌘R | Enter / exit Reading Mode |
| ⌘D | Bookmark current PDF page |
| ⌘Z / ⇧⌘Z | Undo / redo PDF annotations |
| ⌘S | Save changes to the original PDF |
| ⇧⌘S | Save Annotated Copy |
| ⌘, | Settings |
| ⌘C | Copy selected text, subject to PDF permissions |

## Architecture

| Directory | Responsibility |
| --- | --- |
| `Sources/Folio/App` | App lifecycle, single workspace window, settings scene, menus and commands |
| `Sources/Folio/Models` | Tab/workspace state, format detection, background loading, security-scope lifetime, recent-file bookmarks, preferences |
| `Sources/Folio/Parsing` | Markdown block parsing, bounded ZIP reader, OOXML/XML parsing |
| `Sources/Folio/Readers` | Retained PDFKit/AppKit views, native rich-text rendering, search, navigation and zoom |
| `Sources/Folio/Views` | SwiftUI toolbar, tabs, sidebar, reading surface, find bar, settings and error states |
| `Tests/FolioTests` | Shared XCTest/standalone tests |
| `Fixtures` | Reproducible valid and deliberately invalid document samples |
| `Configuration` | Info.plist, entitlements and app icon |
| `Scripts` | Build, fixture generation, project generation, tests and visual checks |

`Workspace` owns the tabs. Each `DocumentSession` owns a security-scoped file access token, a cancellable load task, and one reader controller. File parsing and attributed-text preparation happen on a worker task. Loaded PDF objects are handed to the main actor before any view uses them. The native reader view stays alive while its tab exists, preserving its page/scroll location.

PDFKit provides incremental PDF access and asynchronous search. Markdown uses a small block parser and Apple's `AttributedString(markdown:)` for inline syntax. Both text formats render into selectable `NSTextView` content with native tables and image attachments. Text search is debounced, computed off the main thread, and uses UTF-16 ranges for AppKit correctness. Search results are capped at 10,000 matches per query.

The DOCX reader accesses ZIP entries in memory without extracting paths or running external processes. It checks CRCs, rejects encrypted/unsupported archives and unsafe paths, limits decompression, bounds XML depth/node count, and rejects entity declarations. Remote images, embedded scripts, macros and external document relationships are not executed or fetched. Web/mail links are opened only when clicked.

## Privacy and file access

- Document contents stay local. No analytics or content network requests are implemented.
- History contains filenames, paths, security-scoped access bookmarks, last-opened dates, pin flags, and reading metadata, not PDF contents. Legacy recent files migrate once from UserDefaults. Removing history or clearing recents never deletes the document.
- Security-scoped access remains active while a document is open, including during background loading; closing a tab releases it after outstanding reads finish.
- Recent files are resolved through bookmarks. If a file moved, disappeared, or needs access again, use **Open** to select it again. Bookmarks are refreshed after successful loading.
- The app remembers PDF page, PDF-space position, scroll offset, zoom, fit mode, Reading Mode, sidebar visibility, page layout, and page bookmarks in a local SwiftData store. It opens Home instead of reopening tabs. Resume restores the last document on demand. Exact scroll offsets are reused at the same viewport size; a PDF-page coordinate anchor is used when the window size changes. A changed PDF is clamped to its current page count.

## Limits and fidelity

- **Scanned PDFs need an existing OCR text layer to be searchable. Viewer does not perform OCR.** Passwords are used only to unlock the current document and are not saved.
- Word is a reflowed reader, not an editor or an exact Word layout engine. Page dimensions, headers/footers, page breaks, custom fonts, floating-object positioning, comments, notes, equations, fields, revisions and complex drawings may be simplified or omitted. Reading notes explain detected limitations. For authoritative layout, use Word.
- Word lists support basic decimal/bullet presentation. Custom starts/restarts, numbering overrides, alphabetic/Roman formats and style inheritance may be simplified. Nested tables, merged cells, table images and rich cell formatting are limited; cell text remains readable.
- Markdown is a practical subset, not a complete CommonMark/GFM implementation. Images show descriptive text, HTML is not executed, and local/relative links are disabled. Reference definitions, task-list controls, escaped pipes in tables, complex multiline list items, and rich formatting within table cells are limited. Code has monospaced presentation, not syntax highlighting. Very long code lines wrap.
- Markdown is limited to 16 MiB and must be UTF-8 or BOM-marked UTF-16. DOCX is limited to 128 MiB compressed, 64 MiB per entry, 256 MiB total declared expanded content, fewer than 10,000 entries, 300,000 XML nodes, and 100 levels of XML nesting. Images above 40 megapixels are replaced with a notice. ZIP64 and non-stored/non-deflate compression are unsupported.
- Text readers materialize parsed content and attributed text in memory. They are not streaming renderers; very large documents can take time to lay out after loading. PDFKit is used for large PDFs rather than rasterizing all pages in advance.

## Validation

See `TESTING.md` for observed results and the remaining manual release checklist. This is a functional local release candidate, not a claim that every macOS version, arbitrary Word document, or distribution workflow has been certified.

## Annotation and Apple Pencil behavior

Open **Markup (⇧⌘M)** to display the drawing tools. Hiding Markup returns to text selection. Select text and use Highlight Selected Text to create a highlight. Pen draws solid ink; Marker draws translucent strokes and also works on scans. Ten one-click color swatches plus a custom color picker are available in normal and Reading Mode, with Fine, Medium, Bold, and Thick widths. Pen and Marker keep independent colors. Choosing a swatch while Select or Eraser is active switches back to Pen. Ink uses midpoint curves for smoother pointer tracking, with the same curve geometry in the preview and committed PDF annotation. Annotations are PDF-native, with undo/redo and unsaved-change prompts on tab close, window close, and quit. **Save (⌘S)** writes changes to the original PDF; **Save Annotated Copy (⇧⌘S)** preserves the original and writes a separate file. Originals are only rewritten when you choose Save. PDF annotation permissions are respected.

Pinch on the trackpad or hold ⌘ and scroll to zoom at the pointer while Pen, Marker, or Eraser is selected. A pinch that begins during a pen or marker stroke finishes the stroke at the last drawing point. The selected tool stays active.

Taps leave dots, and strokes include the final pointer position. Leaving and re-entering a page starts a separate segment. Drawing uses a temporary preview and commits one annotation on release. Escape cancels the current stroke. Each open document keeps its own stroke width.

Choose **Eraser** beside Marker, then click or drag over ink or highlights to remove whole annotations, including annotations in reopened PDFs. Each drag is one undo step (**⌘Z**; redo with **⇧⌘Z**). Press **Escape** before releasing to cancel the erase. Save Copy preserves the result without overwriting the original. The eraser does not remove original page text, images, links, or locked annotations; partial-stroke/pixel erasing is not supported.

This is a macOS app. Standard pointer drawing is compatible in principle with Apple Pencil used through [Sidecar](https://support.apple.com/en-us/102597), which Apple documents as providing Pencil input to Mac apps. Sidecar hardware testing remains pending. There is no native iPadOS target, PencilKit canvas, pressure/tilt rendering, or custom Pencil double-tap/squeeze behavior in this release.

## History implementation

`DocumentHistoryEntry` conforms explicitly to SwiftData's public `PersistentModel` protocol with Observation support. This is the equivalent storage plumbing normally generated by `@Model`, used here because the installed command-line toolchain lacks the SwiftData macro plugin. The app uses a local ModelContainer with CloudKit disabled. It checkpoints changed reading state once per second for visible PDF views, plus tab switches, Home, loss of window focus, close and quit. Unchanged checkpoints cause no database writes. A crash can lose the latest second of position changes; annotations still require Save or Save Copy.

Missing or inaccessible files retain history and offer Locate File. Reauthorization updates the same history ID, preserves reading position, refreshes access bookmarks, and merges a duplicate path entry. Storage failures are shown on Home without resetting or deleting the history database.

See `RELEASE.md` for local packaging and the remaining public-release gates.

## Resume and restoring access

Resume switches directly to an already-open document, preserving its live position and annotations. Closed documents use the latest stored security-scoped bookmark. Stale bookmarks are renewed while their file scope is active. If a bookmark is missing or invalid, Viewer tries the saved path using permissions it already has; it never bypasses the sandbox.

If **Restore Document Access** appears, choose **Locate File…**, select the same document, and click **Open**. The history ID, pins and reading position are retained. A genuinely moved or deleted file cannot be reopened until located or restored.

The downloadable local build uses ad-hoc signing. Its code-signing identity changes when the app is rebuilt, so macOS may require access to be granted again after an update. A stable developer signing identity is required to validate persistent access across app updates; this release does not claim to eliminate that OS requirement. See RELEASE.md.

## Quick Share

Use the share icon in the reader toolbar, Continue Reading card, or document row to open the native macOS share picker. Available destinations depend on installed services, including AirDrop and compatible sharing extensions. This is macOS sharing, not a Google/Android Quick Share implementation.

PDF, Markdown, and Word files are shared as private temporary copies. Sharing an open PDF includes visible edits even after Save Annotated Copy. It leaves the save status and original file unchanged. File copying runs off the main thread. Copies passed to the system remain temporarily available for clipboard and delayed extension reads; copies older than 24 hours are cleaned on the next share preparation. A missing or inaccessible history item offers Locate File.

### Saving to the original PDF

Use **Save** in the annotation bar or **⌘S** to update the opened PDF. Save Copy is under the adjacent menu and in the File menu. Closing an edited PDF offers Save, Cancel, Discard, and Save Copy.

New file bookmarks retain the access macOS grants when opening a document. An older read-only grant may require the native Save panel once: keep the original filename to update it. A successful renewed grant is kept for the tab and recorded in history. File permission errors leave your edits unsaved.

Saving coordinates with other macOS document apps and atomically replaces the original. Viewer compares a SHA-256 digest of the current file with the bytes originally loaded (or last saved). If another app changed it, Viewer offers Save Copy instead of overwriting that version. Reading uses a stable in-memory PDF snapshot so replacing the source cannot invalidate lazy page reads. Large PDFs therefore need memory for their source bytes in addition to PDFKit's rendering caches.

The live pen uses a dedicated vector sublayer, separate from AppKit’s backing-store contents, at the window’s backing resolution, updating its pixel density when moved between Retina and standard displays without changing stroke widths or geometry. Pointer events publish the live path directly, without waiting for a view redraw. It remains visible until PDFKit acknowledges rendering the stroke area, including all intersecting tiles; starting another stroke preserves earlier pending strokes. Pointer-up no longer forces a full-view synchronous redraw. On-screen smoothness and translucent marker handoff still need verification on the target Mac.
