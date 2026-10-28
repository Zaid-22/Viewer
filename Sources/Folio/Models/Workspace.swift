import SwiftUI
import UniformTypeIdentifiers
import Combine

@MainActor final class Workspace: ObservableObject {
    @Published var tabs: [DocumentSession] = []
    @Published var selectedID: UUID? {
        willSet { checkpoint() }
        didSet { observeActive(); syncReadingControls() }
    }
    @Published var alert: String?
    @Published var sidebarVisible = true { didSet { active?.pdf?.sidebarVisible = sidebarVisible; checkpoint() } }
    @Published var readingMode = false { didSet { active?.pdf?.readingMode = readingMode; if readingMode { active?.pdf?.annotationTool = .select }; checkpoint() } }
    @Published var showingHome = true
    @Published var missingItem: RecentDocument?
    @Published var reopenMessage = "Select the document again to restore access. Your reading position will be kept."
    private var activeObservation: AnyCancellable?
    private var syncing = false
    let preferences = Preferences()
    let recents: RecentDocuments
    var active: DocumentSession? { tabs.first { $0.id == selectedID } }
    init(recents: RecentDocuments? = nil) { self.recents = recents ?? RecentDocuments(); newTab(); showingHome = true }
    func checkpoint() { if !syncing { active?.pdf?.checkpoint() } }
    private func observeActive() {
        activeObservation = active?.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
    }
    func syncReadingControls() {
        syncing = true
        readingMode = active?.pdf?.readingMode ?? false
        sidebarVisible = active?.pdf?.sidebarVisible ?? true
        syncing = false
    }
    func home() { checkpoint(); showingHome = true }
    func select(_ id: UUID) { selectedID = id; showingHome = false }
    func toggleReadingMode() { readingMode.toggle() }
    func openPDFPanel() { openPanel(pdfOnly: true) }
    func newTab() { let tab = DocumentSession(); tabs.append(tab); selectedID = tab.id; showingHome = true }
    func openPanel() { openPanel(pdfOnly: false) }
    private func openPanel(pdfOnly: Bool) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = pdfOnly ? [.pdf] : DocumentKind.types
        panel.allowsMultipleSelection = true; panel.canChooseDirectories = false
        panel.message = "Choose PDF, Markdown, or Word documents to read."
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            Task { @MainActor in panel.urls.forEach { self?.open($0) } }
        }
    }
    func open(_ url: URL, historyID: String? = nil) {
        guard url.isFileURL else { alert = "Only local document files can be opened."; return }
        do {
            let kind = try DocumentKind(url: url)
            if let existing = tabs.first(where: { $0.url?.standardizedFileURL == url.standardizedFileURL }) {
                if existing.error == nil {
                    if let historyID {
                        let changedIdentity = existing.historyID != historyID
                        let saved = changedIdentity ? recents.item(id: historyID)?.readingState : nil
                        existing.historyID = historyID
                        if !existing.loading {
                            existing.historyID = recents.record(url, kind: kind, replacingID: historyID)
                            if let saved { existing.pdf?.restore(saved) }
                        }
                    }
                    selectedID = existing.id; showingHome = false; return
                }
                close(existing.id, createEmpty: false)
            }
            if let empty = active, empty.url == nil { close(empty.id, createEmpty: false) }
            let tab = DocumentSession(url: url, kind: kind)
            tab.historyID = historyID ?? recents.items.first { $0.path == url.standardizedFileURL.path }?.id
            tabs.append(tab); selectedID = tab.id; showingHome = false
            tab.load(preferences: preferences) { [weak self, weak tab] url, kind in
                guard let self, let tab else { return }
                let saved = tab.historyID.flatMap { self.recents.item(id: $0)?.readingState }
                tab.historyID = self.recents.record(url, kind: kind, replacingID: tab.historyID)
                if let pdf = tab.pdf {
                    if let saved { pdf.restore(saved) }
                    pdf.onReadingState = { [weak self, weak tab, weak pdf] state in
                        guard let id = tab?.historyID, let pdf else { return }
                        self?.recents.update(id, state: state, pageCount: pdf.pageCount)
                    }
                }
                if self.selectedID == tab.id { self.syncReadingControls() }
            }
        } catch { alert = error.localizedDescription }
    }
    func reopen(_ item: RecentDocument) {
        missingItem = nil
        // A retained tab already holds its file scope and the latest position/annotations.
        if let existing = tabs.first(where: { $0.error == nil && ($0.historyID == item.id || $0.url?.standardizedFileURL.path == item.path) }) {
            select(existing.id)
            return
        }
        do {
            let url = try recents.resolve(item)
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let handle = try FileHandle(forReadingFrom: url)
            try handle.close()
            open(url, historyID: item.id)
        }
        catch {
            let failure = error as NSError
            if failure.domain == NSCocoaErrorDomain && [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(failure.code) {
                reopenMessage = "“\(item.name)” could not be found at its saved location. If it moved or its drive is disconnected, reconnect the drive or choose Locate File. Your reading position will be kept."
            } else {
                reopenMessage = "Viewer could not reopen “\(item.name)” with its saved access. Choose Locate File and select the document to grant access again. This can be needed after an app update. Your reading position will be kept."
            }
            missingItem = item
        }
    }
    func close(_ id: UUID, createEmpty: Bool = true) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        guard confirmClose(tabs[index]) else { return }; tabs[index].close(); tabs.remove(at: index)
        if selectedID == id { selectedID = tabs.isEmpty ? nil : tabs[min(index, tabs.count - 1)].id }
        if tabs.isEmpty && createEmpty { newTab() }
    }
    func selectTab(_ delta: Int) { showingHome = false; guard let index = tabs.firstIndex(where: { $0.id == selectedID }), !tabs.isEmpty else { return }; selectedID = tabs[(index + delta + tabs.count) % tabs.count].id }
    func showSearch() { showingHome = false; active?.searchVisible = true; active?.searchRequestID = UUID() }
    func locate(_ item: RecentDocument) {
        let panel = NSOpenPanel(); panel.allowedContentTypes = item.kind == .pdf ? [.pdf] : DocumentKind.types
        panel.message = "Select “\(item.name)” to restore access. Its reading position will be kept."
        panel.directoryURL = URL(fileURLWithPath: item.path).deletingLastPathComponent()
        panel.nameFieldStringValue = item.name
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // The user's explicit selection authorizes updating this history entry.
        open(url, historyID: item.id)
    }
    @discardableResult func saveAnnotatedCopy(_ session: DocumentSession? = nil) -> Bool {
        guard let session = session ?? active, let pdf = session.pdf, let original = session.url else { return false }
        let panel = NSSavePanel(); panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = original.deletingPathExtension().lastPathComponent + " — Annotated.pdf"
        panel.title = "Save Annotated Copy"
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do { try pdf.saveCopy(to: url, original: original); return true }
        catch { alert = error.localizedDescription; return false }
    }
    func confirmClose(_ session: DocumentSession) -> Bool {
        guard session.pdf?.hasUnsavedAnnotations == true else { return true }
        let prompt = NSAlert(); prompt.messageText = "Save annotations to “\(session.title)”?"
        prompt.informativeText = "Save a separate PDF copy to keep your pen and marker changes."
        prompt.addButton(withTitle: "Save Copy…"); prompt.addButton(withTitle: "Cancel"); prompt.addButton(withTitle: "Discard")
        switch prompt.runModal() {
        case .alertFirstButtonReturn: return saveAnnotatedCopy(session)
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }
    func prepareToClose() -> Bool {
        checkpoint()
        return tabs.allSatisfy { confirmClose($0) }
    }
    func acceptDrop(_ providers: [NSItemProvider]) -> Bool {
        let supported = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        for provider in supported {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { [weak self] item, error in
                let url: URL?
                if let data = item as? Data { url = URL(dataRepresentation: data, relativeTo: nil) }
                else { url = item as? URL }
                Task { @MainActor in
                    if let url { self?.open(url) } else { self?.alert = error?.localizedDescription ?? "The dropped file could not be opened. Try Open instead." }
                }
            }
        }
        return !supported.isEmpty
    }
}
