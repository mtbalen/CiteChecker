import Foundation

/// A paragraph of a skeleton as read from Word or a PDF: where it is (as the report names it), its text, and the
/// ranges in italics, when known (Word's; a PDF gives none).
public struct SourceParagraph: Sendable, Equatable {
    /// As the report names it: "para 14", "fn 3", "p. 4".
    public var place: String
    public var text: String
    public var italics: [NSRange]
    /// A quotation set off on its own (Word's Quote style, an indented paragraph): it belongs to the authority
    /// cited just before it.
    public var isQuote: Bool
    /// A PDF's page, from 0, for opening it there.
    public var page: Int?

    public init(place: String, text: String, italics: [NSRange] = [], isQuote: Bool = false, page: Int? = nil) {
        self.place = place
        self.text = text
        self.italics = italics
        self.isQuote = isQuote
        self.page = page
    }
}

/// One place a skeleton cites an authority: a full citation, or a later short one ("*Smith* at [12]", "ibid,
/// [14]") joined to the full one before it. A citation to a law report only is listed with no neutral citation.
public struct Citing: Sendable, Equatable, Identifiable {
    public var id: Int
    /// Which source paragraph it's in.
    public var paragraph: Int
    public var place: String
    public var citation: NeutralCitation?
    /// A law report cited with it, or (with no neutral citation) the only one.
    public var report: String?
    /// The case's name as the skeleton gives it ("" when none could be read).
    public var name: String
    public var pinpoints: [ClosedRange<Int>]
    public var quotes: [String]
    /// A later short mention joined to the full citation before it.
    public var shortForm: Bool
    /// The words as written, for finding them again in the skeleton.
    public var written: String
    /// Where it is in its paragraph.
    public var range: NSRange
    /// A page of the report pinpointed ("at 55", "at 55–57"): not a paragraph, so not checkable.
    public var pages: String? = nil
    /// The report's series is one CiteChecker knows ("BLR"); false for a citation in a form it doesn't ("[2024] CILL 3500").
    public var knownSeries = true

    /// The report's year: "[2024] BLR 50" → 2024.
    public var reportYear: Int? {
        guard let report, let match = report.range(of: "\\d{4}", options: .regularExpression) else { return nil }
        return Int(report[match])
    }

    /// What the report check is keyed on: the report and the name, so short mentions share their full one's.
    public var reportKey: String? {
        guard citation == nil, let report else { return nil }
        return NeutralCitation.key(report) + "|" + name.lowercased()
    }

    /// A case named again with no pinpoint after it ("In *Equitix* Coulson J held …"): kept only if quotations or
    /// pinpoints in its part of the paragraph are its own, so they aren't given to the case cited before it.
    public var bareName = false
    /// Cited as the later history of the case before it ("affirmed [2023] EWCA Civ 292"): what follows is still that
    /// case's, so it takes no pinpoints or quotations of its own.
    public var history = false

    /// A law report alone, no neutral citation with it.
    public var reportOnly: Bool { citation == nil && report != nil }

    /// Pinpoints as the skeleton writes them: "[45]", "[45]–[47]".
    public var pinpointText: String {
        pinpoints.map { $0.count == 1 ? "[\($0.lowerBound)]" : "[\($0.lowerBound)]–[\($0.upperBound)]" }
            .joined(separator: ", ")
    }
}

/// Reads the citations in a skeleton's paragraphs: neutral citations and the reports with them,
/// the case's name before each, the pinpoints after it, the quotations near it, and the short mentions after.
public enum CitationReader {
    public static func read(_ paragraphs: [SourceParagraph]) -> [Citing] {
        var found: [Citing] = []
        // Full citations first, so short mentions can be joined to them.
        for (index, paragraph) in paragraphs.enumerated() {
            found += fullCitations(in: paragraph, at: index)
        }
        var mentions: [Citing] = found
        for (index, paragraph) in paragraphs.enumerated() {
            mentions += shortMentions(in: paragraph, at: index, after: found, all: paragraphs)
        }
        mentions.sort { ($0.paragraph, $0.range.location) < ($1.paragraph, $1.range.location) }
        attachPinpointsAndQuotes(&mentions, paragraphs)
        mentions.removeAll { $0.bareName && $0.pinpoints.isEmpty && $0.quotes.isEmpty }
        for index in mentions.indices { mentions[index].id = index }
        return mentions
    }

    // MARK: Full citations

