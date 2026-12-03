import CiteKit
import DocxKit
import Foundation

/// The report as a Word document: `AuthorityReport.documentXML` as the body of a plain A4 document (Times, a
/// centred Title), made with DocxKit's zip.
enum WordReport {
    static func data(_ results: [AuthorityResult], skeleton: String) -> Data {
        let head = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\r\n"
        let w = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
        let r = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
        let wml = "application/vnd.openxmlformats-officedocument.wordprocessingml."
        let styles = """
            \(head)<w:styles xmlns:w="\(w)"><w:docDefaults><w:rPrDefault><w:rPr>\
            <w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman" w:cs="Times New Roman"/><w:sz w:val="24"/>\
            <w:lang w:val="en-GB"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:after="160"/>\
            </w:pPr></w:pPrDefault></w:docDefaults>\
            <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style>\
            <w:style w:type="paragraph" w:styleId="Title"><w:name w:val="Title"/><w:basedOn w:val="Normal"/>\
            <w:qFormat/><w:pPr><w:jc w:val="center"/></w:pPr><w:rPr><w:b/><w:sz w:val="28"/></w:rPr></w:style></w:styles>
            """
        let types = "\(head)<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">"
            + "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>"
            + "<Default Extension=\"xml\" ContentType=\"application/xml\"/>"
            + "<Override PartName=\"/word/document.xml\" ContentType=\"\(wml)document.main+xml\"/>"
            + "<Override PartName=\"/word/styles.xml\" ContentType=\"\(wml)styles+xml\"/></Types>"
        let relationships = "\(head)<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
            + "<Relationship Id=\"rId1\" Type=\"\(r)/styles\" Target=\"styles.xml\"/></Relationships>"
        let package = "\(head)<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
            + "<Relationship Id=\"rId1\" Type=\"\(r)/officeDocument\" Target=\"word/document.xml\"/></Relationships>"
        let document = AuthorityReport.documentXML(results, skeleton: skeleton)
        return ZipFile.make([("[Content_Types].xml", Data(types.utf8)), ("_rels/.rels", Data(package.utf8)),
                             ("word/document.xml", Data(document.utf8)),
                             ("word/_rels/document.xml.rels", Data(relationships.utf8)),
                             ("word/styles.xml", Data(styles.utf8))])
    }
}

extension DocxDocument {
    /// The body's paragraphs in order (tables' included): index n is ordinal n, as the layout's paragraphs are.
    var bodyParagraphs: [Paragraph] {
        var out: [Paragraph] = []
        func walk(_ blocks: [Block]) {
            for block in blocks {
                switch block {
                case .paragraph(let paragraph): out.append(paragraph)
                case .table(let table): for row in table.rows { for cell in row.cells { walk(cell.blocks) } }
                }
            }
        }
        walk(body)
        return out
    }
}
