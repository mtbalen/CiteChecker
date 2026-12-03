import Foundation

/// A neutral citation ("[2019] EWCA Civ 1234", "[2024] EWHC 1234 (TCC)"): the year, the court as written with its
/// division, and the number. Find Case Law files judgments by them.
public struct NeutralCitation: Hashable, Sendable, Codable {
    public var year: Int
    /// The court's parts as cited: ["EWCA", "Civ"], ["EWHC"], ["UKSC"].
    public var court: [String]
    public var number: Int
    /// The bracketed division after the number: "TCC", "Comm", "LC".
    public var division: String?

    public init(year: Int, court: [String], number: Int, division: String? = nil) {
        self.year = year
        self.court = court
        self.number = number
        self.division = division
    }

    /// As it's written: "[2024] EWHC 1234 (TCC)".
    public var text: String {
        "[\(year)] " + court.joined(separator: " ") + " \(number)" + (division.map { " (\($0))" } ?? "")
    }

    /// For comparing two writings of one citation: spaces, brackets and case aside.
    public var key: String { Self.key(text) }

    /// The same citation but for a division the skeleton left out: "[2022] EWHC 1595" and "[2022] EWHC 1595 (TCC)".
    public func sameButDivision(_ other: NeutralCitation) -> Bool {
        division == nil && year == other.year && number == other.number
            && court.map { $0.uppercased() } == other.court.map { $0.uppercased() }
    }

    public static func key(_ text: String) -> String {
        text.uppercased().filter { $0.isLetter || $0.isNumber }
    }

    /// Where Find Case Law has kept judgments with this citation since before April 2025, and still answers for
    /// newer ones: "ewhc/tcc/2024/1234". Only tried, never trusted: the judgment fetched must carry this citation.
    public var slug: String {
        let parts = (court + (division.map { [$0] } ?? [])).map { $0.lowercased() }
        return (parts + ["\(year)", "\(number)"]).joined(separator: "/")
    }

    /// The court's code as Find Case Law's search takes it: "ewca/civ", "ewhc/tcc", "uksc".
    public var courtCode: String {
        (court + (division.map { [$0] } ?? [])).map { $0.lowercased() }.joined(separator: "/")
    }

    /// The first year a court gave neutral citations: before it, a citation in its name can't be real. The Court of
    /// Appeal, the House of Lords, the Privy Council and the Administrative Court began in 2001, the rest of the High
    /// Court in 2002, the Supreme Court in 2009 (it didn't sit before), the Upper Tribunal in 2008.
    public var firstYear: Int? {
        switch court.first?.uppercased() {
        case "EWCA", "UKHL", "UKPC": return 2001
        case "EWHC": return division?.lowercased() == "admin" ? 2001 : 2002
        case "UKSC": return 2009
        case "UKUT": return 2008
        default: return nil
        }
    }

    /// Courts whose neutral citations CiteChecker knows. Each is a run of words before the number.
    static let courts = ["UKSC", "UKPC", "UKHL", "EWCA Civ", "EWCA Crim", "EWHC", "UKUT", "UKFTT", "UKEAT", "EAT",
                         "EWFC", "EWCOP", "UKIPTrib", "EWCC", "UKAIT"] + elsewhere

    /// Courts outside England and Wales (Northern Ireland, Scotland, Ireland): recognised, but not on Find Case Law.
    static let elsewhere = ["NIQB", "NICA", "NICh", "NIKB", "NIFam", "NICC", "CSOH", "CSIH", "HCJAC", "IESC", "IEHC",
                            "IECA"]

    /// Not a court of England and Wales, so not on Find Case Law.
    public var elsewhere: Bool { Self.elsewhere.contains(court.first ?? "") }
    /// Divisions written in brackets after the number.
    static let divisions = ["Admin", "Admlty", "Ch", "Comm", "Costs", "Fam", "IPEC", "KB", "QB", "Mercantile", "Pat",
                            "TCC", "SCCO", "BP", "IAC", "LC", "AAC", "TC", "GRC", "B", "Lands"]

