import SwiftUI
import PDFKit

struct ReaderView: View {
    @ObservedObject var session: DocumentSession
    @ObservedObject var workspace: Workspace
    @ObservedObject var preferences: Preferences
    @State private var showDetails = false
    var body: some View {
        VStack(spacing: 0) {
            if session.canRead && !workspace.readingMode {
                ReaderControls(session: session, preferences: preferences)
                Divider()
            }
            if session.markupVisible, let pdf = session.pdf, pdf.allowsAnnotations {
                AnnotationToolbar(reader: pdf, workspace: workspace, compact: workspace.readingMode)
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
                else { RetainedNativeView(view: pdf.view, darkPDFPages: preferences.pdfDarkPages) }
            } else if let text = session.text {
                RetainedNativeView(view: text.scrollView)
                    .onChange(of: preferences.style) { _, style in text.changeStyle(style) }
                    .onAppear { text.changeStyle(preferences.style) }
            } else { EmptyStateView(open: workspace.openPanel) }
            if !workspace.readingMode && session.canRead {
                Divider()
                HStack(spacing: 12) {
                    Text(session.kind?.label ?? "")
                    if let pdf = session.pdf {
                        Text("Page \(pdf.page) of \(pdf.pageCount)").monospacedDigit()
                        if pdf.hasUnsavedAnnotations {
                            Button("Save changes") { workspace.saveOriginal() }.buttonStyle(.link)
                        }
                        if !pdf.allowsAnnotations { Text("Markup restricted") }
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
                    if let pdf = session.pdf {
                        ProgressView(value: Double(pdf.page), total: Double(max(pdf.pageCount, 1)))
                            .frame(width: 96).accessibilityLabel("Reading position")
                    }
                }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 16).padding(.vertical, 8)
            }
        }
    }
}
struct RetainedNativeView: NSViewRepresentable {
    let view: NSView
    var darkPDFPages = false
    @Environment(\.colorScheme) private var colorScheme
    func makeNSView(context: Context) -> NSView { view }
    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? AnnotationPDFView)?.setDarkPages(darkPDFPages)
        // Retained AppKit readers need the SwiftUI theme forwarded when switching in-place.
        let appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        if nsView.appearance?.name != appearance?.name {
            nsView.appearance = appearance
            nsView.needsDisplay = true
            if let scroll = nsView as? NSScrollView { scroll.documentView?.needsDisplay = true }
        }
    }
}

private struct ReaderControls: View {
    @ObservedObject var session: DocumentSession
    @ObservedObject var preferences: Preferences
    @State private var pageText = "1"
    @FocusState private var editingPage: Bool
    var body: some View {
        HStack(spacing: 10) {
            if let pdf = session.pdf {
                Button { pdf.go(to: pdf.page - 1) } label: { Image(systemName: "chevron.left") }.disabled(pdf.page <= 1).help("Previous Page").accessibilityLabel("Previous Page")
                TextField("Page", text: $pageText).frame(width: 42).multilineTextAlignment(.center)
                    .focused($editingPage).accessibilityLabel("Page number")
                    .onSubmit {
                        if let page = Int(pageText.trimmingCharacters(in: .whitespaces)) { pdf.go(to: page) }
                        editingPage = false
                        pageText = String(pdf.page)
                    }
                    .onChange(of: editingPage) { _, editing in if !editing { pageText = String(pdf.page) } }
                    .onAppear { pageText = String(pdf.page) }.onChange(of: pdf.page) { _, value in pageText = String(value) }
                Text("of \(pdf.pageCount)").font(.callout).foregroundStyle(.secondary)
                Button { pdf.go(to: pdf.page + 1) } label: { Image(systemName: "chevron.right") }.disabled(pdf.page >= pdf.pageCount).help("Next Page").accessibilityLabel("Next Page")
                Button(action: pdf.toggleBookmark) {
                    Image(systemName: pdf.bookmarkedPages.contains(pdf.page - 1) ? "bookmark.fill" : "bookmark")
                }.help("Bookmark Page (⌘D)").accessibilityLabel("Bookmark Current Page")
                Divider().frame(height: 16)
                Menu {
                    Button("Fit Page", action: pdf.fitPage)
                    Button("Fit Width", action: pdf.fitWidth)
                    Toggle("Dark PDF pages", isOn: $preferences.pdfDarkPages)
                    Divider()
                    Picker("Page Layout", selection: Binding(get: { pdf.layoutMode }, set: { pdf.setLayout($0); pdf.checkpoint() })) {
                        Text("Single Page").tag("single")
                        Text("Continuous").tag("continuous")
                        Text("Two Pages").tag("twoUp")
                        Text("Two Pages Continuous").tag("twoUpContinuous")
                    }
                } label: { Image(systemName: "rectangle.split.2x1") }.fixedSize().help("Page layout and fit").accessibilityLabel("PDF View")
            } else if let text = session.text {
                Text(text.source ? "Markdown Source" : "Reading View").font(.callout).foregroundStyle(.secondary)
                if session.kind == .markdown {
                    Button { text.toggleSource() } label: { Label(text.source ? "Read" : "Source", systemImage: text.source ? "doc.richtext" : "chevron.left.forwardslash.chevron.right") }.help("Switch between rendered Markdown and source")
                }
            }
            Spacer()
            Button { session.zoom(1 / 1.15) } label: { Image(systemName: "minus.magnifyingglass") }.help("Zoom Out (⌘−)").accessibilityLabel("Zoom Out")
            if let pdf = session.pdf {
                Menu {
                    Button("Fit Page", action: pdf.fitPage)
                    Button("Fit Width", action: pdf.fitWidth)
                    Divider()
                    ForEach([50, 75, 100, 125, 150, 200, 300, 400], id: \.self) { percent in
                        Button("\(percent)%") { pdf.setZoom(Double(percent) / 100) }
                    }
                } label: { Text("\(session.zoomPercent)%").monospacedDigit() }
                .fixedSize().accessibilityLabel("Zoom level")
            } else {
                Button("\(session.zoomPercent)%") { session.resetZoom() }.monospacedDigit().help("Reset Zoom (⌘0)")
            }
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
            Toggle(isOn: $session.matchCase) { Text("Aa").font(.system(size: 12, weight: .semibold)) }
                .toggleStyle(.button).help("Match case").accessibilityLabel("Match case")
                .onChange(of: session.matchCase) { _, _ in session.search() }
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
