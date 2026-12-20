import SwiftUI
import UniformTypeIdentifiers

struct WorkspaceView: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var preferences: Preferences
    @State private var dropTargeted = false
    var body: some View {
        VStack(spacing: 0) {
            if (!workspace.readingMode || workspace.showingHome) && workspace.tabs.contains(where: { $0.url != nil }) { TabStrip(workspace: workspace); Divider() }
            HSplitView {
                if workspace.sidebarVisible && !workspace.readingMode && !workspace.showingHome {
                    SidebarView(workspace: workspace, recents: workspace.recents)
                        .frame(minWidth: 190, idealWidth: 230, maxWidth: 330)
                }
                Group {
                    if workspace.showingHome {
                        HomeView(workspace: workspace, recents: workspace.recents)
                    } else if let session = workspace.active {
                        ReaderView(session: session, workspace: workspace, preferences: preferences).id(session.id)
                    } else { EmptyStateView(open: workspace.openPanel) }
                }
                .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(WindowBridge(workspace: workspace).frame(width: 0, height: 0))
        .background(Color(nsColor: .windowBackgroundColor))
        .preferredColorScheme(preferences.colorScheme)
        .navigationTitle(workspace.showingHome || workspace.active?.url == nil ? "Viewer" : workspace.active?.title ?? "Viewer")
        .toolbar {
            if !workspace.showingHome {
                ToolbarItem(placement: .navigation) {
                    Button(action: workspace.home) { Image(systemName: "house") }.help("Home").accessibilityLabel("Home")
                }
                ToolbarItem(placement: .navigation) {
                    Button { workspace.sidebarVisible.toggle() } label: { Image(systemName: "sidebar.left") }
                        .help("Toggle Sidebar (⌃⌘S)").accessibilityLabel("Toggle Sidebar")
                        .disabled(workspace.readingMode)
                }
                ToolbarItem(placement: .navigation) {
                    Button(action: workspace.openPanel) { Image(systemName: "folder") }.help("Open Document (⌘O)").accessibilityLabel("Open Document")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Picker("Appearance", selection: $preferences.appearance) {
                        Label("System", systemImage: "desktopcomputer").tag("system")
                        Label("Light", systemImage: "sun.max").tag("light")
                        Label("Dark", systemImage: "moon").tag("dark")
                    }
                    Divider()
                    Toggle("Dark PDF pages", isOn: $preferences.pdfDarkPages)
                        .help("Darken PDF pages on screen without changing the original or shared copies")
                } label: {
                    Image(systemName: preferences.appearance == "dark" ? "moon.fill" : preferences.appearance == "light" ? "sun.max" : "circle.lefthalf.filled")
                }.help("App appearance and Dark PDF pages").accessibilityLabel("Appearance")
            }
            if let session = workspace.reader {
                if session.pdf?.allowsAnnotations == true {
                    ToolbarItem(placement: .primaryAction) {
                        Button(action: session.toggleMarkup) {
                            Label(session.markupVisible ? "Hide Markup" : "Markup",
                                  systemImage: session.markupVisible ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle")
                            .foregroundStyle(session.markupVisible ? Color.accentColor : .primary)
                        }.help("Show or hide Markup (⇧⌘M)")
                    }
            }
            ToolbarItem(placement: .primaryAction) {
                QuickShareButton(enabled: workspace.canShareActive) { workspace.share(from: $0) }
                    .frame(width: 36, height: 26)
                    .disabled(!workspace.canShareActive)
            }
            ToolbarItem(placement: .primaryAction) {
                Button(action: workspace.toggleReadingMode) {
                    Label(workspace.readingMode ? "Exit Reading Mode" : "Reading Mode", systemImage: workspace.readingMode ? "book.closed" : "book")
                }.help("Reading Mode (⇧⌘R)").disabled(!session.canRead)
            }
            ToolbarItem(placement: .primaryAction) {
                Button(action: workspace.showSearch) { Image(systemName: "magnifyingglass") }
                    .help("Find in Document (⌘F)").accessibilityLabel("Find in Document").disabled(!session.canRead)
            }
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Minimize") { NSApp.keyWindow?.miniaturize(nil) }
                    Button("Maximize / Restore") { NSApp.keyWindow?.zoom(nil) }
                    Button("Enter / Exit Full Screen") { NSApp.keyWindow?.toggleFullScreen(nil) }
                } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }.help("Window Size").accessibilityLabel("Window Size")
            }
        }
        .overlay {
            if dropTargeted {
                ZStack {
                    RoundedRectangle(cornerRadius: 14).fill(.regularMaterial)
                    RoundedRectangle(cornerRadius: 14).strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [9, 6]))
                    Label("Drop to open in Viewer", systemImage: "arrow.down.doc").font(.title2.weight(.semibold))
                }.padding(10).allowsHitTesting(false)
            }
        }
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $dropTargeted, perform: workspace.acceptDrop)
        .confirmationDialog("Restore Document Access", isPresented: Binding(get: { workspace.missingItem != nil }, set: { if !$0 { workspace.missingItem = nil } }), titleVisibility: .visible) {
            if let item = workspace.missingItem {
                Button("Locate File…") { workspace.locate(item); workspace.missingItem = nil }
                Button("Cancel", role: .cancel) { workspace.missingItem = nil }
            }
        } message: { Text(workspace.reopenMessage) }
        .alert("Viewer", isPresented: Binding(get: { workspace.alert != nil }, set: { if !$0 { workspace.alert = nil } })) {
            Button("Open…", action: workspace.openPanel)
            Button("OK", role: .cancel) { workspace.alert = nil }
        } message: { Text(workspace.alert ?? "") }
    }
}

