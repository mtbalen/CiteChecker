import Foundation
import PDFKit
import Testing
@testable import BundleKit

/// Court bundles: numbering, the index, its links and the bookmarks.
struct BundleNumberingTests {
    @Test func numbersRunThroughTheBundle() {
        var options = BundleOptions()
        options.numbering = .page
        let plan = PDFBundle.plan([[2, 3], [1]], options: options)
        #expect(plan.entries.map(\.range) == ["1–2", "3–5", "6"])
        #expect(plan.entries.map(\.tab) == [1, 2, 3])
        #expect(plan.entries.map(\.start) == [0, 2, 5])
        #expect(plan.labels == (1...6).map { "Page \($0)" })
    }

    @Test func sectionsCanBeNumberedApart() {
        var options = BundleOptions()
        options.numbering = .numberOfTotal
        options.restartPerSection = true
        let plan = PDFBundle.plan([[2], [1, 2]], options: options)
        #expect(plan.entries.map(\.range) == ["A1–A2", "B1", "B2–B3"])
        #expect(plan.labels == ["A1 of A2", "A2 of A2", "B1 of B3", "B2 of B3", "B3 of B3"])
    }

    @Test func doubleSidedAddsABlankAfterAnOddDocument() {
        var options = BundleOptions()
        options.doubleSided = true
        options.prefix = "Bundle A"
        let plan = PDFBundle.plan([[3, 2]], options: options)
        #expect(plan.entries.map(\.range) == ["1–3", "5–6"])
        #expect(plan.entries.map(\.blank) == [true, false])
        #expect(plan.entries[1].start == 4)
        #expect(plan.labels.first == "Bundle A Page 1")
        #expect(plan.labels.count == 6)
    }

    @Test func lettersAndNumerals() {
        #expect(PDFBundle.letter(0) == "A")
        #expect(PDFBundle.letter(25) == "Z")
        #expect(PDFBundle.letter(26) == "AA")
        #expect(PDFBundle.roman(4) == "iv")
        #expect(PDFBundle.roman(9) == "ix")
        #expect(PDFBundle.roman(14) == "xiv")
    }
}

@MainActor @Test func aBundleHasItsIndexLinksBookmarksAndNumbers() async throws {
    let folder = try TestFolder()
    defer { folder.remove() }
    let claim = try folder.write(Fixtures.textPDF(["The claim, page one.", "The claim, page two."]), "Claim.pdf")
    let defence = try folder.write(Fixtures.textPDF(["The defence."]), "Defence.pdf")
    let letter = try folder.write(Fixtures.textPDF(["A letter."]), "Letter.pdf")
    var options = BundleOptions()
    options.title = "Trial Bundle"
    options.caseName = "Harbour View v Oakridge"
    options.claimNumber = "HT-2025-000418"
    let out = folder.url.appendingPathComponent("Bundle.pdf")
    let made = try await PDFBundle.make([
        BundleSection(title: "Statements of Case", documents: [
            BundleDocument(url: claim, title: "Particulars of Claim", date: "1 October 2025"),
            BundleDocument(url: defence, title: "Defence", date: "5 November 2025"),
        ]),
        BundleSection(title: "Correspondence", documents: [BundleDocument(url: letter, title: "Letter to Oakridge")]),
    ], options: options, to: out)
    #expect(made.documents == 3)
    let bundle = try #require(PDFDocument(url: out))
    // One index page, then the four pages of the documents.
    #expect(bundle.pageCount == 5)
    let index = try #require(bundle.page(at: 0)?.string)
    for text in ["Claim No. HT-2025-000418", "Harbour View v Oakridge", "TRIAL BUNDLE", "INDEX",
                 "Section A: Statements of Case", "Particulars of Claim", "1 October 2025", "1–2", "Section B",
                 "Letter to Oakridge", "4"] {
        #expect(index.contains(text), "\(text) not in the index")
    }
    #expect(bundle.page(at: 1)?.string?.contains("Page 1") == true)
    #expect(bundle.page(at: 1)?.string?.contains("The claim, page one.") == true)
    #expect(bundle.page(at: 4)?.string?.contains("Page 4") == true)
    // Each line of the index goes to its document's first page.
    let links = bundle.page(at: 0)?.annotations.filter { $0.type == "Link" } ?? []
    #expect(links.count == 3)
    let targets = links.compactMap { ($0.action as? PDFActionGoTo)?.destination.page }.map { bundle.index(for: $0) }
    #expect(targets.sorted() == [1, 3, 4])
    // Bookmarks: the index, then each section with its documents.
    let root = try #require(bundle.outlineRoot)
    #expect(root.numberOfChildren == 3)
    #expect(root.child(at: 1)?.label == "Section A: Statements of Case")
    #expect(root.child(at: 1)?.numberOfChildren == 2)
    #expect(root.child(at: 1)?.child(at: 0)?.label == "1. Particulars of Claim (1 October 2025) · 1–2")
}
