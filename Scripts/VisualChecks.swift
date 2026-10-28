// Offscreen layout snapshots of the actual AppKit reader views, not a UI mockup.
import AppKit
import Foundation
import SwiftUI
import PDFKit
@main struct VisualChecks {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let destination = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let defaults = UserDefaults(suiteName: "ViewerVisualChecks.\(UUID())")!
        let history = RecentDocuments(defaults: defaults)
        let id = history.record(root.appendingPathComponent("Fixtures/Searchable.pdf"), kind: .pdf)!
        var state = PDFReadingState(); state.page = 1
        history.update(id, state: state, pageCount: 3)
        let workspace = Workspace(recents: history)
        let pdfReader = PDFReaderController(document: PDFDocument(), continuous: true)
        pdfReader.annotationTool = .eraser
        defer { pdfReader.stop() }
        NSApplication.shared.applicationIconImage = NSImage(contentsOf: root.appendingPathComponent("Configuration/AppIcon.icns"))
        for dark in [false, true] {
            let home = NSHostingView(rootView: HomeView(workspace: workspace, recents: history)
                .environment(\.colorScheme, dark ? .dark : .light)
                .background(dark ? Color(red: 0.12, green: 0.12, blue: 0.13) : Color.white))
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 740), styleMask: [.titled], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.contentView = home; home.frame = NSRect(x: 0, y: 0, width: 1000, height: 740)
            home.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            if let bitmap = home.bitmapImageRepForCachingDisplay(in: home.bounds) {
                home.cacheDisplay(in: home.bounds, to: bitmap)
                try bitmap.representation(using: .png, properties: [:])!.write(to: destination.appendingPathComponent(dark ? "home-dark.png" : "home-light.png"))
            }
            let toolbar = NSHostingView(rootView: AnnotationToolbar(reader: pdfReader, workspace: workspace)
                .environment(\.colorScheme, dark ? .dark : .light)
                .background(dark ? Color(red: 0.12, green: 0.12, blue: 0.13) : Color.white))
            let toolbarWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1050, height: 60), styleMask: [.titled], backing: .buffered, defer: false)
            toolbarWindow.appearance = window.appearance
            toolbarWindow.contentView = toolbar
            toolbar.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            if let bitmap = toolbar.bitmapImageRepForCachingDisplay(in: toolbar.bounds) {
                toolbar.cacheDisplay(in: toolbar.bounds, to: bitmap)
                try bitmap.representation(using: .png, properties: [:])!.write(to: destination.appendingPathComponent(dark ? "eraser-dark.png" : "eraser-light.png"))
            }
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
