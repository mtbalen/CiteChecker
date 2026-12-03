import Foundation

/// A document's date and title as its file name gives them: "2024-03-14 Letter to Oakridge.pdf" is a letter of 14
/// March 2024. Bundles list their documents by both, and names suggested from what a document says begin with its date.
/// Dates are read the English way: 03/04/2024 is 3 April.
public enum DocumentDate {
    /// A day, without a time or a time zone: a letter is dated 14 March wherever it's read.
    public struct Day: Comparable, Hashable, Sendable, CustomStringConvertible {
        public let year: Int
        public let month: Int
        public let day: Int

        /// Nil for a day that doesn't exist (31 February).
        public init?(year: Int, month: Int, day: Int) {
            guard (1...12).contains(month), (1...31).contains(day), (1000...2999).contains(year),
                  day <= Self.days(in: month, of: year) else { return nil }
            (self.year, self.month, self.day) = (year, month, day)
        }

        /// A day as typed ("14 March 2024", "14/3/24", "2024-03-14"); nil when there isn't one, or it isn't all.
        public init?(_ text: String) {
            let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let found = DocumentDate.find(in: text), found.range == text.startIndex..<text.endIndex else { return nil }
            self = found.day
        }

        public static func < (a: Day, b: Day) -> Bool { (a.year, a.month, a.day) < (b.year, b.month, b.day) }

        /// "14 March 2024".
        public var description: String { formatted(.long) }

        public func formatted(_ style: Style) -> String {
            switch style {
            case .long: "\(day) \(DocumentDate.months[month - 1]) \(year)"
            case .short: "\(day) \(DocumentDate.months[month - 1].prefix(3)) \(year)"
            case .numeric: String(format: "%02d.%02d.%04d", day, month, year)
            case .iso: String(format: "%04d-%02d-%02d", year, month, day)
            }
        }

        public enum Style: String, CaseIterable, Sendable {
            /// 14 March 2024
            case long
            /// 14 Mar 2024
            case short
            /// 14.03.2024
            case numeric
            /// 2024-03-14: sorts by date as a file name.
            case iso
        }

        static func days(in month: Int, of year: Int) -> Int {
            switch month {
            case 2: (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 ? 29 : 28
            case 4, 6, 9, 11: 30
            default: 31
            }
        }
    }

    static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September",
                         "October", "November", "December"]

    /// The date in a file's name, and the name without it (or its extension, or a number in front that only kept the
    /// files in order: "03 Reply" is "Reply"). Nil date when there's none; the title is then the name, so tidied.
    /// A folder's name has no extension to take off (`hasExtension: false`): "Version 2.1" stays so.
    public static func read(_ fileName: String, hasExtension: Bool = true) -> (day: Day?, title: String) {
        var name = fileName
        let ext = (name as NSString).pathExtension
        if hasExtension, !ext.isEmpty, ext.count <= 5, !ext.contains(" ") { name = (name as NSString).deletingPathExtension }
        let found = find(in: name)
        if let found { name.replaceSubrange(found.range, with: " ") }
        return (found?.day, tidy(name))
    }

    /// The first date in `text`, and where it is.
    public static func find(in text: String) -> (day: Day, range: Range<String.Index>)? {
        let whole = NSRange(text.startIndex..., in: text)
        var best: (day: Day, range: Range<String.Index>)?
        for (pattern, make) in patterns {
            for match in pattern.matches(in: text, range: whole) {
                let part = { (index: Int) -> Substring? in Range(match.range(at: index), in: text).map { text[$0] } }
                guard let day = make(part), let range = Range(match.range, in: text) else { continue }
                if best == nil || range.lowerBound < best!.range.lowerBound { best = (day, range) }
                break
            }
        }
        return best
    }

    /// Separators and ordering numbers off the ends, spaces made single.
    static func tidy(_ name: String) -> String {
        var text = name.replacingOccurrences(of: "_", with: " ")
        // "01 ", "1. ", "3 - ", "A1 " in front, when words follow.
        if let number = text.range(of: #"^\s*[A-Za-z]?\d{1,3}[.)]?\s*[-–.]?\s+(?=\p{L})"#, options: .regularExpression) {
            text.removeSubrange(number)
        }
        // Brackets the date was all of: "(dated 2 Nov 2025)" left "(dated )".
        text = text.replacingOccurrences(of: #"[(\[]\s*(?:dated|of|on)?\s*[)\]]"#, with: " ",
                                         options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        let edges = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "-–—_.,;:()[]"))
        return text.trimmingCharacters(in: edges)
    }

    private static func month(_ name: Substring) -> Int? {
        let lower = name.lowercased()
        guard lower.count >= 3 else { return nil }
        return months.firstIndex { $0.lowercased().hasPrefix(lower.prefix(3)) && $0.lowercased().hasPrefix(lower) }
            .map { $0 + 1 }
            ?? (lower == "sept" ? 9 : nil)
    }

    private static func year(_ text: Substring) -> Int? {
        guard let value = Int(text) else { return nil }
        // Two figures: this century up to ten years ahead, else the last.
        if text.count == 2 {
            let now = Calendar(identifier: .gregorian).component(.year, from: Date()) % 100
            return value <= now + 10 ? 2000 + value : 1900 + value
        }
        return value
    }

    private static let monthWord = #"(Jan(?:uary)?|Feb(?:ruary)?|Mar(?:ch)?|Apr(?:il)?|May|June?|July?|Aug(?:ust)?|Sep(?:t(?:ember)?)?|Oct(?:ober)?|Nov(?:ember)?|Dec(?:ember)?)\.?"#

    /// Most particular first: a date written out, then figures with the year first, then the day first.
    nonisolated(unsafe) private static let patterns: [(NSRegularExpression, ((Int) -> Substring?) -> Day?)] = {
        func regex(_ pattern: String) -> NSRegularExpression {
            try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        }
        let words = regex(#"(?<![\p{L}\d])(\d{1,2})(?:st|nd|rd|th)?\s+"# + monthWord + #",?\s+(\d{4})(?!\d)"#)
        let american = regex(#"(?<![\p{L}\d])"# + monthWord + #"\s+(\d{1,2})(?:st|nd|rd|th)?,?\s+(\d{4})(?!\d)"#)
        let yearFirst = regex(#"(?<!\d)((?:19|20)\d\d)([-._ ]?)(0[1-9]|1[0-2])\2(0[1-9]|[12]\d|3[01])(?!\d)"#)
        let dayFirst = regex(#"(?<!\d)(\d{1,2})([-./])(\d{1,2})\2(\d{4}|\d{2})(?!\d)"#)
        return [
            (words, { part in
                guard let d = part(1).flatMap({ Int($0) }), let m = part(2).flatMap(month),
                      let y = part(3).flatMap(year) else { return nil }
                return Day(year: y, month: m, day: d)
            }),
            (american, { part in
                guard let m = part(1).flatMap(month), let d = part(2).flatMap({ Int($0) }),
                      let y = part(3).flatMap(year) else { return nil }
                return Day(year: y, month: m, day: d)
            }),
            (yearFirst, { part in
                guard let y = part(1).flatMap({ Int($0) }), let m = part(3).flatMap({ Int($0) }),
                      let d = part(4).flatMap({ Int($0) }) else { return nil }
                return Day(year: y, month: m, day: d)
            }),
            (dayFirst, { part in
                guard let d = part(1).flatMap({ Int($0) }), let m = part(3).flatMap({ Int($0) }),
                      let y = part(4).flatMap(year) else { return nil }
                return Day(year: y, month: m, day: d)
            }),
        ]
    }()
}
