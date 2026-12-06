import Foundation
import Testing
@testable import CiteKit

/// The authorities checker's logic, with no network: judgments and searches are saved fixtures from
/// Find Case Law (copied under the Open Justice Licence).
@Suite struct CitationTests {
    @Test func neutralCitationsAreRead() {
        let text = "See [2019] EWCA Civ 1234, [2024]  EWHC 99 (tcc) and [2021] UKSC 29 (emphasis added), [2020] ewhc 5 (Comm)."
        let found = NeutralCitation.all(in: text).map(\.citation)
        #expect(found.map(\.text) == ["[2019] EWCA Civ 1234", "[2024] EWHC 99 (TCC)", "[2021] UKSC 29",
                                      "[2020] EWHC 5 (Comm)"])
        #expect(found[1].slug == "ewhc/tcc/2024/99")
        #expect(found[0].courtCode == "ewca/civ")
        #expect(NeutralCitation.parse("[2021] UKUT 12 (LC)")?.slug == "ukut/lc/2021/12")
    }

    @Test func courtsBeforeNeutralCitationsAreKnown() {
        #expect(NeutralCitation.parse("[1999] EWCA Civ 1")!.firstYear == 2001)
        #expect(NeutralCitation.parse("[2001] EWHC 1 (Admin)")!.firstYear == 2001)
        #expect(NeutralCitation.parse("[2001] EWHC 1 (TCC)")!.firstYear == 2002)
        #expect(NeutralCitation.parse("[2005] UKSC 1")!.firstYear == 2009)
    }

    @Test func reportsAreFound() {
        let text = "Hadley v Baxendale (1854) 9 Exch 341 and Caparo v Dickman [1990] 2 AC 605; also [2002] BLR 123."
        #expect(ReportCitation.all(in: text).count == 3)
    }
}

@Suite struct ReaderTests {
    func read(_ texts: [String], italics: [[NSRange]] = []) -> [Citing] {
        CitationReader.read(texts.enumerated().map { index, text in
            SourceParagraph(place: "para \(index + 1)", text: text, italics: index < italics.count ? italics[index] : [])
        })
    }

    @Test func nameAndPinpointAndQuote() {
        let citings = read(["In Triple Point Technology, Inc v PTT Public Company Ltd [2021] UKSC 29 at [35], Lady Arden "
                            + "said that “the court should be slow to find that a party has given up a valuable right”."])
        #expect(citings.count == 1)
        let c = citings[0]
        #expect(c.name == "Triple Point Technology, Inc v PTT Public Company Ltd")
        #expect(c.pinpoints == [35...35])
        #expect(c.quotes == ["the court should be slow to find that a party has given up a valuable right"])
        #expect(c.place == "para 1")
    }

    @Test func leadInsAreNotTheName() {
        let c = read(["The Court of Appeal's decision in Hughes Jarvis Ltd v Searle [2019] EWCA Civ 1, paras 31-33."])[0]
        #expect(c.name == "Hughes Jarvis Ltd v Searle")
        #expect(c.pinpoints == [31...33])
    }

    @Test func italicsGiveTheName() {
        let text = "See also the authority Smith v Jones [2020] EWHC 5 (Comm)."
        let ns = text as NSString
        let c = read([text], italics: [[ns.range(of: "Smith"), ns.range(of: "Jones")]])[0]
        #expect(c.name == "Smith v Jones")
    }

    @Test func rangesAndListsOfPinpoints() {
        let c = read(["R (Miller) v Prime Minister [2019] UKSC 41 at [45]–[47] and [52]."])[0]
        #expect(c.name == "R (Miller) v Prime Minister")
        #expect(c.pinpoints == [45...47, 52...52])
    }

    @Test func shortFormsAndIbid() {
        let citings = read([
            "Hughes Jarvis Ltd v Searle [2019] EWCA Civ 1 at [30].",
            "As the court said in Hughes (above) at [36], the point is clear. Ibid, [37].",
        ])
        #expect(citings.count == 3)
        #expect(citings[1].shortForm && citings[1].citation?.text == "[2019] EWCA Civ 1")
        #expect(citings[1].pinpoints.contains(36...36))
        #expect(citings[2].shortForm && citings[2].pinpoints.contains(37...37))
    }

    @Test func blockQuoteBelongsToTheCitationBefore() {
        let paragraphs = [
            SourceParagraph(place: "para 4", text: "Lady Arden said in Triple Point Technology, Inc v PTT Public Company Ltd [2021] UKSC 29 at [35]:"),
            SourceParagraph(place: "para 5", text: "the court should be slow to find that a party has given up a valuable right", isQuote: true),
        ]
        let c = CitationReader.read(paragraphs)
        #expect(c.count == 1)
        #expect(c[0].quotes == ["the court should be slow to find that a party has given up a valuable right"])
    }

