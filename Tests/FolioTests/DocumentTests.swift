#if !FOLIO_STANDALONE_TESTS
import XCTest
#endif
import AppKit
import PDFKit
import CoreImage
#if !FOLIO_STANDALONE_TESTS
@testable import Folio
#endif

final class DocumentTests: XCTestCase {

    @MainActor func testMovedFileDoesNotReuseUnrelatedBookmark() throws {
        let previous = fixture("Searchable.pdf")
        let newPath = fixture("Outlined.pdf")
        let access = FileBookmarks(create: { url in
            guard url == previous else { throw ReaderError.permission }
            return Data([1])
        }, resolve: { _ in (previous, false) })
        let history = RecentDocuments(defaults: UserDefaults(suiteName: "Moved.\(UUID())")!, bookmarks: access)
        let id = try XCTUnwrap(history.record(previous, kind: .pdf))
        let oldItem = try XCTUnwrap(history.item(id: id))
        history.record(newPath, kind: .pdf, replacingID: id)
        XCTAssertNil(history.item(id: id)?.bookmark)
        XCTAssertEqual(try history.resolve(oldItem).standardizedFileURL.path, newPath.standardizedFileURL.path)
        XCTAssertNotNil(history.storageError)
    }

    @MainActor func testPDFSearchIgnoresSupersededResults() async throws {
        let pdf = try XCTUnwrap(PDFDocument(url: fixture("Searchable.pdf")))
        let reader = PDFReaderController(document: pdf, continuous: false)
        defer { reader.stop() }
        let previous = try XCTUnwrap(pdf.findString("Searchable", withOptions: .caseInsensitive).first)
        reader.search("Searchable")
        reader.search("SEARCHABLE", matchCase: true)
        reader.didMatchString(previous)
        reader.documentDidEndDocumentFind(Notification(name: Notification.Name("CancelledSearch")))
        XCTAssertTrue(reader.searching)
        XCTAssertEqual(reader.matchCount, 0)
        reader.search("")
        try await Task.sleep(for: .milliseconds(280))
        XCTAssertFalse(reader.searching)
        XCTAssertEqual(reader.matchIndex, 0)
        XCTAssertEqual(reader.matchCount, 0)
    }

    func testFolderSearchAndTextProgress() {
        var item = RecentDocument(name: "Agenda.md", path: "/Work/Amman/Agenda.md", opened: .now, pinned: false, kind: .markdown)
        item.textState = TextReadingState(character: 230, progress: 0.725)
        XCTAssertEqual(item.readingProgressLabel, "73% read")
        XCTAssertEqual(HomeDocumentFilter.documents([item], query: " AMMAN ", filter: .markdown, sort: .name).first?.id, item.id)
        item.textState?.progress = 2
        XCTAssertEqual(item.readingProgress, 1)
        item.textState?.progress = -.infinity
        XCTAssertNil(item.readingProgress)
    }

    func testCaseSensitiveTextSearch() {
        let input = "Note note NOTE nôte"
        XCTAssertEqual(TextReaderController.findRanges("note", in: input).count, 4)
        XCTAssertEqual(TextReaderController.findRanges("note", in: input, matchCase: true).count, 2)
        XCTAssertEqual(TextReaderController.findRanges("NOTE", in: input, matchCase: true), [NSRange(location: 10, length: 4)])
    }

