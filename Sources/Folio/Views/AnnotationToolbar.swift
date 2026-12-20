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

    private func tool(_ tool: AnnotationTool, symbol: String) -> some View {
        let selected = reader.annotationTool == tool
        return Button { reader.annotationTool = tool } label: {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .frame(width: 36, height: 30)
                .background(selected ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 7))
                .foregroundStyle(selected ? Color.accentColor : .primary)
                .contentShape(Rectangle())
        }
        .help(tool == .select ? "Select text" : tool.rawValue)
        .accessibilityLabel(tool.rawValue)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var tools: some View {
        HStack(spacing: 3) {
            tool(.select, symbol: "cursorarrow")
            tool(.pen, symbol: "pencil")
            tool(.marker, symbol: "highlighter")
            tool(.eraser, symbol: "eraser")
        }.buttonStyle(.plain).disabled(!reader.allowsAnnotations)
    }

    private var width: some View {
        HStack(spacing: 0) {
            ForEach([("Fine", 1.5), ("Medium", 2.5), ("Bold", 4.0), ("Thick", 6.0)], id: \.0) { name, size in
                let selected = reader.strokeWidth == size
                Button { reader.strokeWidth = size } label: {
                    Capsule().frame(width: 16, height: size)
                        .frame(width: 24, height: 28)
                        .background(selected ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .help("\(name) stroke").accessibilityLabel("\(name) stroke")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.buttonStyle(.plain).disabled(!reader.allowsAnnotations || reader.annotationTool == .eraser)
    }

    private var actions: some View {
        HStack(spacing: 12) {
            Button {
                if !reader.highlightSelection() {
                    workspace.alert = "Select PDF text first. For scans, use the marker to draw a highlight."
                }
            } label: { Image(systemName: "character.cursor.ibeam") }
                .help("Highlight Selected Text").accessibilityLabel("Highlight Selected Text").disabled(!reader.allowsAnnotations)
            Divider().frame(height: 18)
            Button(action: reader.undoAnnotation) { Image(systemName: "arrow.uturn.backward") }
                .disabled(!reader.canUndoAnnotation).help("Undo Annotation (⌘Z)").accessibilityLabel("Undo Annotation")
            Button(action: reader.redoAnnotation) { Image(systemName: "arrow.uturn.forward") }
                .disabled(!reader.canRedoAnnotation).help("Redo Annotation (⇧⌘Z)").accessibilityLabel("Redo Annotation")
            Button { workspace.saveOriginal() } label: { Image(systemName: "square.and.arrow.down") }
                .disabled(!reader.canSaveOriginal).help("Save changes to the original PDF (⌘S)").accessibilityLabel("Save")
            Menu {
                Button("Save Annotated Copy…") { workspace.saveAnnotatedCopy() }
            } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("More save options")
                .accessibilityLabel("More save options").disabled(!reader.allowsAnnotations)
        }.font(.system(size: 15)).buttonStyle(.borderless).fixedSize()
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