    static func fullCitations(in paragraph: SourceParagraph, at index: Int) -> [Citing] {
        let text = paragraph.text
        let ns = text as NSString
        let neutral = NeutralCitation.all(in: text)
        var reports = ReportCitation.all(in: text).filter { report in
            !neutral.contains { NSIntersectionRange($0.range, report).length > 0 }
        }
        // Citations in a form CiteChecker doesn't know ("[2024] CILL 3500"): listed so they aren't missed.
        let unknown = ReportCitation.unknown(in: text).filter { range in
            !neutral.contains { NSIntersectionRange($0.range, range).length > 0 }
                && !reports.contains { NSIntersectionRange($0, range).length > 0 }
        }
        var out: [Citing] = []
        var previousEnd = 0
        for (position, (citation, range)) in neutral.enumerated() {
            var whole = range
            var report: String?
            // A report straight after (", [2002] BLR 123") or straight before ("[1990] 2 AC 605, [2001] UKHL 1")
            // is the same case's.
            let nextStart = position + 1 < neutral.count ? neutral[position + 1].range.location : ns.length
            if let at = reports.firstIndex(where: { r in
                r.location >= NSMaxRange(range) && r.location < nextStart
                    && gap(ns, NSMaxRange(range), r.location).allSatisfy { " ,;\u{00A0}".contains($0) } }) {
                report = ns.substring(with: reports[at])
                whole = NSUnionRange(whole, reports[at])
                reports.remove(at: at)
            } else if let at = reports.firstIndex(where: { r in
                NSMaxRange(r) <= range.location && NSMaxRange(r) >= previousEnd
                    && gap(ns, NSMaxRange(r), range.location).allSatisfy { " ,;\u{00A0}".contains($0) } }) {
                report = ns.substring(with: reports[at])
                whole = NSUnionRange(whole, reports[at])
                reports.remove(at: at)
            }
            // Volume-first reports after it ("; 116 Con LR 118", "; 207 Con LJ 10") are the same case's too.
            while let more = volumeReport.firstMatch(in: text, range: NSRange(location: NSMaxRange(whole),
                                                                               length: ns.length - NSMaxRange(whole))),
                  NSMaxRange(more.range) <= nextStart {
                report = report ?? ns.substring(with: more.range(at: 1))
                whole = NSUnionRange(whole, more.range)
                reports.removeAll { NSIntersectionRange($0, more.range).length > 0 }
            }
            let lead = gap(ns, previousEnd, whole.location)
            let history = !out.isEmpty && lead.range(of: historyLead, options: [.regularExpression, .caseInsensitive]) != nil
            let name: (text: String, range: NSRange?) = history ? ("", nil)
                : caseName(before: whole.location, from: previousEnd, in: paragraph)
            let start = name.range?.location ?? whole.location
            var citing = Citing(id: 0, paragraph: index, place: paragraph.place, citation: citation, report: report,
                                name: history ? out.last!.name : name.text, pinpoints: [], quotes: [], shortForm: false,
                                written: ns.substring(with: whole),
                                range: NSRange(location: start, length: NSMaxRange(whole) - start))
            citing.history = history
            out.append(citing)
            previousEnd = NSMaxRange(whole)
        }
        // Reports alone: the judgment is looked for by its parties' names (`CaseLawClient.judgments(named:)`).
        let alone = (reports.map { ($0, true) } + unknown.map { ($0, false) }).sorted { $0.0.location < $1.0.location }
        for (report, known) in alone {
            let before = out.filter { NSMaxRange($0.range) <= report.location }.map { NSMaxRange($0.range) }.max() ?? 0
            let name = caseName(before: report.location, from: before, in: paragraph)
            let start = name.range?.location ?? report.location
            var citing = Citing(id: 0, paragraph: index, place: paragraph.place, citation: nil,
                                report: ns.substring(with: report), name: name.text, pinpoints: [], quotes: [],
                                shortForm: false, written: ns.substring(with: report),
                                range: NSRange(location: start, length: NSMaxRange(report) - start))
            citing.knownSeries = known
            let rest = NSRange(location: NSMaxRange(report), length: ns.length - NSMaxRange(report))
            if let page = pagePinpoint.firstMatch(in: text, range: rest) {
                let from = ns.substring(with: page.range(at: 1))
                citing.pages = page.range(at: 2).location == NSNotFound ? from : from + "–" + ns.substring(with: page.range(at: 2))
            }
            out.append(citing)
        }
        return out.sorted { $0.range.location < $1.range.location }
    }