    @MainActor func testTextHistorySurvivesRestartAndMove() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let defaults = UserDefaults(suiteName: "TextHistory.\(UUID())")!
        let url = directory.appendingPathComponent("Text.store")
        let history = RecentDocuments(defaults: defaults, storeURL: url)
        let id = try XCTUnwrap(history.record(fixture("Welcome.md"), kind: .markdown))
        let position = TextReadingState(character: 190, progress: 0.3)
        history.update(id, textState: position)
        history.record(fixture("Long-Technical.markdown"), kind: .markdown, replacingID: id)
        let restored = RecentDocuments(defaults: defaults, storeURL: url)
        XCTAssertEqual(restored.item(id: id)?.textState, position)
        XCTAssertNil(restored.item(id: id)?.readingState)
        restored.record(fixture("Searchable.pdf"), kind: .pdf, replacingID: id)
        XCTAssertNil(restored.item(id: id)?.textState)
    }

    @MainActor func testTextReaderRestoresAtNarrowerWidth() throws {
        let content = (0..<160).map { "Paragraph \($0) with some text that will wrap at smaller window widths.\n" }.joined()
        let rich = MarkdownParser.parse(content)
        let rendered = RichTextRenderer.render(rich, style: style)
        let reader = TextReaderController(document: rich, rendered: rendered, style: style)
        defer { reader.stop() }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 740, height: 365), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = reader.scrollView
        reader.scrollView.layoutSubtreeIfNeeded()
        reader.textView.layoutManager?.ensureLayout(for: try XCTUnwrap(reader.textView.textContainer))
        reader.textView.sizeToFit()
        reader.scrollView.contentView.scroll(to: NSPoint(x: 0, y: 960))
        let state = try XCTUnwrap(reader.readingState())
        XCTAssertGreaterThan(state.character, 0)
        XCTAssertGreaterThan(state.progress, 0)
        window.setContentSize(NSSize(width: 400, height: 365))
        reader.scrollView.layoutSubtreeIfNeeded()
        reader.textView.layoutManager?.ensureLayout(for: try XCTUnwrap(reader.textView.textContainer))
        reader.textView.sizeToFit()
        reader.scrollView.contentView.scroll(to: .zero)
        reader.restore(state)
        let restored = try XCTUnwrap(reader.readingState())
        XCTAssertTrue(abs(restored.character - state.character) < 80)
        reader.restore(TextReadingState(character: Int.max, progress: 1))
        XCTAssertTrue(try XCTUnwrap(reader.readingState()).progress > 0.98)
    }

    @MainActor func testShareUsesVisibleEditsAfterSavingCopy() throws {
        let original = fixture("Searchable.pdf")
        let reader = PDFReaderController(document: try XCTUnwrap(PDFDocument(url: original)), continuous: false)
        defer { reader.stop() }
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: copy) }
        XCTAssertFalse(reader.needsShareSnapshot)
        reader.addInk(points: [.zero, NSPoint(x: 60, y: 60)], on: try XCTUnwrap(reader.document.page(at: 0)))
        try reader.saveCopy(to: copy, original: original)
        XCTAssertFalse(reader.hasUnsavedAnnotations)
        XCTAssertTrue(reader.needsShareSnapshot)
        XCTAssertTrue(reader.canSaveOriginal)
        reader.undoAnnotation()
        XCTAssertFalse(reader.needsShareSnapshot)
        reader.redoAnnotation()
        XCTAssertTrue(reader.needsShareSnapshot)
    }

    @MainActor func testLibrarySearchKeepsReaderHiddenAndTabsInOrder() async throws {
        let history = RecentDocuments(defaults: UserDefaults(suiteName: "Library.\(UUID())")!)
        let workspace = Workspace(recents: history)
        workspace.open(fixture("Welcome.md"))
        let first = try XCTUnwrap(workspace.active)
        workspace.open(fixture("Formatted.docx"))
        for _ in 0..<100 where workspace.tabs.contains(where: \.loading) { try await Task.sleep(for: .milliseconds(30)) }
        defer { workspace.tabs.forEach { $0.close() } }
        workspace.select(first.id)
        XCTAssertEqual(history.items.first?.name, "Welcome.md")
        workspace.home()
        let request = workspace.librarySearchID
        workspace.showSearch()
        XCTAssertTrue(workspace.showingHome)
        XCTAssertNil(workspace.reader)
        XCTAssertFalse(first.searchVisible)
        XCTAssertTrue(workspace.librarySearchID != request)
        workspace.select(first.id)
        workspace.showSearch()
        XCTAssertTrue(first.searchVisible)
    }

    @MainActor func testBookmarkRemovalAndIdleCheckpoint() throws {
        let pdf = try XCTUnwrap(PDFDocument(url: fixture("Searchable.pdf")))
        let reader = PDFReaderController(document: pdf, continuous: false)
        defer { reader.stop() }
        var writes = 0
        reader.onReadingState = { _ in writes += 1 }
        reader.toggleBookmark(at: 2)
        reader.toggleBookmark(at: -1)
        reader.toggleBookmark(at: Int.max)
        XCTAssertEqual(reader.bookmarkedPages, [2])
        reader.checkpoint()
        reader.checkpoint()
        XCTAssertEqual(writes, 1)
        reader.toggleBookmark(at: 2)
        XCTAssertEqual(reader.bookmarkedPages, [])
        XCTAssertEqual(reader.page, 1)
        XCTAssertEqual(writes, 2)
    }

    @MainActor func testHidingMarkupRestoresSelection() throws {
        let session = DocumentSession(url: fixture("Searchable.pdf"), kind: .pdf)
        defer { session.close() }
        let reader = PDFReaderController(document: try XCTUnwrap(PDFDocument(url: fixture("Searchable.pdf"))), continuous: true)
        session.pdf = reader
        session.toggleMarkup()
        reader.annotationTool = .pen
        session.toggleMarkup()
        XCTAssertFalse(session.markupVisible)
        XCTAssertEqual(reader.annotationTool, .select)
        XCTAssertEqual(reader.view.tool, .select)
        reader.setZoom(1.5)
        XCTAssertTrue(abs(reader.view.scaleFactor - 1.5) < 0.001)
    }

    // The command-line sandbox denies the filecoordinationd service. Keep real disk
    // reads, atomic writes, revision checks, and PDF serialization in these tests.
    // Native XCTest uses the production coordinator on a full Xcode installation.
    private var testWriteCoordinator: PDFFileRevision.WriteCoordinator {
        #if FOLIO_STANDALONE_TESTS
        return { url, action in try action(url) }
        #else
        return PDFFileRevision.coordinateWrite
        #endif
    }

    @MainActor func testSaveOriginalRoundTripAndUndoAfterRepeatedSaves() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ViewerOriginal-\(UUID()).pdf")
        let alias = url.deletingLastPathComponent().appendingPathComponent("ViewerLink-\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: alias); try? FileManager.default.removeItem(at: url) }
        try FileManager.default.copyItem(at: fixture("Searchable.pdf"), to: url)
        let loaded = try DocumentLoader.load(url: url, kind: .pdf, style: ReadingStyle(size: 16, serif: false, spacing: 4))
        let pdf = try XCTUnwrap(loaded.pdf)
        let reader = PDFReaderController(document: pdf, continuous: true, originalRevision: loaded.pdfRevision)
        defer { reader.stop() }
        let page = try XCTUnwrap(pdf.page(at: 0)), count = page.annotations.count
        let text = pdf.string
        reader.addInk(points: [.init(x: 50, y: 80), .init(x: 90, y: 120)], on: page)
        try reader.saveOriginal(to: url, coordinate: testWriteCoordinator)
        XCTAssertFalse(reader.hasUnsavedAnnotations)
        XCTAssertEqual(PDFDocument(url: url)?.page(at: 0)?.annotations.count, count + 1)
        reader.addInk(points: [.init(x: 50, y: 180), .init(x: 90, y: 220)], on: page, color: .red)
        try reader.saveOriginal(to: url, coordinate: testWriteCoordinator)
        XCTAssertEqual(PDFDocument(url: url)?.page(at: 0)?.annotations.count, count + 2)
        XCTAssertEqual(pdf.string, text); XCTAssertEqual(PDFDocument(url: url)?.string, text)
        reader.undoAnnotation(); XCTAssertTrue(reader.hasUnsavedAnnotations)
        reader.redoAnnotation(); XCTAssertFalse(reader.hasUnsavedAnnotations)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: url)
        reader.undoAnnotation(); try reader.saveOriginal(to: alias, coordinate: testWriteCoordinator)
        XCTAssertFalse(reader.hasUnsavedAnnotations)
        XCTAssertEqual(PDFDocument(url: url)?.page(at: 0)?.annotations.count, count + 1)
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: alias.path), url.path)
    }

    @MainActor func testOriginalSaveRejectsExternalChangesAndKeepsEdits() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ViewerConflict-\(UUID()).pdf")
        let copy = url.deletingLastPathComponent().appendingPathComponent("ViewerCopy-\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: url); try? FileManager.default.removeItem(at: copy) }
        try FileManager.default.copyItem(at: fixture("Searchable.pdf"), to: url)
        let loaded = try DocumentLoader.load(url: url, kind: .pdf, style: ReadingStyle(size: 16, serif: false, spacing: 4))
        let pdf = try XCTUnwrap(loaded.pdf)
        let reader = PDFReaderController(document: pdf, continuous: true, originalRevision: loaded.pdfRevision)
        defer { reader.stop() }
        reader.addInk(points: [.init(x: 50, y: 80), .init(x: 90, y: 120)], on: try XCTUnwrap(pdf.page(at: 0)))
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        var external = try Data(contentsOf: url)
        // Simulate another writer without changing file size or modification time.
        external[external.count - 1] = external.last == 10 ? 32 : 10
        try external.write(to: url)
        if let date = attributes[.modificationDate] { try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path) }
        do { try reader.saveOriginal(to: url, coordinate: testWriteCoordinator); XCTFail("Must reject an external revision") }
        catch PDFSaveError.changedOutsideViewer {} catch { XCTFail("Unexpected error: \(error)") }
        XCTAssertTrue(reader.hasUnsavedAnnotations)
        XCTAssertTrue(reader.canUndoAnnotation)
        XCTAssertEqual(try Data(contentsOf: url), external)
        try reader.saveCopy(to: copy, original: url)
        XCTAssertEqual(PDFDocument(url: copy)?.page(at: 0)?.annotations.count, pdf.page(at: 0)?.annotations.count)
        XCTAssertEqual(try Data(contentsOf: url), external)
    }

    @MainActor func testOriginalSaveFailureDoesNotClearDirtyStateOrRecreateMissingFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ViewerMissing-\(UUID()).pdf")
        let loaded = try DocumentLoader.load(url: fixture("Searchable.pdf"), kind: .pdf, style: ReadingStyle(size: 16, serif: false, spacing: 4))
        let pdf = try XCTUnwrap(loaded.pdf)
        let reader = PDFReaderController(document: pdf, continuous: true, originalRevision: loaded.pdfRevision)
        defer { reader.stop(); try? FileManager.default.removeItem(at: url) }
        reader.addInk(points: [.init(x: 50, y: 80), .init(x: 90, y: 120)], on: try XCTUnwrap(pdf.page(at: 0)))
        XCTAssertThrowsError(try reader.saveOriginal(to: url, coordinate: testWriteCoordinator))
        XCTAssertTrue(reader.hasUnsavedAnnotations)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        let unverified = PDFReaderController(document: pdf, continuous: true)
        defer { unverified.stop() }
        XCTAssertThrowsError(try unverified.saveOriginal(to: fixture("Searchable.pdf")))
    }

    @MainActor func testLiveInkRendersBeforeMouseUpWithAntialiasedEdges() throws {
        try withPenReader { reader, page, event in
            reader.view.autoScales = false
            reader.view.scaleFactor = 1.7
            reader.view.layoutDocumentView()
            reader.strokeWidth = 2.5
            let baseline = page.annotations.count
            let start = NSPoint(x: 150.25, y: 310.5)
            reader.view.mouseDown(with: try event(.leftMouseDown, start))
            let preview = try XCTUnwrap(reader.view.subviews.compactMap { $0 as? InkPreviewView }.first)
            let dot = try XCTUnwrap(preview.strokeLayer.path)
            for index in 1...60 {
                let point = NSPoint(x: start.x + CGFloat(index) * 2, y: start.y + sin(CGFloat(index) / 9) * 25)
                reader.view.mouseDragged(with: try event(.leftMouseDragged, point))
            }
            XCTAssertEqual(page.annotations.count, baseline)
            XCTAssertTrue(preview.strokeLayer.path != dot)
            // No forced view/layer update: rasterize precisely what the input handler
            // has already submitted, before the pointer is lifted.
            for scale: CGFloat in [1, 2] {
                let width = Int(preview.bounds.width * scale), height = Int(preview.bounds.height * scale)
                let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.scaleBy(x: scale, y: scale)
                preview.layer?.render(in: context)
                let bytes = try XCTUnwrap(context.data).bindMemory(to: UInt8.self, capacity: width * height * 4)
                var inkPixels = 0, edgePixels = 0
                for index in 0..<(width * height) {
                    let alpha = bytes[index * 4 + 3]
                    if alpha > 0 { inkPixels += 1 }
                    if alpha > 0 && alpha < 255 { edgePixels += 1 }
                }
                XCTAssertGreaterThan(inkPixels, Int(300 * scale * scale))
                XCTAssertGreaterThan(edgePixels, Int(100 * scale))
                if let directory = ProcessInfo.processInfo.environment["VIEWER_INK_SNAPSHOT_DIR"] {
                    let destination = URL(fileURLWithPath: directory, isDirectory: true)
                    try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
                    let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(context.makeImage()))
                    try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: destination.appendingPathComponent("live-ink-\(Int(scale))x.png"))
                }
            }
        }
    }

    @MainActor func testInkPreviewTracksRetinaScaleWithoutChangingStrokeGeometry() throws {
        @MainActor final class DisplayWindow: NSWindow {
            var simulatedScale: CGFloat = 2
            override var backingScaleFactor: CGFloat { simulatedScale }
        }
        let window = DisplayWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        let preview = InkPreviewView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
        preview.lineWidth = 1.5
        preview.geometry.append(NSPoint(x: 12.25, y: 20.75))
        preview.geometry.append(NSPoint(x: 110.5, y: 95.25))
        window.contentView = preview
        let shape = preview.strokeLayer
        XCTAssertFalse(preview.layer is CAShapeLayer)
        XCTAssertTrue(shape.superlayer === preview.layer)
        XCTAssertEqual(shape.contentsScale, 4) // Twice the Retina pixel density before the first frame.
        preview.updateLayer()
        let path = try XCTUnwrap(shape.path)
        XCTAssertEqual(shape.lineWidth, 1.5)
        XCTAssertFalse(shape.shouldRasterize)
        for scale: CGFloat in [1, 2] {
            window.simulatedScale = scale
            preview.viewDidChangeBackingProperties()
            XCTAssertEqual(shape.contentsScale, 2 * scale)
            XCTAssertTrue(shape.frame.contains(path.boundingBox))
            XCTAssertTrue(shape.frame.width < preview.bounds.width)
            XCTAssertTrue(preview.strokeLayer === shape)
            XCTAssertTrue(shape.path == path)
            XCTAssertEqual(shape.lineWidth, 1.5)
            XCTAssertTrue(shape.animationKeys()?.isEmpty ?? true)
        }
        // A later layer update must also preserve Retina resolution.
        shape.contentsScale = 1
        preview.updateLayer()
        XCTAssertEqual(shape.contentsScale, 4)
        XCTAssertTrue(shape.path == path)
    }

    @MainActor func testFineInkSmoothsPixelStepsAtDifferentZoomLevels() throws {
        // Each alternating sample is half a screen point above or below a straight line.
        for zoom: CGFloat in [0.5, 1, 3] {
            let stroke = SmoothInkPath(viewScale: zoom)
            for i in 0...12 {
                stroke.append(NSPoint(x: CGFloat(i) / zoom, y: (i.isMultiple(of: 2) ? 10.5 : 9.5) / zoom))
            }
            let path = stroke.path
            XCTAssertEqual(path.currentPoint, NSPoint(x: 12 / zoom, y: 10.5 / zoom))
            var points = [NSPoint](repeating: .zero, count: 3)
            for i in 3...10 {
                XCTAssertEqual(path.element(at: i, associatedPoints: &points), .cubicCurveTo)
                XCTAssertTrue(points.allSatisfy { abs($0.y * zoom - 10) < 0.001 })
            }
        }
    }

    @MainActor func testPenAndMarkerRetainSubpixelSamplesAndOpacity() throws {
        try withPenReader { reader, page, event in
            reader.view.autoScales = false
            reader.view.scaleFactor = 1.5
            reader.view.layoutDocumentView()
            for tool in [AnnotationTool.pen, .marker] {
                reader.annotationTool = tool
                let start = NSPoint(x: 220.125, y: 310.25)
                let end = NSPoint(x: start.x + 0.25, y: start.y + 0.125)
                reader.view.mouseDown(with: try event(.leftMouseDown, start))
                let preview = try XCTUnwrap(reader.view.subviews.compactMap { $0 as? InkPreviewView }.first)
                let dot = preview.strokeLayer.path
                reader.view.mouseDragged(with: try event(.leftMouseDragged, end))
                XCTAssertTrue(preview.strokeLayer.path != dot)
                reader.view.mouseUp(with: try event(.leftMouseUp, end))
                let annotation = try XCTUnwrap(page.annotations.last)
                let path = try XCTUnwrap(annotation.paths?.first)
                XCTAssertTrue(abs(path.currentPoint.x + annotation.bounds.minX - end.x) < 0.001)
                XCTAssertTrue(abs(path.currentPoint.y + annotation.bounds.minY - end.y) < 0.001)
                XCTAssertTrue(abs(annotation.color.alphaComponent - (tool == .marker ? 0.3 : 1)) < 0.001)
            }
        }
    }

    @MainActor func testPenRetainsVectorLayerUntilPageDrawAndDoesNotRepublishUnchangedState() throws {
        try withPenReader { reader, page, event in
            let start = NSPoint(x: 160, y: 300), end = NSPoint(x: 250, y: 330)
            reader.view.mouseDown(with: try event(.leftMouseDown, start))
            reader.view.mouseDragged(with: try event(.leftMouseDragged, end))
            let preview = try XCTUnwrap(reader.view.subviews.compactMap { $0 as? InkPreviewView }.first)
            let shape = preview.strokeLayer
            XCTAssertTrue(preview.wantsUpdateLayer)
            XCTAssertNotNil(shape.path); XCTAssertEqual(shape.lineCap, .round)
            let baseline = page.annotations.count
            reader.view.mouseUp(with: try event(.leftMouseUp, end))
            XCTAssertTrue(preview.superview === reader.view) // No blank handoff frame on pointer-up.
            XCTAssertTrue(preview.strokeLayer === shape)
            XCTAssertEqual(page.annotations.count, baseline + 1)
            var changes = 0
            let observation = reader.objectWillChange.sink { changes += 1 }
            reader.view.mouseDown(with: try event(.leftMouseDown, NSPoint(x: 170, y: 400)))
            reader.view.mouseUp(with: try event(.leftMouseUp, NSPoint(x: 260, y: 420)))
            XCTAssertTrue(preview.superview === reader.view) // Starting another stroke preserves the pending one.
            XCTAssertEqual(changes, 0)
            withExtendedLifetime(observation) {}
            reader.undoAnnotation()
            XCTAssertTrue(reader.view.subviews.compactMap { $0 as? InkPreviewView }.isEmpty)
            XCTAssertEqual(page.annotations.count, baseline + 1)
        }
    }

    @MainActor func testPageDrawAcknowledgementCannotRemoveANewerStroke() throws {
        try withPenReader { reader, page, event in
            @MainActor func stroke(_ y: CGFloat) throws {
                reader.view.mouseDown(with: try event(.leftMouseDown, NSPoint(x: 160, y: y)))
                reader.view.mouseUp(with: try event(.leftMouseUp, NSPoint(x: 250, y: y)))
            }
            try stroke(300)
            let first = try XCTUnwrap(reader.view.subviews.compactMap { $0 as? InkPreviewView }.first)
            let bounds = reader.view.bounds
            let midpoint = reader.view.convert(first.geometry.path.bounds, from: first).midX
            let left = CGRect(x: bounds.minX, y: bounds.minY, width: midpoint - bounds.minX, height: bounds.height)
            let right = CGRect(x: midpoint, y: bounds.minY, width: bounds.maxX - midpoint, height: bounds.height)
            XCTAssertTrue(reader.view.inkRendered(on: PDFPage(), in: bounds).isEmpty)
            XCTAssertTrue(reader.view.inkRendered(on: page, in: left).isEmpty)
            XCTAssertTrue(first.superview === reader.view)
            let completed = reader.view.inkRendered(on: page, in: right)
            XCTAssertEqual(completed.count, 1)
            let earlierFrame = ContinuousClock.now
            try stroke(400)
            let second = try XCTUnwrap(reader.view.subviews.compactMap { $0 as? InkPreviewView }.last)
            reader.view.finishInkHandoff(completed)
            XCTAssertNil(first.superview)
            XCTAssertTrue(reader.view.inkRendered(on: page, in: bounds, at: earlierFrame).isEmpty)
            XCTAssertTrue(second.superview === reader.view)
            reader.view.finishInkHandoff(reader.view.inkRendered(on: page, in: bounds))
            XCTAssertNil(second.superview)
            XCTAssertEqual(page.annotations.count, 2)
        }
    }

    @MainActor func testPDFDarkPagesPersistIndependentlyAndPreserveDocument() throws {
        let suite = "ViewerDarkPages.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = Preferences(defaults: defaults)
        XCTAssertFalse(preferences.pdfDarkPages)
        preferences.appearance = "light"; preferences.pdfDarkPages = true
        let restored = Preferences(defaults: defaults)
        XCTAssertTrue(restored.pdfDarkPages); XCTAssertEqual(restored.appearance, "light")
        let source = fixture("Searchable.pdf")
        let sourceData = try Data(contentsOf: source)
        let document = try XCTUnwrap(PDFDocument(url: source))
        let reader = PDFReaderController(document: document, continuous: true)
        defer { reader.stop() }
        let page = try XCTUnwrap(document.page(at: 0))
        reader.addInk(points: [NSPoint(x: 80, y: 100), NSPoint(x: 100, y: 150)], on: page, color: .red)
        reader.annotationTool = .pen
        let originalInk = page.annotations.last?.color
        let originalState = reader.readingState()
        let exportedBefore = try XCTUnwrap(PDFDocument(data: try XCTUnwrap(document.dataRepresentation())))
        reader.view.setDarkPages(true)
        XCTAssertTrue(reader.view.darkPages); XCTAssertEqual(reader.view.contentFilters.count, 3)
        XCTAssertTrue(reader.hasUnsavedAnnotations); XCTAssertTrue(reader.canUndoAnnotation)
        XCTAssertEqual(reader.annotationTool, .pen)
        XCTAssertEqual(page.annotations.last?.color, originalInk)
        XCTAssertEqual(reader.readingState(), originalState)
        let exportedAfter = try XCTUnwrap(PDFDocument(data: try XCTUnwrap(document.dataRepresentation())))
        XCTAssertEqual(exportedAfter.pageCount, exportedBefore.pageCount)
        XCTAssertEqual(exportedAfter.string, exportedBefore.string)
        XCTAssertEqual(exportedAfter.page(at: 0)?.annotations.count, exportedBefore.page(at: 0)?.annotations.count)
        XCTAssertEqual(exportedAfter.page(at: 0)?.annotations.last?.color, exportedBefore.page(at: 0)?.annotations.last?.color)
        XCTAssertEqual(exportedAfter.page(at: 0)?.annotations.last?.bounds, exportedBefore.page(at: 0)?.annotations.last?.bounds)
        reader.view.setDarkPages(false)
        XCTAssertTrue(reader.view.contentFilters.isEmpty)
        XCTAssertEqual(try Data(contentsOf: source), sourceData)
        preferences.pdfDarkPages = false
        XCTAssertFalse(Preferences(defaults: defaults).pdfDarkPages)
    }

    @MainActor func testSmoothedInkPreservesEndpointsAndExport() throws {
        let points = [NSPoint(x: 40, y: 80), NSPoint(x: 70, y: 120), NSPoint(x: 100, y: 70), NSPoint(x: 140, y: 90)]
        let geometry = SmoothInkPath()
        points.forEach { geometry.append($0) }
        let path = geometry.path
        XCTAssertEqual(path.currentPoint, points.last!)
        XCTAssertTrue((0..<path.elementCount).contains { path.element(at: $0) == .cubicCurveTo })
        let document = PDFDocument(), page = PDFPage()
        page.setBounds(NSRect(x: 0, y: 0, width: 200, height: 200), for: .mediaBox)
        document.insert(page, at: 0)
        let annotation = try XCTUnwrap(AnnotationPDFView.ink(points: points, page: page, color: .black, width: 3))
        page.addAnnotation(annotation)
        let local = try XCTUnwrap(annotation.paths?.first)
        XCTAssertEqual(local.elementCount, path.elementCount)
        XCTAssertTrue(abs(local.currentPoint.x + annotation.bounds.minX - points.last!.x) < 0.01)
        XCTAssertTrue(abs(local.currentPoint.y + annotation.bounds.minY - points.last!.y) < 0.01)
        let saved = try XCTUnwrap(PDFDocument(data: try XCTUnwrap(document.dataRepresentation())))
        let savedPage = try XCTUnwrap(saved.page(at: 0))
        let before = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(page.thumbnail(of: NSSize(width: 400, height: 400), for: .mediaBox).tiffRepresentation)))
        let after = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(savedPage.thumbnail(of: NSSize(width: 400, height: 400), for: .mediaBox).tiffRepresentation)))
        var changed = 0, ink = 0
        for y in 0..<min(before.pixelsHigh, after.pixelsHigh) {
            for x in 0..<min(before.pixelsWide, after.pixelsWide) {
                let a = before.colorAt(x: x, y: y)!.usingColorSpace(.deviceRGB)!.redComponent < 0.6
                let b = after.colorAt(x: x, y: y)!.usingColorSpace(.deviceRGB)!.redComponent < 0.6
                if a || b { ink += 1 }; if a != b { changed += 1 }
            }
        }
        XCTAssertGreaterThan(ink, 100)
        XCTAssertTrue(Double(changed) / Double(max(ink, 1)) < 0.1, "Export changed smoothed ink geometry")
    }

    @MainActor func testReadingModeKeepsPenAndIndependentColors() {
        let history = RecentDocuments(defaults: UserDefaults(suiteName: "ViewerReadingInk.\(UUID())")!)
        let workspace = Workspace(recents: history)
        let session = DocumentSession(url: fixture("Searchable.pdf"), kind: .pdf)
        let reader = PDFReaderController(document: PDFDocument(), continuous: true)
        defer { reader.stop() }
        session.pdf = reader; workspace.tabs = [session]; workspace.select(session.id)
        reader.annotationTool = .pen; reader.penColor = InkSwatch.all[4].color
        reader.highlightColor = InkSwatch.all[6].color; reader.strokeWidth = 6
        workspace.toggleReadingMode()
        XCTAssertTrue(workspace.readingMode); XCTAssertEqual(reader.annotationTool, .pen)
        XCTAssertEqual(reader.view.inkColor, InkSwatch.all[4].color)
        reader.annotationTool = .marker
        XCTAssertEqual(reader.view.markerColor, InkSwatch.all[6].color)
        workspace.toggleReadingMode()
        XCTAssertEqual(reader.annotationTool, .marker); XCTAssertEqual(reader.strokeWidth, 6)
    }

    @MainActor func testAppearancePersistsAndInvalidValueUsesSystem() throws {
        let suite = "ViewerAppearance.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = Preferences(defaults: defaults)
        for appearance in ["dark", "light", "system"] {
            preferences.appearance = appearance
            let restored = Preferences(defaults: defaults)
            XCTAssertEqual(restored.appearance, appearance)
            XCTAssertEqual(restored.colorScheme, preferences.colorScheme)
        }
        defaults.set("invalid", forKey: "reading.appearance")
        XCTAssertEqual(Preferences(defaults: defaults).appearance, "system")
        XCTAssertNil(Preferences(defaults: defaults).colorScheme)
    }

    func testHomeFiltersAndSortAcrossFormats() {
        let items = [
            RecentDocument(name: "Notes.md", path: "/a/Notes.md", opened: Date(timeIntervalSince1970: 3), pinned: false, kind: .markdown),
            RecentDocument(name: "Report.pdf", path: "/b/Report.pdf", opened: Date(timeIntervalSince1970: 2), pinned: true, kind: .pdf),
            RecentDocument(name: "Brief.docx", path: "/c/Brief.docx", opened: Date(timeIntervalSince1970: 1), pinned: true, kind: .word)
        ]
        XCTAssertEqual(HomeDocumentFilter.documents(items, query: "", filter: .all, sort: .recent).map(\.name), ["Notes.md", "Report.pdf", "Brief.docx"])
        XCTAssertEqual(HomeDocumentFilter.documents(items, query: "", filter: .all, sort: .name).map(\.name), ["Brief.docx", "Notes.md", "Report.pdf"])
        XCTAssertEqual(HomeDocumentFilter.documents(items, query: "  REPORT  ", filter: .pinned, sort: .recent).map(\.name), ["Report.pdf"])
        XCTAssertEqual(HomeDocumentFilter.documents(items, query: "", filter: .markdown, sort: .recent).count, 1)
        XCTAssertEqual(HomeDocumentFilter.documents(items, query: "Notes", filter: .word, sort: .recent).count, 0)
    }

    func testHomeReadingProgressClampsChangedPageCounts() {
        var state = PDFReadingState(); state.page = 8
        var item = RecentDocument(name: "Read.pdf", path: "/Read.pdf", opened: .now, pinned: false, kind: .pdf, readingState: state, pageCount: 3)
        XCTAssertEqual(item.readingProgressLabel, "Page 3 of 3"); XCTAssertEqual(item.readingProgress, 1)
        item.pageCount = nil
        XCTAssertEqual(item.readingProgressLabel, "Page 9"); XCTAssertNil(item.readingProgress)
        item.kind = .word
        XCTAssertEqual(item.readingProgressLabel, "Ready to read"); XCTAssertNil(item.readingProgress)
    }

    @MainActor func testShareCopiesAllFormatsAndCleansUp() async throws {
        for name in ["Welcome.md", "Formatted.docx", "Searchable.pdf", "Locked.pdf"] {
            let source = fixture(name)
            guard FileManager.default.fileExists(atPath: source.path) else { continue }
            var copy: SharedDocumentCopy? = try await SharedDocumentCopy.prepare(source: source)
            let sharedURL = try XCTUnwrap(copy?.url)
            XCTAssertEqual(sharedURL.lastPathComponent, name)
            XCTAssertFalse(sharedURL == source)
            XCTAssertEqual(try Data(contentsOf: sharedURL), try Data(contentsOf: source))
            copy = nil
            XCTAssertFalse(FileManager.default.fileExists(atPath: sharedURL.path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
        }
        do {
            _ = try await SharedDocumentCopy.prepare(source: fixture("missing-share-file.pdf"))
            XCTFail("Missing file should fail to share")
        } catch { }
    }

    @MainActor func testSharingIncludesAnnotationsWithoutSavingOriginal() async throws {
        let source = fixture("Searchable.pdf")
        let original = try Data(contentsOf: source)
        let document = try XCTUnwrap(PDFDocument(url: source))
        let reader = PDFReaderController(document: document, continuous: true)
        defer { reader.stop() }
        let page = try XCTUnwrap(document.page(at: 0))
        let oldCount = page.annotations.count
        reader.addInk(points: [NSPoint(x: 40, y: 80), NSPoint(x: 90, y: 110)], on: page)
        let data = try XCTUnwrap(document.dataRepresentation())
        let copy = try await SharedDocumentCopy.prepare(source: source, pdfData: data)
        let shared = try XCTUnwrap(PDFDocument(url: copy.url))
        XCTAssertEqual(shared.page(at: 0)?.annotations.count, oldCount + 1)
        XCTAssertTrue(reader.hasUnsavedAnnotations)
        XCTAssertTrue(reader.canUndoAnnotation)
        XCTAssertEqual(try Data(contentsOf: source), original)
        withExtendedLifetime(copy) {}
    }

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
    @MainActor func testMagnifyWhileDrawingKeepsToolAnchorAndStroke() throws {
        final class Pinch: NSEvent {
            var center = NSPoint.zero
            var delta: CGFloat = 0
            override var type: NSEvent.EventType { .magnify }
            override var magnification: CGFloat { delta }
            override var locationInWindow: NSPoint { center }
        }
        try withPenReader { reader, page, event in
            let view = reader.view
            reader.setZoom(2)
            let location = NSPoint(x: 230, y: 240)
            let gesture = Pinch()
            gesture.center = view.convert(location, to: nil)
            for tool in [AnnotationTool.pen, .marker] {
                reader.annotationTool = tool
                let anchor = view.convert(location, to: page)
                let end = NSPoint(x: anchor.x + 20, y: anchor.y + 10)
                let initialCount = page.annotations.count
                view.mouseDown(with: try event(.leftMouseDown, anchor))
                view.mouseDragged(with: try event(.leftMouseDragged, end))
                gesture.delta = 0.25
                view.magnify(with: gesture)
                XCTAssertEqual(view.scaleFactor, 2.5)
                XCTAssertEqual(reader.fitMode, "custom")
                XCTAssertEqual(reader.annotationTool, tool)
                let zoomed = view.convert(anchor, from: page)
                XCTAssertTrue(hypot(zoomed.x - location.x, zoomed.y - location.y) < 2, "Pinch moved the anchor to \(zoomed)")
                view.mouseUp(with: try event(.leftMouseUp, end))
                XCTAssertEqual(page.annotations.count, initialCount + 1)
                gesture.delta = -0.2
                view.magnify(with: gesture)
                XCTAssertEqual(view.scaleFactor, 2)
                XCTAssertEqual(view.tool, tool)
                reader.undoAnnotation()
                XCTAssertEqual(page.annotations.count, initialCount)
            }
        }
    }

    @MainActor func testCommittedInkUsesDisplayResolutionAfterZoomAndRedo() async throws {
        let document = PDFDocument(), page = PDFPage()
        page.setBounds(NSRect(x: 0, y: 0, width: 500, height: 600), for: .mediaBox)
        document.insert(page, at: 0)
        let reader = PDFReaderController(document: document, continuous: false)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 320),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = reader.view
        window.orderBack(nil)
        defer { window.orderOut(nil); reader.stop() }
        reader.setZoom(2)
        reader.view.layoutDocumentView()
        let center = reader.view.convert(NSPoint(x: 270, y: 160), to: page)
        let points = [NSPoint(x: center.x - 40, y: center.y - 8), NSPoint(x: center.x + 40, y: center.y + 8)]
        reader.addInk(points: points, on: page, color: .blue, width: 2.5)
        reader.addInk(points: points, on: page, color: .yellow.withAlphaComponent(0.3), width: 15)
        let root = try XCTUnwrap(reader.view.documentView?.layer)
        // Inspect the on-screen backing stores. PDFPage.draw bypasses them.
        func surfaces(_ layer: CALayer) -> [CALayer] {
            if layer.contents != nil, layer.bounds.width > 80, layer.bounds.width < 150,
               layer.bounds.height < layer.bounds.width { return [layer] }
            return (layer.sublayers ?? []).flatMap(surfaces)
        }
        for zoom in [2.0, 3.0, 1.5] {
            reader.setZoom(zoom)
            if zoom == 1.5 { reader.undoAnnotation(); reader.redoAnnotation() }
            let expected = zoom * window.backingScaleFactor
            for _ in 0..<50 {
                try await Task.sleep(for: .milliseconds(20))
                let layers = surfaces(root)
                if layers.count == 2 && layers.allSatisfy({ $0.contentsScale >= expected && $0.magnificationFilter != .nearest }) { break }
            }
            let layers = surfaces(root)
            XCTAssertEqual(layers.count, 2)
            for layer in layers {
                XCTAssertGreaterThanOrEqual(layer.contentsScale, expected)
                XCTAssertFalse(layer.magnificationFilter == .nearest)
            }
        }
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
