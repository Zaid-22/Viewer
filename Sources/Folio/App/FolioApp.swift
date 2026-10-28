import SwiftUI

@main struct FolioApp: App {
    @NSApplicationDelegateAdaptor(ViewerAppDelegate.self) private var appDelegate
    @StateObject private var workspace = Workspace()
    var body: some Scene {
        Window("Viewer", id: "reader") {
            WorkspaceView(workspace: workspace, preferences: workspace.preferences)
                .frame(minWidth: 780, minHeight: 520)
                .onAppear { ViewerAppDelegate.workspace = workspace }
                .onOpenURL { workspace.open($0) }
        }
        .defaultSize(width: 1120, height: 790)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open…", action: workspace.openPanel).keyboardShortcut("o")
                Button("New Tab", action: workspace.newTab).keyboardShortcut("t")
                Divider()
                Button("Close Tab") { if let tab = workspace.active { workspace.close(tab.id) } }.keyboardShortcut("w")
            }
            CommandGroup(after: .saveItem) {
                Button("Save Annotated Copy…") { workspace.saveAnnotatedCopy() }.keyboardShortcut("s", modifiers: [.command, .shift]).disabled(workspace.active?.pdf?.allowsAnnotations != true)
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Undo Annotation") { workspace.active?.pdf?.undoAnnotation() }.keyboardShortcut("z").disabled(workspace.active?.pdf?.canUndoAnnotation != true)
                Button("Redo Annotation") { workspace.active?.pdf?.redoAnnotation() }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(workspace.active?.pdf?.canRedoAnnotation != true)
            }
            CommandGroup(after: .textEditing) {
                Divider()
                Button("Find in Document", action: workspace.showSearch).keyboardShortcut("f").disabled(workspace.active?.url == nil)
                Button("Find Next") { workspace.active?.nextMatch() }.keyboardShortcut("g")
                Button("Find Previous") { workspace.active?.nextMatch(-1) }.keyboardShortcut("g", modifiers: [.command, .shift])
            }
            CommandMenu("Reading") {
                Button("Home", action: workspace.home).keyboardShortcut("h", modifiers: [.command, .shift])
                Button(workspace.readingMode ? "Exit Reading Mode" : "Enter Reading Mode", action: workspace.toggleReadingMode).keyboardShortcut("r", modifiers: [.command, .shift]).disabled(workspace.showingHome || workspace.active?.url == nil)
                Button("Bookmark Current Page") { workspace.active?.pdf?.toggleBookmark() }.keyboardShortcut("d").disabled(workspace.active?.pdf == nil)
                Divider()
                Button("Zoom In") { workspace.active?.zoom(1.15) }.keyboardShortcut("+", modifiers: .command)
                Button("Zoom In") { workspace.active?.zoom(1.15) }.keyboardShortcut("=", modifiers: .command)
                Button("Zoom Out") { workspace.active?.zoom(1 / 1.15) }.keyboardShortcut("-")
                Button("Reset Zoom / Fit Page") { workspace.active?.resetZoom() }.keyboardShortcut("0")
                Divider()
                Button("Toggle Sidebar") { workspace.sidebarVisible.toggle() }.keyboardShortcut("s", modifiers: [.command, .control])
                Button("Next Tab") { workspace.selectTab(1) }.keyboardShortcut("]", modifiers: [.command, .shift])
                Button("Previous Tab") { workspace.selectTab(-1) }.keyboardShortcut("[", modifiers: [.command, .shift])
            }
        }
        Settings { SettingsView(preferences: workspace.preferences, recents: workspace.recents) }
    }
}
