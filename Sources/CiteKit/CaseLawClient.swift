import Foundation

/// Where Find Case Law's answers come from: the site, or files standing in for it (tests and probes, so they never
/// reach the web).
public protocol CaseLawSource: Sendable {
    /// GET `path` ("uksc/2021/29/data.xml", "atom.xml") with `query`: the status and the body.
    func get(_ path: String, query: [URLQueryItem]) async throws -> (status: Int, data: Data)
}

/// The site itself. It says "CiteChecker" and nothing about the user.
public struct LiveCaseLaw: CaseLawSource {
    public static let base = URL(string: "https://caselaw.nationalarchives.gov.uk/")!
    let session: URLSession

    public init(session: URLSession = .shared) { self.session = session }

    public func get(_ path: String, query: [URLQueryItem]) async throws -> (status: Int, data: Data) {
        var parts = URLComponents(url: Self.base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { parts.queryItems = query }
        var request = URLRequest(url: parts.url!, timeoutInterval: 30)
        request.setValue("CiteChecker", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    }
}

/// Files in a folder standing in for the site: "uksc/2021/29/data.xml" is `uksc_2021_29.xml`; a search for a
/// citation is `atom_` and its slug's file name (`atom_uksc_2017_67.xml`); a search by party from a year is
/// `party_<word>_<year>.xml`; a judgment's PDF is its slug's file name with `.pdf`. Anything else is a 404.
public struct FixtureCaseLaw: CaseLawSource {
    let folder: URL
    public init(folder: URL) { self.folder = folder }

    public static func fileName(slug: String) -> String { slug.replacingOccurrences(of: "/", with: "_") + ".xml" }

    public func get(_ path: String, query: [URLQueryItem]) async throws -> (status: Int, data: Data) {
        var name: String?
        if path.hasSuffix("/data.xml") {
            name = Self.fileName(slug: String(path.dropLast("/data.xml".count)))
        } else if path.hasSuffix("/data.pdf") {
            name = String(Self.fileName(slug: String(path.dropLast("/data.pdf".count))).dropLast(4)) + ".pdf"
        } else if path == "atom.xml", let asked = query.first(where: { $0.name == "query" })?.value,
                  let citation = NeutralCitation.parse(asked) {
            name = "atom_" + Self.fileName(slug: citation.slug)
        } else if path == "atom.xml", let party = query.first(where: { $0.name == "party" })?.value,
                  let from = query.first(where: { $0.name == "from_date_2" })?.value {
            name = "party_\(party.lowercased())_\(from).xml"
        }
        guard let name, let data = try? Data(contentsOf: folder.appendingPathComponent(name)) else { return (404, Data()) }
        return (200, data)
    }
}

/// Finds and fetches judgments by neutral citation, gently: one request a second, a 429 or
/// a server's error tried again after a wait, and each judgment kept for 30 days so a skeleton checked again costs
/// nothing. Ported from legalfrog's `resolveCitation`, `fetchCaseXml` and rate-limited queue.
public actor CaseLawClient {
    public enum Lookup: Sendable, Equatable {
        case found(Judgment)
        /// Not on Find Case Law (which doesn't hold every judgment).
        case notFound
        /// Couldn't ask: offline, or the site kept failing.
        case failed(String)
    }

    let source: CaseLawSource
    let cache: URL?
    let spacing: Duration
    let backoff: Duration
    let maxAge: TimeInterval
    private var nextSlot: ContinuousClock.Instant?
    /// How many requests went to the source (for tests: a second run from the cache makes none).
    public private(set) var requests = 0

    public init(source: CaseLawSource = LiveCaseLaw(), cache: URL?, spacing: Duration = .seconds(1),
                backoff: Duration = .seconds(2), maxAge: TimeInterval = 30 * 24 * 3600) {
        self.source = source
        self.cache = cache
        self.spacing = spacing
        self.backoff = backoff
        self.maxAge = maxAge
    }

    public func judgment(for citation: NeutralCitation) async -> Lookup {
        if let held = held(citation) { return .found(held) }
        do {
            // Where judgments with this citation have been kept; the judgment must carry the citation.
            let needsDivision = citation.division == nil && citation.court.first?.uppercased() == "EWHC"
            if !needsDivision, let (judgment, data) = try await fetch(slug: citation.slug),
               NeutralCitation.key(judgment.citation) == citation.key {
                keep(data, slug: judgment.slug, for: citation)
                return .found(judgment)
            }
            // Otherwise the search, and only an entry whose own neutral citation is this one: never the "closest".
            var query = [URLQueryItem(name: "query", value: "\"\(citation.text)\""),
                         URLQueryItem(name: "per_page", value: "50")]
            if !needsDivision { query.append(URLQueryItem(name: "court", value: citation.courtCode)) }
            let (status, data) = try await request("atom.xml", query)
            guard status == 200 else { return status == 404 ? .notFound : .failed("Find Case Law answered \(status)") }
            // A High Court citation without its division ("[2022] EWHC 1595") matches the one with it.
            for entry in AtomFeed.identifiers(data) where NeutralCitation.key(entry.citation) == citation.key
                || (NeutralCitation.parse(entry.citation).map { citation.sameButDivision($0) } ?? false) {
                if let (judgment, data) = try await fetch(slug: entry.slug) {
                    keep(data, slug: judgment.slug, for: citation)
                    return .found(judgment)
                }
            }
            return .notFound
        } catch let error as URLError {
            return .failed(error.code == .notConnectedToInternet || error.code == .networkConnectionLost
                ? "offline" : error.localizedDescription)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    public enum PDFFailure: Error, LocalizedError, Equatable {
        case notGiven(Int)
        case notPDF

        public var errorDescription: String? {
            switch self {
            case .notGiven(let status): "Find Case Law didn't give its PDF (\(status))"
            case .notPDF: "What Find Case Law gave wasn't a PDF"
            }
        }
    }

    /// A judgment as a PDF: the court's own, or one Find Case Law makes from its text where the court
    /// gave none. One at a time, in the queue like the rest: "downloading judgments one at a time as you need them".
    public func pdf(of judgment: Judgment) async throws -> Data {
        let (status, data) = try await request(judgment.slug + "/data.pdf", [])
        guard status == 200 else { throw PDFFailure.notGiven(status) }
        guard data.starts(with: Data("%PDF".utf8)) else { throw PDFFailure.notPDF }
        return data
    }

    /// Judgments a law report citation could be: found by a party's word (Find Case Law's `party`
    /// search, the rarest-looking word of each side in turn) in `years`, kept only where both sides of the name
    /// match. At most three are fetched; failing to ask is `nil`.
    public func judgments(named name: String, years: ClosedRange<Int>) async -> [Judgment]? {
        let sides = CaseName.sides(name).map(CaseName.words).filter { !$0.isEmpty }
        guard sides.count >= 2 else { return [] }
        var seen = Set<String>()
        var found: [Judgment] = []
        do {
            for side in sides.prefix(2) {
                guard let word = CaseName.searchWord(side) else { continue }
                let (status, data) = try await request("atom.xml", [
                    URLQueryItem(name: "party", value: word),
                    URLQueryItem(name: "from_date_2", value: "\(years.lowerBound)"),
                    URLQueryItem(name: "to_date_2", value: "\(years.upperBound)"),
                    URLQueryItem(name: "per_page", value: "50"),
                ])
                guard status == 200 else { if status == 404 { continue }; return nil }
                for entry in AtomFeed.entries(data) where !seen.contains(entry.slug) {
                    seen.insert(entry.slug)
                    guard CaseName.compare(cited: name, judgment: entry.title) == .same, found.count < 3,
                          let (judgment, _) = try await fetch(slug: entry.slug) else { continue }
                    found.append(judgment)
                }
                if !found.isEmpty { break }
            }
            return found
        } catch {
            return nil
        }
    }

    private func fetch(slug: String) async throws -> (Judgment, Data)? {
        guard slug.range(of: "^[a-z0-9][a-z0-9/.-]*$", options: .regularExpression) != nil, !slug.contains("//") else {
            return nil
        }
        let (status, data) = try await request(slug + "/data.xml", [])
        guard status == 200, let judgment = try? JudgmentXML.parse(data, slug: slug) else { return nil }
        return (judgment, data)
    }

    /// One request, in its turn, tried again up to three times after a 429, a server's error or a dropped line.
    private func request(_ path: String, _ query: [URLQueryItem]) async throws -> (status: Int, data: Data) {
        var attempt = 0
        while true {
            await turn()
            requests += 1
            do {
                let answer = try await source.get(path, query: query)
                if answer.status == 429 || answer.status >= 500, attempt < 3 {
                    attempt += 1
                    try await Task.sleep(for: backoff * (1 << (attempt - 1)))
                    continue
                }
                return answer
            } catch let error as URLError where attempt < 3 && error.code != .notConnectedToInternet {
                attempt += 1
                try await Task.sleep(for: backoff * (1 << (attempt - 1)))
            }
        }
    }

    private func turn() async {
        let clock = ContinuousClock()
        let now = clock.now
        let slot = max(now, nextSlot ?? now)
        nextSlot = slot + spacing
        if slot > now { try? await Task.sleep(until: slot, clock: clock) }
    }

    // MARK: The cache

    private func files(_ citation: NeutralCitation) -> (xml: URL, slug: URL)? {
        guard let cache else { return nil }
        return (cache.appendingPathComponent(citation.key + ".xml"), cache.appendingPathComponent(citation.key + ".slug"))
    }

    private func held(_ citation: NeutralCitation) -> Judgment? {
        guard let files = files(citation),
              let date = (try? files.xml.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
              Date().timeIntervalSince(date) < maxAge,
              let data = try? Data(contentsOf: files.xml),
              let slug = try? String(contentsOf: files.slug, encoding: .utf8) else { return nil }
        return try? JudgmentXML.parse(data, slug: slug)
    }

    private func keep(_ data: Data, slug: String, for citation: NeutralCitation) {
        guard let files = files(citation) else { return }
        try? FileManager.default.createDirectory(at: files.xml.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: files.xml, options: .atomic)
        try? slug.write(to: files.slug, atomically: true, encoding: .utf8)
    }

    /// Everything held, deleted (Settings).
    public static func empty(_ cache: URL) {
        try? FileManager.default.removeItem(at: cache)
    }
}
