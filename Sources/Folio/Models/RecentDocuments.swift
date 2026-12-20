import Foundation
import SwiftData

/// Isolates macOS bookmark operations so stale and invalid grants can be exercised in tests.
struct FileBookmarks {
    var create: (URL) throws -> Data
    var resolve: (Data) throws -> (url: URL, stale: Bool)
    static let system = FileBookmarks(create: { url in
        try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
    }, resolve: { data in
        var stale = false
        let url = try URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
        return (url, stale)
    })
}

struct RecentDocument: Codable, Identifiable {
    var id: String { identifier ?? path }
    let name: String
    let path: String
    var bookmark: Data?
    var opened: Date
    var pinned: Bool
    var kind: DocumentKind
    var identifier: String?
    var readingState: PDFReadingState?
    var pageCount: Int?
    var textState: TextReadingState?
}

@MainActor final class RecentDocuments: ObservableObject {
    @Published private(set) var items: [RecentDocument] = []
    @Published private(set) var storageError: String?
    private var cachedEntries: [DocumentHistoryEntry]?
    private var container: ModelContainer?
    private let bookmarks: FileBookmarks
    private var context: ModelContext? { container?.mainContext }
    init(defaults: UserDefaults = .standard, storeURL: URL? = nil, bookmarks: FileBookmarks = .system) {
        self.bookmarks = bookmarks
        do {
            let schema = Schema([DocumentHistoryEntry.self])
            let config: ModelConfiguration
            if let storeURL {
                config = ModelConfiguration(schema: schema, url: storeURL, cloudKitDatabase: .none)
            } else {
                config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: defaults !== UserDefaults.standard, cloudKitDatabase: .none)
            }
            container = try ModelContainer(for: schema, configurations: [config])
            context?.autosaveEnabled = false
            // Import the earlier UserDefaults history once. Keep the original backup.
            if entries().isEmpty, let data = defaults.data(forKey: "recentDocuments"),
               let old = try? JSONDecoder().decode([RecentDocument].self, from: data),
               !defaults.bool(forKey: "history.swiftDataImported") {
                for item in old {
                    context?.insert(DocumentHistoryEntry(path: item.path, name: item.name, kind: item.kind.rawValue,
                        accessBookmark: item.bookmark, opened: item.opened, pinned: item.pinned))
                }
                try context?.save(); cachedEntries = nil
                defaults.set(true, forKey: "history.swiftDataImported")
            }
            refresh()
        } catch { storageError = "Reading history could not be opened. Your documents are safe. \(error.localizedDescription)" }
    }
    private func entries() -> [DocumentHistoryEntry] {
        if let cachedEntries { return cachedEntries }
        do {
            let result = try context?.fetch(FetchDescriptor<DocumentHistoryEntry>(sortBy: [SortDescriptor(\.opened, order: .reverse)])) ?? []
            cachedEntries = result; return result
        }
        catch { storageError = "Reading history could not be loaded: \(error.localizedDescription)"; return [] }
    }
    private func refresh() {
        items = entries().compactMap { e in
            guard let kind = DocumentKind(rawValue: e.kind) else { return nil }
            return RecentDocument(name: e.name, path: e.path, bookmark: e.accessBookmark, opened: e.opened,
                pinned: e.pinned, kind: kind, identifier: e.identifier,
                readingState: kind == .pdf ? e.readingData.flatMap { try? JSONDecoder().decode(PDFReadingState.self, from: $0) } : nil,
                pageCount: e.pageCount,
                textState: kind == .pdf ? nil : e.readingData.flatMap { try? JSONDecoder().decode(TextReadingState.self, from: $0) })
        }
    }
    private func save() {
        do { try context?.save(); cachedEntries = nil; refresh() }
        catch { storageError = "Reading history could not be saved: \(error.localizedDescription)" }
    }
    @discardableResult func record(_ url: URL, kind: DocumentKind, replacingID: String? = nil) -> String? {
        guard let context else { return nil }
        let path = url.standardizedFileURL.path
        let all = entries()
        let old = all.first { $0.identifier == replacingID } ?? all.first { $0.path == path }
        let entry = old ?? DocumentHistoryEntry(path: path, name: url.lastPathComponent, kind: kind.rawValue)
        if old == nil { context.insert(entry) }
        // Explicit reauthorization retains the original history ID and reading position.
        for duplicate in all where duplicate.path == path && duplicate.identifier != entry.identifier { context.delete(duplicate) }
        if entry.kind != kind.rawValue { entry.readingData = nil; entry.pageCount = 0 }
        if entry.path != path { entry.accessBookmark = nil }
        entry.path = path; entry.name = url.lastPathComponent; entry.kind = kind.rawValue; entry.opened = .now
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do { entry.accessBookmark = try bookmarks.create(url) }
        catch { storageError = "Access could not be remembered for “\(url.lastPathComponent)”. Use Locate File if asked on your next visit." }
        save(); return entry.identifier
    }
    func update(_ id: String, state: PDFReadingState, pageCount: Int) {
        guard let item = item(id: id), item.kind == .pdf,
              item.readingState != state || item.pageCount != pageCount else { return }
        storePosition(id, state: state, pageCount: pageCount)
    }
    func update(_ id: String, textState: TextReadingState) {
        guard let item = item(id: id), item.kind != .pdf, item.textState != textState else { return }
        storePosition(id, state: textState, pageCount: 0)
    }
    func markOpened(_ id: String) {
        guard let entry = entries().first(where: { $0.identifier == id }) else { return }
        entry.opened = .now
        save()
    }
    private func storePosition(_ id: String, state: some Encodable, pageCount: Int) {
        guard let e = entries().first(where: { $0.identifier == id }), let data = try? JSONEncoder().encode(state),
              e.readingData != data || e.pageCount != pageCount else { return }
        e.readingData = data; e.pageCount = pageCount; save()
    }
    func resolve(_ item: RecentDocument) throws -> URL {
        // A Home view may still hold an older value after access was renewed.
        let current = self.item(id: item.id) ?? item
        if let bookmark = current.bookmark, let resolved = try? bookmarks.resolve(bookmark) {
            let scoped = resolved.url.startAccessingSecurityScopedResource()
            defer { if scoped { resolved.url.stopAccessingSecurityScopedResource() } }
            // Refresh while the resolved scope is active; preserve ID, pins and reading state.
            if resolved.stale || resolved.url.standardizedFileURL.path != current.path {
                refreshAccess(current, url: resolved.url)
            }
            return resolved.url
        }
        // Missing/invalid bookmarks are not proof that the file is inaccessible. Attempt the
        // known path using the process's existing permissions; this does not bypass App Sandbox.
        let url = URL(fileURLWithPath: current.path)
        let handle = try FileHandle(forReadingFrom: url)
        try handle.close()
        refreshAccess(current, url: url)
        return url
    }
    private func refreshAccess(_ item: RecentDocument, url: URL) {
        guard let entry = entries().first(where: { $0.identifier == item.id }) else { return }
        if entry.path != url.standardizedFileURL.path { entry.accessBookmark = nil }
        entry.path = url.standardizedFileURL.path; entry.name = url.lastPathComponent
        do { entry.accessBookmark = try bookmarks.create(url) }
        catch { storageError = "This document can be opened now, but access could not be remembered. Select it with Locate File if asked again." }
        save()
    }
    func item(id: String) -> RecentDocument? { items.first { $0.id == id } }
    func togglePin(_ item: RecentDocument) { if let e = entries().first(where: { $0.identifier == item.id }) { e.pinned.toggle(); save() } }
    func remove(_ item: RecentDocument) { if let e = entries().first(where: { $0.identifier == item.id }) { context?.delete(e); save() } }
    func dismissError() { storageError = nil }
    func clearUnpinned() { for e in entries() where !e.pinned { context?.delete(e) }; save() }
}
