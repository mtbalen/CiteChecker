import Foundation

/// What a check found: fine, worth a look, wrong, or nothing to check.
public enum Mark: Int, Sendable, Comparable, Codable {
    case none = 0, ok, look, wrong

    public static func < (a: Mark, b: Mark) -> Bool { a.rawValue < b.rawValue }

    public var symbol: String {
        switch self {
        case .none: "–"
        case .ok: "✓"
        case .look: "!"
        case .wrong: "✗"
        }
    }
}

public struct Finding: Sendable, Equatable {
    public var mark: Mark
    public var note: String
    public init(_ mark: Mark, _ note: String = "") {
        self.mark = mark
        self.note = note
    }
}

public struct QuoteFinding: Sendable, Equatable {
    public var quote: String
    public var mark: Mark
    public var note: String
    /// The judgment's paragraph where it was found, or the nearest.
    public var paragraph: Int?
    /// That paragraph's words, to read beside the quotation.
    public var passage: String?
}

/// One citing checked: whether the case exists, whether its name is right, whether its paragraphs
/// exist and whether the words quoted are there.
public struct AuthorityResult: Sendable, Equatable, Identifiable {
    public var citing: Citing
    public var id: Int { citing.id }
    public var judgment: Judgment?
    public var exists: Finding
    public var name: Finding
    public var paragraphs: Finding
    public var quotes: [QuoteFinding]
    /// Still waiting for Find Case Law.
    public var pending: Bool

    public var quoteMark: Mark { quotes.map(\.mark).max() ?? .none }
    public var worst: Mark { max(exists.mark, name.mark, paragraphs.mark, quoteMark) }

    /// Find Case Law's page for the judgment, at a paragraph's first words where asked (the page has no anchors for
    /// paragraphs, so a text fragment finds them).
    public func link(paragraph: Int? = nil) -> URL? {
        guard let judgment else { return nil }
        guard let paragraph, let text = judgment.paragraphs(numbered: paragraph).first?.text else { return judgment.url }
        let words = text.split(whereSeparator: \.isWhitespace).prefix(6).joined(separator: " ")
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " "))
        let fragment = String(words.unicodeScalars.filter { allowed.contains($0) }.map(Character.init))
            .addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        return URL(string: judgment.url.absoluteString + "#:~:text=" + fragment) ?? judgment.url
    }
}

public enum AuthorityCheck {
    /// Before asking anyone: a report alone isn't checkable here, and a citation from before its court gave neutral
    /// citations can't be real. Nil: ask Find Case Law.
    public static func before(_ citing: Citing) -> AuthorityResult? {
        guard let citation = citing.citation else {
            if let why = reportUncheckable(citing) {
                return AuthorityResult(citing: citing, judgment: nil, exists: why, name: Finding(.none),
                                       paragraphs: pagesFinding(citing), quotes: [], pending: false)
            }
            return nil
        }
        if citation.elsewhere {
            return AuthorityResult(citing: citing, judgment: nil,
                                   exists: Finding(.none, "Not a court of England and Wales: not on Find Case Law"),
                                   name: Finding(.none), paragraphs: Finding(.none), quotes: [], pending: false)
        }
        if let first = citation.firstYear, citation.year < first {
            let court = citation.court.joined(separator: " ")
            return AuthorityResult(citing: citing, judgment: nil,
                                   exists: Finding(.wrong, "Can't exist: \(court) neutral citations began in \(first)"),
                                   name: Finding(.none), paragraphs: Finding(.none), quotes: [], pending: false)
        }
        let thisYear = Calendar(identifier: .gregorian).component(.year, from: Date())
        if citation.year > thisYear {
            return AuthorityResult(citing: citing, judgment: nil,
                                   exists: Finding(.wrong, "Can't exist: \(citation.year) is still to come"),
                                   name: Finding(.none), paragraphs: Finding(.none), quotes: [], pending: false)
        }
        return nil
    }

    /// The years a reported judgment may have been given in: the report's year and the year before.
    public static func years(_ citing: Citing) -> ClosedRange<Int>? {
        citing.reportYear.map { ($0 - 1)...$0 }
    }