    /// A report given volume first, after a citation: "; 116 Con LR 118", ", [2019] BLR 576".
    static let volumeReport = try! NSRegularExpression(
        pattern: "^\\s*[;,]\\s*((?:[\\[(]\\d{4}[\\])]\\s+)?(?:\\d{1,4}\\s+)?[A-Z][A-Za-z.'’&]*(?:\\s*\\(?[A-Z][A-Za-z.'’&]*\\)?){0,3}\\s+\\d{1,5})(?![\\w\\]])")

    /// Words before a citation that make it the case's later history.
    static let historyLead = "(affirmed|aff['’]d|upheld|reversed|rev['’]d|varied|on appeal|appeal (dismissed|allowed))[\\s,:;(]*$"

    /// A page of a report straight after it: ", at 55", " at p. 55", " at 55–57".
    static let pagePinpoint = try! NSRegularExpression(
        pattern: "^\\s*,?\\s*at\\s+(?:pp?\\.?\\s*)?(\\d{1,4})(?!\\d|\\])(?:\\s*(?:-|–|—)\\s*(\\d{1,4}))?")

    private static func gap(_ ns: NSString, _ from: Int, _ to: Int) -> String {
        to > from ? ns.substring(with: NSRange(location: from, length: to - from)) : ""
    }

    // MARK: Names

    /// Words that start a sentence or a reference without being part of a case's name.
    static let leadIns: Set<String> = ["in", "see", "also", "cf", "cf.", "per", "and", "but", "applying", "following",
                                       "approving", "following:", "e.g.", "eg", "as", "the", "decision", "case",
                                       "of", "held", "that", "by", "with", "from", "on", "under", "to", "was", "is",
                                       "where", "which", "authority", "authorities", "judgment", "court"]
    /// Lower-case words that can be inside a name ("Secretary of State for the Home Department").
    static let joiners: Set<String> = ["of", "the", "for", "and", "&", "de", "la", "le", "van", "von", "der", "du",
                                       "on", "application", "ex", "parte", "v", "v.", "vs", "vs.", "re", "plc",
                                       "ltd", "inc", "llp", "co", "anor", "ors", "an", "a"]

