import AppKit
import UniformTypeIdentifiers

enum DocumentKind: String, Codable {
    case pdf, markdown, word
    init(url: URL) throws {
        switch url.pathExtension.lowercased() {
        case "pdf": self = .pdf
        case "md", "markdown": self = .markdown
        case "docx": self = .word
        default: throw ReaderError.unsupported
        }
    }
    var label: String { switch self { case .pdf: "PDF"; case .markdown: "Markdown"; case .word: "Word" } }
    var icon: String { switch self { case .pdf: "doc.richtext"; case .markdown: "text.alignleft"; case .word: "doc.text" } }
    var contentTypes: [UTType] {
        switch self {
        case .pdf: [.pdf]
        case .markdown: ["md", "markdown"].compactMap { UTType(filenameExtension: $0) }
        case .word: [UTType(filenameExtension: "docx")].compactMap { $0 }
        }
    }
    static var types: [UTType] { pdf.contentTypes + markdown.contentTypes + word.contentTypes }
}
enum ReaderError: LocalizedError {
    case unsupported, invalid(String), tooLarge, missing, permission
    var errorDescription: String? {
        switch self {
        case .unsupported: "This format isn’t supported. Choose a PDF, Markdown (.md or .markdown), or Word (.docx) file."
        case .invalid(let reason): "This document couldn’t be read. \(reason)"
        case .tooLarge: "This document exceeds the reader’s safety limits. Try a smaller copy."
        case .missing: "This file has moved or is no longer available. Locate it again using Open."
        case .permission: "Viewer doesn’t have access to this file. Choose it again using Open to grant access."
        }
    }
}
struct TextRun {
    var text: String
    var bold = false
    var italic = false
    var code = false
    var link: URL?
}
struct ContentBlock {
    enum Kind { case paragraph, heading(Int), code, quote, list(String, Int), table([[String]]), image(Data), divider }
    var kind: Kind
    var runs: [TextRun] = []
    var markdown: String?
    var text: String { runs.map(\.text).joined() }
}
struct RichDocument {
    var blocks: [ContentBlock]
    var source: String?
    var warnings: [String] = []
}
struct Heading: Identifiable {
    let id = UUID()
    let title: String
    let level: Int
    let range: NSRange
}
struct ReadingStyle: Equatable {
    var size: Double
    var serif: Bool
    var spacing: Double
}
