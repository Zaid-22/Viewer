import SwiftUI

struct HomeView: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var recents: RecentDocuments
    @AppStorage("library.grid") private var grid = false
    @AppStorage("library.sort") private var sort = HomeDocumentSort.recent
    @FocusState private var focused: Bool
    @Environment(\.colorScheme) private var scheme
    private var paper: Color { scheme == .light ? .white : Color(white: 0.135) }
    private var accent: Color { scheme == .light ? Color(red: 0.08, green: 0.29, blue: 0.59) : Color(red: 0.55, green: 0.77, blue: 1) }
    private var browsing: Bool { workspace.libraryQuery.isEmpty && workspace.libraryFilter == .all }

    var body: some View {
        HStack(spacing: 0) {
            if recents.items.isEmpty {
                welcome
            } else {
                let documents = HomeDocumentFilter.documents(recents.items, query: workspace.libraryQuery, filter: workspace.libraryFilter, sort: sort)
                let latest = browsing ? recents.items.first(where: { $0.readingState != nil || $0.textState != nil }) : nil
                sidebar
                Divider()
                VStack(spacing: 0) {
                    header(documents.first)
                    libraryContent(documents, latest: latest)
                }
            }
        }
        .background(paper)
        .onChange(of: workspace.librarySearchID) { _, _ in focused = true }
        .onExitCommand {
            if focused || !workspace.libraryQuery.isEmpty { workspace.libraryQuery = ""; focused = false }
        }
    }

    private func libraryContent(_ documents: [RecentDocument], latest: RecentDocument?) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let message = recents.storageError { warning(message) }
                if let latest { resume(latest) }
                if documents.isEmpty {
                    ContentUnavailableView {
                        Label("No matching documents", systemImage: "doc.text.magnifyingglass")
                    } description: {
                        Text("Try another search or choose a different filter.")
                    } actions: {
                        Button("Show All Documents") { workspace.libraryQuery = ""; workspace.libraryFilter = .all }
                    }.padding(.vertical, 48)
                } else if browsing {
                    let remaining = documents.filter { $0.id != latest?.id }
                    let pinned = remaining.filter(\.pinned)
                    let others = remaining.filter { !$0.pinned }
                    if !pinned.isEmpty { section("Pinned", items: pinned) }
                    if !others.isEmpty { section(sort == .recent ? "Recent" : "Documents", items: others) }
                } else {
                    section(documents.count == 1 ? "1 document" : "\(documents.count) documents", items: documents)
                }
            }
            .padding(.horizontal, 24).padding(.bottom, 30)
            .frame(maxWidth: 1180).frame(maxWidth: .infinity)
        }
    }

    private var sidebar: some View {
        let backdrop = scheme == .light ? Color(red: 0.94, green: 0.96, blue: 0.99) : Color(white: 0.105)
        return VStack(alignment: .leading, spacing: 4) {
            Label("Library", systemImage: "books.vertical")
                .font(.system(size: 21, weight: .bold)).foregroundStyle(accent)
                .padding(.leading, 8).frame(height: 35)
            openButton.padding(.vertical, 16)
            filterButton(.all, symbol: "rectangle.stack")
            filterButton(.pinned, symbol: "pin")
            Text("File types").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.leading, 10).padding(.top, 21).padding(.bottom, 3)
            filterButton(.pdf, symbol: "doc.richtext")
            filterButton(.markdown, symbol: "chevron.left.forwardslash.chevron.right")
            filterButton(.word, symbol: "doc.text")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.top, 24).frame(width: 200)
        .background(alignment: .bottom) {
            GeometryReader { proxy in
                LibraryLandscape()
                    .overlay(LinearGradient(colors: [backdrop, .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.48)))
                    .frame(height: min(240, max(0, proxy.size.height - 360)))
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }.background(backdrop)
    }

    private func filterButton(_ option: HomeDocumentFilter, symbol: String) -> some View {
        let selected = workspace.libraryFilter == option
        let count = recents.items.lazy.filter(option.matches).count
        return Button { workspace.libraryFilter = option } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol).frame(width: 18)
                Text(option == .all ? "All files" : option.rawValue)
                Spacer()
                Text(count.formatted()).font(.callout).monospacedDigit().foregroundStyle(.secondary)
            }
            .font(.system(size: 14, weight: selected ? .semibold : .regular))
            .foregroundStyle(selected ? accent : .primary)
            .padding(.horizontal, 10).frame(height: 34)
            .background(selected ? accent.opacity(0.11) : .clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func header(_ first: RecentDocument?) -> some View {
        HStack(spacing: 12) {
            Text(workspace.libraryFilter == .all ? "All files" : workspace.libraryFilter.rawValue)
                .font(.system(size: 25, weight: .bold)).fixedSize().accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search files or folders", text: $workspace.libraryQuery)
                    .textFieldStyle(.plain).focused($focused)
                    .onSubmit { if let first { workspace.reopen(first) } }
                if !workspace.libraryQuery.isEmpty {
                    Button { workspace.libraryQuery = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Clear search")
                } else { Text("⌘F").foregroundStyle(.secondary).font(.caption) }
            }
            .padding(.horizontal, 11).frame(minWidth: 190, maxWidth: 268).frame(height: 34)
            .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(focused ? accent : Color.primary.opacity(0.09)))
            layoutControls
        }
        .padding(24).frame(maxWidth: 1180).frame(maxWidth: .infinity)
    }

    private var openButton: some View {
        Button(action: workspace.openPanel) {
            Label("Open Document", systemImage: "folder.badge.plus")
                .font(.system(size: 13, weight: .semibold)).frame(width: 168, height: 35)
                .foregroundStyle(.white).background(Color(red: 0.1, green: 0.32, blue: 0.68), in: RoundedRectangle(cornerRadius: 9))
        }.buttonStyle(.plain).help("Open one or more files (⌘O)")
    }

    private func warning(_ message: String) -> some View {
        HStack {
            Label(message, systemImage: "exclamationmark.triangle").font(.callout)
            Spacer()
            Button(action: recents.dismissError) { Image(systemName: "xmark") }.buttonStyle(.plain).accessibilityLabel("Dismiss warning")
        }.padding(12).background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
    }

    private func resume(_ item: RecentDocument) -> some View {
        HStack(spacing: 14) {
            Button { workspace.reopen(item) } label: {
                HStack(spacing: 16) {
                    DocumentMark(kind: item.kind, width: 48)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Continue reading").font(.subheadline.weight(.semibold)).foregroundStyle(accent)
                        Text(item.name).font(.system(size: 19, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                        HStack(spacing: 9) {
                            Text(item.readingProgressLabel).font(.callout).monospacedDigit().fixedSize()
                            if let progress = item.readingProgress {
                                Capsule().fill(accent.opacity(0.15)).frame(maxWidth: 112).frame(height: 4)
                                    .overlay(alignment: .leading) {
                                        GeometryReader { proxy in
                                            Capsule().fill(accent).frame(width: proxy.size.width * progress)
                                        }
                                    }.accessibilityHidden(true)
                            }
                        }.foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Label("Resume", systemImage: "book")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(accent).fixedSize()
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help(item.path)
            Divider().frame(height: 24)
            PinButton(item: item, recents: recents)
            QuickShareButton(enabled: !workspace.preparingShare) { workspace.share(from: $0, recent: item) }.frame(width: 30, height: 25)
            DocumentMenu(item: item, workspace: workspace, recents: recents)
        }
        .padding(.vertical, 18).padding(.leading, 18).padding(.trailing, 10)
        .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    private var layoutControls: some View {
        HStack(spacing: 12) {
            Menu {
                Picker("Sort by", selection: $sort) {
                    Text("Last opened").tag(HomeDocumentSort.recent)
                    Text("Name").tag(HomeDocumentSort.name)
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down")
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Sort documents").accessibilityLabel("Sort documents")
            Picker("Document layout", selection: $grid) {
                Image(systemName: "list.bullet").tag(false).accessibilityLabel("List")
                Image(systemName: "square.grid.2x2").tag(true).accessibilityLabel("Grid")
            }.pickerStyle(.segmented).labelsHidden().frame(width: 72)
        }
    }

    private func section(_ title: String, items: [RecentDocument]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 16, weight: .semibold)).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: grid ? [GridItem(.adaptive(minimum: 206), spacing: 14)] : [GridItem(.flexible())],
                      spacing: grid ? 14 : 0) {
                ForEach(items) { item in
                    LibraryItem(item: item, workspace: workspace, recents: recents, grid: grid)
                }
            }
        }
    }

    private var welcome: some View {
        HStack(spacing: 0) {
            LibraryLandscape(centered: true)
                .overlay(alignment: .bottom) {
                    Label("Your library stays on this Mac", systemImage: "lock")
                        .font(.callout.weight(.medium)).foregroundStyle(.white)
                        .shadow(color: .black, radius: 3).padding(.bottom, 24)
                }.frame(maxWidth: 420)
            VStack(alignment: .leading, spacing: 14) {
                if let message = recents.storageError { warning(message) }
                HStack(spacing: 8) {
                    ForEach([DocumentKind.pdf, .markdown, .word], id: \.self) { kind in
                        DocumentMark(kind: kind, width: 40)
                    }
                }.padding(.bottom, 8)
                Text("Welcome to Viewer").font(.system(size: 30, weight: .bold))
                Text("Drop a PDF, Markdown, or Word file anywhere in this window.")
                    .font(.system(size: 15)).foregroundStyle(.secondary).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    openButton
                    Text("⌘O").foregroundStyle(.secondary)
                }.padding(.top, 10)
            }
            .frame(width: 320, alignment: .leading)
            .padding(.horizontal, 48).frame(minWidth: 420, maxWidth: .infinity)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct LibraryItem: View {
    let item: RecentDocument
    let workspace: Workspace
    let recents: RecentDocuments
    let grid: Bool
    @State private var hovering = false

    var body: some View {
        Group {
            if grid {
                VStack(alignment: .leading, spacing: 12) {
                    Button { workspace.reopen(item) } label: {
                        VStack(alignment: .leading, spacing: 12) {
                            DocumentMark(kind: item.kind, width: 59)
                                .frame(maxWidth: .infinity).frame(height: 105)
                                .background(item.kind.tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
                            name
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).help(item.path)
                    HStack(spacing: 10) { date; Spacer(); actions }
                }.padding(12).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.12)))
            } else {
                HStack(spacing: 14) {
                    Button { workspace.reopen(item) } label: {
                        HStack(spacing: 15) {
                            DocumentMark(kind: item.kind)
                            name
                            Spacer(minLength: 5)
                            if let progress = item.readingProgress {
                                ProgressView(value: progress).frame(width: 80).accessibilityLabel("Reading progress")
                            }
                            date.frame(width: 92, alignment: .trailing)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).help(item.path)
                    actions
                }.padding(.horizontal, 10).padding(.vertical, 9)
                    .overlay(alignment: .bottom) { Divider().padding(.leading, 59) }
            }
        }
        .background(hovering ? Color.accentColor.opacity(0.07) : .clear, in: RoundedRectangle(cornerRadius: 10))
        .onHover { hovering = $0 }
        .contextMenu { DocumentActions(item: item, workspace: workspace, recents: recents) }
    }

    private var name: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.name).font(.system(size: 14, weight: .medium)).lineLimit(1).truncationMode(.middle)
            Text([item.folder, item.readingProgress == nil ? item.kind.label : item.readingProgressLabel]
                .filter { !$0.isEmpty }.joined(separator: "  ·  ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private var date: some View {
        Text(item.opened, format: .relative(presentation: .named)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
    }

    @ViewBuilder private var actions: some View {
        PinButton(item: item, recents: recents)
        QuickShareButton(enabled: !workspace.preparingShare) { workspace.share(from: $0, recent: item) }.frame(width: 30, height: 24)
        DocumentMenu(item: item, workspace: workspace, recents: recents)
    }
}

private struct PinButton: View {
    let item: RecentDocument
    let recents: RecentDocuments
    var body: some View {
        Button { recents.togglePin(item) } label: {
            Image(systemName: item.pinned ? "pin.fill" : "pin")
                .foregroundStyle(item.pinned ? Color.accentColor : .secondary)
                .frame(width: 22, height: 24).contentShape(Rectangle())
        }.buttonStyle(.plain).help(item.pinned ? "Unpin" : "Pin")
            .accessibilityLabel("\(item.pinned ? "Unpin" : "Pin") \(item.name)")
    }
}

private struct DocumentMenu: View {
    let item: RecentDocument
    let workspace: Workspace
    let recents: RecentDocuments
    var body: some View {
        Menu { DocumentActions(item: item, workspace: workspace, recents: recents) }
        label: { Image(systemName: "ellipsis") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 22).accessibilityLabel("Options for \(item.name)")
    }
}

private struct DocumentActions: View {
    let item: RecentDocument
    let workspace: Workspace
    let recents: RecentDocuments
    var body: some View {
        Button("Open") { workspace.reopen(item) }
        Button(item.pinned ? "Unpin" : "Pin") { recents.togglePin(item) }
        Button("Locate File…") { workspace.locate(item) }
        Divider()
        Button("Remove from History", role: .destructive) { recents.remove(item) }
    }
}