    @Test func reportAloneIsListedAndParallelReportTravels() {
        let citings = read(["Caparo Industries plc v Dickman [1990] 2 AC 605; and Robinson v Chief Constable of West "
                            + "Yorkshire Police [2018] UKSC 4, [2018] AC 736 at [21]."])
        #expect(citings.count == 2)
        #expect(citings[0].citation == nil && citings[0].report == "[1990] 2 AC 605")
        #expect(citings[0].name == "Caparo Industries plc v Dickman")
        #expect(citings[1].report == "[2018] AC 736")
        #expect(citings[1].pinpoints == [21...21])
        #expect(citings[1].name == "Robinson v Chief Constable of West Yorkshire Police")
    }

    @Test func crossReferencesInTheSkeletonAreNotPinpoints() {
        let c = read(["See para 12 above, and Hughes Jarvis Ltd v Searle [2019] EWCA Civ 1."])[0]
        #expect(c.pinpoints.isEmpty)
    }

    @Test func apostrophesDontEndQuotations() {
        let q = CitationReader.quotations(in: "He said ‘the parties’ intention is what counts here’ and left.")
        #expect(q.map(\.text) == ["the parties’ intention is what counts here"])
        #expect(CitationReader.quotations(in: "the “Contract” was").isEmpty)
    }
}

@Suite struct JudgmentTests {
    static func fixture(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "xml", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    @Test func tripleIsRead() throws {
        let j = try JudgmentXML.parse(Self.fixture("uksc_2021_29"), slug: "uksc/2021/29")
        #expect(j.name == "Triple Point Technology, Inc v PTT Public Company Ltd")
        #expect(j.citation == "[2021] UKSC 29")
        #expect(j.paragraphs.first?.number == 1)
        #expect(j.paragraphs.first?.text.hasPrefix("This is an appeal concerning a software contract") == true)
        #expect(!j.restarts)
        // Sub-paragraphs and quotations after 17 are 17's.
        let seventeen = try #require(j.paragraphs(numbered: 17).first)
        #expect(seventeen.text.contains("Warranties, Liabilities and Indemnification"))
        #expect(j.lastNumber ?? 0 > 100)
    }

    @Test func quotedNumbersAreNotTheJudgments() throws {
        let j = try JudgmentXML.parse(Self.fixture("ewca_civ_2019_1"), slug: "ewca/civ/2019/1")
        #expect(j.citation == "[2019] EWCA Civ 1")
        let numbers = j.paragraphs.map(\.number)
        #expect(numbers == Array(1...(numbers.last ?? 0)))
    }

    @Test func paragraphsInsideAndOutsideHeadingsAreAllRead() throws {
        // Sealion: paragraphs 1-93 sit inside headings' levels and 94-143 after them, at another depth.
        let sealion = try JudgmentXML.parse(Self.fixture("ewhc_comm_2012_50"), slug: "ewhc/comm/2012/50")
        #expect(sealion.lastNumber == 143)
        #expect(sealion.paragraphs(numbered: 141).first?.text.contains("Ferdinand Retzlaff") == true)
        let jerram = try JudgmentXML.parse(Self.fixture("ewhc_tcc_2011_1935"), slug: "ewhc/tcc/2011/1935")
        #expect(jerram.lastNumber == 91)
        #expect(!jerram.restarts)
    }

    @Test func numbersWrittenInTheTextAreRead() throws {
        // Try v Eton: most numbers marked up as "53)", some only in the text.
        let j = try JudgmentXML.parse(Self.fixture("ewhc_tcc_2003_60"), slug: "ewhc/tcc/2003/60")
        #expect(j.paragraphs(numbered: 53).first?.text.hasPrefix("Balfour Beatty considered") == true)
        // Paragraphs Find Case Law left inside the one before, numbered only in the text ("65)These are …").
        #expect(j.paragraphs(numbered: 65).first?.text.hasPrefix("These are clear instances") == true)
        let numbers = j.paragraphs.map(\.number)
        for n in [4, 5, 6, 7, 8, 9, 65, 66] { #expect(numbers.contains(n)) }
        #expect(numbers.filter { $0 > 6 } == Array(7...67))
    }

    @Test func atomIdentifiers() throws {
        let ids = AtomFeed.identifiers(try Self.fixture("atom_ewca_civ_2026_1375"))
        #expect(ids.contains { $0.citation == "[2026] EWCA Civ 1375" && $0.slug == "ewca/civ/2026/1375" })
    }
}

@Suite struct NameAndQuoteTests {
    @Test func names() {
        #expect(CaseName.compare(cited: "Hughes Jarvis Ltd v Searle", judgment: "Hughes Jarvis Ltd vSearle & Anor") == .same)
        #expect(CaseName.compare(cited: "Triple Point v PTT", judgment: "Triple Point Technology, Inc v PTT Public Company Ltd") == .same)
        #expect(CaseName.compare(cited: "R (on the application of Miller) v Secretary of State",
                                 judgment: "R (Miller) v Secretary of State for Exiting the European Union") == .same)
        #expect(CaseName.compare(cited: "Triple Point", judgment: "Triple Point Technology, Inc v PTT Public Company Ltd") == .partly)
        #expect(CaseName.compare(cited: "Smith v Jones", judgment: "Triple Point Technology, Inc v PTT Public Company Ltd") == .different)
        #expect(CaseName.compare(cited: "", judgment: "Anything") == .unknown)
        #expect(CaseName.compare(cited: "Café Société Ltd v Brown", judgment: "Cafe Societe Limited v Brown") == .same)
    }

