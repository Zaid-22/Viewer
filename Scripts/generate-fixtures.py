#!/usr/bin/env python3
"""Create deterministic, dependency-free document fixtures for tests and manual QA."""
from pathlib import Path
import zipfile
import base64
import struct
import zlib
root = Path(__file__).resolve().parents[1] / 'Fixtures'
root.mkdir(exist_ok=True)
markdown = '''# Welcome to Folio

A quiet place for **important ideas**, *careful reading*, and `small details`.
Visit [Apple](https://www.apple.com) for an example hyperlink.

## Reading comfortably

> Good typography gets out of the way of the words.

- Open a document
  - Keep your place in another tab
  - Find a phrase with Command-F
- Pin a frequently used document

1. Read the introduction
2. Explore the details

### A small code example

```swift
struct Document {
    let title: String
    let pages: Int
}
// Code is literal: **not bold** and # not a heading
```

## Formats at a glance

| Format | Reader | Notes |
| --- | --- | --- |
| PDF | PDFKit | Original pages |
| Markdown | Native rich text | Headings and code |
| Word | OOXML | Reflowed reading view |

### Search and navigation

Search for **reading** to try moving between matches. Café and cafe also match.

---

## Final notes

Documents remain on your Mac. Enjoy your reading.
'''
(root / 'Welcome.md').write_text(markdown)
(root / 'Long-Technical.markdown').write_text(markdown + '\n'.join(f'## Section {i}\n\nThis is searchable paragraph {i}. ' + 'Long technical content for scrolling and searching. '*8 + '\n\n```javascript\nconst page = '+str(i)+';\n```\n' for i in range(1, 1001)))
# Small PNG produced directly, no imaging dependency.
w,h=480,120
raw=b''.join(b'\0'+ bytes([45,89,115])*w for _ in range(h))
def chunk(tag,data):
    return struct.pack('>I',len(data))+tag+data+struct.pack('>I',zlib.crc32(tag+data)&0xffffffff)
png=b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>2I5B',w,h,8,2,0,0,0))+chunk(b'IDAT',zlib.compress(raw))+chunk(b'IEND',b'')
body='''<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"><w:body>
<w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>Welcome to Word reading</w:t></w:r></w:p>
<w:p><w:r><w:t xml:space="preserve">Folio preserves </w:t></w:r><w:r><w:rPr><w:b/></w:rPr><w:t>bold text</w:t></w:r><w:r><w:t xml:space="preserve"> and </w:t></w:r><w:r><w:rPr><w:i/></w:rPr><w:t>italic text</w:t></w:r><w:r><w:t>.</w:t></w:r></w:p>
<w:p><w:pPr><w:pStyle w:val="Heading2"/></w:pPr><w:r><w:t>A practical reading view</w:t></w:r></w:p>
<w:p><w:pPr><w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/></w:numPr></w:pPr><w:r><w:t>First ordered item</w:t></w:r></w:p>
<w:p><w:pPr><w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/></w:numPr></w:pPr><w:r><w:t>Second ordered item</w:t></w:r></w:p>
<w:p><w:pPr><w:numPr><w:ilvl w:val="0"/><w:numId w:val="2"/></w:numPr></w:pPr><w:r><w:t>A bullet item</w:t></w:r></w:p>
<w:p><w:hyperlink r:id="link1"><w:r><w:t>Visit Apple</w:t></w:r></w:hyperlink></w:p>
<w:tbl><w:tr><w:tc><w:p><w:r><w:t>Feature</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>Support</w:t></w:r></w:p></w:tc></w:tr><w:tr><w:tc><w:p><w:r><w:t>Tables</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>Readable grid</w:t></w:r></w:p></w:tc></w:tr></w:tbl>
<w:p><w:r><w:drawing><wp:inline><wp:extent cx="4572000" cy="1143000"/><wp:docPr id="1" name="Blue banner"/><a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:pic><pic:nvPicPr><pic:cNvPr id="1" name="banner.png"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:embed="image1"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="4572000" cy="1143000"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>
<w:p><w:r><w:t>Embedded images stay local. Search for reading to try the find bar.</w:t></w:r></w:p>
<w:sectPr><w:pgSz w:w="12240" w:h="15840"/><w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440"/></w:sectPr>
</w:body></w:document>'''
styles='''<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:pPr><w:outlineLvl w:val="0"/></w:pPr></w:style><w:style w:type="paragraph" w:styleId="Heading2"><w:name w:val="heading 2"/><w:pPr><w:outlineLvl w:val="1"/></w:pPr></w:style></w:styles>'''
numbering='''<w:numbering xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:abstractNum w:abstractNumId="0"><w:lvl w:ilvl="0"><w:start w:val="1"/><w:numFmt w:val="decimal"/><w:lvlText w:val="%1."/></w:lvl></w:abstractNum><w:abstractNum w:abstractNumId="1"><w:lvl w:ilvl="0"><w:numFmt w:val="bullet"/></w:lvl></w:abstractNum><w:num w:numId="1"><w:abstractNumId w:val="0"/></w:num><w:num w:numId="2"><w:abstractNumId w:val="1"/></w:num></w:numbering>'''
rels='''<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="link1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink" Target="https://www.apple.com" TargetMode="External"/><Relationship Id="image1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/banner.png"/><Relationship Id="styles" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/><Relationship Id="numbering" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/numbering" Target="numbering.xml"/></Relationships>'''
content_types='''<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Default Extension="png" ContentType="image/png"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/><Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/><Override PartName="/word/numbering.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml"/></Types>'''
parts={'[Content_Types].xml':content_types,'_rels/.rels':'<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>','word/document.xml':body,'word/styles.xml':styles,'word/numbering.xml':numbering,'word/_rels/document.xml.rels':rels,'word/media/banner.png':png}
def archive(name, entries, method=zipfile.ZIP_DEFLATED):
    with zipfile.ZipFile(root / name,'w',compression=method) as z:
        for path,content in entries.items():
            entry=zipfile.ZipInfo(path, date_time=(2026,1,1,0,0,0)); entry.compress_type=method
            z.writestr(entry,content)
