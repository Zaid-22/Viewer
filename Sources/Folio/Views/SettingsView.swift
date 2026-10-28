import SwiftUI

struct SettingsView: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var recents: RecentDocuments
    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Theme", selection: $preferences.appearance) {
                    Text("System").tag("system"); Text("Light").tag("light"); Text("Dark").tag("dark")
                }
                Picker("Reading font", selection: $preferences.serif) { Text("System Sans").tag(false); Text("System Serif").tag(true) }
                HStack { Text("Text size"); Slider(value: $preferences.fontSize, in: 11...30, step: 1); Text("\(Int(preferences.fontSize)) pt").monospacedDigit().frame(width: 40) }
                Slider(value: $preferences.lineSpacing, in: 0...12, step: 1) { Text("Line spacing") }
                Text("Typography settings apply to Markdown and Word documents. PDFs keep their original appearance.").font(.caption).foregroundStyle(.secondary)
            }
            Section("PDF") { Toggle("Open PDFs with continuous scrolling", isOn: $preferences.continuous) }
            Section("Privacy") {
                Text("Documents stay on your Mac. Viewer stores reading positions, page bookmarks, preferences, and file-access bookmarks locally; it never uploads document contents.").font(.callout).foregroundStyle(.secondary)
                Button("Clear Recent Documents") { recents.clearUnpinned() }
                Text("Clears unpinned history and saved positions, not your files. Pinned documents are kept.").font(.caption).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped).padding(12).frame(width: 490, height: 500).preferredColorScheme(preferences.colorScheme)
    }
}
