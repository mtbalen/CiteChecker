import AppKit
import CiteKit
import DocxKit
import PDFKit

/// A skeleton read for the authorities checker: its paragraphs as `CitationReader` takes them, each
/// placed as the report names it. Word with changes accepted (what will be filed), numbered as Word numbers it, the
/// footnotes and endnotes too; a PDF from its own copy, page by page, cut where a numbered paragraph starts.
enum AuthoritiesReading {
    enum Failure: LocalizedError {
        case noText
        case unreadable(String)

        var errorDescription: String? {
            switch self {
            case .noText: "This PDF has no text to read. Recognise its text first (PDF › Recognise Text), then check it again."
            case .unreadable(let why): "The document couldn't be read: \(why)"
            }
        }
    }

    static func handles(_ url: URL) -> Bool {
        ["docx", "docm", "pdf"].contains(url.pathExtension.lowercased())
    }

    /// Off the main thread: a Word file's layout and a PDF's pages take a while.
    nonisolated static func read(_ url: URL) throws -> [SourceParagraph] {
        url.pathExtension.lowercased() == "pdf" ? try pdf(url) : try word(url)
    }

    // MARK: Word

    nonisolated static func word(_ url: URL) throws -> [SourceParagraph] {
        let document: DocxDocument
        do { document = try DocxReader.read(url) } catch { throw Failure.unreadable(error.localizedDescription) }
        let layout = DocxLayout(document, markup: .accepted)
        let text = layout.text
        let bodies = document.bodyParagraphs
        var out: [SourceParagraph] = []
        var lastLabel: String?
        for (index, laid) in layout.paragraphs.enumerated() where laid.range.length > 0 {
            guard NSMaxRange(laid.range) <= text.length else { continue }
            let label = text.attributedSubstring(from: NSRange(location: laid.range.location, length: laid.labelLength))
                .string.trimmingCharacters(in: .whitespaces)
            let bodyRange = NSRange(location: laid.range.location + laid.labelLength,
                                    length: laid.range.length - laid.labelLength)
            let (words, italics) = plain(text.attributedSubstring(from: bodyRange))
            guard words.contains(where: \.isLetter) else { continue }
            // A bullet is no number.
            var top = label.trimmingCharacters(in: CharacterSet(charactersIn: ". \t"))
            if !top.contains(where: { $0.isLetter || $0.isNumber }) { top = "" }
            let place: String
            if !top.isEmpty, label.first?.isNumber == true || label.first?.isUppercase == true {
                place = "para " + top
                lastLabel = top
            } else if !top.isEmpty, let lastLabel {
                place = "para \(lastLabel)\(top)"
            } else if let lastLabel {
                place = "para \(lastLabel)"
            } else {
                place = "¶ \(index + 1)"
            }
            var isQuote = false
            if index < bodies.count {
                let paragraph = bodies[index]
                let style = paragraph.style ?? document.styles.defaultParagraph
                let name = style.flatMap { document.styles.byID[$0]?.name ?? $0 } ?? ""
                let left = paragraph.properties.left ?? document.styles.paragraph(style).left ?? 0
                isQuote = name.lowercased().contains("quot") || (label.isEmpty && left >= 1000)
            }
            out.append(SourceParagraph(place: place, text: words, italics: italics, isQuote: isQuote))
        }
        // The notes, in their numbers' order: where most citations are.
        for (key, number) in layout.noteNumbers.sorted(by: {
            $0.key.prefix(1) == $1.key.prefix(1) ? $0.value.localizedStandardCompare($1.value) == .orderedAscending
                : $0.key < $1.key
        }) {
            guard let note = layout.notes[key] else { continue }
            let (words, italics) = plain(note)
            guard words.contains(where: \.isLetter) else { continue }
            out.append(SourceParagraph(place: (key.hasPrefix("f") ? "fn " : "en ") + number, text: words, italics: italics))
        }
        return out
    }

