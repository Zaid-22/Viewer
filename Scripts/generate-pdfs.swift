import AppKit
import CoreText
import PDFKit
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
func makePDF(_ name: String, pages: Int, scanned: Bool = false) {
    let url = output.appendingPathComponent(name)
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let context = CGContext(url as CFURL, mediaBox: &box, nil)!
    for index in 1...pages {
        context.beginPDFPage(nil)
        context.setFillColor(NSColor.white.cgColor); context.fill(box)
        if scanned {
            let image = NSImage(size: NSSize(width: 612, height: 792), flipped: false) { rect in
                NSColor.white.setFill(); rect.fill()
                NSAttributedString(string: "Scanned page — no text layer", attributes: [.font:NSFont.systemFont(ofSize:24), .foregroundColor:NSColor.black]).draw(at: NSPoint(x:50,y:680))
                return true
            }
            let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil)!
            context.draw(cg, in: box)
        } else {
            let text = "Folio • Reading sample\n\nPage \(index) of \(pages)\n\nA native place for your documents.\n\nSearchable text makes finding ideas simple.\n\n" + String(repeating: "Reading should feel calm, clear, and effortless.\n\n", count: 10)
            let attributed = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize:18), .foregroundColor:NSColor.black])
            let framesetter = CTFramesetterCreateWithAttributedString(attributed)
            CTFrameDraw(CTFramesetterCreateFrame(framesetter, CFRange(location:0,length:0), CGPath(rect:CGRect(x:50,y:50,width:512,height:690), transform:nil), nil), context)
        }
        context.endPDFPage()
    }
    context.closePDF()
}
makePDF("Searchable.pdf", pages: 3)
makePDF("Large.pdf", pages: 500)
makePDF("Scanned.pdf", pages: 1, scanned: true)
let pdf = PDFDocument(url: output.appendingPathComponent("Searchable.pdf"))!
pdf.write(to: output.appendingPathComponent("Locked.pdf"), withOptions: [.userPasswordOption:"folio", .ownerPasswordOption:"owner"])
print("Created PDF fixtures")
