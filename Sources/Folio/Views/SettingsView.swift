import SwiftUI

struct SettingsView: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var recents: RecentDocuments
    @State private var confirmingClear = false
    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Theme", selection: $preferences.appearance) {
                    Text("System").tag("system"); Text("Light").tag("light"); Text("Dark").tag("dark")
                }
                Picker("Reading font", selection: $preferences.serif) { Text("System Sans").tag(false); Text("System Serif").tag(true) }
                HStack { Text("Text size"); Slider(value: $preferences.fontSize, in: 11...30, step: 1); Text("\(Int(preferences.fontSize)) pt").monospacedDigit().frame(width: 40) }
                Slider(value: $preferences.lineSpacing, in: 0...12, step: 1) { Text("Line spacing") }
                Text("Typography settings apply to Markdown and Word documents.").font(.caption).foregroundStyle(.secondary)
            }
            Section("PDF") {
                Toggle("Open PDFs with continuous scrolling", isOn: $preferences.continuous)
                Toggle("Dark PDF pages", isOn: $preferences.pdfDarkPages)
                Text("Dark paper and light text, independent of the app theme. Image and ink colors are adjusted on screen; original files and exported copies keep their colors.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Privacy") {
                Text("Documents stay on your Mac unless you choose to share them. Viewer stores reading positions, page bookmarks, preferences, and file-access bookmarks locally.").font(.callout).foregroundStyle(.secondary)
                Button("Clear Recent Documents…") { confirmingClear = true }
                    .disabled(!recents.items.contains { !$0.pinned })
                    .confirmationDialog("Clear unpinned documents?", isPresented: $confirmingClear, titleVisibility: .visible) {
                        Button("Clear History", role: .destructive, action: recents.clearUnpinned)
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("This removes saved positions and page bookmarks for unpinned documents. Your files and pinned entries stay on this Mac.")
                    }
                Text("Clears unpinned history and saved positions, not your files. Pinned documents are kept.").font(.caption).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped).padding(12).frame(width: 490, height: 560).preferredColorScheme(preferences.colorScheme)
    }
}
