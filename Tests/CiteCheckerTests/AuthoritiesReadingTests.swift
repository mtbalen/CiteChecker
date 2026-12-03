import CiteKit
import DocxKit
import Foundation
import Testing
@testable import CiteChecker

/// A skeleton read for the authorities checker : Word numbered as Word numbers it, with its Quote
/// paragraphs and footnotes; a PDF's lines cut into numbered paragraphs.
@Suite struct AuthoritiesReadingTests {
    static let skeleton = Bundle.module.url(forResource: "Skeleton with Authorities", withExtension: "docx",
                                            subdirectory: "Fixtures")!

    @Test func wordSkeleton() throws {
        let paragraphs = try AuthoritiesReading.word(Self.skeleton)
        #expect(paragraphs.map(\.place) == ["¶ 1", "para 1", "para 2", "para 3", "para 4", "para 4", "para 5",
                                            "para 6", "para 7", "para 8", "para 9", "para 10", "fn 1"])
        #expect(paragraphs[5].isQuote)
        // The footnote's number doesn't run into the citation before it ("Civ 1" and "1" aren't "Civ 11").
        #expect(paragraphs[3].text.contains("EWCA Civ 1 at [400]"))
        #expect(!paragraphs[3].text.contains("permission.1"))
        let citings = CitationReader.read(paragraphs)
        #expect(citings.count == 11)
        let quoted = try #require(citings.first { $0.place == "para 4" })
        #expect(quoted.quotes.first?.hasPrefix("This is an appeal concerning a software contract") == true)
        #expect(quoted.name == "Triple Point Technology, Inc v PTT Public Company Ltd")
        let footnote = try #require(citings.first { $0.place == "fn 1" })
        #expect(footnote.citation?.text == "[2026] EWCA Civ 1375")
        #expect(footnote.name == "Transworld Payment Solutions UK Ltd v First Curaçao International Bank NV")
        #expect(citings.first { $0.place == "para 2" }?.name == "Smith v Jones")
    }

    @Test func pdfLinesMadeParagraphs() {
        let pages = [(page: 0, lines: ["SKELETON ARGUMENT", "1. The claimant relies on Smith v Jones [2021]",
                                       "UKSC 29 at [1], where the court found that the con-", "tract was void.",
                                       "2. Second paragraph."]),
                     (page: 1, lines: ["continued from before.", "3. Third."])]
        let paragraphs = AuthoritiesReading.paragraphs(pages)
        #expect(paragraphs.map(\.place) == ["p. 1", "p. 1, para 1", "p. 1, para 2", "p. 2", "p. 2, para 3"])
        #expect(paragraphs[1].text == "The claimant relies on Smith v Jones [2021] UKSC 29 at [1], where the court found that the contract was void.")
        #expect(CitationReader.read(paragraphs).first?.citation?.text == "[2021] UKSC 29")
    }

    @Test @MainActor func wordReportOpens() throws {
        let citing = CitationReader.read([SourceParagraph(place: "para 1", text: "Smith v Jones [2005] UKSC 3 at [4].")])[0]
        let result = try #require(AuthorityCheck.before(citing))
        let data = try AuthoritiesModel.word([result], skeleton: "Skeleton.docx")
        let document = try DocxReader.read(ZipFile(data: data))
        let text = document.bodyParagraphs.map(\.text).joined(separator: "\n")
        #expect(text.contains("Authorities check: Skeleton.docx"))
        #expect(text.contains("UKSC neutral citations began in 2009"))
        #expect(text.contains(AuthorityReport.attribution))
    }

    /// A table read across, row by row (PDFKit gives a page's lines column by column), and a number in the margin
    /// beside its paragraph made one line with it.
    @Test func pdfTableRows() {
        typealias L = AuthoritiesReading.PlacedLine
        let lines = [
            L(y: 763, height: 12, x: 77, text: "Cott UK Ltd v FE"), L(y: 750, height: 12, x: 77, text: "Barber Ltd [1997] 3"),
            L(y: 737, height: 12, x: 77, text: "All ER 540"),
            L(y: 648, height: 12, x: 77, text: "Halifax Financial"), L(y: 636, height: 12, x: 77, text: "Services Ltd"),
            L(y: 763, height: 12, x: 190, text: "C sued D for breach."), L(y: 750, height: 12, x: 190, text: "The court noted"),
            L(y: 737, height: 12, x: 190, text: "it was “well-established”."),
            L(y: 648, height: 12, x: 190, text: "C sued D again."),
            L(y: 500, height: 12, x: 72, text: "4."), L(y: 500, height: 12, x: 90, text: "Given that litigation is"),
            L(y: 485, height: 12, x: 90, text: "already on foot."),
        ]
        #expect(AuthoritiesReading.rows(lines) == [
            "Cott UK Ltd v FE Barber Ltd [1997] 3 All ER 540 C sued D for breach. The court noted it was “well-established”.",
            "Halifax Financial Services Ltd C sued D again.",
            "4. Given that litigation is already on foot.",
        ])
    }

    /// Download All: each judgment's PDF into the folder chosen, named for the case; one already there left alone; one
    /// Find Case Law gives no PDF for reported.
    @Test @MainActor func downloadAll() async throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("CiteKitTests/Fixtures")
        let client = CaseLawClient(source: FixtureCaseLaw(folder: fixtures), cache: nil, spacing: .zero)
        guard case .found(let triple) = await client.judgment(for: NeutralCitation.parse("[2021] UKSC 29")!),
              case .found(let hughes) = await client.judgment(for: NeutralCitation.parse("[2019] EWCA Civ 1")!) else {
            Issue.record("fixtures not found")
            return
        }
        #expect(triple.fileName == "Triple Point Technology, Inc v PTT Public Company Ltd [2021] UKSC 29.pdf")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("fern-download-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = await AuthoritiesModel.download([triple, hughes], to: folder, client: client)
        #expect(first.saved == [triple.fileName])
        #expect(first.failed.count == 1 && first.failed[0].hasPrefix("[2019] EWCA Civ 1"))
        let saved = try Data(contentsOf: folder.appendingPathComponent(triple.fileName))
        #expect(saved.starts(with: Data("%PDF".utf8)))
        let again = await AuthoritiesModel.download([triple], to: folder, client: client)
        #expect(again.existing == [triple.fileName] && again.saved.isEmpty)
        #expect(first.summary(in: folder).hasPrefix("Downloaded 1 judgment to"))
    }
}
