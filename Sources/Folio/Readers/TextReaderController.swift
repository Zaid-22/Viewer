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
    private var searchTask: Task<Void, Never>?
    private var renderTask: Task<Void, Never>?
    private var style: ReadingStyle
    @Published private var zoom: Double = 1
    let wordCount: Int
    private var renderedOffset = NSPoint.zero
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
    }
    var zoomPercent: Int { Int(zoom * 100) }
    func changeStyle(_ value: ReadingStyle) { guard style != value else { return }; style = value; rerender() }
    func zoomBy(_ factor: Double) { zoom = min(2.5, max(0.65, zoom * factor)); rerender() }
    func resetZoom() { zoom = 1; rerender() }
    func toggleSource() {
        if source { sourceOffset = scrollView.contentView.bounds.origin } else { renderedOffset = scrollView.contentView.bounds.origin }
        source.toggle(); rerender(restore: source ? sourceOffset : renderedOffset)
    }
    func go(to heading: Heading) { textView.scrollRangeToVisible(heading.range); textView.showFindIndicator(for: heading.range) }
    private func apply(_ rendered: RenderedText) {
        textView.textStorage?.setAttributedString(rendered.text)
        headings = rendered.headings; warnings = rendered.warnings
    }
    private func rerender(restore: NSPoint? = nil) {
        renderTask?.cancel()
        let offset = restore ?? scrollView.contentView.bounds.origin
        let rich = document; let raw = source
        var effective = style; effective.size *= zoom
        renderTask = Task { [weak self] in
            let worker = Task.detached(priority: .userInitiated) { RichTextRenderer.render(rich, style: effective, source: raw) }
            let rendered = await worker.value
            guard !Task.isCancelled, let self else { return }
            self.apply(rendered)
            if let container = self.textView.textContainer {
                self.textView.layoutManager?.ensureLayout(forBoundingRect: NSRect(origin: offset, size: self.scrollView.contentSize), in: container)
            }
            self.scrollView.contentView.scroll(to: offset); self.scrollView.reflectScrolledClipView(self.scrollView.contentView)
            self.search(self.query)
        }
    }
    func search(_ query: String) {
        self.query = query; searchTask?.cancel()
        clearHighlights(); matches = []; matchCount = 0; matchIndex = 0
        guard !query.isEmpty else { searching = false; return }
        searching = true
        let text = textView.string
        searchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            let worker = Task.detached(priority: .userInitiated) { Self.findRanges(query, in: text) }
            let found = await worker.value
            guard !Task.isCancelled, let self else { return }
            self.matches = found; self.matchCount = found.count; self.searching = false
            for range in found { self.textView.layoutManager?.addTemporaryAttribute(.backgroundColor, value: NSColor.systemYellow.withAlphaComponent(0.35), forCharacterRange: range) }
            if !found.isEmpty { self.matchIndex = 1; self.showMatch() }
        }
    }
    nonisolated static func findRanges(_ query: String, in text: String) -> [NSRange] {
        guard !query.isEmpty else { return [] }
        let ns = text as NSString
        var result: [NSRange] = []; var offset = 0
        while offset < ns.length {
            let range = ns.range(of: query, options: [.caseInsensitive, .diacriticInsensitive], range: NSRange(location: offset, length: ns.length - offset))
            if range.location == NSNotFound { break }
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
    func stop() { searchTask?.cancel(); renderTask?.cancel() }
}

/// Keep long lines comfortable on wide windows while allowing narrow-window reflow.
final class ReadingTextView: NSTextView {
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        let margin = max(24, (newSize.width - 780) / 2)
        if abs(textContainerInset.width - margin) > 0.5 {
            textContainerInset = NSSize(width: margin, height: 30)
        }
    }
}
