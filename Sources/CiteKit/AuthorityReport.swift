import Foundation

/// The check written out: Markdown for Copy Report, and the body of a Word document for Save as
/// Word. Both end with the Open Justice Licence's attribution.
public enum AuthorityReport {
    public static let attribution = "Contains information licensed under the Open Justice Licence v2.0."

    /// Each row's lines: the citing, then a line per finding that isn't plain.
    static func lines(_ result: AuthorityResult) -> (head: String, findings: [String]) {
        let citing = result.citing
        var head = "\(citing.place): " + (citing.name.isEmpty ? "" : citing.name + " ")
        head += citing.citation?.text ?? citing.report ?? citing.written
        if citing.shortForm { head = "\(citing.place): \(citing.written) (\(citing.citation?.text ?? citing.report ?? ""))" }
        else if !citing.pinpoints.isEmpty { head += " at " + citing.pinpointText }
        var findings: [String] = []
        func add(_ label: String, _ finding: Finding) {
            guard finding.mark != .ok, !finding.note.isEmpty else { return }
            findings.append("\(finding.mark.symbol) \(label): \(finding.note)")
        }
        add("Exists", result.exists)
        add("Name", result.name)
        if result.paragraphs.note != "No pinpoint" { add("Paragraphs", result.paragraphs) }
        for quote in result.quotes {
            findings.append("\(quote.mark.symbol) “\(short(quote.quote))”: \(quote.note)")
        }
        return ("\(result.worst.symbol) " + head, findings)
    }

    static func short(_ text: String, _ words: Int = 14) -> String {
        let all = text.split(whereSeparator: \.isWhitespace)
        return all.count <= words ? all.joined(separator: " ") : all.prefix(words).joined(separator: " ") + " …"
    }

    public static func markdown(_ results: [AuthorityResult], skeleton: String, date: Date = Date()) -> String {
        var out = "# Authorities check: \(skeleton)\n\n"
        out += "Checked against The National Archives' Find Case Law, \(day(date)). " + AuthorityCheck.summary(results) + ".\n\n"
        for result in results {
            let (head, findings) = lines(result)
            out += "- " + head + "\n"
            for finding in findings { out += "  - " + finding + "\n" }
        }
        out += "\n" + attribution + "\n"
        return out
    }

    static func day(_ date: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_GB")
        format.dateFormat = "d MMMM yyyy"
        return format.string(from: date)
    }

    /// `word/document.xml` for the report: a title, the summary, a table (Where | Authority | Exists | Name |
    /// Paragraphs | Quotations), the notes under it, and the attribution. The app puts it in a blank document.
    public static func documentXML(_ results: [AuthorityResult], skeleton: String, date: Date = Date()) -> String {
        let w = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
        }
        func p(_ text: String, style: String? = nil, bold: Bool = false, size: Int? = nil) -> String {
            let pPr = style.map { "<w:pPr><w:pStyle w:val=\"\($0)\"/></w:pPr>" } ?? ""
            var rPr = bold ? "<w:b/>" : ""
            if let size { rPr += "<w:sz w:val=\"\(size)\"/>" }
            return "<w:p>\(pPr)<w:r>" + (rPr.isEmpty ? "" : "<w:rPr>\(rPr)</w:rPr>")
                + "<w:t xml:space=\"preserve\">\(esc(text))</w:t></w:r></w:p>"
        }
        func cell(_ text: String, width: Int, bold: Bool = false) -> String {
            let paragraphs = text.split(separator: "\n", omittingEmptySubsequences: false)
                .map { "<w:p><w:pPr><w:spacing w:after=\"0\" w:line=\"240\" w:lineRule=\"auto\"/><w:jc w:val=\"left\"/></w:pPr><w:r><w:rPr>"
                    + (bold ? "<w:b/>" : "") + "<w:sz w:val=\"18\"/></w:rPr><w:t xml:space=\"preserve\">\(esc(String($0)))</w:t></w:r></w:p>" }
                .joined()
            return "<w:tc><w:tcPr><w:tcW w:w=\"\(width)\" w:type=\"dxa\"/></w:tcPr>\(paragraphs)</w:tc>"
        }
        let widths = [1000, 2900, 1300, 1500, 1300, 1600]
        func row(_ cells: [String], bold: Bool = false) -> String {
            "<w:tr>" + zip(cells, widths).map { cell($0, width: $1, bold: bold) }.joined() + "</w:tr>"
        }
        func mark(_ finding: Finding) -> String {
            finding.mark == .none ? (finding.note == "No pinpoint" ? "–" : finding.note.isEmpty ? "–" : finding.note)
                : finding.mark == .ok ? "✓" : "\(finding.mark.symbol) \(finding.note)"
        }
        var body = p("Authorities check: \(skeleton)", style: "Title")
        body += p("Checked against The National Archives' Find Case Law, \(day(date)). " + AuthorityCheck.summary(results) + ".")
        var table = "<w:tbl><w:tblPr><w:tblW w:w=\"9600\" w:type=\"dxa\"/><w:tblBorders>"
            + ["top", "left", "bottom", "right", "insideH", "insideV"].map { "<w:\($0) w:val=\"single\" w:sz=\"4\" w:space=\"0\" w:color=\"999999\"/>" }.joined()
            + "</w:tblBorders><w:tblLayout w:type=\"fixed\"/></w:tblPr><w:tblGrid>"
            + widths.map { "<w:gridCol w:w=\"\($0)\"/>" }.joined() + "</w:tblGrid>"
        table += row(["Where", "Authority", "Exists", "Name", "Paragraphs", "Quotations"], bold: true)
        for result in results {
            let citing = result.citing
            var authority = citing.shortForm ? citing.written + "\n(" + (citing.citation?.text ?? citing.report ?? "") + ")"
                : (citing.name.isEmpty ? "" : citing.name + "\n") + (citing.citation?.text ?? citing.report ?? "")
            if !citing.shortForm, !citing.pinpoints.isEmpty { authority += " at " + citing.pinpointText }
            let quotes = result.quotes.isEmpty ? "–" : result.quotes.map {
                ($0.mark == .ok ? "✓ " : "\($0.mark.symbol) ") + "“\(short($0.quote, 8))” " + $0.note
            }.joined(separator: "\n")
            table += row([citing.place, authority, mark(result.exists), result.judgment == nil ? "–" : mark(result.name),
                          mark(result.paragraphs), quotes])
        }
        table += "</w:tbl>"
        body += table + p("") + p(attribution)
        return "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\r\n<w:document xmlns:w=\"\(w)\"><w:body>"
            + body + "<w:sectPr><w:pgSz w:w=\"11906\" w:h=\"16838\"/><w:pgMar w:top=\"1134\" w:right=\"1134\" "
            + "w:bottom=\"1134\" w:left=\"1134\" w:header=\"709\" w:footer=\"709\" w:gutter=\"0\"/></w:sectPr></w:body></w:document>"
    }
}