private struct TabStrip: View {
    @ObservedObject var workspace: Workspace
    var body: some View {
        HStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(workspace.tabs) { tab in
                            DocumentTab(tab: tab, workspace: workspace, selected: workspace.selectedID == tab.id && (!workspace.showingHome || tab.url == nil))
                                .id(tab.id)
                        }
                    }.padding(.horizontal, 7).padding(.vertical, 4)
                }
                .onChange(of: workspace.selectedID, initial: true) { _, id in
                    if let id { proxy.scrollTo(id) }
                }
            }
            Button(action: workspace.newTab) { Image(systemName: "plus").padding(10) }.buttonStyle(.plain).help("New Tab (⌘T)").accessibilityLabel("New Tab")
        }
    }
}

private struct DocumentTab: View {
    @ObservedObject var tab: DocumentSession
    let workspace: Workspace
    let selected: Bool
    var body: some View {
        HStack(spacing: 3) {
            Button { workspace.select(tab.id) } label: {
                HStack(spacing: 7) {
                    Image(systemName: tab.kind?.icon ?? "books.vertical").foregroundStyle(tab.kind?.tint ?? Color.secondary)
                    Text(tab.title).lineLimit(1).truncationMode(.middle)
                    if tab.pdf?.hasUnsavedAnnotations == true {
                        Circle().fill(Color.accentColor).frame(width: 7, height: 7).accessibilityLabel("Unsaved edits")
                    }
                }
                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                .frame(maxWidth: 186, alignment: .leading).padding(.leading, 10).padding(.vertical, 8).contentShape(Rectangle())
            }.help(tab.url?.path ?? "Library").accessibilityAddTraits(selected ? .isSelected : [])
            Button { workspace.close(tab.id) } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).padding(7).contentShape(Rectangle())
            }.help("Close \(tab.title)").accessibilityLabel("Close \(tab.title)")
        }
        .buttonStyle(.plain).foregroundStyle(selected ? .primary : .secondary)
        .background(selected ? Color(nsColor: .controlBackgroundColor) : .clear, in: RoundedRectangle(cornerRadius: 7))
        .accessibilityElement(children: .contain)
    }
}

struct EmptyStateView: View {
    let open: () -> Void
    var body: some View {
        VStack(spacing: 16) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable().interpolation(.high).scaledToFit()
                .frame(width: 96, height: 96)
                .accessibilityHidden(true)
            Text("Viewer").font(.system(size: 30, weight: .semibold))
            Text("A quiet place to read.").font(.title3).foregroundStyle(.secondary)
            Text("Open a PDF, Markdown, or Word document.\nOr drop a file anywhere in this window.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center).lineSpacing(5)
            Button("Open Document…", action: open).controlSize(.large).keyboardShortcut("o").padding(.top, 4)
            Text("⌘O to open  ·  ⌘T for a new tab").font(.caption).foregroundStyle(.tertiary).padding(.top, 7)
        }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(30)
    }
}