    @Test func quotations() {
        let text = "The court should be slow to find that a party has given up a valuable right, said the judge."
        #expect(QuoteMatch.found("the court should be slow to find", in: text))
        #expect(QuoteMatch.found("[t]he court should be slow … a valuable right", in: text))
        #expect(QuoteMatch.found("The court should be slow to find that a party has given up a [valuable] right", in: text))
        #expect(!QuoteMatch.found("the court should be quick to find", in: text))
        #expect(!QuoteMatch.found("act", in: "a fact"))
        let close = QuoteMatch.closeness("the court should be quick to find that a party has given up a valuable right", to: text)
        #expect(close.score > 0.9 && close.missing == ["quick"])
    }
}

@Suite struct CheckTests {
    static let folder = Bundle.module.resourceURL!.appendingPathComponent("Fixtures")

    func client(cache: URL? = nil) -> CaseLawClient {
        CaseLawClient(source: FixtureCaseLaw(folder: Self.folder), cache: cache, spacing: .zero, backoff: .zero)
    }

    func citing(_ text: String) -> Citing {
        CitationReader.read([SourceParagraph(place: "para 1", text: text)])[0]
    }

    @Test func aGoodCitation() async {
        let c = citing("Triple Point Technology, Inc v PTT Public Company Ltd [2021] UKSC 29 at [1]: “This is an appeal "
                       + "concerning a software contract”.")
        let result = AuthorityCheck.check(c, await client().judgment(for: c.citation!))
        #expect(result.exists.mark == .ok)
        #expect(result.name.mark == .ok)
        #expect(result.paragraphs.mark == .ok)
        #expect(result.quotes.map(\.mark) == [.ok])
        #expect(result.worst == .ok)
    }

    @Test func fiveThingsWrong() async {
        let client = client()
        // A wrong name, a pinpoint past the end, a misquote, a quotation at another paragraph, an invented case.
        let wrongName = citing("Smith v Jones [2021] UKSC 29 at [1].")
        let pastEnd = citing("Triple Point v PTT [2021] UKSC 29 at [900].")
        let misquote = citing("Triple Point v PTT [2021] UKSC 29 at [1]: “This is an appeal concerning a hardware contract”.")
        let elsewhere = citing("Triple Point v PTT [2021] UKSC 29 at [3]: “This is an appeal concerning a software contract”.")
        let invented = citing("Brown v Green [2017] UKSC 67 at [4].")
        let j = await client.judgment(for: wrongName.citation!)
        #expect(AuthorityCheck.check(wrongName, j).name.mark == .wrong)
        #expect(AuthorityCheck.check(pastEnd, j).paragraphs.mark == .wrong)
        #expect(AuthorityCheck.check(pastEnd, j).paragraphs.note.contains("ends at"))
        #expect(AuthorityCheck.check(misquote, j).quotes.first?.mark == .look)
        #expect(AuthorityCheck.check(misquote, j).quotes.first?.note.contains("hardware") == true)
        #expect(AuthorityCheck.check(elsewhere, j).quotes.first?.note == "At [1], not [3]")
        let none = AuthorityCheck.check(invented, await client.judgment(for: invented.citation!))
        #expect(none.exists.mark == .look)
    }

    @Test func impossibleYear() {
        let c = citing("Smith v Jones [2005] UKSC 3.")
        #expect(AuthorityCheck.before(c)?.exists.mark == .wrong)
    }

