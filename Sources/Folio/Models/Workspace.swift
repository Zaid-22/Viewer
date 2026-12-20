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
    @Published var readingMode = false { didSet { active?.pdf?.readingMode = readingMode; checkpoint() } }
    @Published var showingHome = true
    @Published var librarySearchID = UUID()
    @Published var libraryQuery = ""
    @Published var libraryFilter = HomeDocumentFilter.all
    var reader: DocumentSession? { showingHome ? nil : active }
    @Published private(set) var preparingShare = false
    @Published var missingItem: RecentDocument?
    @Published var reopenMessage = "Select the document again to restore access. Your reading position will be kept."
    private var activeObservation: AnyCancellable?
    private var syncing = false
    let preferences = Preferences()
    let recents: RecentDocuments
    var active: DocumentSession? { tabs.first { $0.id == selectedID } }
    init(recents: RecentDocuments? = nil) { self.recents = recents ?? RecentDocuments(); newTab(); showingHome = true }
    func checkpoint() { if !syncing { active?.checkpoint() } }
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
    var canShareActive: Bool {
        !showingHome && active?.url != nil && active?.loading == false && active?.error == nil && !preparingShare
    }

    func share(from anchor: NSView, recent: RecentDocument? = nil) {
        guard !preparingShare else { return }
        let session: DocumentSession?
        if let recent {
            session = tabs.first { $0.error == nil && ($0.historyID == recent.id || $0.url?.standardizedFileURL.path == recent.path) }
        } else { session = active }
        if let session, session.loading { alert = "Wait for this document to finish opening before sharing."; return }
        let source: URL
        do {
            if let url = session?.url { source = url }
            else if let recent { source = try recents.resolve(recent) }
            else { return }
        } catch {
            if let recent {
                reopenMessage = "Locate “\(recent.name)” to restore access before sharing it. Your reading history will be kept."
                missingItem = recent
            } else { alert = error.localizedDescription }
            return
        }
        // Sharing is an export, not a save: keep the unsaved-change prompt and undo history.
        let data: Data?
        if let pdf = session?.pdf, pdf.needsShareSnapshot {
            pdf.view.cancelStroke()
            guard let snapshot = pdf.document.dataRepresentation() else {
                alert = "The annotated PDF could not be prepared for sharing."; return
            }
            data = snapshot
        } else { data = nil }
        preparingShare = true
        Task { [self] in
            defer { preparingShare = false }
            do {
                let copy = try await SharedDocumentCopy.prepare(source: source, pdfData: data)
                DocumentSharing(copy: copy) { [weak self] message in self?.alert = "Sharing failed. \(message)" }.show(from: anchor)
            } catch { alert = "This document could not be prepared for sharing. \(error.localizedDescription)" }
        }
    }
    func select(_ id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        if selectedID != id || showingHome {
            selectedID = id
            if let historyID = tab.historyID, !tab.loading, tab.error == nil { recents.markOpened(historyID) }
        }
        showingHome = tab.url == nil
    }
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
                        let saved = changedIdentity ? recents.item(id: historyID) : nil
                        existing.historyID = historyID
                        if !existing.loading {
                            existing.historyID = recents.record(url, kind: kind, replacingID: historyID)
                            if let state = saved?.readingState { existing.pdf?.restore(state) }
                            if let state = saved?.textState, saved?.kind == kind { existing.text?.restore(state) }
                        }
                    }
                    select(existing.id); return
                }
                close(existing.id, createEmpty: false)
            }
            if let empty = active, empty.url == nil { close(empty.id, createEmpty: false) }
            let tab = DocumentSession(url: url, kind: kind)
            tab.historyID = historyID ?? recents.items.first { $0.path == url.standardizedFileURL.path }?.id
            tabs.append(tab); selectedID = tab.id; showingHome = false
            tab.load(preferences: preferences) { [weak self, weak tab] url, kind in
                guard let self, let tab else { return }
                let saved = tab.historyID.flatMap { self.recents.item(id: $0) }
                tab.historyID = self.recents.record(url, kind: kind, replacingID: tab.historyID)
                if let pdf = tab.pdf {
                    if let state = saved?.readingState { pdf.restore(state) }
                    pdf.onReadingState = { [weak self, weak tab, weak pdf] state in
                        guard let id = tab?.historyID, let pdf else { return }
                        self?.recents.update(id, state: state, pageCount: pdf.pageCount)
                    }
                } else if let text = tab.text {
                    if let state = saved?.textState, saved?.kind == kind { text.restore(state) }
                    text.onReadingState = { [weak self, weak tab] state in
                        guard let id = tab?.historyID else { return }
                        self?.recents.update(id, textState: state)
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
        if selectedID == id {
            selectedID = tabs.isEmpty ? nil : tabs[min(index, tabs.count - 1)].id
            if active?.url == nil { showingHome = true }
        }
        if tabs.isEmpty && createEmpty { newTab() }
    }
    func selectTab(_ delta: Int) {
        guard let index = tabs.firstIndex(where: { $0.id == selectedID }) else { return }
        select(tabs[(index + delta + tabs.count) % tabs.count].id)
    }
    func showSearch() {
        if showingHome { librarySearchID = UUID(); return }
        guard let reader, reader.canRead else { return }
        reader.searchVisible = true
        reader.searchRequestID = UUID()
    }
    func locate(_ item: RecentDocument) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = item.kind.contentTypes
        panel.message = "Select “\(item.name)” to restore access. Its reading position will be kept."
        panel.directoryURL = URL(fileURLWithPath: item.path).deletingLastPathComponent()
        panel.nameFieldStringValue = item.name
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // The user's explicit selection authorizes updating this history entry.
        open(url, historyID: item.id)
    }
    @discardableResult func saveOriginal(_ session: DocumentSession? = nil) -> Bool {
        guard let session = session ?? active, let pdf = session.pdf,
              let original = session.writeURL ?? session.url else { return false }
        do {
            try pdf.saveOriginal(to: original)
            return true
        } catch let error as PDFSaveError {
            return offerSaveCopy(session, reason: error.localizedDescription)
        } catch {
            let failure = error as NSError
            let denied = failure.domain == NSCocoaErrorDomain &&
                [NSFileWriteNoPermissionError, NSFileReadNoPermissionError].contains(failure.code)
            guard denied else { alert = error.localizedDescription; return false }
            // Older history entries hold read-only bookmarks. A native Save panel can
            // renew write access; selecting the existing name updates that same PDF.
            return authorizeSave(session, original: original)
        }
    }
    private func authorizeSave(_ session: DocumentSession, original: URL) -> Bool {
        guard let pdf = session.pdf else { return false }
        let panel = NSSavePanel(); panel.allowedContentTypes = [.pdf]
        panel.title = "Save PDF"
        panel.message = "Allow Viewer to save changes to this PDF. Keep its current name to update the original, or choose another name to save a copy."
        panel.directoryURL = original.deletingLastPathComponent()
        panel.nameFieldStringValue = original.lastPathComponent
        guard panel.runModal() == .OK, let destination = panel.url else { return false }
        let scoped = destination.startAccessingSecurityScopedResource()
        defer { if scoped { destination.stopAccessingSecurityScopedResource() } }
        do {
            if destination.resolvingSymlinksInPath().standardizedFileURL == original.resolvingSymlinksInPath().standardizedFileURL {
                try pdf.saveOriginal(to: destination)
                session.retainWriteAccess(to: destination)
                session.historyID = recents.record(destination, kind: .pdf, replacingID: session.historyID)
            } else {
                try pdf.saveCopy(to: destination, original: original)
            }
            return true
        } catch let error as PDFSaveError {
            return offerSaveCopy(session, reason: error.localizedDescription)
        } catch { alert = error.localizedDescription; return false }
    }
    private func offerSaveCopy(_ session: DocumentSession, reason: String) -> Bool {
        let prompt = NSAlert(); prompt.messageText = "The original PDF could not be saved"
        prompt.informativeText = reason
        prompt.addButton(withTitle: "Save Copy…"); prompt.addButton(withTitle: "Cancel")
        return prompt.runModal() == .alertFirstButtonReturn && saveAnnotatedCopy(session)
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
        prompt.informativeText = "Save updates the original PDF. You can also save a separate copy."
        prompt.addButton(withTitle: "Save"); prompt.addButton(withTitle: "Cancel"); prompt.addButton(withTitle: "Discard")
        prompt.addButton(withTitle: "Save Copy…")
        switch prompt.runModal() {
        case .alertFirstButtonReturn: return saveOriginal(session)
        case .alertThirdButtonReturn: return true
        case NSApplication.ModalResponse(rawValue: NSApplication.ModalResponse.alertThirdButtonReturn.rawValue + 1): return saveAnnotatedCopy(session)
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
            provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { [weak self] data, error in
                let url = data.flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
                Task { @MainActor in
                    if let url { self?.open(url) } else { self?.alert = error?.localizedDescription ?? "The dropped file could not be opened. Try Open instead." }
                }
            }
        }
        return !supported.isEmpty
    }
}
