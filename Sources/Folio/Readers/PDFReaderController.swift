import AppKit
import PDFKit

struct PDFOutlineItem: Identifiable {
    let id = UUID()
    let title: String
    let outline: PDFOutline
    var children: [PDFOutlineItem]?
}
@MainActor final class PDFReaderController: NSObject, ObservableObject, PDFDocumentDelegate {
    let view = AnnotationPDFView()
    let document: PDFDocument
    @Published var page = 1
    @Published var zoomPercent = 100
    @Published var continuous: Bool
    @Published var locked: Bool
    @Published var matchCount = 0
    @Published var matchIndex = 0
    @Published var searching = false
    @Published var outline: [PDFOutlineItem] = []
    private var matches: [PDFSelection] = []
    private var observations: [NSObjectProtocol] = []
    private var searchTask: Task<Void, Never>?
    private var acceptingMatches = false
    var fitMode = "page"
    @Published var readingMode = false
    @Published var sidebarVisible = true
    @Published var bookmarkedPages: [Int] = []
    @Published var layoutMode = "continuous"
    @Published var penColor: NSColor = InkSwatch.all[1].color { didSet { view.inkColor = penColor } }
    @Published var highlightColor: NSColor = InkSwatch.all[6].color { didSet { view.markerColor = highlightColor } }
    @Published var annotationTool: AnnotationTool = .select { didSet { view.tool = annotationTool } }
    @Published var strokeWidth: Double = 2.5 { didSet { view.strokeWidth = strokeWidth } }
    @Published var hasUnsavedAnnotations = false
    @Published var canUndoAnnotation = false
    @Published var canRedoAnnotation = false
    var onReadingState: ((PDFReadingState) -> Void)? { didSet { lastCheckpoint = nil } }
    private var lastCheckpoint: PDFReadingState?
    private var originalAnnotations: Set<ObjectIdentifier> = []
    // Saving a separate copy clears the close prompt, but the on-screen PDF may
    // still differ from the original file used by Share.
    var needsShareSnapshot: Bool { changedAnnotations != originalAnnotations }
    var canSaveOriginal: Bool { allowsAnnotations && (hasUnsavedAnnotations || needsShareSnapshot) }
    private var checkpointTimer: Timer?
    private var pendingRestore: PDFReadingState?
    private struct AnnotationEdit {
        let annotations: [(PDFPage, PDFAnnotation)]
        let removing: Bool
    }
    private var undoAnnotations: [AnnotationEdit] = []
    private var redoAnnotations: [AnnotationEdit] = []
    private var changedAnnotations: Set<ObjectIdentifier> = []
    private var savedAnnotations: Set<ObjectIdentifier> = []
    // Retain touched objects even when a redo branch is discarded so identities cannot be reused.
    private var trackedAnnotations: [ObjectIdentifier: PDFAnnotation] = [:]
    private var restoring = false
    private var originalRevision: PDFFileRevision?
    init(document: PDFDocument, continuous: Bool, originalRevision: PDFFileRevision? = nil) {
        self.document = document; self.continuous = continuous; locked = document.isLocked
        self.originalRevision = originalRevision
        super.init()
        view.inkColor = penColor; view.markerColor = highlightColor
        layoutMode = continuous ? "continuous" : "single"
        view.onStroke = { [weak self] page, annotation in self?.recordAnnotations([(page, annotation)]) }
        view.onErase = { [weak self] annotations in self?.recordAnnotations(annotations, removing: true) }
        view.onCancelTool = { [weak self] in self?.annotationTool = .select }
        view.onMarkupZoom = { [weak self] factor, point in self?.zoomMarkup(by: factor, at: point) }
        view.onLayout = { [weak self] in self?.restoreIfReady() }
        checkpointTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { guard let self, self.view.window != nil else { return }; self.checkpoint() }
        }
        view.document = document; view.displayMode = continuous ? .singlePageContinuous : .singlePage
        view.displayDirection = .vertical; view.displaysPageBreaks = true
        view.backgroundColor = .windowBackgroundColor
        view.minScaleFactor = 0.1; view.maxScaleFactor = 8
        view.autoScales = true
        view.setAccessibilityLabel("PDF document")
        document.delegate = self
        outline = Self.makeOutline(document.outlineRoot)
        observations.append(NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: view, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updatePage() }
        })
        observations.append(NotificationCenter.default.addObserver(forName: .PDFViewScaleChanged, object: view, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.view.cancelStroke()
                self.view.scheduleInkResolutionUpdate()
                self.zoomPercent = Int(self.view.scaleFactor * 100)
            }
        })
        observations.append(NotificationCenter.default.addObserver(forName: .PDFViewVisiblePagesChanged, object: view, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.view.scheduleInkResolutionUpdate() }
        })
        view.postsFrameChangedNotifications = true
        observations.append(NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: view, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.view.cancelStroke(); if self?.fitMode == "width" { self?.fitWidth() } }
        })
    }
    var pageCount: Int { document.pageCount }
    func unlock(_ password: String) -> Bool {
        guard document.unlock(withPassword: password) else { return false }
        locked = false
        bookmarkedPages = bookmarkedPages.filter { $0 < pageCount }
        view.needsLayout = true
        outline = Self.makeOutline(document.outlineRoot)
        fitPage()
        return true
    }
    private func updatePage() { if let current = view.currentPage { page = document.index(for: current) + 1 } }
    func go(to number: Int) {
        view.cancelStroke()
        // Clamp before subtracting: a valid Int.min entered in the page field must not overflow.
        let index = min(max(number, 1), max(document.pageCount, 1)) - 1
        guard let page = document.page(at: index) else { return }
        view.go(to: page)
    }
    func go(to item: PDFOutlineItem) {
        view.cancelStroke()
        if let action = item.outline.action as? PDFActionGoTo { view.go(to: action.destination) }
        else if let destination = item.outline.destination { view.go(to: destination) }
    }
    func changeMode(_ value: Bool) { setLayout(value ? "continuous" : "single") }
    func setLayout(_ mode: String) {
        view.cancelStroke()
        layoutMode = ["single", "continuous", "twoUp", "twoUpContinuous"].contains(mode) ? mode : "continuous"
        continuous = layoutMode == "continuous" || layoutMode == "twoUpContinuous"
        view.displayMode = layoutMode == "single" ? .singlePage : layoutMode == "twoUp" ? .twoUp : layoutMode == "twoUpContinuous" ? .twoUpContinuous : .singlePageContinuous
        if fitMode == "width" { fitWidth() }
    }
    func zoomBy(_ factor: Double) { setZoom(view.scaleFactor * factor) }
    private func zoomMarkup(by factor: CGFloat, at location: NSPoint) {
        guard let page = view.page(for: location, nearest: true),
              let scroll = view.documentView?.enclosingScrollView else { return }
        let anchor = view.convert(location, to: page)
        zoomBy(factor)
        // The clip view is in scaled document coordinates and may be flipped.
        // Measure both positions in its new coordinate system after the zoom.
        let clip = scroll.contentView
        let actual = clip.convert(view.convert(anchor, from: page), from: view)
        let desired = clip.convert(location, from: view)
        let origin = clip.bounds.origin
        clip.scroll(to: NSPoint(x: origin.x + actual.x - desired.x, y: origin.y + actual.y - desired.y))
        scroll.reflectScrolledClipView(clip)
    }
    func setZoom(_ scale: Double) {
        guard scale.isFinite else { return }
        view.cancelStroke()
        fitMode = "custom"
        view.autoScales = false
        view.scaleFactor = min(view.maxScaleFactor, max(view.minScaleFactor, scale))
    }
    func fitPage() { view.cancelStroke(); fitMode = "page"; view.autoScales = true }
    func fitWidth() {
        view.cancelStroke()
        fitMode = "width"; view.autoScales = false
        guard let page = view.currentPage ?? document.page(at: 0), view.bounds.width > 40 else { return }
        let bounds = page.bounds(for: view.displayBox)
        let width = (page.rotation % 180 == 0 ? bounds.width : bounds.height) * (layoutMode.hasPrefix("twoUp") ? 2 : 1)
        guard width > 0 else { return }
        let scale = max(view.minScaleFactor, min(view.maxScaleFactor, (view.bounds.width - 28) / width))
        if abs(view.scaleFactor - scale) > 0.001 { view.scaleFactor = scale }
    }
    func search(_ query: String, matchCase: Bool = false) {
        acceptingMatches = false
        searchTask?.cancel(); document.cancelFindString()
        matches = []; matchCount = 0; matchIndex = 0; searching = false; view.highlightedSelections = []
        guard !query.isEmpty, !locked else { return }
        searching = true
        searchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled, let self else { return }
            self.acceptingMatches = true
            self.document.beginFindString(query, withOptions: matchCase ? [] : [.caseInsensitive])
        }
    }
    nonisolated func didMatchString(_ instance: PDFSelection) {
        MainActor.assumeIsolated { receiveMatch(instance) }
    }
    private func receiveMatch(_ instance: PDFSelection) {
        guard acceptingMatches, matches.count < 10_000 else { return }
        instance.color = NSColor.systemYellow.withAlphaComponent(0.45)
        matches.append(instance)
        // Avoid invalidating the entire SwiftUI workspace on every hit in a long document.
        if matches.count == 1 || matches.count.isMultiple(of: 100) { matchCount = matches.count }
        if matches.count == 1 { matchIndex = 1; showMatch() }
        if matches.count == 10_000 {
            acceptingMatches = false
            document.cancelFindString()
            searching = false
            view.highlightedSelections = matches
        }
    }
    nonisolated func documentDidEndDocumentFind(_ notification: Notification) {
        MainActor.assumeIsolated {
            guard acceptingMatches else { return }
            acceptingMatches = false
            matchCount = matches.count
            searching = false
            view.highlightedSelections = matches
        }
    }
    func nextMatch(_ delta: Int = 1) { guard !matches.isEmpty else { return }; matchIndex = (matchIndex - 1 + delta + matches.count) % matches.count + 1; showMatch() }
    private func showMatch() { let selection = matches[matchIndex - 1]; view.setCurrentSelection(selection, animate: false); view.go(to: selection) }
    func stop() { checkpoint(); checkpointTimer?.invalidate(); checkpointTimer = nil; view.cancelStroke(); view.onLayout = nil; view.onStroke = nil; view.onErase = nil; view.onCancelTool = nil; searchTask?.cancel(); document.cancelFindString(); document.delegate = nil; observations.forEach(NotificationCenter.default.removeObserver); observations = [] }
    var allowsAnnotations: Bool { !locked && document.allowsCommenting }
    func readingState() -> PDFReadingState {
        if var pending = pendingRestore {
            pending.readingMode = readingMode; pending.sidebarVisible = sidebarVisible; pending.bookmarks = bookmarkedPages
            return pending
        }
        let destination = view.currentDestination
        let clip = view.documentView?.enclosingScrollView?.contentView
        var state = PDFReadingState()
        state.page = destination?.page.map { document.index(for: $0) } ?? max(0, page - 1)
        state.x = Double(destination?.point.x ?? 0); state.y = Double(destination?.point.y ?? 0)
        state.scale = max(0.1, view.scaleFactor); state.fit = fitMode; state.layout = layoutMode
        state.readingMode = readingMode; state.sidebarVisible = sidebarVisible; state.bookmarks = bookmarkedPages
        state.scrollX = Double(clip?.bounds.origin.x ?? 0); state.scrollY = Double(clip?.bounds.origin.y ?? 0)
        state.viewportWidth = Double(clip?.bounds.width ?? 0); state.viewportHeight = Double(clip?.bounds.height ?? 0)
        return state
    }
    func restore(_ state: PDFReadingState) {
        pendingRestore = state; readingMode = state.readingMode; sidebarVisible = state.sidebarVisible
        bookmarkedPages = Array(Set(state.bookmarks.filter { $0 >= 0 && (locked || $0 < document.pageCount) })).sorted()
        view.needsLayout = true
    }
    private func restoreIfReady() {
        guard !restoring, !locked, view.window != nil, view.bounds.width > 100, view.bounds.height > 100,
              let state = pendingRestore, let target = document.page(at: min(max(0, state.page), max(0, pageCount - 1))) else { return }
        restoring = true
        pendingRestore = nil
        setLayout(state.layout)
        view.autoScales = false
        view.scaleFactor = state.scale.isFinite ? min(8, max(0.1, state.scale)) : 1
        switch state.fit {
        case "page": fitPage()
        case "width": fitWidth()
        default: fitMode = "custom"
        }
        view.layoutDocumentView()
        if state.x.isFinite && state.y.isFinite { view.go(to: PDFDestination(page: target, at: NSPoint(x: state.x, y: state.y))) }
        if let scroll = view.documentView?.enclosingScrollView,
           abs(scroll.contentView.bounds.width - state.viewportWidth) < 1,
           abs(scroll.contentView.bounds.height - state.viewportHeight) < 1,
           state.scrollX.isFinite, state.scrollY.isFinite {
            scroll.contentView.scroll(to: NSPoint(x: state.scrollX, y: state.scrollY))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
        updatePage(); restoring = false
    }
    func checkpoint() {
        guard !restoring, !locked, let onReadingState else { return }
        let state = readingState()
        guard lastCheckpoint != state else { return }
        guard [state.x, state.y, state.scale, state.scrollX, state.scrollY, state.viewportWidth, state.viewportHeight].allSatisfy(\.isFinite) else { return }
        lastCheckpoint = state
        onReadingState(state)
    }
    func toggleBookmark() { toggleBookmark(at: page - 1) }
    func toggleBookmark(at index: Int) {
        guard !locked, (0..<pageCount).contains(index) else { return }
        if bookmarkedPages.contains(index) { bookmarkedPages.removeAll { $0 == index } }
        else { bookmarkedPages.append(index); bookmarkedPages.sort() }
        checkpoint()
    }
    func addInk(points: [NSPoint], on page: PDFPage, color: NSColor = .systemBlue, width: CGFloat = 2.5) {
        guard allowsAnnotations, document.index(for: page) != NSNotFound,
              let annotation = AnnotationPDFView.ink(points: points, page: page, color: color, width: width) else { return }
        page.addAnnotation(annotation); recordAnnotations([(page, annotation)])
    }
    @discardableResult func highlightSelection() -> Bool {
        guard allowsAnnotations, let selection = view.currentSelection else { return false }
        var added: [(PDFPage, PDFAnnotation)] = []
        for line in selection.selectionsByLine() {
            for page in line.pages {
                let bounds = line.bounds(for: page)
                guard !bounds.isEmpty, !bounds.isInfinite else { continue }
                let annotation = PDFAnnotation(bounds: bounds, forType: .highlight, withProperties: nil)
                annotation.color = view.markerColor.withAlphaComponent(0.45)
                page.addAnnotation(annotation); added.append((page, annotation))
            }
        }
        guard !added.isEmpty else { return false }
        recordAnnotations(added); view.clearSelection(); return true
    }
    private func recordAnnotations(_ group: [(PDFPage, PDFAnnotation)], removing: Bool = false) {
        let edit = AnnotationEdit(annotations: group, removing: removing)
        undoAnnotations.append(edit); redoAnnotations.removeAll(); trackChanges(edit); annotationChanged()
    }
    private func trackChanges(_ edit: AnnotationEdit) {
        for (_, annotation) in edit.annotations {
            let id = ObjectIdentifier(annotation)
            trackedAnnotations[id] = annotation
            if !changedAnnotations.insert(id).inserted { changedAnnotations.remove(id) }
        }
    }
    private func annotationChanged() {
        view.scheduleInkResolutionUpdate()
        let dirty = changedAnnotations != savedAnnotations
        let undoable = !undoAnnotations.isEmpty, redoable = !redoAnnotations.isEmpty
        // Subsequent strokes normally leave these three flags unchanged. Avoid rebuilding
        // the SwiftUI reader/toolbars on every pointer-up when there is no UI state change.
        if hasUnsavedAnnotations != dirty { hasUnsavedAnnotations = dirty }
        if canUndoAnnotation != undoable { canUndoAnnotation = undoable }
        if canRedoAnnotation != redoable { canRedoAnnotation = redoable }
        // PDFKit invalidates the changed annotation itself. A whole-view invalidation
        // here makes every pen-up redraw the page and interrupts live ink tracking.
    }
    func undoAnnotation() {
        view.cancelStroke()
        guard let edit = undoAnnotations.popLast() else { return }
        edit.annotations.forEach { if edit.removing { $0.0.addAnnotation($0.1) } else { $0.0.removeAnnotation($0.1) } }
        redoAnnotations.append(edit); trackChanges(edit); annotationChanged()
    }
    func redoAnnotation() {
        view.cancelStroke()
        guard let edit = redoAnnotations.popLast() else { return }
        edit.annotations.forEach { if edit.removing { $0.0.removeAnnotation($0.1) } else { $0.0.addAnnotation($0.1) } }
        undoAnnotations.append(edit); trackChanges(edit); annotationChanged()
    }
    func saveOriginal(to original: URL, coordinate: PDFFileRevision.WriteCoordinator = PDFFileRevision.coordinateWrite) throws {
        view.cancelStroke()
        guard allowsAnnotations else { throw ReaderError.permission }
        guard let originalRevision else { throw PDFSaveError.missingOriginalRevision }
        guard let data = document.dataRepresentation() else {
            throw NSError(domain: "Viewer", code: 2, userInfo: [NSLocalizedDescriptionKey: "The annotated PDF could not be exported."])
        }
        self.originalRevision = try originalRevision.replace(at: original, with: data, coordinate: coordinate)
        originalAnnotations = changedAnnotations
        savedAnnotations = changedAnnotations; hasUnsavedAnnotations = false
    }
    func saveCopy(to destination: URL, original: URL) throws {
        view.cancelStroke()
        guard allowsAnnotations else { throw ReaderError.permission }
        let samePath = destination.resolvingSymlinksInPath().standardizedFileURL == original.resolvingSymlinksInPath().standardizedFileURL
        let a = try? destination.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier as? NSObject
        let b = try? original.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier as? NSObject
        guard !samePath, !(a != nil && b != nil && a == b) else {
            throw NSError(domain: "Viewer", code: 1, userInfo: [NSLocalizedDescriptionKey: "Choose a different name to preserve the original PDF."])
        }
        guard let data = document.dataRepresentation() else {
            throw NSError(domain: "Viewer", code: 2, userInfo: [NSLocalizedDescriptionKey: "The annotated PDF could not be exported."])
        }
        try data.write(to: destination, options: .atomic)
        savedAnnotations = changedAnnotations; hasUnsavedAnnotations = false
    }
    private static func makeOutline(_ root: PDFOutline?, depth: Int = 0) -> [PDFOutlineItem] {
        guard let root, depth < 30 else { return [] }
        return (0..<min(root.numberOfChildren, 2_000)).compactMap { index in
            guard let child = root.child(at: index) else { return nil }
            let children = makeOutline(child, depth: depth + 1)
            return PDFOutlineItem(title: child.label ?? "Untitled section", outline: child, children: children.isEmpty ? nil : children)
        }
    }
}