    /// Why a report alone can't be looked for, if it can't: no year, too old for Find Case Law, or no two parties.
    static func reportUncheckable(_ citing: Citing) -> Finding? {
        let unknown = citing.knownSeries ? "" : "A citation in a form CiteChecker doesn't know. "
        let mark: Mark = citing.knownSeries ? .none : .look
        guard let year = citing.reportYear, year >= 2001 else {
            return Finding(mark, unknown + "A law report from before Find Case Law's judgments: not checkable here")
        }
        guard CaseName.sides(citing.name).map(CaseName.words).filter({ !$0.isEmpty }).count >= 2 else {
            return Finding(mark, unknown + "A law report with no two parties' names to look for its judgment by")
        }
        return nil
    }

    static func pagesFinding(_ citing: Citing) -> Finding {
        guard citing.pinpoints.isEmpty, let pages = citing.pages else { return Finding(.none) }
        return Finding(.none, "At \(pages): a page of the report, not checkable here")
    }

    /// A law report alone checked through the judgment found by its parties' names (`CaseLawClient.judgments`):
    /// marked ! as found, since a name and a year are not a citation. Of several, the one with the quotations, or
    /// else the one with the pinpoints; otherwise each is named and none is checked.
    public static func check(_ citing: Citing, candidates: [Judgment]?) -> AuthorityResult {
        if let known = before(citing) { return known }
        var result = AuthorityResult(citing: citing, judgment: nil, exists: Finding(.none), name: Finding(.none),
                                     paragraphs: pagesFinding(citing), quotes: [], pending: false)
        let unknown = citing.knownSeries ? "" : "A citation in a form CiteChecker doesn't know. "
        guard let candidates else {
            result.exists = Finding(.none, "Not checked: Find Case Law couldn't be reached")
            return result
        }
        var chosen = candidates
        if chosen.count > 1, !citing.quotes.isEmpty {
            let quoted = chosen.filter { j in
                citing.quotes.allSatisfy { QuoteMatch.found($0, in: j.paragraphs.map(\.text).joined(separator: "\n")) }
            }
            if !quoted.isEmpty { chosen = quoted }
        }
        if chosen.count > 1, !citing.pinpoints.isEmpty {
            let pinned = chosen.filter { j in
                let numbers = Set(j.paragraphs.map(\.number))
                return citing.pinpoints.allSatisfy { numbers.contains($0.lowerBound) && numbers.contains($0.upperBound) }
            }
            if !pinned.isEmpty { chosen = pinned }
        }
        let years = years(citing).map { "\($0.lowerBound)–\($0.upperBound)" } ?? ""
        guard let judgment = chosen.first else {
            result.exists = Finding(citing.knownSeries ? .none : .look,
                                    unknown + "A law report: no judgment between these parties on Find Case Law in \(years)")
            return result
        }
        guard chosen.count == 1 else {
            let named = chosen.map(\.citation).joined(separator: " or ")
            result.exists = Finding(.look, unknown + "Could be \(named): check which the report is of")
            return result
        }
        result.judgment = judgment
        result.exists = Finding(.look, unknown + "Probably \(judgment.citation), found by its parties' names: check it's the judgment reported")
        result.name = name(citing.name, judgment)
        if !citing.pinpoints.isEmpty { result.paragraphs = paragraphs(citing.pinpoints, judgment) }
        result.quotes = citing.quotes.map { quote($0, citing.pinpoints, judgment) }
        return result
    }

    public static func pending(_ citing: Citing) -> AuthorityResult {
        before(citing) ?? AuthorityResult(citing: citing, judgment: nil, exists: Finding(.none, "Checking…"),
                                          name: Finding(.none), paragraphs: Finding(.none), quotes: [], pending: true)
    }

    public static func check(_ citing: Citing, _ lookup: CaseLawClient.Lookup) -> AuthorityResult {
        if let known = before(citing) { return known }
        var result = AuthorityResult(citing: citing, judgment: nil, exists: Finding(.none), name: Finding(.none),
                                     paragraphs: Finding(.none), quotes: [], pending: false)
        switch lookup {
        case .failed(let why):
            result.exists = Finding(.none, why == "offline" ? "Not checked: offline" : "Not checked: \(why)")
            return result
        case .notFound:
            result.exists = Finding(.look, "Not on Find Case Law. It doesn't hold every judgment, so check it by hand")
            return result
        case .found(let judgment):
            result.judgment = judgment
            result.exists = Finding(.ok, judgment.citation)
            if !citing.shortForm, let found = NeutralCitation.parse(judgment.citation), found.key != citing.citation?.key {
                result.exists = Finding(.look, "Found as \(judgment.citation): the citation lacks its division")
            }
            result.name = name(citing.name, judgment)
            result.paragraphs = paragraphs(citing.pinpoints, judgment)
            result.quotes = citing.quotes.map { quote(  $0, citing.pinpoints, judgment) }
            return result
        }
    }