    @Test func foundThroughTheSearch() async throws {
        // A source that has no judgment at the citation's own place, only through the search.
        struct Moved: CaseLawSource {
            let inner: FixtureCaseLaw
            func get(_ path: String, query: [URLQueryItem]) async throws -> (status: Int, data: Data) {
                if path == "ewca/civ/2026/1375/data.xml", query.isEmpty, Moved.first.swap(false) { return (404, Data()) }
                return try await inner.get(path, query: query)
            }
            final class Flag: @unchecked Sendable { var value = true; func swap(_ v: Bool) -> Bool { defer { value = v }; return value } }
            static let first = Flag()
        }
        let client = CaseLawClient(source: Moved(inner: FixtureCaseLaw(folder: Self.folder)), cache: nil,
                                   spacing: .zero, backoff: .zero)
        guard case .found(let j) = await client.judgment(for: NeutralCitation.parse("[2026] EWCA Civ 1375")!) else {
            Issue.record("not found")
            return
        }
        #expect(j.slug == "ewca/civ/2026/1375")
    }

    @Test func cacheMeansNoSecondRequest() async throws {
        let cache = FileManager.default.temporaryDirectory.appendingPathComponent("fern-authorities-\(UUID())")
        defer { try? FileManager.default.removeItem(at: cache) }
        let first = client(cache: cache)
        let citation = NeutralCitation.parse("[2021] UKSC 29")!
        _ = await first.judgment(for: citation)
        #expect(await first.requests == 1)
        let second = client(cache: cache)
        guard case .found = await second.judgment(for: citation) else { Issue.record("not held"); return }
        #expect(await second.requests == 0)
    }

    @Test func retriesAfterTooManyRequests() async {
        struct Busy: CaseLawSource {
            final class Count: @unchecked Sendable { var n = 0 }
            let count = Count()
            let inner: FixtureCaseLaw
            func get(_ path: String, query: [URLQueryItem]) async throws -> (status: Int, data: Data) {
                count.n += 1
                if count.n <= 2 { return (429, Data()) }
                return try await inner.get(path, query: query)
            }
        }
        let source = Busy(inner: FixtureCaseLaw(folder: Self.folder))
        let client = CaseLawClient(source: source, cache: nil, spacing: .zero, backoff: .milliseconds(1))
        guard case .found = await client.judgment(for: NeutralCitation.parse("[2021] UKSC 29")!) else {
            Issue.record("gave up")
            return
        }
        #expect(source.count.n == 3)
    }

    @Test func reportAndSummary() async {
        let c = citing("Smith v Jones [2021] UKSC 29 at [900].")
        let result = AuthorityCheck.check(c, await client().judgment(for: c.citation!))
        let markdown = AuthorityReport.markdown([result], skeleton: "Skeleton.docx")
        #expect(markdown.contains("✗ para 1: Smith v Jones [2021] UKSC 29 at [900]"))
        #expect(markdown.contains(AuthorityReport.attribution))
        #expect(AuthorityCheck.summary([result]).hasPrefix("1 citation, 1 authority: 1 name, 1 pinpoint"))
        let xml = AuthorityReport.documentXML([result], skeleton: "Skeleton.docx")
        #expect((try? XMLDocument(xmlString: xml)) != nil)
    }
}

/// Quotations go to the authority their own sentence cites, before or after them ("particular prejudice…" is
/// Electrical Waste's, cited at its sentence's end, not GS Woodland's in the sentence before).
@Suite struct QuoteAttributionTests {
    static let paragraph = "The court asks what “is perceived to offer the best course to ensure that the whole "
        + "matter is adjudicated as fairly, quickly and efficiently as possible”: Electrical Waste Recycling Group Ltd v "
        + "Philips Electronics UK Ltd [2012] EWHC 38 (Ch) at [5], applied in GS Woodland Court GP 1 Ltd v RGCM Ltd "
        + "[2026] EWHC 351 (TCC) at [50]. Among the factors is any “particular prejudice to one or other of the parties "
        + "(for example by delaying any ultimate award of compensation or damages)”, and whether a split would help "
        + "settlement (Electrical Waste at [5]–[6]). A split needs a clear justification: Jinxin Inc v Aser Media Pte "
        + "Ltd [2022] EWHC 2431 (Comm) at [23]."

