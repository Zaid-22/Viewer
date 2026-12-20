import SwiftUI
import PDFKit

struct SidebarView: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var recents: RecentDocuments
    var body: some View {
        if let pdf = workspace.reader?.pdf, !pdf.locked {
            PDFSidebar(reader: pdf, files: files).id(workspace.selectedID)
        } else {
            List {
                if let session = workspace.reader, session.url != nil {
                    Section("Contents") { DocumentOutlineView(session: session) }
                }
                files
            }.listStyle(.sidebar)
        }
    }

    @ViewBuilder private var files: some View {
        if !recents.items.filter(\.pinned).isEmpty {
            Section("Pinned") { ForEach(recents.items.filter(\.pinned)) { item in recentRow(item) } }
        }
        Section("Recent Documents") {
            if recents.items.filter({ !$0.pinned }).isEmpty {
                Text("Documents you open appear here.").font(.caption).foregroundStyle(.secondary).padding(.vertical, 6)
            }
            ForEach(recents.items.filter { !$0.pinned }.sorted { $0.opened > $1.opened }) { item in recentRow(item) }
        }
    }
    private func recentRow(_ item: RecentDocument) -> some View {
        Button { workspace.reopen(item) } label: {
            Label {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name).lineLimit(1)
                    Text(item.kind.label).font(.caption2).foregroundStyle(.secondary)
                }
            } icon: { Image(systemName: item.kind.icon).foregroundStyle(.secondary) }
            .padding(.vertical, 3).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain).help(item.path)
            .contextMenu {
                Button(item.pinned ? "Unpin" : "Pin Document") { recents.togglePin(item) }
                Button("Locate File…") { workspace.locate(item) }
                Button("Remove from Recents", role: .destructive) { recents.remove(item) }
            }
    }
}
private struct DocumentOutlineView: View {
    @ObservedObject var session: DocumentSession
    var body: some View {
        if let pdf = session.pdf, !pdf.outline.isEmpty {
            OutlineGroup(pdf.outline, children: \.children) { item in
                Button(item.title) { pdf.go(to: item) }.buttonStyle(.plain).font(.callout).lineLimit(2).padding(.vertical, 3)
            }
        } else if let text = session.text, !text.headings.isEmpty {
            ForEach(text.headings) { heading in
                Button { text.go(to: heading) } label: {
                    Text(heading.title).font(.callout).lineLimit(2).padding(.leading, CGFloat(max(0, heading.level - 1) * 10)).padding(.vertical, 3)
                }.buttonStyle(.plain)
            }
        } else {
            Text(session.loading ? "Loading contents…" : "No document outline").font(.caption).foregroundStyle(.secondary).padding(.vertical, 6)
        }
    }
}

private struct PDFSidebar<Files: View>: View {
    @ObservedObject var reader: PDFReaderController
    let files: Files
    @State private var selection = "pages"

    var body: some View {
        VStack(spacing: 0) {
            Picker("PDF Sidebar", selection: $selection) {
                Image(systemName: "rectangle.grid.1x2").tag("pages").help("Pages").accessibilityLabel("Pages")
                Image(systemName: "list.bullet.indent").tag("outline").help("Contents").accessibilityLabel("Contents")
                Image(systemName: "bookmark").tag("saved").help("Bookmarks").accessibilityLabel("Bookmarks")
                Image(systemName: "clock").tag("recent").help("Recent files").accessibilityLabel("Recent files")
            }.pickerStyle(.segmented).labelsHidden().padding(10)
            Divider()
            if selection == "pages" {
                ThumbnailView(reader: reader).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    if selection == "outline" {
                        Section("Contents") {
                            if reader.outline.isEmpty { Text("No document outline").foregroundStyle(.secondary) }
                            OutlineGroup(reader.outline, children: \.children) { item in
                                Button(item.title) { reader.go(to: item) }.buttonStyle(.plain).lineLimit(3)
                            }
                        }
                    } else if selection == "saved" {
                        Section("Bookmarks") {
                            if reader.bookmarkedPages.isEmpty {
                                Text("Press ⌘D to bookmark the current page.").foregroundStyle(.secondary)
                            }
                            ForEach(reader.bookmarkedPages, id: \.self) { page in
                                HStack {
                                    Button {
                                        reader.go(to: page + 1)
                                    } label: {
                                        Label("Page \(page + 1)", systemImage: "bookmark.fill")
                                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                                    }
                                    Button { reader.toggleBookmark(at: page) } label: { Image(systemName: "xmark") }
                                        .help("Remove bookmark").accessibilityLabel("Remove bookmark for page \(page + 1)")
                                }.buttonStyle(.plain).padding(.vertical, 4)
                            }
                        }
                    } else { files }
                }.listStyle(.sidebar)
            }
        }
    }
}
private struct ThumbnailView: NSViewRepresentable {
    let reader: PDFReaderController
    func makeNSView(context: Context) -> PDFThumbnailView {
        let view = PDFThumbnailView(); view.pdfView = reader.view
        view.thumbnailSize = NSSize(width: 110, height: 145)
        view.maximumNumberOfColumns = 1; view.allowsDragging = false
        view.setAccessibilityLabel("PDF page thumbnails")
        return view
    }
    func updateNSView(_ view: PDFThumbnailView, context: Context) { if view.pdfView !== reader.view { view.pdfView = reader.view } }
}
