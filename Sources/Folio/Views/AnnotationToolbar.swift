import SwiftUI

struct AnnotationToolbar: View {
    @ObservedObject var reader: PDFReaderController
    @ObservedObject var workspace: Workspace
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                Picker("Annotation Tool", selection: $reader.annotationTool) {
                    Text("Select").tag(AnnotationTool.select)
                    Text("Pen").tag(AnnotationTool.pen)
                    Text("Marker").tag(AnnotationTool.marker)
                    Text("Eraser").tag(AnnotationTool.eraser)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 290).disabled(!reader.allowsAnnotations)
                    .help("Eraser: click or drag over ink or highlights to remove whole annotations. Undo with ⌘Z.")
                ColorPicker("Annotation Color", selection: Binding(
                    get: { Color(nsColor: reader.annotationTool == .marker ? reader.highlightColor : reader.penColor) },
                    set: { if reader.annotationTool == .marker { reader.highlightColor = NSColor($0) } else { reader.penColor = NSColor($0) } }
                ), supportsOpacity: false).labelsHidden().help("Annotation Color").disabled(!reader.allowsAnnotations || reader.annotationTool == .eraser)
                Picker("Stroke Width", selection: $reader.strokeWidth) {
                    Text("Fine").tag(1.5); Text("Medium").tag(2.5); Text("Bold").tag(4.0)
                }.frame(width: 100).labelsHidden().help("Stroke Width").disabled(!reader.allowsAnnotations || reader.annotationTool == .eraser)
                Button { if !reader.highlightSelection() { workspace.alert = "Use Select to select PDF text, then click Highlight Text. For scans, use Marker to draw a highlight." } } label: {
                    Image(systemName: "textformat.abc")
                }.help("Highlight Selected Text").accessibilityLabel("Highlight Selected Text").disabled(!reader.allowsAnnotations)
                Button(action: reader.undoAnnotation) { Image(systemName: "arrow.uturn.backward") }.disabled(!reader.canUndoAnnotation).help("Undo Annotation (⌘Z)").accessibilityLabel("Undo Annotation")
                Button(action: reader.redoAnnotation) { Image(systemName: "arrow.uturn.forward") }.disabled(!reader.canRedoAnnotation).help("Redo Annotation (⇧⌘Z)").accessibilityLabel("Redo Annotation")
                Button(action: reader.toggleBookmark) { Image(systemName: reader.bookmarkedPages.contains(reader.page - 1) ? "bookmark.fill" : "bookmark") }.help("Bookmark Page (⌘D)").accessibilityLabel("Bookmark Current Page")
                Button { workspace.saveAnnotatedCopy() } label: { Label("Save Copy", systemImage: "square.and.arrow.down") }.disabled(!reader.hasUnsavedAnnotations)
                if !reader.allowsAnnotations { Text("Annotations restricted by PDF").font(.caption).foregroundStyle(.secondary) }
            }.buttonStyle(.borderless).padding(.horizontal, 16).padding(.vertical, 9)
        }
        Divider()
    }
}
