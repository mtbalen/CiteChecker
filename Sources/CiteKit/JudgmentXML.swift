import Foundation

/// A judgment from Find Case Law: its name, citation and numbered paragraphs.
public struct Judgment: Sendable, Equatable {
    public struct Paragraph: Sendable, Equatable {
        public var number: Int
        /// Its words, with the sub-paragraphs and quotations that follow it before the next number.
        public var text: String
    }

    public var name: String
    public var citation: String
    public var date: String
    /// Where it is on Find Case Law: "uksc/2021/29".
    public var slug: String
    public var paragraphs: [Paragraph]
    /// Words before the first numbered paragraph (the heading, the parties).
    public var preamble: String
    /// The numbers start again somewhere (some judgments number each judge's speech afresh), so a number can
    /// point to more than one paragraph.
    public var restarts: Bool

    public var url: URL { URL(string: "https://caselaw.nationalarchives.gov.uk/" + slug)! }
    public var lastNumber: Int? { paragraphs.map(\.number).max() }

    public func paragraphs(numbered number: Int) -> [Paragraph] { paragraphs.filter { $0.number == number } }

    /// A file name for its PDF: "Triple Point Technology, Inc v PTT Public Company Ltd [2021] UKSC 29.pdf". What the
    /// Finder won't take (/ and :) made a dash; a long name cut at a word.
    public var fileName: String {
        var title = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: " -")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if title.count > 150 {
            title = String(title.prefix(150))
            if let space = title.lastIndex(of: " ") { title = String(title[..<space]) }
        }
        let cite = citation.replacingOccurrences(of: "/", with: "-")
        let whole = [title, cite].filter { !$0.isEmpty }.joined(separator: " ")
        return (whole.isEmpty ? slug.replacingOccurrences(of: "/", with: " ") : whole) + ".pdf"
    }
}

/// Reads Find Case Law's XML (LegalDocML): `FRBRname` and `uk:cite` for the name and citation, and each `paragraph`
/// whose `num` is a whole number for the numbered paragraphs, as legalfrog's parser does. The sub-paragraphs ("(a)")
/// and quotations after a numbered paragraph are its siblings in the XML, not its children, so the text is read as
/// one stream and cut where each number is. Numbers in a quoted contract, statute or judgment sit inside one of the
/// judgment's own paragraphs, at another depth: the depth with most numbers is the judgment's own. But its paragraphs
/// can be at two depths (some inside a heading's `level`, some after it), and some older judgments leave paragraphs
/// inside the one before with the number in the text ("65)These are …"): numbers from either that fill a gap in the
/// judgment's own, in order, are added.
public enum JudgmentXML {
    public enum Failure: Error, Equatable { case notXML }

    public static func parse(_ data: Data, slug: String) throws -> Judgment {
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = false
        parser.delegate = reader
        guard parser.parse(), reader.sawRoot else { throw Failure.notXML }
        return reader.judgment(slug: slug)
    }

