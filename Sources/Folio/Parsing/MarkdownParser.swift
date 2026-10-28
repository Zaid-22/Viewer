import Foundation

/// Block structure is parsed locally; inline Markdown is handled by Apple's AttributedString parser.
enum MarkdownParser {
    static func parse(_ source: String) -> RichDocument {
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var blocks: [ContentBlock] = []
        var warnings: Set<String> = []
        var index = 0
        func textBlock(_ kind: ContentBlock.Kind, _ text: String) -> ContentBlock {
            ContentBlock(kind: kind, runs: [TextRun(text: text)], markdown: text)
        }
        func cells(_ line: String) -> [String] {
            var value = line.trimmingCharacters(in: .whitespaces)
            if value.hasPrefix("|") { value.removeFirst() }
            if value.hasSuffix("|") { value.removeLast() }
            return value.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        }
        func listParts(_ line: String) -> (String, Int, String)? {
            let pattern = #"^(\s*)([-+*]|\d+[.)])\s+(.*)$"#
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) else { return nil }
            let ns = line as NSString
            let marker = ns.substring(with: match.range(at: 2))
            return (marker.count == 1 ? "•" : marker, ns.substring(with: match.range(at: 1)).count / 2,
                    ns.substring(with: match.range(at: 3)))
        }
        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { index += 1; continue }
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let char = trimmed.first!
                let fence = String(trimmed.prefix(while: { $0 == char }))
                index += 1
                var code: [String] = []
                while index < lines.count && !lines[index].trimmingCharacters(in: .whitespaces).hasPrefix(fence) {
                    code.append(lines[index]); index += 1
                }
                blocks.append(ContentBlock(kind: .code, runs: [TextRun(text: code.joined(separator: "\n"))]))
                if index < lines.count { index += 1 }
                continue
            }
            let hashes = trimmed.prefix(while: { $0 == "#" }).count
            if (1...6).contains(hashes), trimmed.dropFirst(hashes).first == " " {
                blocks.append(textBlock(.heading(hashes), String(trimmed.dropFirst(hashes + 1))))
                index += 1; continue
            }
            if index + 1 < lines.count {
                let next = lines[index + 1].trimmingCharacters(in: .whitespaces)
                if next.count >= 3 && (next.allSatisfy { $0 == "=" } || next.allSatisfy { $0 == "-" }) {
                    blocks.append(textBlock(.heading(next.first == "=" ? 1 : 2), trimmed)); index += 2; continue
                }
                let separators = cells(next)
                if trimmed.contains("|"), !separators.isEmpty,
                   separators.allSatisfy({ cell in cell.filter { $0 == "-" }.count >= 3 && cell.allSatisfy { "-: ".contains($0) } }) {
                    var rows = [cells(trimmed)]; index += 2
                    while index < lines.count && lines[index].contains("|") && !lines[index].isEmpty {
                        rows.append(cells(lines[index])); index += 1
                    }
                    blocks.append(ContentBlock(kind: .table(rows))); continue
                }
            }
            if ["---", "***", "___"].contains(trimmed) { blocks.append(ContentBlock(kind: .divider)); index += 1; continue }
            if let (marker, depth, text) = listParts(line) {
                blocks.append(textBlock(.list(marker, depth), text)); index += 1; continue
            }
            if trimmed.hasPrefix(">") {
                blocks.append(textBlock(.quote, String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces))); index += 1; continue
            }
            var paragraph = [trimmed]; index += 1
            while index < lines.count {
                let next = lines[index].trimmingCharacters(in: .whitespaces)
                if next.isEmpty || next.hasPrefix("#") || next.hasPrefix(">") || next.hasPrefix("```") || next.hasPrefix("~~~") || listParts(lines[index]) != nil || next.contains("|") || ["---", "***", "___"].contains(next) { break }
                paragraph.append(next); index += 1
            }
            let text = paragraph.joined(separator: "\n")
            if text.contains("![") { warnings.insert("Markdown images are shown as their descriptive text. Remote content is never fetched.") }
            if text.contains("<") && text.contains(">") { warnings.insert("Embedded HTML is displayed as text; scripts and remote content are never executed.") }
            blocks.append(textBlock(.paragraph, text))
        }
        return RichDocument(blocks: blocks, source: source, warnings: warnings.sorted())
    }
}
