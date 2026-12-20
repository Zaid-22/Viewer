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
        VStack(spacing: 0) {
            if recents.items.isEmpty {
                welcome
            } else {
                let documents = HomeDocumentFilter.documents(recents.items, query: workspace.libraryQuery, filter: workspace.libraryFilter, sort: sort)
                let latest = browsing ? recents.items.first(where: { $0.readingState != nil || $0.textState != nil }) : nil
                let remaining = documents.filter { $0.id != latest?.id }
                header(documents.first)
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        if let message = recents.storageError { warning(message) }
                        if let latest { resume(latest) }
                        if !remaining.isEmpty || latest == nil {
                            filters
                            if documents.isEmpty {
                                ContentUnavailableView {
                                    Label("No matching documents", systemImage: "doc.text.magnifyingglass")
                                } description: {
                                    Text("Try a different file name or folder.")
                                } actions: {
                                    Button("Show All Documents") { workspace.libraryQuery = ""; workspace.libraryFilter = .all }
                                }.padding(.vertical, 48)
                            } else if browsing {
                                let pinned = remaining.filter(\.pinned)
                                let others = remaining.filter { !$0.pinned }
                                if !pinned.isEmpty { section("Pinned", items: pinned) }
                                if !others.isEmpty { section(sort == .recent ? "Recent" : "Documents", items: others) }
                            } else {
                                section(documents.count == 1 ? "1 document" : "\(documents.count) documents", items: documents)
                            }
                        }
                    }
                    .padding(.horizontal, 32).padding(.bottom, 30)
                    .frame(maxWidth: 1180).frame(maxWidth: .infinity)
                }
            }
        }
        .background(paper)
        .onChange(of: workspace.librarySearchID) { _, _ in focused = true }
        .onExitCommand {
            if focused || !workspace.libraryQuery.isEmpty { workspace.libraryQuery = ""; focused = false }
        }
    }

    private func header(_ first: RecentDocument?) -> some View {
        HStack(spacing: 14) {
            Text("Library").font(.system(size: 29, weight: .bold))
            Spacer()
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
            .padding(.horizontal, 11).frame(width: 246, height: 34)
            .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(focused ? accent : Color.primary.opacity(0.09)))
            openButton
        }
        .padding(.horizontal, 32).padding(.vertical, 24).frame(maxWidth: 1180).frame(maxWidth: .infinity)
    }

    private var openButton: some View {
        Button(action: workspace.openPanel) {
            Label("Open Document", systemImage: "folder.badge.plus")
                .font(.system(size: 13, weight: .semibold)).padding(.horizontal, 16).frame(height: 35)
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
        let base = scheme == .light ? Color(red: 0.91, green: 0.95, blue: 1) : Color(red: 0.08, green: 0.14, blue: 0.23)
        return HStack {
            VStack(alignment: .leading, spacing: 10) {
                Label("Continue reading", systemImage: "book").font(.system(size: 13, weight: .semibold)).foregroundStyle(accent)
                Text(item.name).font(.system(size: 25, weight: .bold)).lineLimit(1).truncationMode(.middle).help(item.path)
                HStack(spacing: 10) {
                    Text(item.readingProgressLabel).font(.callout).monospacedDigit()
                    if let progress = item.readingProgress {
                        ProgressView(value: progress).tint(accent).frame(width: 110)
                            .accessibilityLabel("Reading position").accessibilityValue(item.readingProgressLabel)
                    }
                }.foregroundStyle(.secondary)
                HStack(spacing: 15) {
                    Button { workspace.reopen(item) } label: {
                        HStack(spacing: 10) {
                            Text("Resume")
                            Image(systemName: "arrow.right")
                        }.font(.system(size: 13, weight: .semibold)).foregroundStyle(base)
                            .padding(.horizontal, 17).frame(height: 32).background(accent, in: Capsule())
                    }.buttonStyle(.plain)
                    PinButton(item: item, recents: recents)
                    QuickShareButton(enabled: !workspace.preparingShare) { workspace.share(from: $0, recent: item) }.frame(width: 30, height: 25)
                    DocumentMenu(item: item, workspace: workspace, recents: recents)
                }.padding(.top, 7)
            }.frame(maxWidth: 385, alignment: .leading)
            Spacer(minLength: 245)
        }
        .padding(.horizontal, 28).padding(.vertical, 24)
        .background {
            LibraryLandscape().overlay(LinearGradient(stops: [
                .init(color: base, location: 0.32), .init(color: base.opacity(0.92), location: 0.43),
                .init(color: .clear, location: 0.68)
            ], startPoint: .leading, endPoint: .trailing))
        }.clipShape(RoundedRectangle(cornerRadius: 15))
    }

    private var filters: some View {
        HStack(spacing: 22) {
            ForEach(HomeDocumentFilter.allCases) { option in
                let selected = workspace.libraryFilter == option
                Button { workspace.libraryFilter = option } label: {
                    Text(option == .all ? "All files" : option.rawValue)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(selected ? accent : .secondary)
                        .padding(.vertical, 12).contentShape(Rectangle())
                        .overlay(alignment: .bottom) {
                            if selected { Capsule().fill(accent).frame(height: 2) }
                        }
                }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer(minLength: 0)
            Menu {
                Picker("Sort by", selection: $sort) {
                    Text("Last opened").tag(HomeDocumentSort.recent)
                    Text("Name").tag(HomeDocumentSort.name)
                }
            } label: {
                Label(sort == .recent ? "Last opened" : "Name", systemImage: "arrow.up.arrow.down")
            }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Sort documents")
            Picker("Document layout", selection: $grid) {
                Image(systemName: "list.bullet").tag(false).accessibilityLabel("List")
                Image(systemName: "square.grid.2x2").tag(true).accessibilityLabel("Grid")
            }.pickerStyle(.segmented).labelsHidden().frame(width: 72)
        }.overlay(alignment: .bottom) { Divider() }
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
        VStack(spacing: 15) {
            if let message = recents.storageError { warning(message).padding(.horizontal) }
            Spacer(minLength: 12)
            ZStack {
                DocumentMark(kind: .markdown, width: 67).rotationEffect(.degrees(-18)).offset(x: -66, y: 7)
                DocumentMark(kind: .word, width: 67).rotationEffect(.degrees(18)).offset(x: 72, y: 7)
                DocumentMark(kind: .pdf, width: 79).offset(y: -4)
            }.shadow(color: .black.opacity(0.12), radius: 7, y: 6).padding(.bottom, 12)
            Text("Welcome to Viewer").font(.system(size: 32, weight: .bold))
            Text("Drop a PDF, Markdown, or Word file anywhere in this window.")
                .font(.system(size: 15)).foregroundStyle(.secondary)
            openButton.padding(.top, 8)
            Text("or press ⌘O").font(.callout).foregroundStyle(.secondary)
            Spacer(minLength: 16)
            Spacer(minLength: 16)
            Label("Your library stays on this Mac", systemImage: "lock").font(.caption.weight(.medium))
                .foregroundStyle(.white).shadow(color: .black, radius: 3).padding(.bottom, 22)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            LibraryLandscape(centered: true)
                .overlay(LinearGradient(stops: [.init(color: paper, location: 0), .init(color: paper.opacity(0.91), location: 0.4),
                    .init(color: paper.opacity(0.72), location: 0.55), .init(color: .clear, location: 0.76)],
                    startPoint: .top, endPoint: .bottom))
                .overlay(LinearGradient(colors: [.clear, .black.opacity(0.52)], startPoint: UnitPoint(x: 0.5, y: 0.84), endPoint: .bottom))
        }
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
                    HStack { date; Spacer(); actions }
                }.padding(12).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.12)))
            } else {
                HStack(spacing: 18) {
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
                }.padding(.horizontal, 10).padding(.vertical, 11)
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
