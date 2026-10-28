import SwiftUI

struct HomeView: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var recents: RecentDocuments
    private var pdfs: [RecentDocument] { recents.items.filter { $0.kind == .pdf }.sorted { $0.opened > $1.opened } }
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                HStack(spacing: 16) {
                    Image(nsImage: NSApplication.shared.applicationIconImage).resizable().frame(width: 64, height: 64).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Viewer").font(.largeTitle.bold())
                        Text("Pick up where you left off.").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Open PDF…", action: workspace.openPDFPanel).controlSize(.large).buttonStyle(.borderedProminent)
                }
                if let error = recents.storageError {
                    Label(error, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange)
                }
                if let recent = pdfs.first(where: { $0.readingState != nil }) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Continue Reading").font(.title2.bold())
                        HStack {
                            Image(systemName: "book.pages").font(.largeTitle).foregroundStyle(.tint)
                            VStack(alignment: .leading, spacing: 7) {
                                Text(recent.name).font(.headline).lineLimit(2)
                                Text(progress(recent)).font(.callout).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Resume") { workspace.reopen(recent) }.controlSize(.large)
                        }.padding(22).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 16))
                    }
                }
                VStack(alignment: .leading, spacing: 16) {
                    Text("Recent PDFs").font(.title2.bold())
                    if pdfs.isEmpty {
                        ContentUnavailableView("Your reading starts here", systemImage: "doc.text", description: Text("Open a PDF to remember its page, zoom, layout, and reading position."))
                    }
                    ForEach(pdfs) { item in
                        HStack(spacing: 14) {
                            Image(systemName: item.pinned ? "pin.fill" : "doc.richtext").foregroundStyle(.secondary)
                            Button { workspace.reopen(item) } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.name).font(.headline).lineLimit(1)
                                    Text(progress(item)).font(.caption).foregroundStyle(.secondary)
                                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            Text(item.opened, style: .date).font(.caption).foregroundStyle(.secondary)
                            Menu {
                                Button(item.pinned ? "Unpin" : "Pin") { recents.togglePin(item) }
                                Button("Locate File…") { workspace.locate(item) }
                                Button("Remove from History", role: .destructive) { recents.remove(item) }
                            } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).frame(width: 26).accessibilityLabel("Options for \(item.name)")
                        }.padding(.vertical, 10)
                        Divider()
                    }
                }
                Text("Markdown and Word documents are also supported. Use Open Document or drop a file into the window.")
                    .font(.callout).foregroundStyle(.secondary)
            }.padding(36).frame(maxWidth: 1000)
                .frame(maxWidth: .infinity)
        }
    }
    private func progress(_ item: RecentDocument) -> String {
        guard let state = item.readingState else { return "Ready to read" }
        return "Page \(state.page + 1) of \(max(item.pageCount ?? 1, state.page + 1))"
    }
}