    static func name(_ cited: String, _ judgment: Judgment) -> Finding {
        switch CaseName.compare(cited: cited, judgment: judgment.name) {
        case .same: return Finding(.ok, judgment.name)
        case .partly: return Finding(.look, "Find Case Law has “\(judgment.name)”")
        case .different: return Finding(.wrong, "This citation is “\(judgment.name)”")
        case .unknown: return Finding(.none, judgment.name)
        }
    }

    static func paragraphs(_ pinpoints: [ClosedRange<Int>], _ judgment: Judgment) -> Finding {
        guard !pinpoints.isEmpty else { return Finding(.none, "No pinpoint") }
        guard let last = judgment.lastNumber else {
            return Finding(.look, "The judgment has no numbered paragraphs")
        }
        let numbers = judgment.paragraphs.map(\.number)
        let ends = pinpoints.flatMap { [$0.lowerBound, $0.upperBound] }
        let missing = Array(Set(ends.filter { !numbers.contains($0) })).sorted()
        if !missing.isEmpty {
            let named = missing.map { "[\($0)]" }.joined(separator: ", ")
            return Finding(.wrong, missing.allSatisfy { $0 > last }
                ? "\(named) cited; the judgment ends at [\(last)]" : "The judgment has no \(named)")
        }
        let twice = ends.filter { n in numbers.filter { $0 == n }.count > 1 }
        if judgment.restarts, let n = twice.first {
            return Finding(.look, "[\(n)] is there more than once: the numbering starts again")
        }
        return Finding(.ok, pinpoints.map { $0.count == 1 ? "[\($0.lowerBound)]" : "[\($0.lowerBound)]–[\($0.upperBound)]" }
            .joined(separator: ", "))
    }

