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
            CommandGroup(replacing: .saveItem) {
                Button("Save") { workspace.saveOriginal() }.keyboardShortcut("s")
                    .disabled(workspace.reader?.pdf?.canSaveOriginal != true)
                Button("Save Annotated Copy…") { workspace.saveAnnotatedCopy() }.keyboardShortcut("s", modifiers: [.command, .shift]).disabled(workspace.reader?.pdf?.allowsAnnotations != true)
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Undo Annotation") { workspace.reader?.pdf?.undoAnnotation() }.keyboardShortcut("z").disabled(workspace.reader?.pdf?.canUndoAnnotation != true)
                Button("Redo Annotation") { workspace.reader?.pdf?.redoAnnotation() }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(workspace.reader?.pdf?.canRedoAnnotation != true)
            }
            CommandGroup(after: .textEditing) {
                Divider()
                Button(workspace.showingHome ? "Search Library" : "Find in Document", action: workspace.showSearch)
                    .keyboardShortcut("f").disabled(!workspace.showingHome && workspace.reader?.canRead != true)
                Button("Find Next") { workspace.reader?.nextMatch() }.keyboardShortcut("g")
                Button("Find Previous") { workspace.reader?.nextMatch(-1) }.keyboardShortcut("g", modifiers: [.command, .shift])
            }
            CommandMenu("Reading") {
                Button("Home", action: workspace.home).keyboardShortcut("h", modifiers: [.command, .shift])
                Button(workspace.readingMode ? "Exit Reading Mode" : "Enter Reading Mode", action: workspace.toggleReadingMode).keyboardShortcut("r", modifiers: [.command, .shift]).disabled(workspace.reader?.canRead != true)
                Button("Bookmark Current Page") { workspace.reader?.pdf?.toggleBookmark() }.keyboardShortcut("d").disabled(workspace.reader?.pdf?.locked != false)
                Button(workspace.reader?.markupVisible == true ? "Hide Markup" : "Show Markup") { workspace.reader?.toggleMarkup() }
                    .keyboardShortcut("m", modifiers: [.command, .shift]).disabled(workspace.reader?.pdf?.allowsAnnotations != true)
                Button("Fit Width") { workspace.reader?.pdf?.fitWidth() }
                    .keyboardShortcut("9").disabled(workspace.reader?.pdf?.locked != false)
                Divider()
                Group {
                    Button("Zoom In") { workspace.reader?.zoom(1.15) }.keyboardShortcut("+", modifiers: .command)
                    Button("Zoom In") { workspace.reader?.zoom(1.15) }.keyboardShortcut("=", modifiers: .command)
                    Button("Zoom Out") { workspace.reader?.zoom(1 / 1.15) }.keyboardShortcut("-")
                    Button("Reset Zoom / Fit Page") { workspace.reader?.resetZoom() }.keyboardShortcut("0")
                }.disabled(workspace.reader?.canRead != true)
                Divider()
                Button("Toggle Sidebar") { workspace.sidebarVisible.toggle() }.keyboardShortcut("s", modifiers: [.command, .control]).disabled(workspace.showingHome || workspace.readingMode)
                Button("Next Tab") { workspace.selectTab(1) }.keyboardShortcut("]", modifiers: [.command, .shift])
                Button("Previous Tab") { workspace.selectTab(-1) }.keyboardShortcut("[", modifiers: [.command, .shift])
            }
        }
        Settings { SettingsView(preferences: workspace.preferences, recents: workspace.recents) }
    }
}
