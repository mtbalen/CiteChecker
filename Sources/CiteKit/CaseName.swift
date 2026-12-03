import Foundation

/// Case names compared as a barrister would read them: "v", "v." and "vs" alike; "Ltd" and
/// "Limited", "&" and "and"; "& Anor", "& Ors" and the parties' roles dropped; "R (on the application of X) v Y"
/// as "R (X) v Y"; accents and punctuation aside.
public enum CaseName {
    public enum Verdict: Sendable, Equatable {
        /// Each side's main words are in the judgment's name.
        case same
        /// Only one side given, or only one side's words found: shortened, or worth a look.
        case partly
        /// Neither side's words are there: most likely another case's citation.
        case different
        /// No name was read in the skeleton.
        case unknown
    }

    /// Words that say nothing about which case it is.
    static let noise: Set<String> = ["v", "vs", "and", "the", "of", "ltd", "limited", "plc", "llp", "inc", "co",
                                     "company", "anor", "another", "ors", "others", "re", "in", "r", "on",
                                     "application", "ex", "parte", "respondent", "respondents", "appellant",
                                     "appellants", "claimant", "claimants", "defendant", "defendants", "a", "an",
                                     "matter", "for", "corporation", "corp", "group", "holdings", "uk", "llc",
                                     "petitioner", "applicant", "interested", "party", "parties", "intervener",
                                     "s", "de", "la", "le"]

    /// The sides of a name ("Smith v Jones" → ["Smith", "Jones"]); one side when there's no "v".
    public static func sides(_ name: String) -> [String] {
        // Find Case Law's names sometimes lose the space after "v" ("Hughes Jarvis Ltd vSearle").
        let spaced = name.replacingOccurrences(of: "\\bv(?=[A-Z])", with: "v ", options: .regularExpression)
        let parts = spaced.components(separatedBy: try! NSRegularExpression(pattern: "\\s+(?:v|vs)\\.?\\s+"))
        return parts.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// A side's words of note: folded, lower case, without noise or a citation.
    public static func words(_ side: String) -> [String] {
        var text = side.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_GB"))
        text = text.replacingOccurrences(of: "\\[\\d{4}\\].*$", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "&", with: " and ")
        let words = text.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return words.filter { !noise.contains($0) && !($0.count == 1 && $0.first?.isLetter == true) }
    }

    /// Words too common to find a case by.
    static let common: Set<String> = ["secretary", "state", "department", "council", "borough", "county", "city",
                                      "district", "commissioners", "revenue", "customs", "bank", "insurance",
                                      "services", "home", "health", "trust", "national", "international", "royal",
                                      "london", "england", "british", "united", "kingdom", "properties", "property",
                                      "developments", "construction", "investments", "management", "solutions",
                                      "chief", "constable", "police", "hmrc", "minister", "justice", "attorney",
                                      "general", "director", "public", "prosecutions", "mayor", "authority"]

    /// The word of a side to search for it by: its first of four letters or more that isn't common ("Hughes" for
    /// "Hughes Jarvis Ltd", "Miller" for "R (Miller)", "Triple" for "Triple Point Technology, Inc"), else its longest.
    public static func searchWord(_ words: [String]) -> String? {
        words.first { !common.contains($0) && $0.count >= 4 && !$0.allSatisfy(\.isNumber) }
            ?? words.max { $0.count < $1.count }
    }

    public static func compare(cited: String, judgment: String) -> Verdict {
        let citedSides = sides(cited).map(words).filter { !$0.isEmpty }
        guard !citedSides.isEmpty else { return .unknown }
        let theirs = Set(sides(judgment).flatMap(words))
        guard !theirs.isEmpty else { return .unknown }
        // A side matches when most of its words (at least one) are in the judgment's name.
        let matches = citedSides.map { side -> Bool in
            let found = side.filter { theirs.contains($0) }
            return found.count * 2 >= side.count && !found.isEmpty
        }
        let any = citedSides.contains { side in side.contains { theirs.contains($0) } }
        if citedSides.count >= 2, matches.allSatisfy({ $0 }) { return .same }
        if !any { return .different }
        return .partly
    }
}

/// The words of a quotation compared with a judgment's:
/// case, spacing, curly quotes, dashes and punctuation aside. An ellipsis, or words in square brackets (an editor's
/// change), splits it into pieces found in order; "[t]he" is "the".
public enum QuoteMatch {
    /// Letters and numbers only, lower case, one space between words.
    public static func normal(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_GB"))
        var out = ""
        var space = true
        for character in folded {
            if character.isLetter || character.isNumber {
                out.append(character)
                space = false
            } else if character == "'" || character == "’" || character == "‘" {
                continue
            } else if !space {
                out.append(" ")
                space = true
            }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// The quotation's pieces, each to be found in order.
    public static func pieces(_ quote: String) -> [String] {
        var text = quote
        // One letter in brackets is a change of case: kept as the letter.
        text = text.replacingOccurrences(of: "\\[([A-Za-z])\\]", with: "$1", options: .regularExpression)
        text = text.replacingOccurrences(of: "\\((?:emphasis|underlining|italics)[^)]*\\)", with: "",
                                         options: [.regularExpression, .caseInsensitive])
        let splitter = try! NSRegularExpression(pattern: "\\.\\s*\\.\\s*\\.|…|\\[[^\\]]*\\]")
        return text.components(separatedBy: splitter).map(normal).filter { !$0.isEmpty }
    }

    /// Whether the quotation is in `text`, its pieces in order.
    public static func found(_ quote: String, in text: String) -> Bool {
        let pieces = pieces(quote)
        guard !pieces.isEmpty else { return false }
        let hay = " " + normal(text) + " "
        var at = hay.startIndex
        for piece in pieces {
            // Whole words only: "act" isn't found in "fact".
            guard let r = hay.range(of: " " + piece + " ", range: at..<hay.endIndex) else { return false }
            at = hay.index(before: r.upperBound)
        }
        return true
    }

    /// How much of the quotation's words a text has, in order (0 to 1), and which of the quotation's words it
    /// lacks: for "found with a word or two changed" and the nearest passage.
    public static func closeness(_ quote: String, to text: String) -> (score: Double, missing: [String]) {
        let q = pieces(quote).joined(separator: " ").split(separator: " ").map(String.init)
        let t = normal(text).split(separator: " ").map(String.init)
        guard !q.isEmpty, !t.isEmpty else { return (0, q) }
        // Longest common subsequence of words, keeping which of the quotation's words were matched.
        var table = Array(repeating: Array(repeating: 0, count: t.count + 1), count: q.count + 1)
        for i in stride(from: q.count - 1, through: 0, by: -1) {
            for j in stride(from: t.count - 1, through: 0, by: -1) {
                table[i][j] = q[i] == t[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
            }
        }
        var missing: [String] = []
        var i = 0, j = 0
        while i < q.count {
            if j < t.count, q[i] == t[j] { i += 1; j += 1 }
            else if j < t.count, table[i][j + 1] >= table[i + 1][j] { j += 1 }
            else { missing.append(q[i]); i += 1 }
        }
        return (Double(table[0][0]) / Double(q.count), missing)
    }
}

extension String {
    /// Pieces of the string between matches of `pattern`.
    func components(separatedBy pattern: NSRegularExpression) -> [String] {
        let ns = self as NSString
        var out: [String] = []
        var at = 0
        for match in pattern.matches(in: self, range: NSRange(location: 0, length: ns.length)) {
            out.append(ns.substring(with: NSRange(location: at, length: match.range.location - at)))
            at = NSMaxRange(match.range)
        }
        out.append(ns.substring(from: at))
        return out
    }
}
