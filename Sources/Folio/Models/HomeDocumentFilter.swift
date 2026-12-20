import Foundation

enum HomeDocumentSort: String { case recent, name }

enum HomeDocumentFilter: String, CaseIterable, Identifiable {
    case all = "All", pdf = "PDF", markdown = "Markdown", word = "Word", pinned = "Pinned"
    var id: String { rawValue }

    static func documents(_ items: [RecentDocument], query: String, filter: Self, sort: HomeDocumentSort) -> [RecentDocument] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter { item in
            let matches: Bool
            switch filter {
            case .all: matches = true
            case .pdf: matches = item.kind == .pdf
            case .markdown: matches = item.kind == .markdown
            case .word: matches = item.kind == .word
            case .pinned: matches = item.pinned
            }
            return matches && (query.isEmpty || item.name.localizedStandardContains(query)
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