    static func quote(_ quote: String, _ pinpoints: [ClosedRange<Int>], _ judgment: Judgment) -> QuoteFinding {
        let cited = Set(pinpoints.flatMap { Array($0) })
        let all = judgment.paragraphs
        func text(_ numbers: Set<Int>) -> String {
            all.filter { numbers.contains($0.number) }.map(\.text).joined(separator: "\n")
        }
        func passage(_ number: Int) -> String? { judgment.paragraphs(numbered: number).first.map(\.text) }
        if !cited.isEmpty, QuoteMatch.found(quote, in: text(cited)) {
            let at = all.first { cited.contains($0.number) && QuoteMatch.found(quote, in: $0.text) }?.number
                ?? cited.min()!
            return QuoteFinding(quote: quote, mark: .ok, note: "At [\(at)]", paragraph: at, passage: passage(at))
        }
        // Somewhere else in the judgment: the paragraph it's in.
        if let found = all.first(where: { QuoteMatch.found(quote, in: $0.text) }) {
            let note = cited.isEmpty ? "At [\(found.number)] (no pinpoint given)"
                : "At [\(found.number)], not " + pinpoints.map { "[\($0.lowerBound)]" }.joined(separator: ", ")
            return QuoteFinding(quote: quote, mark: cited.isEmpty ? .ok : .look, note: note,
                                paragraph: found.number, passage: found.text)
        }
        // Over two paragraphs or more (an ellipsis can join them): where it starts.
        let whole = all.map(\.text).joined(separator: "\n")
        if QuoteMatch.found(quote, in: whole), let first = QuoteMatch.pieces(quote).first,
           let start = all.first(where: { QuoteMatch.found(first, in: $0.text) }) {
            let near = cited.isEmpty || cited.contains(start.number) || cited.contains(start.number + 1)
            return QuoteFinding(quote: quote, mark: near ? .ok : .look,
                                note: "From [\(start.number)] on, over more than one paragraph"
                                    + (near ? "" : ", not " + pinpoints.map { "[\($0.lowerBound)]" }.joined(separator: ", ")),
                                paragraph: start.number, passage: start.text)
        }
        if QuoteMatch.found(quote, in: judgment.preamble) {
            return QuoteFinding(quote: quote, mark: cited.isEmpty ? .ok : .look,
                                note: "In the judgment's heading, not a numbered paragraph", paragraph: nil, passage: nil)
        }
        // Not word for word: the nearest paragraph, the cited ones first; a long quotation, or one with an ellipsis,
        // also against runs of paragraphs from each (it may go on over several).
        var best: (number: Int, score: Double, missing: [String])?
        let order = all.filter { cited.contains($0.number) } + all.filter { !cited.contains($0.number) }
        for paragraph in order {
            let (score, missing) = QuoteMatch.closeness(quote, to: paragraph.text)
            if best == nil || score > best!.score + 0.001 { best = (paragraph.number, score, missing) }
        }
        let words = QuoteMatch.pieces(quote).joined(separator: " ").split(separator: " ").count
        if (best?.score ?? 0) < 0.75, QuoteMatch.pieces(quote).count > 1 || words > 40 {
            for (index, paragraph) in all.enumerated() {
                let run = all[index..<min(all.count, index + 6)].map(\.text).joined(separator: "\n")
                let (score, missing) = QuoteMatch.closeness(quote, to: run)
                if score > (best?.score ?? 0) + 0.001 { best = (paragraph.number, score, missing) }
            }
        }
        if let best, best.score >= 0.75 {
            let words = best.missing.prefix(8).joined(separator: " ")
            let place = cited.isEmpty || cited.contains(best.number) ? "At [\(best.number)]"
                : "At [\(best.number)], not " + pinpoints.map { "[\($0.lowerBound)]" }.joined(separator: ", ")
            return QuoteFinding(quote: quote, mark: .look,
                                note: "\(place), with words changed" + (words.isEmpty ? "" : ": the judgment lacks “\(words)”"),
                                paragraph: best.number, passage: passage(best.number))
        }
        if let best, best.score >= 0.4 {
            return QuoteFinding(quote: quote, mark: .wrong, note: "Not in the judgment; nearest is [\(best.number)]",
                                paragraph: best.number, passage: passage(best.number))
        }
        return QuoteFinding(quote: quote, mark: .wrong, note: "Not in the judgment", paragraph: nil, passage: nil)
    }

    /// Counted for the summary line: "23 citations, 19 authorities: 2 not found, 1 wrong name, 3 pinpoints, 1
    /// quotation".
    public static func summary(_ results: [AuthorityResult]) -> String {
        let authorities = Set(results.map { $0.citing.citation?.key ?? $0.citing.reportKey ?? $0.citing.written }).count
        var problems: [String] = []
        let notFound = Set(results.filter { $0.exists.mark >= .look }.compactMap { $0.citing.citation?.key }).count
        if notFound > 0 { problems.append("\(notFound) not found") }
        let names = results.filter { $0.name.mark >= .look && !$0.citing.shortForm }.count
        if names > 0 { problems.append("\(names) \(names == 1 ? "name" : "names")") }
        let pins = results.filter { $0.paragraphs.mark >= .look }.count
        if pins > 0 { problems.append("\(pins) \(pins == 1 ? "pinpoint" : "pinpoints")") }
        let quotes = results.flatMap(\.quotes).filter { $0.mark >= .look }.count
        if quotes > 0 { problems.append("\(quotes) \(quotes == 1 ? "quotation" : "quotations")") }
        let reports = results.filter { $0.citing.reportOnly }
        let traced = Set(reports.filter { $0.judgment != nil }.compactMap(\.citing.reportKey)).count
        let unchecked = Set(reports.filter { $0.judgment == nil }.compactMap(\.citing.reportKey)).count
        var line = "\(results.count) \(results.count == 1 ? "citation" : "citations"), \(authorities) "
            + (authorities == 1 ? "authority" : "authorities")
        line += problems.isEmpty ? ": nothing to look at" : ": " + problems.joined(separator: ", ")
        if traced > 0 { line += "; \(traced) law \(traced == 1 ? "report" : "reports") traced to the judgment by name" }
        if unchecked > 0 { line += "; \(unchecked) law \(unchecked == 1 ? "report" : "reports") not checked" }
        return line
    }
}