    /// The number a `num` gives a paragraph: "12.", "12", "[12]", "12)"; nil for "(a)", "4.1" and the like.
    static func number(_ text: String) -> Int? {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasSuffix(")"), !trimmed.hasPrefix("(") { trimmed.removeLast() }
        trimmed = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "[]."))
        guard !trimmed.isEmpty, trimmed.count <= 4, trimmed.allSatisfy(\.isNumber) else { return nil }
        return Int(trimmed)
    }

    final class Reader: NSObject, XMLParserDelegate {
        var sawRoot = false
        var name = ""
        var cite = ""
        var date = ""
        /// The body's text as one stream, and where each numbered paragraph starts in it, at what depth.
        var stream = ""
        var marks: [(number: Int, depth: Int, at: String.Index, bracketed: Bool, nested: Bool)] = []

        private var stack: [String] = []
        /// How many `header` and `judgmentBody` elements it's in: the text read is theirs only, not the metadata's.
        private var bodyLevel = 0
        private var inBody: Bool { bodyLevel > 0 }
        private var reading: String?   // "cite", "num"
        private var collected = ""
        private var paragraphDepths: [Int] = []

        func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String] = [:]) {
            let local = element.split(separator: ":").last.map(String.init) ?? element
            if local == "akomaNtoso" { sawRoot = true }
            stack.append(local)
            switch local {
            case "FRBRname" where name.isEmpty:
                name = attributes["value"] ?? ""
            case "FRBRdate" where attributes["name"] == "judgment" && date.isEmpty:
                date = attributes["date"] ?? ""
            case "cite" where element.hasPrefix("uk:") && cite.isEmpty:
                reading = "cite"
                collected = ""
            case "header", "judgmentBody":
                bodyLevel += 1
            case "paragraph":
                paragraphDepths.append(stack.count)
            case "num" where inBody && stack.dropLast().last == "paragraph":
                reading = "num"
                collected = ""
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if reading != nil { collected += string; return }
            if inBody { stream += string }
        }

        func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
            let local = stack.popLast() ?? element
            switch local {
            case "cite" where reading == "cite":
                cite = collected.trimmingCharacters(in: .whitespacesAndNewlines)
                reading = nil
            case "num" where reading == "num":
                reading = nil
                if let number = JudgmentXML.number(collected), let depth = paragraphDepths.last {
                    if !stream.hasSuffix("\n") { stream += "\n" }
                    marks.append((number, depth, stream.endIndex, collected.contains("["), paragraphDepths.count > 1))
                } else {
                    stream += collected + " "
                }
            case "paragraph":
                paragraphDepths.removeLast()
            case "p", "td", "th", "heading", "subheading", "tr", "blockContainer", "level", "intro", "content",
                 "wrapUp", "authorialNote":
                if inBody, !stream.hasSuffix("\n") { stream += "\n" }
            case "header", "judgmentBody":
                bodyLevel -= 1
                if !stream.hasSuffix("\n") { stream += "\n" }
            default:
                break
            }
        }

        func judgment(slug: String) -> Judgment {
            // The depth with most numbers is the judgment's own numbering.
            var counts: [Int: Int] = [:]
            for mark in marks { counts[mark.depth, default: 0] += 1 }
            let depth = counts.max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }?.key
            // And in the judgment's own style: "12." or "[12]", whichever most are. The other is a quotation of
            // another judgment's paragraphs ("[23]" in a judgment numbered "23.").
            let atDepth = marks.filter { $0.depth == depth }
            let bracketed = atDepth.filter(\.bracketed).count * 2 > atDepth.count
            let own = atDepth.filter { $0.bracketed == bracketed }.map { (number: $0.number, at: $0.at) }
            // Then the numbers that fill its gaps in order: paragraphs at another depth (after a heading's `level`)
            // that aren't inside another paragraph, and numbers written at the start of a line.
            let others = marks.filter { $0.depth != depth && !$0.nested && $0.bracketed == bracketed }
                .map { (number: $0.number, at: $0.at) }
            let all = Self.fillGaps(own, with: others + writtenNumbers())
            var paragraphs: [Judgment.Paragraph] = []
            var seen = Set<String>()
            for (index, mark) in all.enumerated() {
                let end = index + 1 < all.count ? all[index + 1].at : stream.endIndex
                let text = Self.tidy(String(stream[mark.at..<end]))
                // Some of Find Case Law's XML holds the judgment twice over: the second copy's paragraphs go.
                guard seen.insert("\(mark.number)|\(text)").inserted else { continue }
                paragraphs.append(.init(number: mark.number, text: text))
            }
            // Headings numbered in the paragraphs' series ("1. Introduction", then "1. This appeal concerns…"): a
            // number given twice, once to a short line with no full stop, is a heading's.
            let given = Dictionary(grouping: paragraphs, by: \.number).mapValues(\.count)
            paragraphs.removeAll { paragraph in
                given[paragraph.number, default: 0] > 1
                    && paragraph.text.split(whereSeparator: \.isWhitespace).count <= 8 && !paragraph.text.contains(".")
            }
            let preamble = Self.tidy(String(stream[..<(all.first?.at ?? stream.endIndex)]))
            var restarts = false
            for index in paragraphs.indices.dropFirst() where paragraphs[index].number <= paragraphs[index - 1].number {
                restarts = true
            }
            return Judgment(name: name, citation: cite, date: date, slug: slug, paragraphs: paragraphs,
                            preamble: preamble, restarts: restarts)
        }

        /// Numbers at the start of a line ("65)These are …", "4. The …"), where they are: for judgments whose XML
        /// leaves some paragraphs inside the one before, with the number in the text.
        func writtenNumbers() -> [(number: Int, at: String.Index)] {
            guard let pattern = try? NSRegularExpression(pattern: #"^[ \t]*(\d{1,4})[.)][ \t]*(?=\S)"#,
                                                         options: .anchorsMatchLines) else { return [] }
            let whole = NSRange(stream.startIndex..., in: stream)
            return pattern.matches(in: stream, range: whole).compactMap { match in
                guard let digits = Range(match.range(at: 1), in: stream), let number = Int(stream[digits]),
                      let end = Range(match.range, in: stream)?.upperBound else { return nil }
                return (number, end)
            }
        }

        /// The judgment's numbers with others added where they fill a gap, in the text and in the count: after [64]
        /// and before [67], a 65 and then a 66 are taken. A list quoted or set out in the judgment ("1) … 6)" after
        /// [18]) doesn't fit a gap, so it's passed over.
        static func fillGaps(_ own: [(number: Int, at: String.Index)],
                             with candidates: [(number: Int, at: String.Index)]) -> [(number: Int, at: String.Index)] {
            guard !own.isEmpty else { return own }
            var result = own
            for candidate in candidates.sorted(by: { $0.at < $1.at }) {
                let before = result.last { $0.at < candidate.at }?.number ?? 0
                let after = result.first { $0.at > candidate.at }?.number ?? Int.max
                guard candidate.number == before + 1, candidate.number < after else { continue }
                result.append(candidate)
                result.sort { $0.at < $1.at }
            }
            return result
        }

        /// Lines kept, the spaces in each made one.
        static func tidy(_ text: String) -> String {
            text.split(separator: "\n").map { line in
                line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            }.filter { !$0.isEmpty }.joined(separator: "\n")
        }
    }
}

