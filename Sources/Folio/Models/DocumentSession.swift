import AppKit
import Combine

/// Shared by the session and its load worker so closing a loading tab does not revoke access mid-read.
private final class ScopedFileAccess: @unchecked Sendable {
    let url: URL
    private let active: Bool
    init(_ url: URL) { self.url = url; active = url.startAccessingSecurityScopedResource() }
    deinit { if active { url.stopAccessingSecurityScopedResource() } }
}

@MainActor final class DocumentSession: ObservableObject, Identifiable {
    let id = UUID()
    let url: URL?
    let kind: DocumentKind?
    var historyID: String?
    @Published var loading = false
    @Published var error: String?
    @Published var pdf: PDFReaderController?
    @Published var text: TextReaderController?
    @Published var searchVisible = false
    @Published var query = ""
    @Published var matchCase = false
    @Published var markupVisible = false
    var canRead: Bool { text != nil || pdf?.locked == false }
    func toggleMarkup() {
        markupVisible.toggle()
        if !markupVisible { pdf?.annotationTool = .select }
    }
    func checkpoint() { pdf?.checkpoint(); text?.checkpoint() }
    @Published var searchRequestID = UUID()
    private var fileAccess: ScopedFileAccess?
    private var writeAccess: ScopedFileAccess?
    private(set) var writeURL: URL?
    private var task: Task<Void, Never>?
    private var forwarding: AnyCancellable?
    var title: String { url?.lastPathComponent ?? "New Tab" }
    init(url: URL? = nil, kind: DocumentKind? = nil) { self.url = url; self.kind = kind }
    func load(preferences: Preferences, onSuccess: @escaping (URL, DocumentKind) -> Void) {
        guard let url, let kind else { return }
        loading = true
        let access = ScopedFileAccess(url)
        fileAccess = access
        let style = preferences.style; let continuous = preferences.continuous
        task = Task { [weak self] in
            do {
                let worker = Task.detached(priority: .userInitiated) {
                    defer { withExtendedLifetime(access) {} }
                    try Task.checkCancellation()
                    return try DocumentLoader.load(url: url, kind: kind, style: style)
                }
                let loaded = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                guard let self, !Task.isCancelled else { return }
                if let document = loaded.pdf {
                    let reader = PDFReaderController(document: document, continuous: continuous, originalRevision: loaded.pdfRevision)
                    self.pdf = reader
                    self.forwarding = reader.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
                } else if let rich = loaded.rich, let rendered = loaded.rendered {
                    let reader = TextReaderController(document: rich, rendered: rendered, style: style)
                    self.text = reader
                    self.forwarding = reader.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
                }
                self.loading = false; onSuccess(url, kind)
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.loading = false; self.error = error.localizedDescription; self.releaseScope()
            }
        }
    }
    var matchCount: Int { pdf?.matchCount ?? text?.matchCount ?? 0 }
    var matchIndex: Int { pdf?.matchIndex ?? text?.matchIndex ?? 0 }
    var searching: Bool { pdf?.searching ?? text?.searching ?? false }
    var zoomPercent: Int { pdf?.zoomPercent ?? text?.zoomPercent ?? 100 }
    func search() { pdf?.search(query, matchCase: matchCase); text?.search(query, matchCase: matchCase) }
    func nextMatch(_ delta: Int = 1) { pdf?.nextMatch(delta); text?.nextMatch(delta) }
    func zoom(_ factor: Double) { pdf?.zoomBy(factor); text?.zoomBy(factor) }
    func resetZoom() { pdf?.fitPage(); text?.resetZoom() }
    func close() { task?.cancel(); pdf?.stop(); text?.stop(); forwarding = nil; pdf = nil; text = nil; releaseScope() }
    func retainWriteAccess(to url: URL) {
        writeAccess = ScopedFileAccess(url)
        writeURL = url
    }
    private func releaseScope() { fileAccess = nil; writeAccess = nil; writeURL = nil }
}
