import AppKit
import SwiftUI

/// A private copy keeps sharing independent of tabs, file permissions, and later edits.
final class SharedDocumentCopy: @unchecked Sendable {
    let url: URL
    private let directory: URL
    private var handedOff = false
    private static var cacheRoot: URL { FileManager.default.temporaryDirectory.appendingPathComponent("Viewer-SharedCopies", isDirectory: true) }

    private init(url: URL, directory: URL) { self.url = url; self.directory = directory }

    static func prepare(source: URL, pdfData: Data? = nil) async throws -> SharedDocumentCopy {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        return try await Task.detached(priority: .userInitiated) {
            cleanupExpired()
            let directory = cacheRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let destination = directory.appendingPathComponent(source.lastPathComponent)
            do {
                if let pdfData { try pdfData.write(to: destination, options: .atomic) }
                else { try FileManager.default.copyItem(at: source, to: destination) }
                return SharedDocumentCopy(url: destination, directory: directory)
            } catch {
                try? FileManager.default.removeItem(at: directory)
                throw error
            }
        }.value
    }

    // Copy and third-party extensions may consume the URL after their completion callback.
    // Keep handed-off snapshots for a grace period; clean stale snapshots on subsequent use.
    func retainForDeferredReaders() { handedOff = true }
    static func cleanupExpired() {
        let cutoff = Date().addingTimeInterval(-24 * 60 * 60)
        let entries = (try? FileManager.default.contentsOfDirectory(at: cacheRoot, includingPropertiesForKeys: [.creationDateKey])) ?? []
        for entry in entries {
            guard UUID(uuidString: entry.lastPathComponent) != nil,
                  let date = try? entry.resourceValues(forKeys: [.creationDateKey]).creationDate, date < cutoff else { continue }
            try? FileManager.default.removeItem(at: entry)
        }
    }
    deinit { if !handedOff { try? FileManager.default.removeItem(at: directory) } }
}

/// Retained until the picker is cancelled or the selected service completes, even if its tab closes.
@MainActor final class DocumentSharing: NSObject, NSSharingServicePickerDelegate, NSSharingServiceDelegate {
    private static var active: [UUID: DocumentSharing] = [:]
    private let id = UUID()
    private let copy: SharedDocumentCopy
    private var picker: NSSharingServicePicker?
    private let failure: (String) -> Void

    init(copy: SharedDocumentCopy, failure: @escaping (String) -> Void) {
        self.copy = copy; self.failure = failure
    }

    func show(from view: NSView) {
        guard view.window != nil else { return }
        copy.retainForDeferredReaders()
        Self.active[id] = self
        let picker = NSSharingServicePicker(items: [copy.url])
        self.picker = picker; picker.delegate = self
        picker.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }

    nonisolated func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker, didChoose service: NSSharingService?) {
        if service == nil { Task { @MainActor in self.finish() } }
    }

    nonisolated func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker,
                              delegateFor sharingService: NSSharingService) -> NSSharingServiceDelegate? { self }

    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) { finish() }

    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        if (error as NSError).code != NSUserCancelledError { failure(error.localizedDescription) }
        finish()
    }

    private func finish() { picker = nil; Self.active[id] = nil }
}

/// AppKit supplies an actual button anchor for the system sharing picker.
struct QuickShareButton: NSViewRepresentable {
    var title: String = ""
    var enabled = true
    var action: (NSView) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }
    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(title: title, target: context.coordinator, action: #selector(Coordinator.share(_:)))
        button.bezelStyle = .rounded
        button.image = NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: "Quick Share")
        button.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        button.setAccessibilityLabel("Quick Share")
        return button
    }
    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.action = action
        button.title = title; button.isEnabled = enabled
        button.toolTip = "Share a copy using AirDrop, Mail, or another app"
    }
    final class Coordinator: NSObject {
        var action: (NSView) -> Void
        init(action: @escaping (NSView) -> Void) { self.action = action }
        @objc func share(_ sender: NSButton) { action(sender) }
    }
}
