import AppKit

struct RenderedText {
    let text: NSAttributedString
    let headings: [Heading]
    let warnings: [String]
}
enum RichTextRenderer {
    static func render(_ document: RichDocument, style: ReadingStyle, source: Bool = false) -> RenderedText {
        let base = font(size: style.size, serif: style.serif)
        if source, let raw = document.source {
            return RenderedText(text: NSAttributedString(string: raw, attributes: [.font: NSFont.monospacedSystemFont(ofSize: style.size, weight: .regular), .foregroundColor: NSColor.labelColor]), headings: [], warnings: document.warnings)
        }
        let result = NSMutableAttributedString(string: "")
        var headings: [Heading] = []
        var warnings = document.warnings
        for block in document.blocks {
            if Task.isCancelled { break }
            let paragraph = NSMutableParagraphStyle()
            paragraph.paragraphSpacing = style.size * 0.75
            paragraph.lineSpacing = style.spacing
            var blockFont = base
            var color = NSColor.labelColor
            var prefix = ""
            switch block.kind {
            case .heading(let level):
                blockFont = NSFont.systemFont(ofSize: style.size * [1.9, 1.5, 1.25, 1.12, 1.05, 1][min(5, max(0, level - 1))], weight: .semibold)
                paragraph.paragraphSpacingBefore = style.size
            case .code:
                blockFont = NSFont.monospacedSystemFont(ofSize: style.size * 0.9, weight: .regular)
                paragraph.headIndent = 14; paragraph.firstLineHeadIndent = 14
                paragraph.paragraphSpacingBefore = 0
                paragraph.paragraphSpacing = 0
            case .quote:
                color = .secondaryLabelColor; paragraph.headIndent = 20; paragraph.firstLineHeadIndent = 20
            case .list(let marker, let depth):
                prefix = marker + "\t"
                let indent = CGFloat(24 + min(depth, 8) * 22)
                paragraph.firstLineHeadIndent = indent - 20; paragraph.headIndent = indent
                paragraph.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
                paragraph.paragraphSpacing = 5
            case .divider:
                result.append(NSAttributedString(string: "────────────\n", attributes: [.foregroundColor: NSColor.separatorColor, .paragraphStyle: paragraph])); continue
            case .table(let rows):
                appendTable(rows, to: result, font: base, paragraph: paragraph); continue
            case .image(let data):
                // Check dimensions before decoding to avoid pathological image allocations.
                guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                      let width = properties[kCGImagePropertyPixelWidth] as? Double,
                      let height = properties[kCGImagePropertyPixelHeight] as? Double,
                      width > 0, height > 0, width * height <= 40_000_000,
                      let image = NSImage(data: data) else {
                    warnings.append("An image uses an unsupported format or exceeds the image size limit.")
                    result.append(NSAttributedString(string: "[Image unavailable]\n", attributes: [.font: base, .foregroundColor: NSColor.secondaryLabelColor])); continue
                }
                let attachment = NSTextAttachment()
                let ratio = min(1, 640 / width, 600 / height)
                image.size = NSSize(width: width * ratio, height: height * ratio)
                attachment.attachmentCell = ResponsiveImageCell(imageCell: image)
                let imageText = NSMutableAttributedString(attachment: attachment)
                imageText.append(NSAttributedString(string: "\n"))
                result.append(imageText); continue
            default: break
            }
            let content = NSMutableAttributedString(string: prefix, attributes: [.font: blockFont])
            if let markdown = block.markdown,
               let parsed = try? AttributedString(markdown: markdown, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
                let inline = NSMutableAttributedString(attributedString: NSAttributedString(parsed))
                inline.enumerateAttributes(in: NSRange(location: 0, length: inline.length)) { attrs, range, _ in
                    var chosen = blockFont
                    if let rawIntent = attrs[.inlinePresentationIntent] as? NSNumber {
                        let intent = InlinePresentationIntent(rawValue: rawIntent.uintValue)
                        if intent.contains(.code) { chosen = NSFont.monospacedSystemFont(ofSize: style.size * 0.9, weight: .regular); inline.addAttribute(.backgroundColor, value: NSColor.quaternaryLabelColor.withAlphaComponent(0.12), range: range) }
                        if intent.contains(.stronglyEmphasized) { chosen = NSFontManager.shared.convert(chosen, toHaveTrait: .boldFontMask) }
                        if intent.contains(.emphasized) { chosen = NSFontManager.shared.convert(chosen, toHaveTrait: .italicFontMask) }
                        if intent.contains(.strikethrough) { inline.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: range) }
                    }
                    inline.addAttribute(.font, value: chosen, range: range)
                    if let url = attrs[.link] as? URL, !["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") { inline.removeAttribute(.link, range: range) }
                }
                content.append(inline)
            } else {
                for run in block.runs {
                    var chosen = blockFont
                    if run.bold { chosen = NSFontManager.shared.convert(chosen, toHaveTrait: .boldFontMask) }
                    if run.italic { chosen = NSFontManager.shared.convert(chosen, toHaveTrait: .italicFontMask) }
                    var attrs: [NSAttributedString.Key: Any] = [.font: chosen]
                    if let link = run.link { attrs[.link] = link }
                    content.append(NSAttributedString(string: run.text, attributes: attrs))
                }
            }
            content.append(NSAttributedString(string: "\n"))
            let range = NSRange(location: 0, length: content.length)
            content.addAttributes([.foregroundColor: color, .paragraphStyle: paragraph], range: range)
            if case .code = block.kind { content.addAttribute(.backgroundColor, value: NSColor.quaternaryLabelColor.withAlphaComponent(0.1), range: range) }
            if case .heading(let level) = block.kind { headings.append(Heading(title: content.string.trimmingCharacters(in: .whitespacesAndNewlines), level: level, range: NSRange(location: result.length, length: content.length))) }
            result.append(content)
            if case .code = block.kind { result.append(NSAttributedString(string: "\n", attributes: [.font: base])) }
        }
        return RenderedText(text: result, headings: headings, warnings: Array(Set(warnings)).sorted())
    }
    private static func font(size: Double, serif: Bool) -> NSFont {
        if serif, let descriptor = NSFont.systemFont(ofSize: size).fontDescriptor.withDesign(.serif), let font = NSFont(descriptor: descriptor, size: size) { return font }
        return .systemFont(ofSize: size)
    }
    private static func appendTable(_ rows: [[String]], to result: NSMutableAttributedString, font: NSFont, paragraph: NSParagraphStyle) {
        let columns = rows.map(\.count).max() ?? 0
        guard columns > 0 else { return }
        let table = NSTextTable(); table.numberOfColumns = columns; table.collapsesBorders = true
        table.layoutAlgorithm = .automaticLayoutAlgorithm
        for (rowIndex, row) in rows.enumerated() {
            for column in 0..<columns {
                let cell = NSTextTableBlock(table: table, startingRow: rowIndex, rowSpan: 1, startingColumn: column, columnSpan: 1)
                cell.setWidth(1, type: .absoluteValueType, for: .border)
                cell.setBorderColor(.separatorColor)
                cell.setWidth(8, type: .absoluteValueType, for: .padding)
                if rowIndex == 0 { cell.backgroundColor = NSColor.quaternaryLabelColor.withAlphaComponent(0.1) }
                let p = paragraph.mutableCopy() as! NSMutableParagraphStyle
                p.textBlocks = [cell]; p.paragraphSpacing = 4
                let raw = column < row.count ? row[column] : ""
                // Tables deliberately use literal cell text for Word; Markdown inline styling is handled by the block reader elsewhere.
                result.append(NSAttributedString(string: raw + "\n", attributes: [.font: rowIndex == 0 ? NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask) : font, .foregroundColor: NSColor.labelColor, .paragraphStyle: p]))
            }
        }
        result.append(NSAttributedString(string: "\n", attributes: [.font: font]))
    }
}

/// Scale an attachment down when its line becomes narrower after window resizing.
private final class ResponsiveImageCell: NSTextAttachmentCell {
    override func cellFrame(for textContainer: NSTextContainer, proposedLineFragment lineFrag: NSRect, glyphPosition position: NSPoint, characterIndex charIndex: Int) -> NSRect {
        var frame = super.cellFrame(for: textContainer, proposedLineFragment: lineFrag, glyphPosition: position, characterIndex: charIndex)
        let available = max(1, textContainer.containerSize.width - textContainer.lineFragmentPadding * 2)
        if frame.width > available {
            let ratio = available / frame.width
            frame.size = NSSize(width: available, height: frame.height * ratio)
        }
        return frame
    }
    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        image?.draw(in: cellFrame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}