    /// The case's name just before a citation: the italic words there (Word's), else the run of capitalised words
    /// and joiners back from it, round a "v".
    static func caseName(before end: Int, from start: Int, in paragraph: SourceParagraph) -> (text: String, range: NSRange?) {
        let ns = paragraph.text as NSString
        guard end > start else { return ("", nil) }
        if let italic = italicName(before: end, from: start, in: paragraph) { return italic }
        var window = ns.substring(with: NSRange(location: start, length: end - start))
        var offset = start
        // From the last thing that can't be in a name: a quotation's end, a semicolon, a colon, a sentence's end.
        let stops: [String] = [";", ":", "“", "”", "\"", "‘", "’ ", ". ", "? ", "! ", "\n", "\t"]
        for stop in stops {
            if let r = window.range(of: stop, options: .backwards) {
                // A full stop in "v." or "Co." isn't a sentence's end.
                if stop == ". " {
                    let before = window[..<r.lowerBound].split(separator: " ").last.map(String.init) ?? ""
                    if ["v", "Co", "No", "St", "Ltd", "Inc", "Bros"].contains(before) { continue }
                }
                let cut = window.distance(from: window.startIndex, to: r.upperBound)
                offset += (String(window.prefix(cut)) as NSString).length
                window = String(window[r.upperBound...])
            }
        }
        // Words, keeping each one's place.
        var words: [(word: String, range: NSRange)] = []
        let windowNS = window as NSString
        let wordPattern = try! NSRegularExpression(pattern: "[^\\s,]+")
        for match in wordPattern.matches(in: window, range: NSRange(location: 0, length: windowNS.length)) {
            words.append((windowNS.substring(with: match.range),
                          NSRange(location: match.range.location + offset, length: match.range.length)))
        }
        // Back from the citation: capitalised words, joiners and bracketed parts; stop at anything else.
        var first = words.count
        while first > 0 {
            let word = words[first - 1].word
            let bare = word.trimmingCharacters(in: CharacterSet(charactersIn: "()[]*"))
            let lower = bare.lowercased()
            let capital = bare.first.map { $0.isUppercase || $0.isNumber } ?? false
            if capital || joiners.contains(lower) || word.hasPrefix("(") || word.hasSuffix(")") {
                first -= 1
            } else {
                break
            }
        }
        // Lead-ins at the front ("In", "See") aren't the name, unless "In re" / "In the matter of".
        while first < words.count {
            let lower = words[first].word.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "()"))
            let next = first + 1 < words.count ? words[first + 1].word.lowercased() : ""
            if lower == "in", next == "re" || next == "the" { break }
            if leadIns.contains(lower) || (joiners.contains(lower) && !["re", "r"].contains(lower)) {
                first += 1
            } else {
                break
            }
        }
        // A stray bracket left open at the end ("(" before the citation) goes.
        while let last = words.last, first < words.count, ["(", "[", "–", "-"].contains(last.word) { words.removeLast() }
        guard first < words.count else { return ("", nil) }
        let range = NSUnionRange(words[first].range, words[words.count - 1].range)
        var name = ns.substring(with: range).trimmingCharacters(in: CharacterSet(charactersIn: " ,(*"))
        // An unclosed bracket at the end ("Smith v Jones (") isn't part of it.
        if name.hasSuffix("(") { name = String(name.dropLast()).trimmingCharacters(in: .whitespaces) }
        return (name, range)
    }

    /// Italic words ending just before the citation, joined across a plain "v" between them.
    private static func italicName(before end: Int, from start: Int, in paragraph: SourceParagraph) -> (text: String, range: NSRange?)? {
        let ns = paragraph.text as NSString
        let ranges = paragraph.italics.filter { $0.location >= start && NSMaxRange($0) <= end }
            .sorted { $0.location < $1.location }
        guard var last = ranges.last else { return nil }
        let after = ns.substring(with: NSRange(location: NSMaxRange(last), length: end - NSMaxRange(last)))
        guard after.allSatisfy({ " ,(\u{00A0}".contains($0) }) else { return nil }
        for earlier in ranges.dropLast().reversed() {
            let between = ns.substring(with: NSRange(location: NSMaxRange(earlier), length: last.location - NSMaxRange(earlier)))
            let trimmed = between.trimmingCharacters(in: .whitespaces)
            guard trimmed.isEmpty || ["v", "v.", "vs", "vs."].contains(trimmed) else { break }
            last = NSUnionRange(earlier, last)
        }
        let text = ns.substring(with: last).trimmingCharacters(in: CharacterSet(charactersIn: " ,("))
        guard text.contains(where: \.isLetter) else { return nil }
        return (text, last)
    }

    // MARK: Short mentions

    /// The word a short mention would use for a case: its first party's first word of note ("Triple" for "Triple
    /// Point Technology, Inc v PTT"; "Begum" for "R (Begum) v Denbigh High School").
    static func shortKey(_ name: String) -> String? { shortKeys(name).first?.word }

    /// The words a short mention can use for a case: each side's first word of note, the second side's only with its
    /// next word after it ("Children’s Ark" for Kajima Construction v Children’s Ark Partnership; not "Secretary").
    static func shortKeys(_ name: String) -> [(word: String, next: String?)] {
        let skip: Set<String> = ["r", "re", "in", "the", "on", "application", "of", "ex", "parte", "matter", "a", "an"]
        var out: [(String, String?)] = []
        for (side, text) in CaseName.sides(name).prefix(2).enumerated() {
            let words = text.replacingOccurrences(of: "(", with: " ").replacingOccurrences(of: ")", with: " ")
                .split(whereSeparator: { $0.isWhitespace || $0 == "," }).map(String.init)
            guard let at = words.firstIndex(where: { word in
                guard let first = word.first, first.isUppercase, word.count > 2 else { return false }
                let lower = word.lowercased()
                return !skip.contains(lower) && (side == 0 || !CaseName.common.contains(lower) && !CaseName.noise.contains(lower))
            }) else { continue }
            let next = at + 1 < words.count ? words[at + 1] : nil
            if side == 1, next == nil || next?.first?.isUppercase != true { continue }
            out.append((words[at], side == 0 ? nil : next))
        }
        return out
    }

    static let pinpointAfterName = try! NSRegularExpression(
        pattern: "^(?:\\s*\\[\\d{1,4}\\]|[^.;“”\"]{0,40}?(?:\\(above\\)|\\(supra\\)|supra|above)?[^.;“”\"]{0,20}?\\b(?:at|para(?:graph)?s?\\.?|§)\\s*\\[?\\d{1,4}\\]?)")
    static let ibid = try! NSRegularExpression(pattern: "\\b(?:[Ii]bid|[Ii]d)\\.?,?\\s*(?:at\\s*)?\\[\\d{1,4}\\]")

    static func shortMentions(in paragraph: SourceParagraph, at index: Int, after full: [Citing],
                              all paragraphs: [SourceParagraph]) -> [Citing] {
        let text = paragraph.text
        let ns = text as NSString
        let taken = full.filter { $0.paragraph == index }.map(\.range)
        var out: [Citing] = []
        func earlier(_ location: Int) -> [Citing] {
            full.filter { ($0.citation != nil || $0.report != nil)
                && ($0.paragraph < index || ($0.paragraph == index && $0.range.location < location)) }
        }
        var keys: [String: String?] = [:]
        for citing in full where citing.citation != nil || citing.report != nil {
            for key in shortKeys(citing.name) { keys[key.word] = key.next }
        }
        for (key, needed) in keys {
            let escaped = NSRegularExpression.escapedPattern(for: key)
                + (needed.map { "\\s+" + NSRegularExpression.escapedPattern(for: $0) } ?? "")
            let pattern = try! NSRegularExpression(pattern: "\\b\(escaped)\\b")
            for match in pattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                guard !taken.contains(where: { NSIntersectionRange($0, match.range).length > 0 || NSLocationInRange(match.range.location, $0) }),
                      !out.contains(where: { NSIntersectionRange($0.range, match.range).length > 0 }) else { continue }
                let rest = NSRange(location: NSMaxRange(match.range), length: ns.length - NSMaxRange(match.range))
                // The latest full citation with this key before here.
                guard var source = earlier(match.range.location).last(where: {
                    !$0.history && shortKeys($0.name).contains { $0.word == key }
                }) else { continue }
                // The case's appeal, cited as its history, where the sentence speaks of the appeal ("Coulson LJ").
                if let appeal = full.first(where: { $0.history && $0.paragraph == source.paragraph
                                                    && $0.range.location > source.range.location }),
                   sentenceAround(match.range.location, in: ns).range(of: "\\bLJJ?\\b|Court of Appeal|[Oo]n appeal",
                                                                      options: .regularExpression) != nil {
                    source = appeal
                }
                if let pin = pinpointAfterName.firstMatch(in: text, range: rest) {
                    let range = NSRange(location: match.range.location, length: NSMaxRange(pin.range) - match.range.location)
                    out.append(short(source, index, paragraph, range, ns))
                    continue
                }
                // Named alone. At a sentence's start a capital says nothing ("Complete the form"), so there the name's
                // next word must follow too ("Complete Ceiling adds …").
                var range = match.range
                let words = source.name.split(whereSeparator: { $0.isWhitespace || $0 == "," }).map(String.init)
                if let at = words.firstIndex(of: key), at + 1 < words.count {
                    let next = words[at + 1]
                    let after = ns.substring(with: rest)
                    if after.hasPrefix(" " + next) { range.length += 1 + (next as NSString).length }
                }
                let before = ns.substring(to: match.range.location).trimmingCharacters(in: .whitespaces)
                // "the Wimbledon summary", "the Equitix approach": a description, not a citation; "in line with
                // Courtney", "compare Cott": a passing reference, which mustn't take the quotation that follows.
                let lowerBefore = before.lowercased()
                if lowerBefore.hasSuffix(" the") || lowerBefore == "the" { continue }
                if lowerBefore.range(of: "(in line with|compare|cf\\.?|contrast|unlike|like|see also|as in)$",
                                     options: .regularExpression) != nil { continue }
                let startsSentence = before.isEmpty || ".?!:;(".contains(before.last!)
                if startsSentence, range.length == match.range.length { continue }
                var citing = short(source, index, paragraph, range, ns)
                citing.bareName = true
                out.append(citing)
            }
        }
        for match in ibid.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard let source = earlier(match.range.location).last else { continue }
            out.append(short(source, index, paragraph, match.range, ns))
        }
        return out
    }

    private static func short(_ source: Citing, _ index: Int, _ paragraph: SourceParagraph, _ range: NSRange,
                              _ ns: NSString) -> Citing {
        var citing = Citing(id: 0, paragraph: index, place: paragraph.place, citation: source.citation,
                            report: source.report, name: source.name, pinpoints: [], quotes: [], shortForm: true,
                            written: ns.substring(with: range), range: range)
        citing.knownSeries = source.knownSeries
        return citing
    }

    // MARK: Pinpoints and quotations

    static let bracketed = try! NSRegularExpression(
        pattern: "\\[(\\d{1,4})(?:\\s*\\([a-z0-9]{1,6}\\))?(?:\\s*[-–]\\s*\\([a-z0-9]{1,6}\\))?\\](?:\\s*(?:-|–|—|to)\\s*\\[(\\d{1,4})(?:\\([a-z0-9]{1,6}\\))?\\])?")
    static let worded = try! NSRegularExpression(
        pattern: "(?:\\bparagraphs?|\\bparas?\\.?|§§?)\\s*(?>(\\d{1,4})(?:\\s*(?:-|–|—|to)\\s*(\\d{1,4}))?)(?!\\d)(?!\\.\\d)(?!\\s+(?:above|below|of\\s+(?:the|this|these|my|our|his|her|its)\\s+(?!judgment)))",
        options: [.caseInsensitive])

    /// A judge named as saying the words: "Coulson LJ", "Joanna Smith J", "HHJ Watson", "Lord Reed", "the judge",
    /// "He said".
    static let judgeSays = "\\b[A-Z][A-Za-z’'-]+\\s+(J|LJ|JJ|LJJ|JSC|MR|C|V-C|QC|KC)\\b|\\bHHJ\\b|\\b(Lord|Lady)\\s+[A-Z]|\\b[Tt]he (judge|court|Judge|Court) (said|held|added|explained|observed|noted|went on|continued)|\\b(He|She) (said|held|added|explained|observed|went on|continued)"

    /// Whether a bracketed number reads as a pinpoint: after "at", "para", "per … at", an opening bracket, a comma,
    /// "and", "to" or a dash in a list, or a quotation's end; or just before a colon that opens a quotation.
    static func introduced(_ range: NSRange, in text: NSString) -> Bool {
        let before = text.substring(to: range.location).trimmingCharacters(in: .whitespaces)
        let after = text.substring(from: NSMaxRange(range)).trimmingCharacters(in: .whitespaces)
        if after.hasPrefix(":") { return true }
        guard let last = before.last else { return true }
        if "(,–—-&”\"’§".contains(last) { return true }
        let word = before.split(whereSeparator: { $0.isWhitespace || $0 == "(" }).last.map { $0.lowercased() } ?? ""
        return ["at", "para", "para.", "paras", "paras.", "paragraph", "paragraphs", "and", "to", "or", "cf", "cf.",
                "see", "also", "pp", "pp."].contains(word)
    }

    /// Another court's judgment named after a citation: its pinpoints aren't the citation's.
    static let otherCourt = try! NSRegularExpression(
        pattern: "\\b(?:discussed|referred\\s+to|cited|considered|approved|applied|followed|distinguished|explained|endorsed|criticised|doubted)(?:\\s+with\\s+approval)?\\s+(?:by|in)\\b|\\b(?:by|in|before|to|from)\\s+the\\s+(?:Court\\s+of\\s+Appeal|Supreme\\s+Court|House\\s+of\\s+Lords|Privy\\s+Council|Divisional\\s+Court)|\\bon\\s+appeal\\b",
        options: [.caseInsensitive])

    /// Quotations in `text`: curly double, straight double and curly single quotes, outermost only, three words or
    /// more (a defined term in quotes isn't a quotation of an authority).
    public static func quotations(in text: String) -> [(text: String, range: NSRange)] {
        let ns = text as NSString
        let pairs: [(String, String)] = [("“", "”"), ("\"", "\""), ("‘", "’")]
        var out: [(String, NSRange)] = []
        var at = 0
        while at < ns.length {
            var best: (open: Int, pair: (String, String))?
            for pair in pairs {
                let r = ns.range(of: pair.0, range: NSRange(location: at, length: ns.length - at))
                if r.location != NSNotFound, best == nil || r.location < best!.open { best = (r.location, pair) }
            }
            guard let best else { break }
            var search = best.open + 1
            var close = NSNotFound
            // A closing single quote can be an apostrophe ("parties’ intention"): one followed by a letter isn't.
            while search < ns.length {
                let r = ns.range(of: best.pair.1, range: NSRange(location: search, length: ns.length - search))
                guard r.location != NSNotFound else { break }
                let next = r.location + 1 < ns.length ? ns.substring(with: NSRange(location: r.location + 1, length: 1)) : " "
                if best.pair.1 == "’", next.first?.isLetter == true { search = r.location + 1; continue }
                // "the parties’ intention": after an s, with another ’ to come before the next ‘, it's possessive.
                if best.pair.1 == "’", r.location > 0, ns.substring(with: NSRange(location: r.location - 1, length: 1)) == "s" {
                    let rest = NSRange(location: r.location + 1, length: ns.length - r.location - 1)
                    let another = ns.range(of: "’", range: rest).location
                    let opening = ns.range(of: "‘", range: rest).location
                    if another != NSNotFound, opening == NSNotFound || another < opening { search = r.location + 1; continue }
                }
                close = r.location
                break
            }
            guard close != NSNotFound else { break }
            let inner = NSRange(location: best.open + 1, length: close - best.open - 1)
            let quoted = ns.substring(with: inner).trimmingCharacters(in: .whitespacesAndNewlines)
            if quoted.split(whereSeparator: \.isWhitespace).count >= 3 { out.append((quoted, inner)) }
            at = close + 1
        }
        return out
    }

    static func attachPinpointsAndQuotes(_ mentions: inout [Citing], _ paragraphs: [SourceParagraph]) {
        var lastWithCitation: Int?
        for (index, paragraph) in paragraphs.enumerated() {
            let ns = paragraph.text as NSString
            let here = mentions.indices.filter {
                mentions[$0].paragraph == index && (mentions[$0].citation != nil || mentions[$0].report != nil)
                    && !mentions[$0].history
            }
            let quotes = quotations(in: paragraph.text)
            if here.isEmpty {
                // A quotation set off after a paragraph that cited: the last authority cited there.
                if let last = lastWithCitation, mentions[last].paragraph == index - 1 || paragraph.isQuote && mentions[last].paragraph >= index - 2 {
                    let wholeQuote = paragraph.isQuote || quotes.count == 1 && quotes[0].range.length >= ns.length - 4
                    if wholeQuote {
                        let text = quotes.first?.text ?? paragraph.text.trimmingCharacters(in: .whitespacesAndNewlines)
                        if text.split(whereSeparator: \.isWhitespace).count >= 3 { mentions[last].quotes.append(text) }
                    }
                }
                continue
            }
            // Quotations and citations hidden, so their digits aren't pinpoints.
            var masked = paragraph.text as NSString
            let mutable = NSMutableString(string: masked)
            let every = mentions.indices.filter { mentions[$0].paragraph == index }
            for range in quotes.map(\.range) + every.map({ citationPart(mentions[$0], ns) }) {
                mutable.replaceCharacters(in: range, with: String(repeating: " ", count: range.length))
            }
            masked = mutable
            // Each quotation's authority: one cited in its own sentence (the nearest before it, else the first after:
            // "“…”: Smith v Jones", "the factors include “…” (Smith at [5])"); with none there, the nearest before.
            let sentences = sentenceStarts(masked as String)
            func sentence(_ location: Int) -> Int { sentences.lastIndex { $0 <= location } ?? 0 }
            var owner: [Int: [String]] = [:]
            func sentenceText(_ location: Int) -> String {
                let k = sentence(location)
                let end = k + 1 < sentences.count ? sentences[k + 1] : ns.length
                return (masked as NSString).substring(with: NSRange(location: sentences[k], length: end - sentences[k]))
            }
            for (number, quote) in quotes.enumerated() {
                let at = quote.range.location
                let inSentence = here.filter { sentence(mentions[$0].range.location) == sentence(at) }
                var chosen = inSentence.last { mentions[$0].range.location < at }
                // A citation after: only for the quotation just before it ("“A” … “B” per Ohpen" is B's).
                if chosen == nil, let after = inSentence.first(where: { mentions[$0].range.location > at }),
                   number + 1 >= quotes.count || quotes[number + 1].range.location > mentions[after].range.location {
                    chosen = after
                }
                // A citation in an earlier sentence: only where this one says a judge said it ("Coulson LJ added:"),
                // not a rule, a clause or a letter quoted after a case has been cited.
                if chosen == nil, inSentence.isEmpty,
                   sentenceText(at).range(of: judgeSays, options: .regularExpression) != nil {
                    chosen = here.last { mentions[$0].range.location < at }
                }
                guard let chosen else { continue }
                // A quotation before its sentence's citation, with a reference of its own between ("“private
                // papers of the company” for “its rival” [140]"), quotes the evidence, not the authority.
                let owned = mentions[chosen].range.location
                // (Not a citation inside the quotation itself: the quotation is then the judgment's own words.)
                if owned > NSMaxRange(quote.range) {
                    let between = NSRange(location: NSMaxRange(quote.range), length: owned - NSMaxRange(quote.range))
                    if bracketed.firstMatch(in: masked as String, range: between) != nil { continue }
                }
                owner[chosen, default: []].append(quote.text)
            }
            for (position, mention) in here.enumerated() {
                let start = mentions[mention].range.location
                let end = position + 1 < here.count ? mentions[here[position + 1]].range.location : ns.length
                // The part of the paragraph that's this mention's: from it to the next. Pinpoints before the first
                // mention are no case's: a reference to the evidence ("[255]"), more often than not.
                let from = start
                var segment = NSRange(location: from, length: end - from)
                // Pinpoints after another court's judgment is named ("endorsed by the Court of Appeal at [38]") are
                // that judgment's, which isn't this citation.
                if let other = otherCourt.firstMatch(in: masked as String, range: segment) {
                    segment.length = other.range.location - segment.location
                }
                var pins: [ClosedRange<Int>] = []
                for pattern in [bracketed, worded] {
                    for match in pattern.matches(in: masked as String, range: segment) {
                        // A number in brackets straight after another number is a reference to the evidence
                        // ("Jones 1 §§12.1–12.2 [140]"), not a paragraph of the judgment.
                        let before = ns.substring(to: match.range.location).trimmingCharacters(in: .whitespaces)
                        if pattern === bracketed, before.last?.isNumber == true { continue }
                        // And one after an ordinary word ("the draft Order [235]") is a page of the bundle: a
                        // pinpoint is introduced ("at [35]", "([45])", "[50]–[55]" in a list, "“…” [2]", "[92]:").
                        if pattern === bracketed, !introduced(match.range, in: masked as NSString) { continue }
                        // In a later sentence, only where it says who said it ("He went on at [47]", "Coulson LJ
                        // added [92]:"): "The draft Order is at [235]" is the bundle's.
                        if sentence(match.range.location) != sentence(start),
                           sentenceText(match.range.location).range(of: judgeSays, options: .regularExpression) == nil {
                            continue
                        }
                        guard let a = Int(ns.substring(with: match.range(at: 1))) else { continue }
                        let b = match.range(at: 2).location == NSNotFound ? a : Int(ns.substring(with: match.range(at: 2))) ?? a
                        pins.append(min(a, b)...max(a, b))
                    }
                }
                // A short mention's own pinpoint is in its written words, which aren't masked.
                if mentions[mention].shortForm {
                    let own = mentions[mention].range
                    for pattern in [bracketed, worded] {
                        for match in pattern.matches(in: paragraph.text, range: own) {
                            guard let a = Int(ns.substring(with: match.range(at: 1))) else { continue }
                            let b = match.range(at: 2).location == NSNotFound ? a : Int(ns.substring(with: match.range(at: 2))) ?? a
                            pins.append(min(a, b)...max(a, b))
                        }
                    }
                }
                var seen = Set<ClosedRange<Int>>()
                mentions[mention].pinpoints = pins.filter { seen.insert($0).inserted }
                    .sorted { $0.lowerBound < $1.lowerBound }
                mentions[mention].quotes = owner[mention] ?? []
            }
            lastWithCitation = here.last
        }
    }

    /// The sentence a place is in, roughly: from the full stop before to the one after.
    static func sentenceAround(_ location: Int, in ns: NSString) -> String {
        let starts = sentenceStarts(ns as String)
        let start = starts.last { $0 <= location } ?? 0
        let end = starts.first { $0 > location } ?? ns.length
        return ns.substring(with: NSRange(location: start, length: end - start))
    }

    /// Where each sentence starts, in text whose quotations are blanked: after ". ", "? " or "! " and a capital or
    /// an opening bracket, unless the full stop ends "v.", "Ltd." and the like.
    static func sentenceStarts(_ text: String) -> [Int] {
        let ns = text as NSString
        var starts = [0]
        let pattern = try! NSRegularExpression(pattern: "(\\S*)[.?!]\\)?\\s+(?=[A-Z(“\"‘\\[])")
        let abbreviations: Set<String> = ["v", "vs", "ltd", "co", "no", "nos", "para", "paras", "p", "pp", "cf", "e.g",
                                          "i.e", "eg", "ie", "st", "mr", "mrs", "ms", "dr", "art", "s", "ss", "reg",
                                          "inc", "bros", "corp", "plc", "op", "cit", "ibid", "id", "fn", "ch", "vol"]
        for match in pattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let word = ns.substring(with: match.range(at: 1)).lowercased()
                .trimmingCharacters(in: CharacterSet(charactersIn: "([*"))
            if abbreviations.contains(word) { continue }
            starts.append(NSMaxRange(match.range))
        }
        return starts
    }

    /// The citation itself within a mention (its years and numbers aren't pinpoints); a short mention keeps all.
    private static func citationPart(_ mention: Citing, _ ns: NSString) -> NSRange {
        if mention.shortForm { return NSRange(location: mention.range.location, length: 0) }
        let r = ns.range(of: mention.written, range: mention.range)
        return r.location == NSNotFound ? mention.range : r
    }
}