    /// Matches a neutral citation: year, court, number, and the division if it's one CiteChecker knows (so "(emphasis
    /// added)" after a citation isn't read as one).
    static let pattern: NSRegularExpression = {
        let courtPattern = Self.courts.map { $0.replacingOccurrences(of: " ", with: "\\s+") }.joined(separator: "|")
        let divisionPattern = Self.divisions.joined(separator: "|")
        return try! NSRegularExpression(
            pattern: "\\[\\s*(\\d{4})\\s*\\]\\s*(\(courtPattern))\\s+(\\d{1,5})(?:\\s*\\(\\s*(\(divisionPattern))\\s*\\))?(?![\\w])",
            options: [.caseInsensitive])
    }()

    /// Every neutral citation in `text`, with where it is.
    public static func all(in text: String) -> [(citation: NeutralCitation, range: NSRange)] {
        let ns = text as NSString
        return pattern.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            guard let year = Int(ns.substring(with: match.range(at: 1))),
                  let number = Int(ns.substring(with: match.range(at: 3))) else { return nil }
            let court = ns.substring(with: match.range(at: 2)).split(whereSeparator: \.isWhitespace).map { word in
                canonical(String(word), among: courts.flatMap { $0.split(separator: " ").map(String.init) })
            }
            let division = match.range(at: 4).location == NSNotFound ? nil
                : canonical(ns.substring(with: match.range(at: 4)), among: divisions)
            return (NeutralCitation(year: year, court: court, number: number, division: division), match.range)
        }
    }

    public static func parse(_ text: String) -> NeutralCitation? { all(in: text).first?.citation }

    /// A word as CiteChecker writes it ("Civ", "TCC"), whatever case it was typed in.
    private static func canonical(_ word: String, among known: [String]) -> String {
        known.first { $0.caseInsensitiveCompare(word) == .orderedSame } ?? word
    }
}

/// A law report citation ("[1990] 2 AC 605", "(1854) 9 Exch 341", "[2002] BLR 123"): found so it can be listed,
/// never checked here (Find Case Law has judgments, not reports).
public enum ReportCitation {
    /// The series CiteChecker recognises, as they're usually written.
    static let series = ["AC", "QB", "KB", "Ch", "Fam", "P", "WLR", "All ER \\(Comm\\)", "All ER", "Lloyd's Rep PN",
                         "Lloyd's Rep", "Lloyd’s Rep", "BLR", "Con LR", "Const LJ", "TCLR", "BCLC", "BCC", "Bus LR",
                         "CLC", "EMLR", "ICR", "IRLR", "P & CR", "EGLR", "EG", "HLR", "FSR", "RPC", "Cr App R",
                         "Crim LR", "Costs LR", "PNLR", "Exch", "HL Cas", "App Cas", "CB", "M & W", "QBD", "ChD",
                         "Ch D", "LR", "BPIR", "STC", "TC", "UKHRR", "EHRR", "Env LR", "JPL", "Lloyd's Rep IR",
                         "Build LR", "Constr LJ", "Con LJ", "WLUK", "IL Pr", "I\\.L\\.Pr", "CILL", "Arb LR",
                         "ArbLR", "Lloyd's Rep Plus", "BCLC", "PIQR", "Fam Law", "FLR", "WTLR", "Ch D", "CSOH",
                         "SLT", "SC", "NI"]

    static let pattern: NSRegularExpression = {
        let names = series.map { $0.replacingOccurrences(of: " ", with: "\\s*") }.joined(separator: "|")
        return try! NSRegularExpression(
            pattern: "[\\[(](\\d{4})[\\])]\\s+(?:Vol\\.?\\s*)?(?:\\d{1,3}\\s+)?(?:\(names))\\.?\\s+\\d{1,5}(?![\\w])",
            options: [])
    }()

    public static func all(in text: String) -> [NSRange] {
        pattern.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)).map(\.range)
    }

    /// Anything else shaped like a report: a year in brackets, perhaps a volume, capitalised letters for a series and
    /// a page ("[2024] CILL 3500", "(2019) 185 ConLR 1"). Found so a citation CiteChecker doesn't know isn't missed.
    static let shape = try! NSRegularExpression(
        pattern: "[\\[(](\\d{4})[\\])]\\s+(?:\\d{1,3}\\s+)?[A-Z][A-Za-z'’&.]*(?:\\s+[A-Z(][A-Za-z'’&.()]*){0,3}\\s+\\d{1,5}(?![\\w\\]])")

    public static func unknown(in text: String) -> [NSRange] {
        shape.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)).map(\.range)
    }
}
