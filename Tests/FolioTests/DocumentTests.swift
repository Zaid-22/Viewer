#if !FOLIO_STANDALONE_TESTS
import XCTest
#endif
import AppKit
import PDFKit
#if !FOLIO_STANDALONE_TESTS
@testable import Folio
#endif

final class DocumentTests: XCTestCase {
    private var fixtureRoot: URL {
        #if !FOLIO_STANDALONE_TESTS
        if let bundled = Bundle(for: DocumentTests.self).url(forResource: "Fixtures", withExtension: nil) { return bundled }
        #endif
        return URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures")
    }
    private func fixture(_ name: String) -> URL { fixtureRoot.appendingPathComponent(name) }
    private let style = ReadingStyle(size: 16, serif: false, spacing: 4)

    func testDocumentKindsAreCaseInsensitive() throws {
        XCTAssertEqual(try DocumentKind(url: URL(fileURLWithPath: "/file.PDF")), .pdf)
        XCTAssertEqual(try DocumentKind(url: fixture("Welcome.md")), .markdown)
        XCTAssertEqual(try DocumentKind(url: fixture("Long-Technical.markdown")), .markdown)
        XCTAssertEqual(try DocumentKind(url: fixture("Formatted.docx")), .word)
        XCTAssertThrowsError(try DocumentKind(url: fixture("Unsupported.txt")))
    }
    func testMarkdownStructure() {
        let parsed = MarkdownParser.parse("# Title\n\n## Details\n\n- One\n  - Two\n\n> Quote\n\n```swift\nlet x = 1\n```\n\n| A | B |\n| --- | --- |\n| 1 | 2 |")
        XCTAssertEqual(parsed.blocks.count, 7)
        if case .heading(1) = parsed.blocks[0].kind {} else { XCTFail("Missing heading") }
        if case .list("•", 1) = parsed.blocks[3].kind {} else { XCTFail("Missing nested list") }
        if case .code = parsed.blocks[5].kind { XCTAssertEqual(parsed.blocks[5].text, "let x = 1") } else { XCTFail("Missing code") }
        if case .table(let rows) = parsed.blocks[6].kind { XCTAssertEqual(rows, [["A","B"],["1","2"]]) } else { XCTFail("Missing table") }
    }
    func testSetextHeadingsAndUnterminatedFence() {
        let parsed = MarkdownParser.parse("Title\n===\n\n```\nliteral **code**")
        XCTAssertEqual(parsed.blocks.count, 2)
        if case .heading(1) = parsed.blocks[0].kind {} else { XCTFail() }
        XCTAssertEqual(parsed.blocks[1].text, "literal **code**")
    }
    func testMarkdownInlineFormatting() {
        let rendered = RichTextRenderer.render(MarkdownParser.parse("# Title\n\n**bold** and *italic* with `code` and [link](https://example.com)"), style: style)
        XCTAssertFalse(rendered.text.string.contains("**"))
        XCTAssertEqual(rendered.headings.first?.title, "Title")
        let boldRange = (rendered.text.string as NSString).range(of: "bold")
        let font = rendered.text.attribute(.font, at: boldRange.location, effectiveRange: nil) as! NSFont
        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.bold))
        let codeRange = (rendered.text.string as NSString).range(of: "code")
        let codeFont = rendered.text.attribute(.font, at: codeRange.location, effectiveRange: nil) as! NSFont
        XCTAssertTrue(codeFont.isFixedPitch)
        let linkRange = (rendered.text.string as NSString).range(of: "link")
        XCTAssertNotNil(rendered.text.attribute(.link, at: linkRange.location, effectiveRange: nil))
    }
    func testMarkdownSourceAndUnsafeLinks() {
        let source = "# Raw\n\n[unsafe](file:///etc/passwd)"
        let rich = MarkdownParser.parse(source)
        XCTAssertEqual(RichTextRenderer.render(rich, style: style, source: true).text.string, source)
        let rendered = RichTextRenderer.render(rich, style: style)
        let range = (rendered.text.string as NSString).range(of: "unsafe")
        XCTAssertNil(rendered.text.attribute(.link, at: range.location, effectiveRange: nil))
    }
    func testLongMarkdown() throws {
        let loaded = try DocumentLoader.load(url: fixture("Long-Technical.markdown"), kind: .markdown, style: style)
        XCTAssertGreaterThan(loaded.rendered!.headings.count, 1000)
        XCTAssertGreaterThan(loaded.rendered!.text.length, 300_000)
    }
    func testWordFormattingAndStructure() throws {
        let rich = try DOCXParser.parse(url: fixture("Formatted.docx"))
        XCTAssertTrue(rich.blocks.contains { if case .heading(1) = $0.kind { return true }; return false })
        XCTAssertTrue(rich.blocks.flatMap(\.runs).contains { $0.text == "bold text" && $0.bold })
        XCTAssertTrue(rich.blocks.flatMap(\.runs).contains { $0.text == "italic text" && $0.italic })
        XCTAssertTrue(rich.blocks.flatMap(\.runs).contains { $0.link?.host == "www.apple.com" })
        XCTAssertTrue(rich.blocks.contains { if case .list("2.", 0) = $0.kind { return true }; return false })
        XCTAssertTrue(rich.blocks.contains { if case .table(let rows) = $0.kind { return rows.count == 2 }; return false })
        XCTAssertTrue(rich.blocks.contains { if case .image(let data) = $0.kind { return !data.isEmpty }; return false })
        XCTAssertFalse(rich.warnings.isEmpty)
    }
    func testWordRenderingIncludesImageAndNativeTable() throws {
        let loaded = try DocumentLoader.load(url: fixture("Formatted.docx"), kind: .word, style: style)
        let text = loaded.rendered!.text
        var attachments = 0, tableCells = 0
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attrs, _, _ in
            if attrs[.attachment] != nil { attachments += 1 }
            if let paragraph = attrs[.paragraphStyle] as? NSParagraphStyle, !paragraph.textBlocks.isEmpty { tableCells += 1 }
        }
        XCTAssertEqual(attachments, 1); XCTAssertGreaterThanOrEqual(tableCells, 4)
    }
    func testStoredZIP() throws { XCTAssertFalse(try DOCXParser.parse(url: fixture("Stored.docx")).blocks.isEmpty) }
    func testInvalidWordFilesFailClearly() {
        for file in ["Corrupt.docx", "Missing-Body.docx", "Malformed-XML.docx", "Unsafe-Path.docx", "Entities.docx"] {
            XCTAssertThrowsError(try DOCXParser.parse(url: fixture(file)), file)
        }
    }
    func testTruncatedZIPNeverCrashes() throws {
        let data = try Data(contentsOf: fixture("Formatted.docx"))
        for length in [0, 1, 21, 22, 64, data.count - 1, data.count / 2] {
            XCTAssertThrowsError(try ZIPArchive(data: data.prefix(length)))
        }
    }
    func testZIPIntegrityCheck() throws {
        var data = try Data(contentsOf: fixture("Stored.docx"))
        let needle = Data("Welcome to Word reading".utf8)
        let range = try XCTUnwrap(data.range(of: needle)); data[range.lowerBound] ^= 1
        let archive = try ZIPArchive(data: data)
        XCTAssertThrowsError(try archive.read("word/document.xml"))
    }
    func testMissingAndInvalidEncoding() {
        XCTAssertThrowsError(try DocumentLoader.load(url: fixture("Missing.md"), kind: .markdown, style: style))
        XCTAssertThrowsError(try DocumentLoader.load(url: fixture("Invalid-UTF8.md"), kind: .markdown, style: style))
    }
    func testSearchablePDF() throws {
        let loaded = try DocumentLoader.load(url: fixture("Searchable.pdf"), kind: .pdf, style: style)
        let pdf = try XCTUnwrap(loaded.pdf)
        XCTAssertEqual(pdf.pageCount, 3)
        XCTAssertFalse(pdf.findString("Searchable", withOptions: .caseInsensitive).isEmpty)
        let outlined = try XCTUnwrap(PDFDocument(url: fixture("Outlined.pdf")))
        XCTAssertEqual(outlined.outlineRoot?.numberOfChildren, 3)
    }
    func testLargePDF() throws {
        let pdf = try XCTUnwrap(DocumentLoader.load(url: fixture("Large.pdf"), kind: .pdf, style: style).pdf)
        XCTAssertEqual(pdf.pageCount, 500)
        XCTAssertTrue(pdf.page(at: 499)?.string?.contains("Page 500") == true)
    }
    func testScannedPDFHasNoSearchableText() throws {
        let pdf = try XCTUnwrap(DocumentLoader.load(url: fixture("Scanned.pdf"), kind: .pdf, style: style).pdf)
        XCTAssertEqual(pdf.pageCount, 1)
        XCTAssertTrue(pdf.findString("Scanned", withOptions: .caseInsensitive).isEmpty)
    }
    func testLockedPDF() throws {
        let pdf = try XCTUnwrap(DocumentLoader.load(url: fixture("Locked.pdf"), kind: .pdf, style: style).pdf)
        XCTAssertTrue(pdf.isLocked); XCTAssertFalse(pdf.unlock(withPassword: "wrong")); XCTAssertTrue(pdf.unlock(withPassword: "folio"))
    }
    func testUnicodeSearchUsesUTF16Ranges() {
        let text = "📚 Café cafe CAFÉ"
        let ranges = TextReaderController.findRanges("cafe", in: text)
        XCTAssertEqual(ranges.count, 3)
        XCTAssertEqual((text as NSString).substring(with: ranges[0]), "Café")
        XCTAssertTrue(TextReaderController.findRanges("", in: text).isEmpty)
        XCTAssertEqual(TextReaderController.findRanges("aa", in: "aaaa").count, 2)
    }
    @MainActor func testTabLifecycleAndDuplicateOpening() async throws {
        let workspace = Workspace(recents: RecentDocuments(defaults: UserDefaults(suiteName: "ViewerTests.\(UUID())")!))
        XCTAssertEqual(workspace.tabs.count, 1)
        workspace.open(fixture("Welcome.md"))
        XCTAssertEqual(workspace.tabs.count, 1)
        let first = try XCTUnwrap(workspace.active)
        workspace.open(fixture("Welcome.md")); XCTAssertEqual(workspace.tabs.count, 1)
        workspace.newTab(); XCTAssertEqual(workspace.tabs.count, 2)
        workspace.open(fixture("Searchable.pdf")); XCTAssertEqual(workspace.tabs.count, 2)
        for _ in 0..<100 where workspace.tabs.contains(where: \.loading) { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertNotNil(first.text); XCTAssertNotNil(workspace.active?.pdf)
        workspace.selectedID = first.id
        let retainedView = first.text?.scrollView
        workspace.selectTab(1); workspace.selectTab(-1)
        XCTAssertTrue(workspace.active?.text?.scrollView === retainedView)
        workspace.close(first.id); XCTAssertEqual(workspace.tabs.count, 1)
        workspace.close(workspace.tabs[0].id); XCTAssertNil(workspace.active?.url)
    }
    @MainActor func testPDFNavigationAndZoom() throws {
        let pdf = try XCTUnwrap(PDFDocument(url: fixture("Outlined.pdf")))
        let reader = PDFReaderController(document: pdf, continuous: true)
        defer { reader.stop() }
        XCTAssertEqual(reader.outline.count, 3)
        reader.go(to: reader.outline[2]); XCTAssertEqual(pdf.index(for: reader.view.currentPage!), 2)
        reader.view.frame = NSRect(x: 0, y: 0, width: 700, height: 700)
        reader.go(to: 999); XCTAssertEqual(pdf.index(for: reader.view.currentPage!), 2)
        reader.go(to: -1); XCTAssertEqual(pdf.index(for: reader.view.currentPage!), 0)
        reader.go(to: Int.max); XCTAssertEqual(pdf.index(for: reader.view.currentPage!), 2)
        reader.go(to: Int.min); XCTAssertEqual(pdf.index(for: reader.view.currentPage!), 0)
        reader.changeMode(false); XCTAssertEqual(reader.view.displayMode, .singlePage)
        reader.fitWidth(); XCTAssertGreaterThan(reader.view.scaleFactor, 0)
        let scale = reader.view.scaleFactor; reader.zoomBy(1.15); XCTAssertGreaterThan(reader.view.scaleFactor, scale)
    }
    @MainActor func testRecentPinningAndPreferences() throws {
        let suite = "FolioTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let recents = RecentDocuments(defaults: defaults)
        recents.record(fixture("Welcome.md"), kind: .markdown)
        recents.record(fixture("Welcome.md"), kind: .markdown)
        XCTAssertEqual(recents.items.count, 1)
        recents.togglePin(recents.items[0]); recents.clearUnpinned(); XCTAssertEqual(recents.items.count, 1)
        recents.remove(recents.items[0]); XCTAssertTrue(recents.items.isEmpty)
        let preferences = Preferences(defaults: defaults); preferences.fontSize = 20; preferences.appearance = "dark"
        let restored = Preferences(defaults: defaults); XCTAssertEqual(restored.fontSize, 20); XCTAssertEqual(restored.appearance, "dark")
    }
    @MainActor func testTextReaderSearchAndResize() async throws {
        let loaded = try DocumentLoader.load(url: fixture("Welcome.md"), kind: .markdown, style: style)
        let reader = TextReaderController(document: loaded.rich!, rendered: loaded.rendered!, style: style)
        defer { reader.stop() }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.contentView = reader.scrollView
        reader.scrollView.layoutSubtreeIfNeeded()
        reader.textView.layoutManager?.ensureLayout(for: reader.textView.textContainer!)
        XCTAssertGreaterThan(reader.textView.frame.width, 400)
        XCTAssertGreaterThan(reader.textView.layoutManager!.usedRect(for: reader.textView.textContainer!).height, 500)
        var previousY: CGFloat = -1
        for heading in reader.headings {
            let glyphs = reader.textView.layoutManager!.glyphRange(forCharacterRange: heading.range, actualCharacterRange: nil)
            let rect = reader.textView.layoutManager!.boundingRect(forGlyphRange: glyphs, in: reader.textView.textContainer!)
            XCTAssertGreaterThan(rect.minY, previousY)
            previousY = rect.minY
        }
        reader.search("reading")
        for _ in 0..<100 where reader.searching { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertGreaterThan(reader.matchCount, 2)
        reader.nextMatch(); XCTAssertEqual(reader.matchIndex, 2)
        reader.search(""); XCTAssertEqual(reader.matchCount, 0)
        window.setContentSize(NSSize(width: 480, height: 520))
        reader.scrollView.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(reader.textView.textContainer!.containerSize.width, 300)
        XCTAssertTrue(reader.textView.textContainer!.containerSize.width <= 480)
        reader.toggleSource()
        for _ in 0..<100 where reader.textView.string != loaded.rich!.source! { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertEqual(reader.textView.string, loaded.rich!.source!)
        reader.toggleSource()
        for _ in 0..<100 where reader.headings.isEmpty { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertFalse(reader.headings.isEmpty)
    }
    func testPermissionAndOversizeFailures() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("FolioTests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let inaccessible = directory.appendingPathComponent("private.md")
        try Data("Private".utf8).write(to: inaccessible)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: inaccessible.path)
        XCTAssertThrowsError(try DocumentLoader.load(url: inaccessible, kind: .markdown, style: style))
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: inaccessible.path)
        let large = directory.appendingPathComponent("large.md")
        FileManager.default.createFile(atPath: large.path, contents: nil)
        let handle = try FileHandle(forWritingTo: large)
        try handle.truncate(atOffset: 17 * 1024 * 1024); try handle.close()
        XCTAssertThrowsError(try DocumentLoader.load(url: large, kind: .markdown, style: style))
        let invalidPDF = directory.appendingPathComponent("invalid.pdf")
        try Data("not a PDF".utf8).write(to: invalidPDF)
        XCTAssertThrowsError(try DocumentLoader.load(url: invalidPDF, kind: .pdf, style: style))
    }
    @MainActor func testClosingLoadingTabIsSafe() async throws {
        let workspace = Workspace(recents: RecentDocuments(defaults: UserDefaults(suiteName: "ViewerTests.\(UUID())")!))
        workspace.open(fixture("Long-Technical.markdown"))
        let id = workspace.active!.id
        workspace.close(id)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(workspace.tabs.count, 1)
        XCTAssertNil(workspace.active?.url)
        XCTAssertNil(workspace.active?.text)
    }

    @MainActor func testHistoryPersistsAllReadingSettings() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = directory.appendingPathComponent("History.store")
        let suite = "ViewerHistoryTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var state = PDFReadingState()
        state.page = 2; state.x = 43.25; state.y = 514.75; state.scale = 1.75
        state.fit = "custom"; state.layout = "twoUpContinuous"; state.readingMode = true; state.sidebarVisible = false
        state.scrollX = 24; state.scrollY = 624.5; state.viewportWidth = 700; state.viewportHeight = 600; state.bookmarks = [0, 2]
        let id: String
        do {
            let history = RecentDocuments(defaults: defaults, storeURL: store)
            id = try XCTUnwrap(history.record(fixture("Searchable.pdf"), kind: .pdf))
            history.update(id, state: state, pageCount: 3)
            history.togglePin(try XCTUnwrap(history.items.first))
        }
        let reopened = RecentDocuments(defaults: defaults, storeURL: store)
        XCTAssertEqual(reopened.items.count, 1)
        let item = try XCTUnwrap(reopened.item(id: id))
        XCTAssertEqual(item.readingState, state); XCTAssertEqual(item.pageCount, 3); XCTAssertTrue(item.pinned)
        let workspace = Workspace(recents: reopened)
        XCTAssertTrue(workspace.showingHome); XCTAssertNil(workspace.active?.url)
    }
    @MainActor func testHistoryReauthorizationAndRemovalPreserveOriginal() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let old = directory.appendingPathComponent("old.pdf"), moved = directory.appendingPathComponent("moved.pdf")
        try FileManager.default.copyItem(at: fixture("Searchable.pdf"), to: old)
        let history = RecentDocuments(defaults: UserDefaults(suiteName: "ViewerTests.\(UUID())")!)
        let id = try XCTUnwrap(history.record(old, kind: .pdf))
        var state = PDFReadingState(); state.page = 2
        history.update(id, state: state, pageCount: 3)
        try FileManager.default.moveItem(at: old, to: moved)
        history.record(moved, kind: .pdf)
        history.record(moved, kind: .pdf, replacingID: id)
        XCTAssertEqual(history.items.count, 1)
        let entry = try XCTUnwrap(history.items.first)
        XCTAssertEqual(entry.id, id); XCTAssertEqual(entry.path, moved.path); XCTAssertEqual(entry.readingState?.page, 2)
        history.remove(entry)
        XCTAssertTrue(history.items.isEmpty); XCTAssertTrue(FileManager.default.fileExists(atPath: moved.path))
        XCTAssertEqual(try Data(contentsOf: moved), try Data(contentsOf: fixture("Searchable.pdf")))
    }
    @MainActor func testResumeReusesOpenTabWithoutResolvingBookmark() async throws {
        var resolves = 0
        let access = FileBookmarks(create: { _ in Data([1]) }, resolve: { _ in resolves += 1; throw ReaderError.permission })
        let defaults = UserDefaults(suiteName: "ViewerResumeTests.\(UUID())")!
        let history = RecentDocuments(defaults: defaults, bookmarks: access)
        let workspace = Workspace(recents: history)
        workspace.open(fixture("Searchable.pdf"))
        for _ in 0..<100 where workspace.active?.loading == true { try await Task.sleep(for: .milliseconds(20)) }
        let tab = try XCTUnwrap(workspace.active)
        let reader = try XCTUnwrap(tab.pdf)
        reader.go(to: 2)
        let recent = try XCTUnwrap(history.items.first)
        workspace.home(); workspace.reopen(recent)
        XCTAssertEqual(resolves, 0); XCTAssertNil(workspace.missingItem)
        XCTAssertEqual(workspace.active?.id, tab.id); XCTAssertTrue(workspace.active?.pdf === reader)
        XCTAssertEqual(reader.page, 2); XCTAssertFalse(workspace.showingHome)
        tab.close()
    }

    @MainActor func testResumeFallbackWithInvalidOrMissingBookmark() throws {
        for missing in [false, true] {
            let access = FileBookmarks(create: { _ in if missing { throw ReaderError.permission }; return Data([0xFF]) }, resolve: { _ in throw ReaderError.permission })
            let history = RecentDocuments(defaults: UserDefaults(suiteName: "ViewerFallbackTests.\(UUID())")!, bookmarks: access)
            let id = try XCTUnwrap(history.record(fixture("Searchable.pdf"), kind: .pdf))
            var state = PDFReadingState(); state.page = 2
            history.update(id, state: state, pageCount: 3)
            let item = try XCTUnwrap(history.item(id: id))
            XCTAssertEqual(try history.resolve(item).standardizedFileURL, fixture("Searchable.pdf").standardizedFileURL)
            XCTAssertEqual(history.item(id: id)?.readingState, state)
            XCTAssertEqual(history.items.count, 1)
        }
    }

    @MainActor func testStaleBookmarkRefreshPersistsMovedPathAndReadingState() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ViewerBookmark-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let old = directory.appendingPathComponent("old.pdf"), moved = directory.appendingPathComponent("moved.pdf")
        try FileManager.default.copyItem(at: fixture("Searchable.pdf"), to: old)
        var fresh = false
        var resolvedData: [Data] = []
        let access = FileBookmarks(create: { _ in Data([fresh ? 2 : 1]) }, resolve: { data in
            resolvedData.append(data); return (moved, data == Data([1]))
        })
        let defaults = UserDefaults(suiteName: "ViewerStaleTests.\(UUID())")!
        let store = directory.appendingPathComponent("History.store")
        let history = RecentDocuments(defaults: defaults, storeURL: store, bookmarks: access)
        let id = try XCTUnwrap(history.record(old, kind: .pdf))
        var state = PDFReadingState(); state.page = 2; state.scale = 1.7; state.bookmarks = [1]
        history.update(id, state: state, pageCount: 3)
        history.togglePin(try XCTUnwrap(history.item(id: id)))
        let snapshot = try XCTUnwrap(history.item(id: id))
        try FileManager.default.moveItem(at: old, to: moved); fresh = true
        XCTAssertEqual(try history.resolve(snapshot), moved)
        XCTAssertEqual(try history.resolve(snapshot), moved) // Old Home snapshot must use renewed data.
        XCTAssertEqual(resolvedData, [Data([1]), Data([2])])
        let reopened = RecentDocuments(defaults: defaults, storeURL: store, bookmarks: access)
        let item = try XCTUnwrap(reopened.item(id: id))
        XCTAssertEqual(item.path, moved.standardizedFileURL.path); XCTAssertEqual(item.bookmark, Data([2]))
        XCTAssertEqual(item.readingState, state); XCTAssertTrue(item.pinned)
        XCTAssertEqual(try Data(contentsOf: moved), try Data(contentsOf: fixture("Searchable.pdf")))
    }

    @MainActor func testReauthorizationRefreshesAlreadyOpenHistoryEntry() async throws {
        var version: UInt8 = 1
        let access = FileBookmarks(create: { _ in Data([version]) }, resolve: { _ in throw ReaderError.permission })
        let history = RecentDocuments(defaults: UserDefaults(suiteName: "ViewerRenewTests.\(UUID())")!, bookmarks: access)
        let workspace = Workspace(recents: history)
        workspace.open(fixture("Searchable.pdf"))
        for _ in 0..<100 where workspace.active?.loading == true { try await Task.sleep(for: .milliseconds(20)) }
        let tab = try XCTUnwrap(workspace.active), id = try XCTUnwrap(tab.historyID)
        let reader = try XCTUnwrap(tab.pdf)
        reader.go(to: 2); version = 2
        workspace.open(fixture("Searchable.pdf"), historyID: id)
        XCTAssertEqual(workspace.active?.id, tab.id); XCTAssertEqual(reader.page, 2)
        XCTAssertEqual(history.item(id: id)?.bookmark, Data([2]))
        tab.close()
    }

    @MainActor func testResumeClosedDocumentFromPersistentHistory() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ViewerResumeRestart-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let defaults = UserDefaults(suiteName: "ViewerRestartTests.\(UUID())")!
        let store = directory.appendingPathComponent("History.store")
        let first = Workspace(recents: RecentDocuments(defaults: defaults, storeURL: store))
        first.open(fixture("Searchable.pdf"))
        for _ in 0..<100 where first.active?.loading == true { try await Task.sleep(for: .milliseconds(20)) }
        let tab = try XCTUnwrap(first.active), id = try XCTUnwrap(tab.historyID)
        var state = PDFReadingState(); state.page = 2; state.scale = 1.4; state.fit = "custom"; state.bookmarks = [0, 2]
        try XCTUnwrap(tab.pdf).restore(state)
        first.close(tab.id)
        let history = RecentDocuments(defaults: defaults, storeURL: store)
        let second = Workspace(recents: history)
        second.reopen(try XCTUnwrap(history.item(id: id)))
        for _ in 0..<100 where second.active?.loading == true { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNil(second.missingItem); XCTAssertNil(second.active?.error)
        XCTAssertEqual(second.active?.historyID, id)
        XCTAssertEqual(second.active?.pdf?.readingState(), state)
        second.active?.close()
    }

    @MainActor func testResumeMissingAndDeniedFilesKeepHistory() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ViewerDenied-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("private.pdf")
        try FileManager.default.copyItem(at: fixture("Searchable.pdf"), to: file)
        let access = FileBookmarks(create: { _ in Data([1]) }, resolve: { _ in throw ReaderError.permission })
        let history = RecentDocuments(defaults: UserDefaults(suiteName: "ViewerDeniedTests.\(UUID())")!, bookmarks: access)
        let id = try XCTUnwrap(history.record(file, kind: .pdf))
        let item = try XCTUnwrap(history.item(id: id))
        let workspace = Workspace(recents: history)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        workspace.reopen(item)
        XCTAssertEqual(workspace.missingItem?.id, id); XCTAssertTrue(workspace.reopenMessage.contains("grant access"))
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        try FileManager.default.removeItem(at: file)
        workspace.reopen(item)
        XCTAssertEqual(workspace.missingItem?.id, id); XCTAssertTrue(workspace.reopenMessage.contains("could not be found"))
        XCTAssertEqual(history.items.count, 1)
    }

    @MainActor func testAnnotationUndoExportAndOriginalProtection() throws {
        let pdf = try XCTUnwrap(PDFDocument(url: fixture("Searchable.pdf")))
        let reader = PDFReaderController(document: pdf, continuous: true)
        defer { reader.stop() }
        let page = try XCTUnwrap(pdf.page(at: 0))
        let count = page.annotations.count
        reader.addInk(points: [NSPoint(x: 40, y: 80), NSPoint(x: 90, y: 110)], on: page)
        XCTAssertEqual(page.annotations.count, count + 1); XCTAssertTrue(reader.hasUnsavedAnnotations)
        reader.undoAnnotation(); XCTAssertEqual(page.annotations.count, count); XCTAssertFalse(reader.hasUnsavedAnnotations)
        reader.redoAnnotation(); XCTAssertEqual(page.annotations.count, count + 1)
        let selected = try XCTUnwrap(pdf.findString("Searchable", withOptions: .caseInsensitive).first)
        reader.view.setCurrentSelection(selected, animate: false)
        XCTAssertTrue(reader.highlightSelection())
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent("Annotated-\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: destination) }
        let originalData = try Data(contentsOf: fixture("Searchable.pdf"))
        XCTAssertThrowsError(try reader.saveCopy(to: fixture("Searchable.pdf"), original: fixture("Searchable.pdf")))
        try reader.saveCopy(to: destination, original: fixture("Searchable.pdf"))
        let saved = try XCTUnwrap(PDFDocument(url: destination))
        XCTAssertEqual(saved.page(at: 0)?.annotations.count, page.annotations.count)
        XCTAssertFalse(reader.hasUnsavedAnnotations)
        XCTAssertEqual(try Data(contentsOf: fixture("Searchable.pdf")), originalData)
        reader.undoAnnotation(); XCTAssertTrue(reader.hasUnsavedAnnotations)
        reader.redoAnnotation(); XCTAssertFalse(reader.hasUnsavedAnnotations)
    }
    @MainActor func testLockedPDFCannotBeAnnotated() throws {
        let pdf = try XCTUnwrap(PDFDocument(url: fixture("Locked.pdf")))
        let reader = PDFReaderController(document: pdf, continuous: true)
        defer { reader.stop() }
        XCTAssertFalse(reader.allowsAnnotations); XCTAssertFalse(reader.highlightSelection())
    }
    @MainActor func testPendingRestoreAndBookmarks() throws {
        let pdf = try XCTUnwrap(PDFDocument(url: fixture("Searchable.pdf")))
        let reader = PDFReaderController(document: pdf, continuous: true)
        defer { reader.stop() }
        var state = PDFReadingState(); state.page = 2; state.scale = 1.8; state.x = 55; state.y = 400
        state.fit = "custom"; state.layout = "twoUp"; state.readingMode = true; state.sidebarVisible = false; state.bookmarks = [0, 2]
        reader.restore(state)
        XCTAssertEqual(reader.readingState(), state)
        XCTAssertTrue(reader.readingMode); XCTAssertFalse(reader.sidebarVisible)
        reader.page = 3; reader.toggleBookmark(); XCTAssertEqual(reader.bookmarkedPages, [0])
        reader.toggleBookmark(); XCTAssertEqual(reader.bookmarkedPages, [0, 2])
        reader.setLayout("twoUpContinuous"); XCTAssertEqual(reader.view.displayMode, .twoUpContinuous)
        reader.setLayout("invalid"); XCTAssertEqual(reader.view.displayMode, .singlePageContinuous)
    }

    @MainActor func testExactScrollRestorationInWindow() throws {
        let first = PDFReaderController(document: try XCTUnwrap(PDFDocument(url: fixture("Searchable.pdf"))), continuous: true)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 600), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.contentView = first.view
        first.view.frame = NSRect(x: 0, y: 0, width: 700, height: 600)
        first.view.layoutSubtreeIfNeeded(); first.zoomBy(1.5); first.go(to: 2)
        first.view.layoutDocumentView()
        let scroll = try XCTUnwrap(first.view.documentView?.enclosingScrollView)
        scroll.contentView.scroll(to: NSPoint(x: 35, y: 900))
        scroll.reflectScrolledClipView(scroll.contentView)
        let state = first.readingState()
        first.stop()
        let second = PDFReaderController(document: try XCTUnwrap(PDFDocument(url: fixture("Searchable.pdf"))), continuous: false)
        defer { second.stop() }
        second.restore(state)
        window.contentView = second.view
        second.view.frame = NSRect(x: 0, y: 0, width: 700, height: 600)
        second.view.layoutSubtreeIfNeeded()
        let restored = second.readingState()
        XCTAssertEqual(restored.page, state.page)
        XCTAssertTrue(abs(restored.scale - state.scale) < 0.01)
        XCTAssertTrue(abs(restored.scrollX - state.scrollX) < 1)
        XCTAssertTrue(abs(restored.scrollY - state.scrollY) < 1)
        XCTAssertEqual(restored.layout, state.layout)
    }
    @MainActor func testLegacyHistoryMigrationAndMissingFile() throws {
        let suite = "ViewerMigrationTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let old = RecentDocument(name: "Gone.pdf", path: "/missing/Gone.pdf", bookmark: nil, opened: Date(), pinned: true, kind: .pdf)
        defaults.set(try JSONEncoder().encode([old]), forKey: "recentDocuments")
        let history = RecentDocuments(defaults: defaults)
        XCTAssertEqual(history.items.count, 1); XCTAssertTrue(history.items[0].pinned)
        let workspace = Workspace(recents: history)
        workspace.reopen(history.items[0])
        XCTAssertNotNil(workspace.missingItem); XCTAssertTrue(workspace.showingHome)
        XCTAssertEqual(history.items.count, 1)
    }

    @MainActor private func withPenReader(_ run: (PDFReaderController, PDFPage, (NSEvent.EventType, NSPoint) throws -> NSEvent) throws -> Void) throws {
        let pdf = try XCTUnwrap(PDFDocument(url: fixture("Searchable.pdf")))
        let page = try XCTUnwrap(pdf.page(at: 0))
        let reader = PDFReaderController(document: pdf, continuous: false)
        defer { reader.stop() }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 600), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.contentView = reader.view
        reader.view.layoutSubtreeIfNeeded(); reader.fitPage(); reader.view.layoutDocumentView()
        reader.annotationTool = .pen
        try run(reader, page) { type, location in
            let point = reader.view.convert(reader.view.convert(location, from: page), to: nil)
            return try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        }
    }

    @MainActor func testPenTapAndMouseUpEndpoint() throws {
        try withPenReader { reader, page, event in
            let before = page.annotations.count
            let start = NSPoint(x: 200, y: 300), end = NSPoint(x: 270, y: 340)
            reader.view.mouseDown(with: try event(.leftMouseDown, start))
            reader.view.mouseUp(with: try event(.leftMouseUp, start))
            XCTAssertEqual(page.annotations.count, before + 1)
            reader.view.mouseDown(with: try event(.leftMouseDown, start))
            reader.view.mouseDragged(with: try event(.leftMouseDragged, NSPoint(x: 220, y: 310)))
            reader.view.mouseUp(with: try event(.leftMouseUp, end))
            XCTAssertEqual(page.annotations.count, before + 2)
            XCTAssertTrue(page.annotations.last?.bounds.contains(end) == true)
            reader.undoAnnotation(); reader.undoAnnotation()
            XCTAssertEqual(page.annotations.count, before)
        }
    }

    @MainActor func testPenPreviewCancellationDoesNotMutatePDF() throws {
        try withPenReader { reader, page, event in
            let before = page.annotations.count
            reader.view.mouseDown(with: try event(.leftMouseDown, NSPoint(x: 200, y: 300)))
            reader.view.mouseDragged(with: try event(.leftMouseDragged, NSPoint(x: 250, y: 330)))
            XCTAssertEqual(page.annotations.count, before)
            XCTAssertFalse(reader.hasUnsavedAnnotations)
            reader.view.cancelOperation(nil)
            reader.view.mouseUp(with: try event(.leftMouseUp, NSPoint(x: 260, y: 340)))
            XCTAssertEqual(page.annotations.count, before)
            XCTAssertFalse(reader.canUndoAnnotation)
        }
    }

    @MainActor func testPenDoesNotBridgeOutsidePage() throws {
        try withPenReader { reader, page, event in
            reader.view.mouseDown(with: try event(.leftMouseDown, NSPoint(x: 200, y: 300)))
            reader.view.mouseDragged(with: try event(.leftMouseDragged, NSPoint(x: 220, y: 300)))
            reader.view.mouseDragged(with: try event(.leftMouseDragged, NSPoint(x: -20, y: 300)))
            reader.view.mouseDragged(with: try event(.leftMouseDragged, NSPoint(x: 220, y: 450)))
            reader.view.mouseUp(with: try event(.leftMouseUp, NSPoint(x: 240, y: 450)))
            XCTAssertEqual(page.annotations.last?.paths?.count, 2)
        }
    }

    @MainActor func testPenLongStrokeAndZoomCancellation() throws {
        try withPenReader { reader, page, event in
            let before = page.annotations.count
            reader.view.mouseDown(with: try event(.leftMouseDown, NSPoint(x: 100, y: 300)))
            for index in 1...2_000 {
                let point = NSPoint(x: 100 + Double(index) / 10, y: 300 + sin(Double(index) / 10) * 30)
                reader.view.mouseDragged(with: try event(.leftMouseDragged, point))
            }
            XCTAssertEqual(page.annotations.count, before)
            reader.view.mouseUp(with: try event(.leftMouseUp, NSPoint(x: 300, y: 300)))
            XCTAssertEqual(page.annotations.count, before + 1)
            reader.view.mouseDown(with: try event(.leftMouseDown, NSPoint(x: 200, y: 300)))
            reader.view.mouseDragged(with: try event(.leftMouseDragged, NSPoint(x: 250, y: 320)))
            reader.zoomBy(1.15)
            reader.view.mouseUp(with: try event(.leftMouseUp, NSPoint(x: 270, y: 340)))
            XCTAssertEqual(page.annotations.count, before + 1)
            reader.undoAnnotation(); XCTAssertEqual(page.annotations.count, before)
        }
    }

    @MainActor func testPenDotRendersAfterExport() throws {
        let pdf = PDFDocument(), page = PDFPage()
        page.setBounds(NSRect(x: 0, y: 0, width: 200, height: 200), for: .mediaBox)
        pdf.insert(page, at: 0)
        let reader = PDFReaderController(document: pdf, continuous: false)
        defer { reader.stop() }
        reader.addInk(points: [NSPoint(x: 100, y: 100)], on: page, color: .black, width: 6)
        let reopened = try XCTUnwrap(PDFDocument(data: try XCTUnwrap(pdf.dataRepresentation())))
        let exported = try XCTUnwrap(reopened.page(at: 0))
        XCTAssertEqual(exported.annotations.count, 1)
        let image = exported.thumbnail(of: NSSize(width: 200, height: 200), for: .mediaBox)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(image.tiffRepresentation)))
        var inkPixels = 0
        for x in (bitmap.pixelsWide / 2 - 8)...(bitmap.pixelsWide / 2 + 8) {
            for y in (bitmap.pixelsHigh / 2 - 8)...(bitmap.pixelsHigh / 2 + 8) {
                if let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), color.redComponent < 0.5, color.alphaComponent > 0.5 { inkPixels += 1 }
            }
        }
        XCTAssertGreaterThan(inkPixels, 4)
    }

    @MainActor func testStrokeWidthBelongsToEachDocument() throws {
        let first = PDFReaderController(document: PDFDocument(), continuous: true)
        let second = PDFReaderController(document: PDFDocument(), continuous: true)
        defer { first.stop(); second.stop() }
        first.strokeWidth = 4; second.strokeWidth = 1.5
        XCTAssertEqual(first.view.strokeWidth, 4); XCTAssertEqual(second.view.strokeWidth, 1.5)
        first.annotationTool = .marker; first.annotationTool = .pen
        XCTAssertEqual(first.strokeWidth, 4)
        XCTAssertNil(AnnotationPDFView.ink(points: [NSPoint(x: 10, y: 10)], page: PDFPage(), color: .black, width: .infinity))
    }

    @MainActor func testEraserGeometryAndProtectedAnnotations() throws {
        let page = PDFPage()
        let ink = try XCTUnwrap(AnnotationPDFView.ink(points: [NSPoint(x: 100, y: 100), NSPoint(x: 200, y: 100), NSPoint(x: 200, y: 200)], page: page, color: .blue, width: 3))
        XCTAssertTrue(AnnotationPDFView.eraserHits(ink, at: NSPoint(x: 150, y: 100), radius: 6))
        XCTAssertFalse(AnnotationPDFView.eraserHits(ink, at: NSPoint(x: 120, y: 180), radius: 6))
        let link = PDFAnnotation(bounds: ink.bounds, forType: .link, withProperties: nil)
        XCTAssertFalse(AnnotationPDFView.eraserHits(link, at: NSPoint(x: 150, y: 100), radius: 6))
        ink.setValue(NSNumber(value: 128), forAnnotationKey: .flags)
        XCTAssertFalse(AnnotationPDFView.eraserHits(ink, at: NSPoint(x: 150, y: 100), radius: 6))
    }

    @MainActor func testEraserDragGroupsUndoAndRedo() throws {
        try withPenReader { reader, page, event in
            let before = page.annotations.count
            reader.addInk(points: [NSPoint(x: 200, y: 300), NSPoint(x: 200, y: 350)], on: page)
            reader.addInk(points: [NSPoint(x: 280, y: 300), NSPoint(x: 280, y: 350)], on: page, color: .yellow, width: 15)
            reader.annotationTool = .eraser
            reader.view.mouseDown(with: try event(.leftMouseDown, NSPoint(x: 180, y: 325)))
            reader.view.mouseDragged(with: try event(.leftMouseDragged, NSPoint(x: 300, y: 325)))
            reader.view.mouseUp(with: try event(.leftMouseUp, NSPoint(x: 300, y: 325)))
            XCTAssertEqual(page.annotations.count, before)
            XCTAssertFalse(reader.hasUnsavedAnnotations)
            reader.undoAnnotation()
            XCTAssertEqual(page.annotations.count, before + 2); XCTAssertTrue(reader.hasUnsavedAnnotations)
            reader.redoAnnotation()
            XCTAssertEqual(page.annotations.count, before); XCTAssertFalse(reader.hasUnsavedAnnotations)
        }
    }

    @MainActor func testEraserCancellationAndEmptyClick() throws {
        try withPenReader { reader, page, event in
            reader.addInk(points: [NSPoint(x: 200, y: 300), NSPoint(x: 250, y: 300)], on: page)
            let before = page.annotations.count
            reader.annotationTool = .eraser
            reader.view.mouseDown(with: try event(.leftMouseDown, NSPoint(x: 220, y: 300)))
            XCTAssertEqual(page.annotations.count, before - 1)
            reader.view.cancelOperation(nil)
            XCTAssertEqual(page.annotations.count, before)
            reader.annotationTool = .eraser
            reader.view.mouseDown(with: try event(.leftMouseDown, NSPoint(x: 400, y: 500)))
            reader.view.mouseUp(with: try event(.leftMouseUp, NSPoint(x: 400, y: 500)))
            reader.undoAnnotation()
            XCTAssertEqual(page.annotations.count, before - 1)
            XCTAssertFalse(reader.hasUnsavedAnnotations)
        }
    }

    @MainActor func testEraserExistingHighlightsExportAndRotation() throws {
        try withPenReader { reader, page, event in
            page.rotation = 90; reader.view.layoutDocumentView()
            let original = try Data(contentsOf: fixture("Searchable.pdf"))
            let highlight = PDFAnnotation(bounds: NSRect(x: 190, y: 290, width: 80, height: 25), forType: .highlight, withProperties: nil)
            page.addAnnotation(highlight) // An existing annotation, outside this session's undo history.
            let before = page.annotations.count
            reader.annotationTool = .eraser
            reader.view.mouseDown(with: try event(.leftMouseDown, NSPoint(x: 220, y: 300)))
            reader.view.mouseUp(with: try event(.leftMouseUp, NSPoint(x: 220, y: 300)))
            XCTAssertEqual(page.annotations.count, before - 1); XCTAssertTrue(reader.hasUnsavedAnnotations)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("Erased-\(UUID()).pdf")
            defer { try? FileManager.default.removeItem(at: url) }
            try reader.saveCopy(to: url, original: fixture("Searchable.pdf"))
            let exported = try XCTUnwrap(PDFDocument(url: url))
            XCTAssertEqual(exported.page(at: 0)?.annotations.count, before - 1)
            XCTAssertFalse(reader.hasUnsavedAnnotations)
            reader.undoAnnotation(); XCTAssertEqual(page.annotations.count, before); XCTAssertTrue(reader.hasUnsavedAnnotations)
            reader.redoAnnotation(); XCTAssertFalse(reader.hasUnsavedAnnotations)
            XCTAssertEqual(try Data(contentsOf: fixture("Searchable.pdf")), original)
        }
    }

    @MainActor func testEraserWorksOnReopenedInk() throws {
        let pdf = PDFDocument(), page = PDFPage()
        pdf.insert(page, at: 0)
        page.addAnnotation(try XCTUnwrap(AnnotationPDFView.ink(points: [NSPoint(x: 100, y: 100), NSPoint(x: 200, y: 200)], page: page, color: .blue, width: 3)))
        let reopened = try XCTUnwrap(PDFDocument(data: try XCTUnwrap(pdf.dataRepresentation())))
        let ink = try XCTUnwrap(reopened.page(at: 0)?.annotations.first)
        XCTAssertTrue(AnnotationPDFView.eraserHits(ink, at: NSPoint(x: 150, y: 150), radius: 6))
        XCTAssertFalse(AnnotationPDFView.eraserHits(ink, at: NSPoint(x: 120, y: 180), radius: 6))
    }

    @MainActor func testPenAndMarkerMouseGesturesOnRotatedPage() throws {
        let pdf = try XCTUnwrap(PDFDocument(url: fixture("Searchable.pdf")))
        let page = try XCTUnwrap(pdf.page(at: 0)); page.rotation = 90
        let reader = PDFReaderController(document: pdf, continuous: false)
        defer { reader.stop() }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 600), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.contentView = reader.view; reader.view.frame = NSRect(x: 0, y: 0, width: 700, height: 600)
        reader.view.layoutSubtreeIfNeeded(); reader.fitPage(); reader.view.layoutDocumentView()
        let bounds = page.bounds(for: .cropBox)
        let start = NSPoint(x: bounds.midX, y: bounds.midY), end = NSPoint(x: bounds.midX + 25, y: bounds.midY + 30)
        func event(_ type: NSEvent.EventType, _ location: NSPoint) throws -> NSEvent {
            let point = reader.view.convert(reader.view.convert(location, from: page), to: nil)
            return try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        }
        let before = page.annotations.count
        reader.annotationTool = .pen
        let viewPoint = reader.view.convert(reader.view.convert(start, from: page), to: reader.view.superview)
        XCTAssertTrue(reader.view.hitTest(viewPoint) === reader.view)
        reader.view.mouseDown(with: try event(.leftMouseDown, start))
        reader.view.mouseDragged(with: try event(.leftMouseDragged, end))
        reader.view.mouseUp(with: try event(.leftMouseUp, end))
        XCTAssertEqual(page.annotations.count, before + 1); XCTAssertTrue(reader.canUndoAnnotation)
        reader.annotationTool = .marker
        reader.view.mouseDown(with: try event(.leftMouseDown, start))
        reader.view.mouseDragged(with: try event(.leftMouseDragged, end))
        reader.view.mouseUp(with: try event(.leftMouseUp, end))
        XCTAssertEqual(page.annotations.count, before + 2)
        XCTAssertTrue((page.annotations.last?.color.alphaComponent ?? 1) < 0.5)
        reader.undoAnnotation(); reader.undoAnnotation(); XCTAssertEqual(page.annotations.count, before)
    }

}