    @Test func eachQuotationToItsOwnSentencesAuthority() async throws {
        let citings = CitationReader.read([SourceParagraph(place: "para 34.1", text: Self.paragraph)])
        #expect(citings.count == 4)
        let electrical = citings[0], woodland = citings[1], short = citings[2], jinxin = citings[3]
        #expect(electrical.quotes.first?.hasPrefix("is perceived to offer") == true)
        #expect(woodland.quotes.isEmpty)
        #expect(short.shortForm && short.quotes.first?.hasPrefix("particular prejudice") == true)
        #expect(short.pinpoints.contains(5...6))
        #expect(jinxin.quotes.isEmpty)
        let client = CaseLawClient(source: FixtureCaseLaw(folder: CheckTests.folder), cache: nil, spacing: .zero)
        let result = AuthorityCheck.check(short, await client.judgment(for: short.citation!))
        #expect(result.quotes.map(\.mark) == [.ok])
    }

    @Test func aQuotationBeforeItsCitationInTheSameSentence() {
        let citings = CitationReader.read([SourceParagraph(place: "para 1", text:
            "Smith v Jones [2021] UKSC 29 at [1] is the leading case. “A judgment is not a statute and is not to be "
            + "read as one”: Hughes Jarvis Ltd v Searle [2019] EWCA Civ 1 at [30].")])
        #expect(citings[0].quotes.isEmpty)
        #expect(citings[1].quotes.count == 1)
    }
}

/// Shapes from a real skeleton the checker first got wrong (3 December 2026), in sentences of our own.
@Suite struct RealSkeletonShapesTests {
    func read(_ texts: [String]) -> [Citing] {
        CitationReader.read(texts.enumerated().map { SourceParagraph(place: "para \($0 + 1)", text: $1) })
    }

    static let first = "Hughes Jarvis Ltd v Searle [2019] EWCA Civ 1 at [30] and Triple Point Technology, Inc v PTT "
        + "Public Company Ltd [2021] UKSC 29 at [1] are the authorities."

    @Test func aCaseNamedAgainWithoutAPinpointTakesItsQuotations() {
        let c = read([Self.first, "In Triple Point the court described “an appeal concerning a software contract” "
                      + "([1]); at [2] it went on. Hughes Jarvis Ltd v Searle [2019] EWCA Civ 1 is different ([31])."])
        let named = c.filter { $0.paragraph == 1 }
        #expect(named.count == 2)
        #expect(named[0].bareName && named[0].citation?.text == "[2021] UKSC 29")
        #expect(named[0].quotes == ["an appeal concerning a software contract"])
        #expect(named[0].pinpoints == [1...1, 2...2])
        #expect(named[1].pinpoints == [31...31] && named[1].quotes.isEmpty)
    }

    @Test func aNameAloneWithNothingOfItsOwnIsDropped() {
        let c = read([Self.first, "Triple Point Technology was a software company. The Hughes approach is settled."])
        #expect(c.filter { $0.paragraph == 1 }.isEmpty)
    }

    @Test func theNameAsADescriptionIsNotAMention() {
        let c = read(["Triple Point Technology, Inc v PTT Public Company Ltd [2021] UKSC 29 at [1] shows that the "
                      + "Hughes test was never meant to be “set in stone for all time”.", Self.first])
        #expect(c[0].quotes == ["set in stone for all time"])
    }

    @Test func anotherCourtsPinpointsAreNotTheCitations() {
        let c = read([Self.first, "Hughes established the point (at [30], confirmed at [31]–[32]; endorsed by the "
                      + "Court of Appeal at [38])."])
        let later = c.filter { $0.paragraph == 1 }
        #expect(later.count == 1 && later[0].pinpoints == [30...30, 31...32])
    }

    @Test func referencesToTheEvidenceAreNotPinpoints() {
        let c = read([Self.first, "Triple Point and Hughes (Jones 1 §§12.1–12.2 [140]).",
                      "Triple Point at [1] applies (see paragraph 10.2 above)."])
        #expect(c.filter { $0.paragraph == 1 }.allSatisfy { $0.pinpoints.isEmpty })
        #expect(c.filter { $0.paragraph == 2 }.first?.pinpoints == [1...1])
    }

    @Test func aQuotationOfARuleBeforeTheCitingSentenceIsNoCases() {
        let c = read(["The rule allows a stay where “there are special circumstances which render it inexpedient”. "
                      + "Hughes Jarvis Ltd v Searle [2019] EWCA Civ 1 at [30] applies it."])
        #expect(c[0].quotes.isEmpty)
    }

    @Test func aCitationInsideAQuotationDoesntCrash() {
        let c = read(["As the judge put it, “the test in Hughes Jarvis Ltd v Searle [2019] EWCA Civ 1 at [30] is "
                      + "well known and applies here”."])
        #expect(c.count == 1)
    }

    @Test func aQuotationOfTheEvidenceBeforeTheCitation() {
        let c = read(["An objection that the request sought “private papers of the company” for “its rival” [140], "
                      + "answered in Hughes Jarvis Ltd v Searle [2019] EWCA Civ 1 at [30]."])
        #expect(c[0].quotes.isEmpty && c[0].pinpoints == [30...30])
    }
}

