import Foundation

enum HomeDocumentSort: String { case recent, name }

enum HomeDocumentFilter: String, CaseIterable, Identifiable {
    case all = "All", pdf = "PDF", markdown = "Markdown", word = "Word", pinned = "Pinned"
    var id: String { rawValue }

    func matches(_ item: RecentDocument) -> Bool {
        switch self {
        case .all: true
        case .pdf: item.kind == .pdf
        case .markdown: item.kind == .markdown
        case .word: item.kind == .word
        case .pinned: item.pinned
        }
    }

    static func documents(_ items: [RecentDocument], query: String, filter: Self, sort: HomeDocumentSort) -> [RecentDocument] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter { item in
            filter.matches(item) && (query.isEmpty || item.name.localizedStandardContains(query)
                || item.folder.localizedStandardContains(query))
        }.sorted { a, b in
            if sort == .name {
                let order = a.name.localizedStandardCompare(b.name)
                if order != .orderedSame { return order == .orderedAscending }
            }
            if a.opened != b.opened { return a.opened > b.opened }
            return a.id < b.id
        }
    }
}

extension RecentDocument {
    var folder: String { URL(fileURLWithPath: path).deletingLastPathComponent().lastPathComponent }
    var readingProgressLabel: String {
        if kind != .pdf, let progress = readingProgress { return "\(Int((progress * 100).rounded()))% read" }
        guard kind == .pdf, let state = readingState else { return "Ready to read" }
        let page = min(Int.max - 1, max(0, state.page)) + 1
        guard let count = pageCount, count > 0 else { return "Page \(page)" }
        return "Page \(min(page, count)) of \(count)"
    }
    var readingProgress: Double? {
        if kind != .pdf, let progress = textState?.progress, progress.isFinite { return min(1, max(0, progress)) }
        guard kind == .pdf, let state = readingState, let count = pageCount, count > 0 else { return nil }
        return min(1, max(0, (Double(state.page) + 1) / Double(count)))
    }
}
