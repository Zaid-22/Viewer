import Foundation

final class XMLNode {
    let name: String
    let attributes: [String: String]
    var children: [XMLNode] = []
    var text = ""
    init(_ name: String, _ attributes: [String: String]) { self.name = name; self.attributes = attributes }
    func child(_ name: String) -> XMLNode? { children.first { $0.name == name } }
    func descendants(_ name: String) -> [XMLNode] { children.flatMap { ($0.name == name ? [$0] : []) + $0.descendants(name) } }
    func attribute(_ name: String) -> String? { attributes[name] ?? attributes.first { $0.key.split(separator: ":").last.map(String.init) == name }?.value }
    var allText: String { text + children.map(\.allText).joined() }
}
private final class XMLTreeParser: NSObject, XMLParserDelegate {
    var stack: [XMLNode] = []
    var root: XMLNode?
    var count = 0
    var exceeded = false
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes: [String: String]) {
        count += 1
        if count > 300_000 || stack.count > 100 { exceeded = true; parser.abortParsing(); return }
        let node = XMLNode(elementName.split(separator: ":").last.map(String.init) ?? elementName, attributes)
        if let parent = stack.last { parent.children.append(node) } else { root = node }
        stack.append(node)
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { stack.last?.text += string }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) { if !stack.isEmpty { stack.removeLast() } }
    func parser(_ parser: XMLParser, foundInternalEntityDeclarationWithName name: String, value: String?) { parser.abortParsing() }
    func parser(_ parser: XMLParser, foundExternalEntityDeclarationWithName name: String, publicID: String?, systemID: String?) { parser.abortParsing() }
    static func parse(_ data: Data) throws -> XMLNode {
        // OOXML has no reason to declare entities. Reject DTDs rather than expanding untrusted entities.
        let prefix = String(decoding: data, as: UTF8.self)
        guard !prefix.localizedCaseInsensitiveContains("<!DOCTYPE"), !prefix.localizedCaseInsensitiveContains("<!ENTITY") else { throw ReaderError.invalid("XML entity declarations aren’t supported.") }
        let delegate = XMLTreeParser()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        guard parser.parse(), let root = delegate.root else {
            if delegate.exceeded { throw ReaderError.tooLarge }
            throw ReaderError.invalid("The Word XML is malformed.")
        }
        return root
    }
}