/// Shapes from a second real skeleton (a PDF, 3 December 2026), in sentences of our own.
@Suite struct SecondSkeletonShapesTests {
    func read(_ texts: [String]) -> [Citing] {
        CitationReader.read(texts.enumerated().map { SourceParagraph(place: "para \($0 + 1)", text: $1) })
    }

    static let kajima = "In Kajima Construction Europe (UK) Ltd v Children’s Ark Partnership Ltd [2022] EWHC 1595; 203 Con LR "
        + "91, affirmed [2023] EWCA Civ 292; 207 Con LJ 10, at first instance Joanna Smith J said that “the relevant "
        + "authorities dealing with court proceedings support the proposition”."

    @Test func laterHistoryTakesNothingAndTheSecondPartyIsAShortName() throws {
        let c = read([Self.kajima,
                      "See Children’s Ark at [46] per Joanna Smith J.",
                      "On appeal, Coulson LJ in Children’s Ark said at [92] that the stay was usual."])
        try #require(c.count == 4)
        #expect(c[0].name == "Kajima Construction Europe (UK) Ltd v Children’s Ark Partnership Ltd")
        #expect(c[0].report == "203 Con LR 91" && c[0].quotes.count == 1)
        #expect(c[1].history && c[1].quotes.isEmpty && c[1].citation?.text == "[2023] EWCA Civ 292")
        #expect(c[2].shortForm && c[2].citation?.text == "[2022] EWHC 1595" && c[2].pinpoints == [46...46])
        #expect(c[3].citation?.text == "[2023] EWCA Civ 292")
    }

    @Test func aHighCourtCitationWithoutItsDivisionIsFound() async {
        let c = read([Self.kajima])[0]
        let client = CaseLawClient(source: FixtureCaseLaw(folder: CheckTests.folder), cache: nil, spacing: .zero)
        let result = AuthorityCheck.check(c, await client.judgment(for: c.citation!))
        #expect(result.judgment?.citation == "[2022] EWHC 1595 (TCC)")
        #expect(result.exists.mark == .look && result.exists.note.contains("lacks its division"))
        #expect(result.name.mark == .ok)
    }

    @Test func quotationsGoWhereTheirSentenceSays() {
        let c = read(["Smith v Jones [2021] UKSC 29 at [1] is the start. Clause 68.2 provides: “the parties shall consult "
                      + "in good faith”. The obligation to “consult in good faith in an attempt” is not “sufficiently "
                      + "clear and certain by reference” per Smith. Lord Reed added: “the words must be given effect”."])
        // The clause's words are no case's; the rest are Smith's (the last mention of it, "per Smith", takes them).
        #expect(c.flatMap(\.quotes) == ["sufficiently clear and certain by reference", "the words must be given effect"])
        #expect(c.allSatisfy { $0.citation?.text == "[2021] UKSC 29" })
    }

    @Test func passingReferencesAndOtherJudgmentsPinpoints() {
        let c = read(["Cable & Wireless Plc v IBM UK Ltd [2002] EWHC 2059 (Comm) and Courtney & Fairbairn Ltd v Tolaini "
                      + "Brothers (Hotels) Ltd [1975] 1 WLR 297 were cited.",
                      "In line with Courtney, Colman J said: “there is an obvious lack of certainty”.",
                      "Snookes v Jan-King (GB) Ltd [2006] EWHC 289 (QB), discussed by Coulson LJ at [84], is different.",
                      "Cable & Wireless at [61(v)] and [58(iii)] says so."])
        #expect(!c.contains { $0.paragraph == 1 && $0.bareName })
        #expect(c.first { $0.citation?.text == "[2006] EWHC 289 (QB)" }?.pinpoints.isEmpty == true)
        #expect(c.last?.pinpoints == [58...58, 61...61])
    }

    @Test func theBundleIsNotTheJudgment() {
        let c = read(["The applicant has acted promptly (cf. Broseley London Ltd v Prime Asset Management Ltd "
                      + "[2020] EWHC 944 (TCC) at [35], [50]–[55]): its letter was sent [301–305] about £50,000 "
                      + "[310]. The draft order [320] fixes a date. The draft order is at [321]. He went on at "
                      + "[60] to say so. On appeal, the point was put at [92]."])
        #expect(c.first?.pinpoints == [35...35, 50...55, 60...60])
    }

    @Test func otherCourtsAreRecognised() {
        let c = read(["Abbas v Rotary (International) Ltd [2012] NIQB 41 is Northern Irish."])[0]
        #expect(AuthorityCheck.before(c)?.exists.note.contains("England and Wales") == true)
    }

