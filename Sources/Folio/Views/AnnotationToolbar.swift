import SwiftUI

struct InkSwatch: Identifiable {
    let id: String
    let color: NSColor
    // Fixed sRGB colors stay legible on PDF paper in both app appearances.
    static let all: [InkSwatch] = [
        .init(id: "Black", color: NSColor(srgbRed: 0.10, green: 0.12, blue: 0.16, alpha: 1)),
        .init(id: "Blue", color: NSColor(srgbRed: 0.12, green: 0.39, blue: 0.92, alpha: 1)),
        .init(id: "Purple", color: NSColor(srgbRed: 0.51, green: 0.26, blue: 0.84, alpha: 1)),
        .init(id: "Pink", color: NSColor(srgbRed: 0.89, green: 0.24, blue: 0.51, alpha: 1)),
        .init(id: "Red", color: NSColor(srgbRed: 0.88, green: 0.19, blue: 0.19, alpha: 1)),
        .init(id: "Orange", color: NSColor(srgbRed: 0.96, green: 0.46, blue: 0.10, alpha: 1)),
        .init(id: "Yellow", color: NSColor(srgbRed: 0.98, green: 0.78, blue: 0.12, alpha: 1)),
        .init(id: "Green", color: NSColor(srgbRed: 0.15, green: 0.62, blue: 0.32, alpha: 1)),
        .init(id: "Teal", color: NSColor(srgbRed: 0.06, green: 0.57, blue: 0.62, alpha: 1)),
        .init(id: "White", color: .white)
    ]
}

struct AnnotationToolbar: View {
    @ObservedObject var reader: PDFReaderController
    @ObservedObject var workspace: Workspace
    var compact = false
    private var selectedColor: NSColor { reader.annotationTool == .marker ? reader.highlightColor : reader.penColor }
    private func choose(_ color: NSColor) {
        // Choosing a color from Select or Eraser is a shortcut back to the pen.
        if reader.annotationTool == .marker { reader.highlightColor = color }
        else { reader.penColor = color; reader.annotationTool = .pen }
    }
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                tools
                width
                Divider().frame(height: 18)
                swatches
                Spacer(minLength: 6)
                actions
            }
            VStack(spacing: 8) {
                HStack(spacing: 12) { tools; Spacer(minLength: 4); actions }
                HStack(spacing: 8) { swatches; Spacer(minLength: 4); width }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, compact ? 5 : 8)
        .background(Color(nsColor: .controlBackgroundColor))
        Divider()
    }

    private var tools: some View {
        Picker("Annotation Tool", selection: $reader.annotationTool) {
            Image(systemName: "cursorarrow").tag(AnnotationTool.select).help("Select text").accessibilityLabel("Select")
            Image(systemName: "pencil.tip").tag(AnnotationTool.pen).help("Pen").accessibilityLabel("Pen")
            Image(systemName: "highlighter").tag(AnnotationTool.marker).help("Marker").accessibilityLabel("Marker")
            Image(systemName: "eraser").tag(AnnotationTool.eraser).help("Eraser").accessibilityLabel("Eraser")
        }.pickerStyle(.segmented).labelsHidden().frame(width: 168).disabled(!reader.allowsAnnotations)
    }

    private var width: some View {
        Picker("Stroke Width", selection: $reader.strokeWidth) {
            Text("Fine").tag(1.5)
            Text("Medium").tag(2.5)
            Text("Bold").tag(4.0)
            Text("Thick").tag(6.0)
        }.frame(width: 91).labelsHidden().help("Stroke width").disabled(!reader.allowsAnnotations || reader.annotationTool == .eraser)
    }

    private var actions: some View {
        HStack(spacing: 12) {
            Button {
                if !reader.highlightSelection() {
                    workspace.alert = "Select PDF text first. For scans, use the marker to draw a highlight."
                }
            } label: { Image(systemName: "textformat.abc") }
                .help("Highlight Selected Text").accessibilityLabel("Highlight Selected Text").disabled(!reader.allowsAnnotations)
            Divider().frame(height: 18)
            Button(action: reader.undoAnnotation) { Image(systemName: "arrow.uturn.backward") }
                .disabled(!reader.canUndoAnnotation).help("Undo Annotation (⌘Z)").accessibilityLabel("Undo Annotation")
            Button(action: reader.redoAnnotation) { Image(systemName: "arrow.uturn.forward") }
                .disabled(!reader.canRedoAnnotation).help("Redo Annotation (⇧⌘Z)").accessibilityLabel("Redo Annotation")
            Button { workspace.saveOriginal() } label: { Label("Save", systemImage: "square.and.arrow.down") }
                .disabled(!reader.canSaveOriginal).help("Save changes to the original PDF (⌘S)")
            Menu {
                Button("Save Annotated Copy…") { workspace.saveAnnotatedCopy() }
            } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("More save options")
                .accessibilityLabel("More save options").disabled(!reader.allowsAnnotations)
        }.buttonStyle(.borderless).fixedSize()
    }

    private var swatches: some View {
        HStack(spacing: 4) {
            ForEach(InkSwatch.all) { swatch in
                let selected = selectedColor.usingColorSpace(.sRGB) == swatch.color.usingColorSpace(.sRGB)
                Button { choose(swatch.color) } label: {
                    Circle().fill(Color(nsColor: swatch.color))
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.2), lineWidth: 1))
                        .padding(4)
                        .overlay(Circle().strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
                        .frame(width: 26, height: 26).contentShape(Circle())
                }.buttonStyle(.plain).help(swatch.id)
                    .accessibilityLabel("\(swatch.id) ink").accessibilityAddTraits(selected ? [.isSelected] : [])
            }
            ColorPicker("Custom color", selection: Binding(get: { Color(nsColor: selectedColor) },
                set: { choose(NSColor($0)) }), supportsOpacity: false)
                .labelsHidden().help("Choose a custom color").accessibilityLabel("Custom ink color")
        }.disabled(!reader.allowsAnnotations).fixedSize()
    }
}
