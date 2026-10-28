import SwiftUI
import UniformTypeIdentifiers

struct WorkspaceView: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var preferences: Preferences
    @State private var dropTargeted = false
    var body: some View {
        VStack(spacing: 0) {
            if !workspace.readingMode || workspace.showingHome { TabStrip(workspace: workspace); Divider() }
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
            ToolbarItem(placement: .navigation) {
                Button(action: workspace.home) { Image(systemName: "house") }.help("Home").accessibilityLabel("Home")
            }
            ToolbarItem(placement: .navigation) {
                Button { workspace.sidebarVisible.toggle() } label: { Image(systemName: "sidebar.left") }
                    .help("Toggle Sidebar (⌃⌘S)").accessibilityLabel("Toggle Sidebar")
            }
            ToolbarItem(placement: .navigation) {
                Button(action: workspace.openPanel) { Image(systemName: "folder") }.help("Open Document (⌘O)").accessibilityLabel("Open Document")
            }
            ToolbarItem(placement: .primaryAction) {
                Button(action: workspace.toggleReadingMode) {
                    Label(workspace.readingMode ? "Exit Reading Mode" : "Reading Mode", systemImage: workspace.readingMode ? "book.closed" : "book")
                }.help("Reading Mode (⇧⌘R)").disabled(workspace.showingHome || workspace.active?.url == nil)
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Minimize") { NSApp.keyWindow?.miniaturize(nil) }
                    Button("Maximize / Restore") { NSApp.keyWindow?.zoom(nil) }
                    Button("Enter / Exit Full Screen") { NSApp.keyWindow?.toggleFullScreen(nil) }
                } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }.help("Window Size").accessibilityLabel("Window Size")
            }
            ToolbarItem(placement: .primaryAction) {
                Button(action: workspace.showSearch) { Image(systemName: "magnifyingglass") }.help("Find in Document (⌘F)").accessibilityLabel("Find in Document").disabled(workspace.active?.url == nil)
            }
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 10).stroke(Color.accentColor, lineWidth: 3).padding(8).allowsHitTesting(false)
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
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(workspace.tabs) { tab in
                        HStack(spacing: 7) {
                            Button { workspace.select(tab.id) } label: {
                                Label(tab.title, systemImage: tab.kind?.icon ?? "doc")
                                    .font(.system(size: 12)).lineLimit(1).frame(maxWidth: 180, alignment: .leading)
                                    .padding(.leading, 10).padding(.vertical, 9).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            Button { workspace.close(tab.id) } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).padding(6) }
                                .buttonStyle(.plain).help("Close \(tab.title)").accessibilityLabel("Close \(tab.title)")
                        }
                        .foregroundStyle(workspace.selectedID == tab.id ? .primary : .secondary)
                        .background(workspace.selectedID == tab.id ? Color(nsColor: .controlBackgroundColor) : .clear)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                        .accessibilityElement(children: .contain)
                    }
                }.padding(.horizontal, 7).padding(.vertical, 4)
            }
            Button(action: workspace.newTab) { Image(systemName: "plus").padding(10) }.buttonStyle(.plain).help("New Tab (⌘T)").accessibilityLabel("New Tab")
        }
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