    @Test func judgmentNumberingQuirks() throws {
        // The judgment held twice, a numbered heading and a quoted "[23]" in a judgment numbered "23.".
        let body = """
            <paragraph><num>1.</num><content><p>Introduction</p></content></paragraph>
            <paragraph><num>1.</num><content><p>This appeal concerns a clause.</p></content></paragraph>
            <paragraph><num>2.</num><content><p>The judge said:</p></content></paragraph>
            <paragraph><num>[23]</num><content><p>Words of another judgment.</p></content></paragraph>
            <paragraph><num>3.</num><content><p>We agree.</p></content></paragraph>
            """
        let xml = """
            <akomaNtoso xmlns="http://docs.oasis-open.org/legaldocml/ns/akn/3.0" xmlns:uk="https://caselaw.nationalarchives.gov.uk/akn">
            <judgment><meta><identification><FRBRWork><FRBRname value="A v B"/></FRBRWork></identification>
            <proprietary><uk:cite>[2023] EWCA Civ 1</uk:cite></proprietary></meta>
            <judgmentBody><decision>\(body)\(body)</decision></judgmentBody></judgment></akomaNtoso>
            """
        let j = try JudgmentXML.parse(Data(xml.utf8), slug: "ewca/civ/2023/1")
        #expect(j.paragraphs.map(\.number) == [1, 2, 3])
        #expect(j.paragraphs[1].text.contains("Words of another judgment"))
        #expect(!j.restarts)
    }

    @Test func aQuotationOverSeveralParagraphs() {
        let j = Judgment(name: "A v B", citation: "[2016] EWHC 1 (TCC)", date: "", slug: "ewhc/tcc/2016/1",
                         paragraphs: [.init(number: 61, text: "First, the principal dispute is before the court in any event."),
                                      .init(number: 65, text: "It would be contrary to the overriding objective to stay these proceedings.")],
                         preamble: "", restarts: false)
        let exact = AuthorityCheck.quote("the principal dispute … is before the court … to stay these proceedings", [], j)
        #expect(exact.mark == .ok && exact.paragraph == 61)
        let slip = AuthorityCheck.quote("the principal dispute … is before the court in any event … it would be "
                                        + "contrary to the overriding objective to stay those proceedings", [], j)
        #expect(slip.mark == .look && slip.note.contains("those"))
    }
}

/// A law report cited without its neutral citation: the judgment found by its parties' names.
@Suite struct ReportTests {
    static let folder = Bundle.module.resourceURL!.appendingPathComponent("Fixtures")

    func client() -> CaseLawClient {
        CaseLawClient(source: FixtureCaseLaw(folder: Self.folder), cache: nil, spacing: .zero, backoff: .zero)
    }

    func read(_ texts: [String]) -> [Citing] {
        CitationReader.read(texts.enumerated().map { SourceParagraph(place: "para \($0 + 1)", text: $1) })
    }

    func check(_ citing: Citing) async -> AuthorityResult {
        if let known = AuthorityCheck.before(citing) { return known }
        return AuthorityCheck.check(citing, candidates: await client().judgments(named: citing.name,
                                                                                 years: AuthorityCheck.years(citing)!))
    }

    @Test func reportKeepsItsPinpointsQuotesAndShortMentions() {
        let citings = read(["In Hughes Jarvis Ltd v Searle [2019] BLR 50 at [30], the court held that “a judgment is "
                            + "not to be read as a statute”.", "Hughes (above) at [31] is to the same effect."])
        #expect(citings.count == 2)
        #expect(citings[0].reportOnly && citings[0].pinpoints == [30...30] && citings[0].quotes.count == 1)
        #expect(citings[0].reportYear == 2019)
        #expect(citings[1].shortForm && citings[1].report == "[2019] BLR 50" && citings[1].pinpoints == [31...31])
        #expect(citings[0].reportKey == citings[1].reportKey)
    }

    @Test func pagesAndUnknownSeries() {
        let citings = read(["Smith v Jones [2015] BLR 100 at 112, and Brown v Green [2024] Bldg Rep 3500."])
        #expect(citings.count == 2)
        #expect(citings[0].pages == "112" && citings[0].pinpoints.isEmpty && citings[0].knownSeries)
        #expect(citings[1].report == "[2024] Bldg Rep 3500" && !citings[1].knownSeries)
        #expect(read(["Smith v Jones [2019] EWCA Cvi 12."]).first?.knownSeries == false)
    }

