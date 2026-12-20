import Foundation
import PDFKit

/// PDFKit objects are created on one worker and handed to the main actor once, before any view owns them.
struct LoadedDocument: @unchecked Sendable {
    let pdf: PDFDocument?
    let rich: RichDocument?
    let rendered: RenderedText?
    var pdfRevision: PDFFileRevision? = nil
}
enum DocumentLoader {
    static func load(url: URL, kind: DocumentKind, style: ReadingStyle) throws -> LoadedDocument {
        guard FileManager.default.fileExists(atPath: url.path) else { throw ReaderError.missing }
        guard FileManager.default.isReadableFile(atPath: url.path) else { throw ReaderError.permission }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true else { throw ReaderError.invalid("Choose a regular document file.") }
        switch kind {
        case .pdf:
            // Keep a stable backing snapshot when the original is atomically replaced on Save.
            let data = try Data(contentsOf: url)
            guard let pdf = PDFDocument(data: data), pdf.pageCount > 0 || pdf.isLocked else { throw ReaderError.invalid("The PDF is empty or damaged.") }
            return LoadedDocument(pdf: pdf, rich: nil, rendered: nil, pdfRevision: PDFFileRevision(data: data))
        case .markdown:
            guard (values.fileSize ?? 0) <= 16 * 1024 * 1024 else { throw ReaderError.tooLarge }
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            let utf16BOM = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
            guard let text = utf16BOM && data.count.isMultiple(of: 2) ? String(data: data, encoding: .utf16) : String(data: data, encoding: .utf8) else { throw ReaderError.invalid("Markdown must use UTF-8 or UTF-16 text encoding.") }
            let rich = MarkdownParser.parse(text)
            return LoadedDocument(pdf: nil, rich: rich, rendered: RichTextRenderer.render(rich, style: style))
        case .word:
            guard (values.fileSize ?? 0) <= 128 * 1024 * 1024 else { throw ReaderError.tooLarge }
            let rich = try DOCXParser.parse(url: url)
            return LoadedDocument(pdf: nil, rich: rich, rendered: RichTextRenderer.render(rich, style: style))
        }
    }
}
