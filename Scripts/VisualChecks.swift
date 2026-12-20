// Offscreen layout snapshots of the actual AppKit reader views, not a UI mockup.
import AppKit
import Foundation
import SwiftUI
import PDFKit
import CoreImage
@main struct VisualChecks {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let destination = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let defaults = UserDefaults(suiteName: "ViewerVisualChecks.\(UUID())")!
        // Rendering fixtures should not request durable access to files in the checkout.
        let history = RecentDocuments(defaults: defaults, bookmarks: FileBookmarks(
            create: { Data($0.path.utf8) }, resolve: { (URL(fileURLWithPath: String(decoding: $0, as: UTF8.self)), false) }))
        let id = history.record(root.appendingPathComponent("Fixtures/Searchable.pdf"), kind: .pdf)!
        var state = PDFReadingState(); state.page = 1
        history.update(id, state: state, pageCount: 3)
        history.togglePin(history.item(id: id)!)
        let markdownID = history.record(root.appendingPathComponent("Fixtures/Welcome.md"), kind: .markdown)!
        history.togglePin(history.item(id: markdownID)!)
        history.record(root.appendingPathComponent("Fixtures/Formatted.docx"), kind: .word)
        history.record(root.appendingPathComponent("Fixtures/Long-Technical.markdown"), kind: .markdown)
        history.record(root.appendingPathComponent("Fixtures/Outlined.pdf"), kind: .pdf)
        history.markOpened(id)
        let workspace = Workspace(recents: history)
        let pdfReader = PDFReaderController(document: PDFDocument(), continuous: true)
        pdfReader.annotationTool = .eraser
        defer { pdfReader.stop() }
        NSApplication.shared.applicationIconImage = NSImage(contentsOf: root.appendingPathComponent("Configuration/AppIcon.icns"))
        for (dark, width, empty, grid) in [(false, 1000.0, false, false), (true, 1000.0, false, false),
            (false, 780.0, false, false), (false, 780.0, true, false), (true, 780.0, true, false), (false, 1000.0, false, true)] {
            defaults.set(grid, forKey: "library.grid")
            let displayedHistory = empty ? RecentDocuments(defaults: UserDefaults(suiteName: "ViewerEmptyVisual.\(UUID())")!) : history
            let home = NSHostingView(rootView: HomeView(workspace: workspace, recents: displayedHistory)
                .defaultAppStorage(defaults)
                .environment(\.colorScheme, dark ? .dark : .light)
                .background(dark ? Color(red: 0.12, green: 0.12, blue: 0.13) : Color.white))
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 800), styleMask: [.titled], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.contentView = home; home.frame = NSRect(x: 0, y: 0, width: width, height: 800)
            home.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            if let bitmap = home.bitmapImageRepForCachingDisplay(in: home.bounds) {
                home.cacheDisplay(in: home.bounds, to: bitmap)
                try bitmap.representation(using: .png, properties: [:])!.write(to: destination.appendingPathComponent(grid ? "home-grid.png" : empty ? (dark ? "home-empty-dark.png" : "home-empty.png") : width == 780 ? "home-compact.png" : dark ? "home-dark.png" : "home-light.png"))
            }
            pdfReader.annotationTool = grid ? .pen : .eraser
            let toolbar = NSHostingView(rootView: AnnotationToolbar(reader: pdfReader, workspace: workspace)
                .environment(\.colorScheme, dark ? .dark : .light)
                .background(dark ? Color(red: 0.12, green: 0.12, blue: 0.13) : Color.white))
            let toolbarWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width == 780 ? 480 : 1050, height: 105), styleMask: [.titled], backing: .buffered, defer: false)
            toolbarWindow.appearance = window.appearance
            toolbarWindow.contentView = toolbar
            toolbar.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            if let bitmap = toolbar.bitmapImageRepForCachingDisplay(in: toolbar.bounds) {
                toolbar.cacheDisplay(in: toolbar.bounds, to: bitmap)
                let name = grid ? "pen-toolbar.png" : width == 780 ? "eraser-compact.png" : dark ? "eraser-dark.png" : "eraser-light.png"
                try bitmap.representation(using: .png, properties: [:])!.write(to: destination.appendingPathComponent(name))
            }
        }
        if CommandLine.arguments.contains("--chrome-only") { return }
        // Compare vector preview geometry with exported ink. These images cannot verify
        // the timing of PDFKit's on-screen tile handoff.
        let inkDocument = PDFDocument(), inkPage = PDFPage()
        inkPage.setBounds(NSRect(x: 0, y: 0, width: 450, height: 300), for: .mediaBox)
        inkDocument.insert(inkPage, at: 0)
        let inkReader = PDFReaderController(document: inkDocument, continuous: false)
        defer { inkReader.stop() }
        let inkWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        inkWindow.contentView = inkReader.view
        inkReader.view.layoutSubtreeIfNeeded(); inkReader.fitPage(); inkReader.view.layoutDocumentView()
        inkReader.annotationTool = .pen; inkReader.penColor = InkSwatch.all[1].color; inkReader.strokeWidth = 4
        func event(_ type: NSEvent.EventType, point: NSPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: inkReader.view.convert(inkReader.view.convert(point, from: inkPage), to: nil), modifierFlags: [], timestamp: 0, windowNumber: inkWindow.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        let samples = (0...60).map { NSPoint(x: 50 + Double($0) * 5, y: 150 + sin(Double($0) / 6) * 55) }
        for tool in [AnnotationTool.pen, .marker] {
            inkReader.annotationTool = tool
            inkReader.view.mouseDown(with: event(.leftMouseDown, point: samples[0]))
            for sample in samples.dropFirst() { inkReader.view.mouseDragged(with: event(.leftMouseDragged, point: sample)) }
            for committed in [false, true] {
                let image = NSImage(size: inkReader.view.bounds.size)
                image.lockFocus()
                NSColor.white.setFill(); inkReader.view.bounds.fill()
                let context = NSGraphicsContext.current!.cgContext
                if committed {
                    inkReader.view.mouseUp(with: event(.leftMouseUp, point: samples.last!))
                    // Draw the reopened PDF at the same backing scale as the preview.
                    // A page thumbnail would introduce a second, lower resolution raster.
                    let saved = PDFDocument(data: inkDocument.dataRepresentation()!)!
                    let pageRect = inkReader.view.convert(inkPage.bounds(for: .mediaBox), from: inkPage)
                    context.translateBy(x: pageRect.minX, y: pageRect.minY)
                    context.scaleBy(x: inkReader.view.scaleFactor, y: inkReader.view.scaleFactor)
                    saved.page(at: 0)!.draw(with: .mediaBox, to: context)
                } else if let preview = inkReader.view.subviews.compactMap({ $0 as? InkPreviewView }).first {
                    context.translateBy(x: preview.frame.minX, y: preview.frame.minY)
                    preview.layer?.render(in: context)
                }
                image.unlockFocus()
                let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
                let name = tool.rawValue.lowercased() + (committed ? "-committed.png" : "-preview.png")
                try bitmap.representation(using: .png, properties: [:])!.write(to: destination.appendingPathComponent(name))
            }
            inkReader.undoAnnotation()
        }
        // Inspect PDF night colors using the exact compositor filters used by the reader.
        let nightDocument = PDFDocument(url: root.appendingPathComponent("Fixtures/Searchable.pdf"))!
        let nightPage = nightDocument.page(at: 0)!
        let sampleInk = AnnotationPDFView.ink(points: [NSPoint(x: 60, y: 170), NSPoint(x: 220, y: 190)], page: nightPage, color: InkSwatch.all[1].color, width: 5)!
        nightPage.addAnnotation(sampleInk)
        let pageBitmap = NSBitmapImageRep(data: nightPage.thumbnail(of: NSSize(width: 650, height: 850), for: .mediaBox).tiffRepresentation!)!
        try pageBitmap.representation(using: .png, properties: [:])!.write(to: destination.appendingPathComponent("pdf-original-colors.png"))
        var filteredPage = CIImage(cgImage: pageBitmap.cgImage!)
        for filter in PDFPageDisplay.darkFilters() {
            filter.setValue(filteredPage, forKey: kCIInputImageKey); filteredPage = filter.outputImage!
        }
        let imageContext = CIContext(options: [.useSoftwareRenderer: false])
        if let renderedPage = imageContext.createCGImage(filteredPage, from: filteredPage.extent) {
            let darkBitmap = NSBitmapImageRep(cgImage: renderedPage)
            try darkBitmap.representation(using: .png, properties: [:])!.write(to: destination.appendingPathComponent("pdf-dark-pages.png"))
        } else {
            print("SKIP dark-page raster: Core Image rendering is unavailable in this execution environment.")
        }
        let style = ReadingStyle(size: 16, serif: false, spacing: 4)
        for (file, kind) in [("Welcome.md", DocumentKind.markdown), ("Formatted.docx", .word)] {
            let loaded = try DocumentLoader.load(url: root.appendingPathComponent("Fixtures/" + file), kind: kind, style: style)
            for dark in [false, true] {
                let reader = TextReaderController(document: loaded.rich!, rendered: loaded.rendered!, style: style)
                let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 1050), styleMask: [.titled], backing: .buffered, defer: false)
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                window.contentView = reader.scrollView
                reader.scrollView.layoutSubtreeIfNeeded()
                reader.textView.layoutManager?.ensureLayout(for: reader.textView.textContainer!)
                reader.textView.sizeToFit()
                reader.scrollView.contentView.scroll(to: .zero)
                reader.scrollView.displayIfNeeded()
                guard let bitmap = reader.scrollView.bitmapImageRepForCachingDisplay(in: reader.scrollView.bounds) else { fatalError("Cannot render snapshot") }
                reader.scrollView.cacheDisplay(in: reader.scrollView.bounds, to: bitmap)
                let name = kind.rawValue + (dark ? "-dark" : "-light") + ".png"
                try bitmap.representation(using: .png, properties: [:])!.write(to: destination.appendingPathComponent(name))
                print("Rendered \(name), text width \(reader.textView.frame.width), height \(reader.textView.frame.height)")
                reader.stop()
            }
        }
    }
}