    @Test func tracedByName() async {
        let c = read(["Triple Point Technology, Inc v PTT Public Company Ltd [2021] 1 WLR 100 at [1]: “This is an "
                      + "appeal concerning a software contract”."])[0]
        let result = await check(c)
        #expect(result.judgment?.citation == "[2021] UKSC 29")
        #expect(result.exists.mark == .look && result.exists.note.hasPrefix("Probably [2021] UKSC 29"))
        #expect(result.name.mark == .ok && result.paragraphs.mark == .ok && result.quotes.map(\.mark) == [.ok])
    }

    @Test func pastTheEndThroughAReport() async {
        // "Searle" alone misses it (Find Case Law's name lacks a space: "vSearle"); "Hughes" finds it.
        let c = read(["Hughes Jarvis Ltd v Searle [2019] BLR 50 at [400]."])[0]
        let result = await check(c)
        #expect(result.judgment?.citation == "[2019] EWCA Civ 1")
        #expect(result.paragraphs.mark == .wrong)
    }

    @Test func notFoundTooOldOrNamelessIsNotAProblem() async {
        let none = await check(read(["Hughes v Nobody Atall [2019] BLR 50."])[0])
        #expect(none.exists.mark == .none && none.judgment == nil)
        #expect(AuthorityCheck.before(read(["Caparo Industries plc v Dickman [1990] 2 AC 605."])[0])?.exists.mark == Mark.none)
        #expect(AuthorityCheck.before(read(["Re Spectrum Plus Ltd [2005] 2 AC 680."])[0])?.exists.note.contains("two parties") == true)
        let unknown = AuthorityCheck.before(read(["Brown v Green [1999] Bldg Rep 3500."])[0])
        #expect(unknown?.exists.mark == .look)
    }

    @Test func severalCandidatesChosenByTheQuotation() throws {
        let data = try JudgmentTests.fixture("uksc_2021_29")
        let a = try JudgmentXML.parse(data, slug: "uksc/2021/29")
        var b = a
        b.citation = "[2020] EWCA Civ 99"
        b.paragraphs = [.init(number: 1, text: "Something else entirely.")]
        let c = read(["Triple Point Technology, Inc v PTT Public Company Ltd [2021] 1 WLR 100 at [1]: “This is an "
                      + "appeal concerning a software contract”."])[0]
        #expect(AuthorityCheck.check(c, candidates: [b, a]).judgment?.citation == "[2021] UKSC 29")
        let bare = read(["Triple Point Technology, Inc v PTT Public Company Ltd [2021] 1 WLR 100."])[0]
        let both = AuthorityCheck.check(bare, candidates: [b, a])
        #expect(both.judgment == nil && both.exists.note.hasPrefix("Could be [2020] EWCA Civ 99 or [2021] UKSC 29"))
    }
}

/// Against the real site, kept out of the default run: `CITECHECKER_LIVE=1 swift test --filter LiveCaseLaw`.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["CITECHECKER_LIVE"] != nil))
struct LiveCaseLawTests {
    @Test func wellKnownCitationsResolve() async throws {
        let client = CaseLawClient(cache: nil)
        let paragraph = SourceParagraph(place: "para 1", text:
            "Triple Point Technology, Inc v PTT Public Company Ltd [2021] UKSC 29 at [1]: “This is an appeal concerning "
            + "a software contract”. Hughes Jarvis Ltd v Searle [2019] EWCA Civ 1 at [30]. Brown v Green [2017] UKSC 67.")
        let results = await withTaskGroup(of: Void.self) { _ in
            var out: [AuthorityResult] = []
            for citing in CitationReader.read([paragraph]) {
                out.append(AuthorityCheck.check(citing, await client.judgment(for: citing.citation!)))
            }
            return out
        }
        #expect(results.map(\.exists.mark) == [.ok, .ok, .look])
        #expect(results[0].name.mark == .ok && results[0].quotes.first?.mark == .ok)
        #expect(results[1].name.mark == .ok && results[1].paragraphs.mark == .ok)
    }

    @Test func judgmentsPDF() async throws {
        let client = CaseLawClient(cache: nil)
        guard case .found(let j) = await client.judgment(for: NeutralCitation.parse("[2021] UKSC 29")!) else {
            Issue.record("not found")
            return
        }
        let pdf = try await client.pdf(of: j)
        #expect(pdf.starts(with: Data("%PDF".utf8)) && pdf.count > 50_000)
    }

    @Test func reportTracedByName() async {
        let client = CaseLawClient(cache: nil)
        let found = await client.judgments(named: "Hughes Jarvis Ltd v Searle", years: 2018...2019)
        #expect(found?.map(\.citation) == ["[2019] EWCA Civ 1"])
    }
}
