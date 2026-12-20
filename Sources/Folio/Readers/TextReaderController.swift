import AppKit

@MainActor final class TextReaderController: NSObject, ObservableObject, NSTextViewDelegate {
    let scrollView = NSScrollView()
    let textView = ReadingTextView(frame: .zero)
    let document: RichDocument
    @Published var headings: [Heading] = []
    @Published var warnings: [String] = []
    @Published var source = false
    @Published var matchCount = 0
    @Published var matchIndex = 0
    @Published var searching = false
    private var matches: [NSRange] = []
    private var query = ""
    private var matchCase = false
    private var pendingPosition: TextReadingState?
    private var renderedPosition: TextReadingState?
    private var scrollObserver: NSObjectProtocol?
    private var checkpointTask: Task<Void, Never>?
    var onReadingState: ((TextReadingState) -> Void)?
    private var searchTask: Task<Void, Never>?
    private var renderTask: Task<Void, Never>?
    private var style: ReadingStyle
    @Published private var zoom: Double = 1
    let wordCount: Int
    private var sourceOffset = NSPoint.zero
    init(document: RichDocument, rendered: RenderedText, style: ReadingStyle) {
        self.document = document; self.style = style
        wordCount = rendered.text.string.split(whereSeparator: \.isWhitespace).count
        super.init()
        scrollView.hasVerticalScroller = true; scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true; scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor
        textView.isEditable = false; textView.isSelectable = true; textView.isRichText = true
        textView.isVerticallyResizable = true; textView.isHorizontallyResizable = false
        textView.minSize = NSSize(width: 0, height: 0); textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainerInset = NSSize(width: 38, height: 30)
        textView.backgroundColor = .textBackgroundColor
        textView.usesFindPanel = false
        textView.delegate = self
        textView.setAccessibilityLabel("Document text")
        scrollView.documentView = textView
        apply(rendered)
        textView.onReady = { [weak self] in self?.restoreIfReady() }
        let clip = scrollView.contentView
        clip.postsBoundsChangedNotifications = true
        scrollObserver = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification,
            object: clip, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleCheckpoint() }
        }
    }

    func readingState() -> TextReadingState? {
        if source { return renderedPosition }
        if let pendingPosition { return pendingPosition }
        guard let layout = textView.layoutManager, let container = textView.textContainer,
              let length = textView.textStorage?.length, length > 0, scrollView.contentSize.width > 0 else { return nil }
        let y = max(0, scrollView.contentView.bounds.minY)
        let distance = max(0, textView.bounds.height - scrollView.contentSize.height)
        let point = NSPoint(x: 0, y: max(0, y - textView.textContainerOrigin.y + 1))
        let anchor = layout.characterIndex(for: point, in: container, fractionOfDistanceBetweenInsertionPoints: nil)
        return TextReadingState(character: y < 1 ? 0 : min(length - 1, anchor),
                                progress: distance > 0 ? min(1, y / distance) : 0)
    }

    func restore(_ state: TextReadingState) {
        renderedPosition = state
        guard !source else { return }
        pendingPosition = state
        restoreIfReady()
    }

    private func restoreIfReady() {
        guard let state = pendingPosition, !source, textView.window != nil,
              scrollView.contentSize.width > 100, scrollView.contentSize.height > 100,
              let layout = textView.layoutManager, let container = textView.textContainer,
              let length = textView.textStorage?.length, length > 0 else { return }
        pendingPosition = nil
        let index = min(length - 1, max(0, state.character))
        let range = NSRange(location: index, length: 1)
        layout.ensureLayout(forCharacterRange: range)
        let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let y = layout.boundingRect(forGlyphRange: glyphs, in: container).minY + textView.textContainerOrigin.y
        let limit = max(0, textView.bounds.height - scrollView.contentSize.height)
        let target = state.progress >= 1 ? limit : index == 0 ? 0 : min(limit, y)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: target))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private func scheduleCheckpoint() {
        guard onReadingState != nil, !source, textView.window != nil else { return }
        checkpointTask?.cancel()
        checkpointTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
            self?.checkpoint()
        }
    }

    func checkpoint() {
        guard let onReadingState, let state = readingState() else { return }
        onReadingState(state)
    }
    var zoomPercent: Int { Int(zoom * 100) }
    func changeStyle(_ value: ReadingStyle) { guard style != value else { return }; style = value; rerender() }
    func zoomBy(_ factor: Double) { zoom = min(2.5, max(0.65, zoom * factor)); rerender() }
    func resetZoom() { zoom = 1; rerender() }
    func toggleSource() {
        if source { sourceOffset = scrollView.contentView.bounds.origin } else { renderedPosition = readingState() }
        source.toggle(); rerender(restore: source ? sourceOffset : .zero)
    }
    func go(to heading: Heading) { textView.scrollRangeToVisible(heading.range); textView.showFindIndicator(for: heading.range) }
    private func apply(_ rendered: RenderedText) {
        textView.textStorage?.setAttributedString(rendered.text)
        headings = rendered.headings; warnings = rendered.warnings
    }
    private func rerender(restore: NSPoint? = nil) {
        renderTask?.cancel()
        let offset = restore ?? scrollView.contentView.bounds.origin
        let position = restore != nil ? renderedPosition : readingState()
        let rich = document; let raw = source
        var effective = style; effective.size *= zoom
        renderTask = Task { [weak self] in
            let worker = Task.detached(priority: .userInitiated) { RichTextRenderer.render(rich, style: effective, source: raw) }
            let rendered = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            guard !Task.isCancelled, let self else { return }
            self.apply(rendered)
            if let container = self.textView.textContainer {
                self.textView.layoutManager?.ensureLayout(forBoundingRect: NSRect(origin: offset, size: self.scrollView.contentSize), in: container)
            }
            self.scrollView.contentView.scroll(to: offset); self.scrollView.reflectScrolledClipView(self.scrollView.contentView)
            if !raw, let position { self.restore(position) }
            self.search(self.query, matchCase: self.matchCase)
        }
    }
    func search(_ query: String, matchCase: Bool = false) {
        self.matchCase = matchCase
        self.query = query; searchTask?.cancel()
        clearHighlights(); matches = []; matchCount = 0; matchIndex = 0
        guard !query.isEmpty else { searching = false; return }
        searching = true
        let text = textView.string
        searchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            let worker = Task.detached(priority: .userInitiated) { Self.findRanges(query, in: text, matchCase: matchCase) }
            let found = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            guard !Task.isCancelled, let self else { return }
            self.matches = found; self.matchCount = found.count; self.searching = false
            for range in found { self.textView.layoutManager?.addTemporaryAttribute(.backgroundColor, value: NSColor.systemYellow.withAlphaComponent(0.35), forCharacterRange: range) }
            if !found.isEmpty { self.matchIndex = 1; self.showMatch() }
        }
    }
    nonisolated static func findRanges(_ query: String, in text: String, matchCase: Bool = false) -> [NSRange] {
        guard !query.isEmpty else { return [] }
        let ns = text as NSString
        var result: [NSRange] = []; var offset = 0
        let options: NSString.CompareOptions = matchCase ? [.diacriticInsensitive] : [.caseInsensitive, .diacriticInsensitive]
        while offset < ns.length && !Task.isCancelled {
            let range = ns.range(of: query, options: options, range: NSRange(location: offset, length: ns.length - offset))
            if range.location == NSNotFound || range.length == 0 { break }
            result.append(range); offset = NSMaxRange(range)
            if result.count == 10_000 { break }
        }
        return result
    }
    func nextMatch(_ delta: Int = 1) { guard !matches.isEmpty else { return }; matchIndex = (matchIndex - 1 + delta + matches.count) % matches.count + 1; showMatch() }
    private func showMatch() { let range = matches[matchIndex - 1]; textView.scrollRangeToVisible(range); textView.showFindIndicator(for: range) }
    private func clearHighlights() { textView.layoutManager?.removeTemporaryAttribute(.backgroundColor, forCharacterRange: NSRange(location: 0, length: textView.textStorage?.length ?? 0)) }
    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        guard let url = link as? URL, ["https", "http", "mailto"].contains(url.scheme?.lowercased() ?? "") else { return true }
        NSWorkspace.shared.open(url); return true
    }
    func stop() {
        checkpoint()
        if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
        scrollObserver = nil
        textView.onReady = nil
        checkpointTask?.cancel()
        searchTask?.cancel()
        renderTask?.cancel()
    }
}

/// Keep long lines comfortable on wide windows while allowing narrow-window reflow.
final class ReadingTextView: NSTextView {
    var onReady: (() -> Void)?
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { DispatchQueue.main.async { [weak self] in self?.onReady?() } }
    }
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        let margin = max(24, (newSize.width - 780) / 2)
        if abs(textContainerInset.width - margin) > 0.5 {
            textContainerInset = NSSize(width: margin, height: 30)
        }
    }
}