    /// Text without raised characters (a note's number would run into a citation: "Civ 1" and a "2" make "Civ 12"),
    /// and the ranges set in italics.
    nonisolated static func plain(_ text: NSAttributedString) -> (String, [NSRange]) {
        var out = ""
        var italics: [NSRange] = []
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
            var piece = (text.string as NSString).substring(with: range)
            if (attributes[.baselineOffset] as? CGFloat ?? 0) > 0 || (attributes[.superscript] as? Int ?? 0) > 0 {
                piece = " "
            }
            piece = piece.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\u{2028}", with: " ")
            let start = (out as NSString).length
            out += piece
            if let font = attributes[.font] as? NSFont, font.fontDescriptor.symbolicTraits.contains(.italic) {
                let r = NSRange(location: start, length: (piece as NSString).length)
                if let last = italics.last, NSMaxRange(last) == r.location {
                    italics[italics.count - 1] = NSUnionRange(last, r)
                } else {
                    italics.append(r)
                }
            }
        }
        return (out, italics)
    }

    // MARK: PDF

    /// A line starting a numbered paragraph: "12. ", "12 " followed by a capital.
    nonisolated static let numbered = try! NSRegularExpression(pattern: "^(\\d{1,3})\\.?\\s+(?=[A-Z“\"‘(])")

    nonisolated static func pdf(_ url: URL) throws -> [SourceParagraph] {
        // Its own copy, never the document on screen (PDFKit works on pages off the main thread).
        guard let document = PDFDocument(url: url) else { throw Failure.unreadable("not a PDF that can be opened") }
        var pages: [(Int, [String])] = []
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            let box = page.bounds(for: .mediaBox)
            // Each line with where it is, so a table's columns are read across, row by row, not one column after
            // another (as the page's text gives them).
            var placed: [PlacedLine] = []
            for line in page.selection(for: box)?.selectionsByLine() ?? [] {
                let bounds = line.bounds(for: page)
                let text = (line.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty, bounds.minY.isFinite, bounds.height.isFinite, bounds.height > 0 else { continue }
                placed.append(PlacedLine(y: bounds.midY, height: bounds.height, x: bounds.minX, text: text))
            }
            pages.append((index, rows(placed)))
        }
        guard pages.contains(where: { !$0.1.isEmpty }) else { throw Failure.noText }
        return paragraphs(pages)
    }

    struct PlacedLine {
        var y: CGFloat
        var height: CGFloat
        var x: CGFloat
        var text: String
    }

    /// A page's lines in reading order, each table row made one line: its cells left to right, each cell's lines
    /// together. A row starts where lines begin side by side after a gap in the left column (a cell's start); a
    /// number in the margin beside its paragraph ("4." then the text) is such a row too, and comes out as one line.
    nonisolated static func rows(_ lines: [PlacedLine]) -> [String] {
        let sorted = lines.sorted { abs($0.y - $1.y) > 0.4 * min($0.height, $1.height) ? $0.y > $1.y : $0.x < $1.x }
        // Lines side by side on the page.
        var visual: [[PlacedLine]] = []
        for line in sorted {
            if let last = visual.last?.first, abs(last.y - line.y) < 0.4 * min(last.height, line.height) {
                visual[visual.count - 1].append(line)
            } else {
                visual.append([line])
            }
        }
        var out: [String] = []
        var table: [(x: CGFloat, lines: [String], lastY: CGFloat, height: CGFloat)]?
        func flush() {
            guard let cells = table else { return }
            out.append(cells.sorted { $0.x < $1.x }.map { joined($0.lines) }.joined(separator: " "))
            table = nil
        }
        func column(_ line: PlacedLine) -> Int? { table?.firstIndex { abs($0.x - line.x) < 6 } }
        func continues(_ line: PlacedLine) -> Bool {
            guard let at = column(line), let cell = table?[at] else { return false }
            return cell.lastY - line.y <= 1.8 * max(cell.height, line.height)
        }
        for row in visual {
            let parts = row.sorted { $0.x < $1.x }
            if parts.count >= 2 {
                if table != nil, parts.allSatisfy(continues) {
                    for line in parts {
                        let at = column(line)!
                        table![at].lines.append(line.text)
                        table![at].lastY = line.y
                    }
                } else {
                    flush()
                    table = parts.map { ($0.x, [$0.text], $0.y, $0.height) }
                }
            } else if let line = parts.first {
                if table != nil, continues(line) {
                    let at = column(line)!
                    table![at].lines.append(line.text)
                    table![at].lastY = line.y
                } else {
                    flush()
                    out.append(line.text)
                }
            }
        }
        flush()
        return out
    }

    /// Lines joined with spaces, a word broken over a line ("con-" "tract") put back together.
    nonisolated static func joined(_ lines: [String]) -> String {
        var text = ""
        for line in lines {
            if text.hasSuffix("-"), line.first?.isLowercase == true {
                text.removeLast()
                text += line
            } else {
                text += (text.isEmpty ? "" : " ") + line
            }
        }
        return text
    }

    /// Pages' lines made paragraphs: a new one where a line starts with a paragraph's number, the lines of each
    /// joined (a word broken over a line put back together).
    nonisolated static func paragraphs(_ pages: [(page: Int, lines: [String])]) -> [SourceParagraph] {
        var out: [SourceParagraph] = []
        var lastNumber = 0
        for (page, lines) in pages {
            var current: (number: Int?, text: String)?
            func flush() {
                guard let current, current.text.contains(where: \.isLetter) else { return }
                let place = current.number.map { "p. \(page + 1), para \($0)" } ?? "p. \(page + 1)"
                out.append(SourceParagraph(place: place, text: current.text, page: page))
            }
            for line in lines {
                let ns = line as NSString
                if let match = numbered.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
                   let n = Int(ns.substring(with: match.range(at: 1))), n > lastNumber, n <= lastNumber + 12 {
                    flush()
                    lastNumber = n
                    current = (n, ns.substring(from: NSMaxRange(match.range)))
                    continue
                }
                if current == nil { current = (nil, "") }
                if current!.text.hasSuffix("-"), line.first?.isLowercase == true {
                    current!.text.removeLast()
                    current!.text += line
                } else {
                    current!.text += (current!.text.isEmpty ? "" : " ") + line
                }
            }
            flush()
        }
        return out
    }
}