enum DOCXParser {
    static func parse(url: URL) throws -> RichDocument { try parse(archive: ZIPArchive(url: url)) }
    static func parse(archive: ZIPArchive) throws -> RichDocument {
        guard let document = try archive.read("word/document.xml") else { throw ReaderError.invalid("The Word document body is missing.") }
        let tree = try XMLTreeParser.parse(document)
        guard let body = tree.child("body") else { throw ReaderError.invalid("The Word document body is invalid.") }
        struct Relation { let target: String; let external: Bool }
        var relations: [String: Relation] = [:]
        if let data = try archive.read("word/_rels/document.xml.rels") {
            let relTree = try XMLTreeParser.parse(data)
            for node in relTree.children {
                if let id = node.attribute("Id"), let target = node.attribute("Target") {
                    relations[id] = Relation(target: target, external: node.attribute("TargetMode") == "External")
                }
            }
        }
        var headingStyles: [String: Int] = [:]
        if let data = try archive.read("word/styles.xml") {
            for style in try XMLTreeParser.parse(data).children where style.name == "style" {
                if let id = style.attribute("styleId") {
                    let name = style.child("name")?.attribute("val") ?? id
                    if let level = style.child("pPr")?.child("outlineLvl")?.attribute("val").flatMap(Int.init) { headingStyles[id] = min(6, level + 1) }
                    else if name.lowercased().hasPrefix("heading"), let level = Int(name.filter(\.isNumber)) { headingStyles[id] = min(6, max(1, level)) }
                }
            }
        }
        var numbering: [String: [Int: String]] = [:]
        if let data = try archive.read("word/numbering.xml") {
            let root = try XMLTreeParser.parse(data)
            var abstracts: [String: [Int: String]] = [:]
            for node in root.children where node.name == "abstractNum" {
                var levels: [Int: String] = [:]
                for level in node.children where level.name == "lvl" { levels[Int(level.attribute("ilvl") ?? "0") ?? 0] = level.child("numFmt")?.attribute("val") ?? "bullet" }
                abstracts[node.attribute("abstractNumId") ?? ""] = levels
            }
            for node in root.children where node.name == "num" { numbering[node.attribute("numId") ?? ""] = abstracts[node.child("abstractNumId")?.attribute("val") ?? ""] }
        }
        var blocks: [ContentBlock] = []
        var warnings: Set<String> = []
        var counts: [String: Int] = [:]
        func runs(in node: XMLNode, link: URL? = nil) -> [TextRun] {
            if node.name == "del" { return [] }
            if node.name == "r" {
                let properties = node.child("rPr")
                func enabled(_ property: String) -> Bool { guard let n = properties?.child(property) else { return false }; return !["0", "false", "off"].contains(n.attribute("val") ?? "true") }
                let text = node.children.map { child -> String in
                    switch child.name { case "t": child.allText; case "tab": "\t"; case "br", "cr": "\n"; default: "" }
                }.joined()
                return text.isEmpty ? [] : [TextRun(text: text, bold: enabled("b"), italic: enabled("i"), link: link)]
            }
            var target = link
            if node.name == "hyperlink", let id = node.attribute("id"), let relation = relations[id], relation.external,
               let url = URL(string: relation.target), ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") { target = url }
            return node.children.flatMap { runs(in: $0, link: target) }
        }
        func paragraph(_ node: XMLNode) {
            let properties = node.child("pPr")
            var kind: ContentBlock.Kind = .paragraph
            if let style = properties?.child("pStyle")?.attribute("val"), let level = headingStyles[style] ?? (style.lowercased().hasPrefix("heading") ? Int(style.filter(\.isNumber)) : nil) { kind = .heading(min(6, max(1, level))) }
            else if let level = properties?.child("outlineLvl")?.attribute("val").flatMap(Int.init), level < 6 { kind = .heading(level + 1) }
            else if let num = properties?.child("numPr"), let id = num.child("numId")?.attribute("val"), id != "0" {
                let level = Int(num.child("ilvl")?.attribute("val") ?? "0") ?? 0
                let format = numbering[id]?[level] ?? "bullet"
                let key = "\(id):\(level)"
                counts[key, default: 0] += 1
                if format != "bullet" && format != "decimal" { warnings.insert("Some list numbering styles are simplified to decimal numbers.") }
                kind = .list(format == "bullet" ? "•" : "\(counts[key]!).", min(8, level))
            }
            let content = runs(in: node)
            if !content.isEmpty { blocks.append(ContentBlock(kind: kind, runs: content)) }
            for image in node.descendants("blip") {
                guard let id = image.attribute("embed"), let relation = relations[id], !relation.external else { warnings.insert("A linked image was not loaded. External content is never fetched."); continue }
                let target = relation.target.hasPrefix("/") ? String(relation.target.dropFirst()) : "word/" + relation.target
                guard !target.split(separator: "/").contains(".."), let bytes = try? archive.read(target) else { warnings.insert("An embedded image could not be read."); continue }
                blocks.append(ContentBlock(kind: .image(bytes)))
            }
        }
        for child in body.children {
            try Task.checkCancellation()
            switch child.name {
            case "p": paragraph(child)
            case "tbl":
                let rows = child.children.filter { $0.name == "tr" }.map { row in
                    row.children.filter { $0.name == "tc" }.map { cell in cell.children.filter { $0.name == "p" }.map { runs(in: $0).map(\.text).joined() }.joined(separator: "\n") }
                }
                blocks.append(ContentBlock(kind: .table(rows)))
                if !child.descendants("blip").isEmpty { warnings.insert("Images inside tables are not displayed.") }
                if !child.descendants("gridSpan").isEmpty || !child.descendants("vMerge").isEmpty { warnings.insert("Merged table cells are displayed as a simple grid.") }
                warnings.insert("Table text is preserved; complex cell formatting and links are simplified.")
            case "sectPr": break
            case "sdt":
                for p in child.descendants("p") { paragraph(p) }
                warnings.insert("Content controls are presented as plain document content.")
            default: warnings.insert("Some Word layout elements aren’t supported in reading view.")
            }
        }
        let unsupported = ["ins", "del", "footnoteReference", "endnoteReference", "commentReference", "fldChar", "pict", "object", "txbxContent", "oMath", "chart", "altChunk"]
        if unsupported.contains(where: { !tree.descendants($0).isEmpty }) {
            warnings.insert("This document contains revisions, notes, fields, equations, or drawing objects. These may be simplified or omitted; use Word for full fidelity.")
        }
        if archive.names.contains(where: { $0.hasPrefix("word/header") || $0.hasPrefix("word/footer") }) { warnings.insert("Headers and footers are omitted from the continuous reading view.") }
        warnings.insert("Word reading view preserves common content, not exact page layout, fonts, or pagination.")
        return RichDocument(blocks: blocks, warnings: warnings.sorted())
    }
}