extension AtomFeed {
    /// Each entry's title (the case's name) with its neutral citation and where it is.
    public static func entries(_ data: Data) -> [(title: String, citation: String, slug: String)] {
        final class Reader: NSObject, XMLParserDelegate {
            var found: [(String, String, String)] = []
            var title: String?
            var reading: String?
            var text = ""
            var slug = ""
            func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?,
                        qualifiedName: String?, attributes: [String: String] = [:]) {
                switch element {
                case "entry": title = nil
                case "title": reading = "title"; text = ""
                case "tna:identifier" where attributes["type"] == "ukncn":
                    reading = "ncn"; text = ""; slug = attributes["slug"] ?? ""
                default: break
                }
            }
            func parser(_ parser: XMLParser, foundCharacters string: String) { if reading != nil { text += string } }
            func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
                if element == "title", reading == "title" { title = text.trimmingCharacters(in: .whitespacesAndNewlines) }
                if element == "tna:identifier", reading == "ncn", let title, !slug.isEmpty {
                    found.append((title, text.trimmingCharacters(in: .whitespacesAndNewlines), slug))
                }
                reading = nil
            }
        }
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.parse()
        return reader.found
    }
}

/// Find Case Law's Atom feed: each entry's neutral citations and where each is (`tna:identifier` of type `ukncn`,
/// its `slug`), as legalfrog reads them.
public enum AtomFeed {
    public static func identifiers(_ data: Data) -> [(citation: String, slug: String)] {
        final class Reader: NSObject, XMLParserDelegate {
            var found: [(String, String)] = []
            var slug: String?
            var text = ""
            func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?,
                        qualifiedName: String?, attributes: [String: String] = [:]) {
                if element == "tna:identifier", attributes["type"] == "ukncn" {
                    slug = attributes["slug"]
                    text = ""
                }
            }
            func parser(_ parser: XMLParser, foundCharacters string: String) { if slug != nil { text += string } }
            func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
                if element == "tna:identifier", let slug {
                    found.append((text.trimmingCharacters(in: .whitespacesAndNewlines), slug))
                    self.slug = nil
                }
            }
        }
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.parse()
        return reader.found
    }
}
