import SwiftUI
import PDFKit

struct ReaderView: View {
    @ObservedObject var session: DocumentSession
    @ObservedObject var workspace: Workspace
    @ObservedObject var preferences: Preferences
    @State private var showDetails = false
    var body: some View {
        VStack(spacing: 0) {
            if session.url != nil && !session.loading && session.error == nil && !workspace.readingMode {
                ReaderControls(session: session, preferences: preferences)
                Divider()
                if let pdf = session.pdf, !pdf.locked { AnnotationToolbar(reader: pdf, workspace: workspace) }
            }
            if session.searchVisible {
                SearchBar(session: session)
                Divider()
            }
            if session.loading {
                VStack(spacing: 12) { ProgressView(); Text("Opening \(session.title)…").foregroundStyle(.secondary) }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = session.error {
                ContentUnavailableView {
                    Label("Couldn’t Open This Document", systemImage: "doc.badge.ellipsis")
                } description: { Text(error) } actions: { Button("Choose File Again…", action: workspace.openPanel) }
            } else if let pdf = session.pdf {
                if pdf.locked { UnlockPDFView(reader: pdf) }
                else { RetainedNativeView(view: pdf.view) }
            } else if let text = session.text {
                RetainedNativeView(view: text.scrollView)
                    .onChange(of: preferences.style) { _, style in text.changeStyle(style) }
                    .onAppear { text.changeStyle(preferences.style) }
            } else { EmptyStateView(open: workspace.openPanel) }
            if !workspace.readingMode && (session.pdf != nil || session.text != nil) {
                Divider()
                HStack(spacing: 12) {
                    Text(session.kind?.label ?? "")
                    if let pdf = session.pdf {
                        Text("Page \(pdf.page) of \(pdf.pageCount)")
                        if !pdf.document.allowsCopying { Text("Copying restricted by document") }
                    } else if let text = session.text {
                        Text("\(text.wordCount.formatted()) words")
                        if text.source { Text("Source") }
                    }
                    Spacer()
                    if let warnings = session.text?.warnings, !warnings.isEmpty {
                        Button { showDetails.toggle() } label: { Label("Reading notes", systemImage: "info.circle") }.buttonStyle(.plain)
                            .popover(isPresented: $showDetails) {
                                VStack(alignment: .leading, spacing: 12) {
                                    Text("About this document").font(.headline)
                                    ForEach(warnings, id: \.self) { Text($0).font(.callout).fixedSize(horizontal: false, vertical: true) }
                                }.padding(20).frame(width: 370)
                            }
                    }
                    Text("\(session.zoomPercent)%").monospacedDigit()
                }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 16).padding(.vertical, 8)
            }
        }
    }
}
struct RetainedNativeView: NSViewRepresentable {
    let view: NSView
    func makeNSView(context: Context) -> NSView { view }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

private struct ReaderControls: View {
    @ObservedObject var session: DocumentSession
    @ObservedObject var preferences: Preferences
    @State private var pageText = "1"
    var body: some View {
        HStack(spacing: 10) {
            if let pdf = session.pdf {
                Button { pdf.go(to: pdf.page - 1) } label: { Image(systemName: "chevron.left") }.disabled(pdf.page <= 1).help("Previous Page").accessibilityLabel("Previous Page")
                TextField("Page", text: $pageText).frame(width: 42).multilineTextAlignment(.center)
                    .accessibilityLabel("Page number").onSubmit { if let page = Int(pageText) { pdf.go(to: page) }; pageText = String(pdf.page) }
                    .onAppear { pageText = String(pdf.page) }.onChange(of: pdf.page) { _, value in pageText = String(value) }
                Text("of \(pdf.pageCount)").font(.callout).foregroundStyle(.secondary)
                Button { pdf.go(to: pdf.page + 1) } label: { Image(systemName: "chevron.right") }.disabled(pdf.page >= pdf.pageCount).help("Next Page").accessibilityLabel("Next Page")
                Divider().frame(height: 16)
                Menu {
                    Button("Fit Page", action: pdf.fitPage)
                    Button("Fit Width", action: pdf.fitWidth)
                    Divider()
                    Picker("Page Layout", selection: Binding(get: { pdf.layoutMode }, set: { pdf.setLayout($0); pdf.checkpoint() })) {
                        Text("Single Page").tag("single")
                        Text("Continuous").tag("continuous")
                        Text("Two Pages").tag("twoUp")
                        Text("Two Pages Continuous").tag("twoUpContinuous")
                    }
                } label: { Label("View", systemImage: "rectangle") }.fixedSize()
            } else if let text = session.text {
                Text(text.source ? "Markdown Source" : "Reading View").font(.callout).foregroundStyle(.secondary)
                if session.kind == .markdown {
                    Button { text.toggleSource() } label: { Label(text.source ? "Read" : "Source", systemImage: text.source ? "doc.richtext" : "chevron.left.forwardslash.chevron.right") }.help("Switch between rendered Markdown and source")
                }
            }
            Spacer()
            Button { session.zoom(1 / 1.15) } label: { Image(systemName: "minus.magnifyingglass") }.help("Zoom Out (⌘−)").accessibilityLabel("Zoom Out")
            Button { session.resetZoom() } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }.help("Reset Zoom / Fit Page (⌘0)").accessibilityLabel("Reset Zoom")
            Button { session.zoom(1.15) } label: { Image(systemName: "plus.magnifyingglass") }.help("Zoom In (⌘+)").accessibilityLabel("Zoom In")
        }.buttonStyle(.borderless).padding(.horizontal, 16).padding(.vertical, 9)
    }
}
private struct SearchBar: View {
    @ObservedObject var session: DocumentSession
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Find in document", text: $session.query).textFieldStyle(.plain).focused($focused)
                .onChange(of: session.query) { _, _ in session.search() }
                .onSubmit { session.nextMatch() }
            if session.searching { ProgressView().controlSize(.small) }
            else if !session.query.isEmpty {
                Text(session.matchCount == 0 ? "No matches" : "\(session.matchIndex) of \(session.matchCount)\(session.matchCount == 10_000 ? "+" : "")").font(.caption).foregroundStyle(.secondary)
            }
            Button { session.nextMatch(-1) } label: { Image(systemName: "chevron.up") }.disabled(session.matchCount == 0).accessibilityLabel("Previous Match")
            Button { session.nextMatch() } label: { Image(systemName: "chevron.down") }.disabled(session.matchCount == 0).accessibilityLabel("Next Match")
            Button("Done") { session.searchVisible = false; session.query = ""; session.search() }.keyboardShortcut(.escape, modifiers: [])
        }.buttonStyle(.borderless).padding(.horizontal, 16).padding(.vertical, 10)
            .onAppear { focused = true }
            .onChange(of: session.searchRequestID) { _, _ in focused = true }
    }
}
private struct UnlockPDFView: View {
    @ObservedObject var reader: PDFReaderController
    @State private var password = ""
    @State private var failed = false
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.doc").font(.largeTitle).foregroundStyle(.secondary)
            Text("This PDF is password protected").font(.headline)
            SecureField("Document password", text: $password).frame(width: 240).onSubmit(unlock)
            if failed { Text("That password didn’t unlock the PDF. Try again.").font(.caption).foregroundStyle(.red) }
            Button("Unlock", action: unlock).buttonStyle(.borderedProminent)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func unlock() { failed = !reader.unlock(password); password = "" }
}