archive('Formatted.docx',parts)
archive('Stored.docx',parts,zipfile.ZIP_STORED)
archive('Missing-Body.docx',{'empty.txt':'no body'})
archive('Malformed-XML.docx',{'word/document.xml':'<broken>'})
archive('Unsafe-Path.docx',{'../escape':'bad'})
archive('Entities.docx',{'word/document.xml':'<!DOCTYPE x [<!ENTITY x "bad">]><w:document xmlns:w="x"><w:body>&x;</w:body></w:document>'})
(root / 'Corrupt.docx').write_bytes(b'not a zip')
(root / 'Unsupported.txt').write_text('unsupported')
(root / 'Invalid-UTF8.md').write_bytes(b'\xff\xff\xff')
print('Created document fixtures in',root)
# An independent PDF fixture with explicit outline objects (does not rely on PDFKit's writer).
objects=[
 b'<< /Type /Catalog /Pages 2 0 R /Outlines 6 0 R >>',
 b'<< /Type /Pages /Kids [3 0 R 4 0 R 5 0 R] /Count 3 >>',
 *[f'<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 10 0 R >> >> /Contents {11+i} 0 R >>'.encode() for i in range(3)],
 b'<< /Type /Outlines /First 7 0 R /Last 9 0 R /Count 3 >>',
 b'<< /Title (Chapter 1) /Parent 6 0 R /Next 8 0 R /Dest [3 0 R /Fit] >>',
 b'<< /Title (Chapter 2) /Parent 6 0 R /Prev 7 0 R /Next 9 0 R /Dest [4 0 R /Fit] >>',
 b'<< /Title (Chapter 3) /Parent 6 0 R /Prev 8 0 R /Dest [5 0 R /Fit] >>',
 b'<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
]
for index in range(3):
 content=f'BT /F1 24 Tf 50 700 Td (Chapter {index+1} - Searchable reading sample) Tj ET'.encode()
 objects.append(b'<< /Length '+str(len(content)).encode()+b' >>\nstream\n'+content+b'\nendstream')
pdf=bytearray(b'%PDF-1.4\n'); offsets=[0]
for index,obj in enumerate(objects,1):
 offsets.append(len(pdf)); pdf+=f'{index} 0 obj\n'.encode()+obj+b'\nendobj\n'
xref=len(pdf)
pdf+=f'xref\n0 {len(objects)+1}\n0000000000 65535 f \n'.encode()
for offset in offsets[1:]:pdf+=f'{offset:010} 00000 n \n'.encode()
pdf+=f'trailer\n<< /Size {len(objects)+1} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n'.encode()
(root/'Outlined.pdf').write_bytes(pdf)
