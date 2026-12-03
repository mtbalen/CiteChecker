import AppKit
import CoreText
import PDFKit

/// A court bundle: the documents, in order and in sections, made into one PDF with an index at the front, every page
/// numbered, the index's lines linked to their documents, and a bookmark for each. As BunTool makes them
/// (buntool.co.uk), on this Mac. The originals aren't changed.
///
/// What's in front of the documents (a cover sheet, the index) isn't numbered with them: the index's pages are i, ii…,
/// so a document's page numbers don't move when the index grows a page.
public struct BundleDocument: Equatable, Sendable {
    public var url: URL
    public var title: String
    /// As it's to be shown in the index ("14 March 2024"); empty for none.
    public var date: String

    public init(url: URL, title: String, date: String = "") {
        self.url = url
        self.title = title
        self.date = date
    }
}

public struct BundleSection: Equatable, Sendable {
    /// "Statements of Case"; empty: the section has only its letter.
    public var title: String
    public var documents: [BundleDocument]

    public init(title: String = "", documents: [BundleDocument]) {
        self.title = title
        self.documents = documents
    }
}

public struct BundleOptions: Equatable, Codable, Sendable {
    public enum Numbering: String, Codable, CaseIterable, Sendable {
        case page, pageOfTotal, number, numberOfTotal, none

        public var example: String {
            switch self {
            case .page: "Page 1"
            case .pageOfTotal: "Page 1 of 250"
            case .number: "1"
            case .numberOfTotal: "1 of 250"
            case .none: "None"
            }
        }
    }

    public enum Position: String, Codable, CaseIterable, Sendable { case left, centre, right }

    public var title = ""
    public var caseName = ""
    public var claimNumber = ""
    public var confidential = false
    public var numbering = Numbering.page
    /// Put before each page's number: "Bundle A " makes "Bundle A Page 1".
    public var prefix = ""
    public var position = Position.centre
    public var fontSize: CGFloat = 10
    /// Each section's pages are numbered from 1, after its letter: A1, A2… B1.
    public var restartPerSection = false
    /// A blank page after each document of an odd number of pages, so each starts on a right-hand page when printed
    /// on both sides (and a tab can go between them).
    public var doubleSided = false
    /// "Section", "Part" or "": before each section's letter in the index.
    public var sectionWord = "Section"
    public var showDates = true
    /// The index in a serif face (Times); else a sans serif (Helvetica).
    public var serif = true
    /// Markup in the documents drawn into the bundle's pages (else left out).
    public var markup = false
    /// Handwriting (ink) drawn into the pages too: asked for on its own and off each time, as a barrister's notes in
    /// the margin are privileged. Optional underneath so options saved before it still read.
    public var handwriting: Bool {
        get { handwritingAsked ?? false }
        set { handwritingAsked = newValue }
    }
    private var handwritingAsked: Bool?

    public init() {}

    /// The options last used, but for what names this bundle (its title, case and claim number, confidentiality).
    public static var saved: BundleOptions {
        guard let data = UserDefaults.standard.data(forKey: "bundleOptions"),
              let saved = try? JSONDecoder().decode(BundleOptions.self, from: data) else { return BundleOptions() }
        var options = saved
        options.title = ""
        options.caseName = ""
        options.claimNumber = ""
        options.confidential = false
        options.handwriting = false
        return options
    }

    public func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: "bundleOptions") }
    }
}

public enum PDFBundle {
    /// Where each document went: its tab in the index, its section, and its first and last page numbers as stamped.
    public struct Entry: Equatable, Sendable {
        public let tab: Int
        public let section: Int
        public let first: String
        public let last: String
        /// The page of the bundle (from 0) it starts on, counted from the first of the documents.
        public let start: Int
        public let pages: Int
        /// A blank page after it (double-sided).
        public let blank: Bool

        /// "1" or "1–12", as the index shows it.
        public var range: String { first == last ? first : first + "–" + last }
    }

    /// The bundle's pages worked out: each document's numbers, each page's label (from the first of the documents),
    /// and the number of pages after the front.
    public struct Plan: Equatable, Sendable {
        public let entries: [Entry]
        public let labels: [String]
    }

    /// "A", "B"… "Z", "AA"…
    public static func letter(_ section: Int) -> String {
        var number = section, text = ""
        repeat {
            text = String(UnicodeScalar(65 + number % 26)!) + text
            number = number / 26 - 1
        } while number >= 0
        return text
    }

    /// How `sections` would be numbered, given each document's page count (in the same order).
    public static func plan(_ pageCounts: [[Int]], options: BundleOptions) -> Plan {
        var entries: [Entry] = [], numbers: [(section: Int, number: Int)] = []
        var tab = 1, number = 1
        for (section, counts) in pageCounts.enumerated() {
            if options.restartPerSection { number = 1 }
            for pages in counts {
                let first = number
                for _ in 0..<pages { numbers.append((section, number)); number += 1 }
                let blank = options.doubleSided && pages % 2 == 1
                if blank { numbers.append((section, number)); number += 1 }
                entries.append(Entry(tab: tab, section: section, first: figure(first, section, options),
                                     last: figure(first + max(pages, 1) - 1, section, options),
                                     start: entries.last.map { $0.start + $0.pages + ($0.blank ? 1 : 0) } ?? 0,
                                     pages: pages, blank: blank))
                tab += 1
            }
        }
        // Each section's last number, for "of Y" when they're numbered apart.
        var lastInSection: [Int: Int] = [:]
        for (section, number) in numbers { lastInSection[section] = number }
        let labels = numbers.map { section, number in
            let total = options.restartPerSection ? lastInSection[section] ?? number : numbers.count
            return label(figure(number, section, options), total: figure(total, section, options), options: options)
        }
        return Plan(entries: entries, labels: labels)
    }

    /// "12", or "B12" when sections are numbered apart.
    static func figure(_ number: Int, _ section: Int, _ options: BundleOptions) -> String {
        (options.restartPerSection ? letter(section) : "") + String(number)
    }

    /// What's stamped on a page: "Page 12", "12 of 250"…, after the prefix. Empty: nothing stamped.
    static func label(_ figure: String, total: String, options: BundleOptions) -> String {
        let text: String
        switch options.numbering {
        case .page: text = "Page \(figure)"
        case .pageOfTotal: text = "Page \(figure) of \(total)"
        case .number: text = figure
        case .numberOfTotal: text = "\(figure) of \(total)"
        case .none: return ""
        }
        return options.prefix.isEmpty ? text : options.prefix + (options.prefix.hasSuffix(" ") ? "" : " ") + text
    }

    /// "i", "ii", "iv": the index's pages.
    static func roman(_ number: Int) -> String {
        let values = [(10, "x"), (9, "ix"), (5, "v"), (4, "iv"), (1, "i")]
        var left = number, text = ""
        for (value, numeral) in values {
            while left >= value { text += numeral; left -= value }
        }
        return text
    }

    public struct Made: Equatable, Sendable {
        public let url: URL
        public let documents: Int
        /// Every page, the front included.
        public let pages: Int
    }

    /// Makes the bundle at `url` (replacing what's there: a save panel asked), from `sections` in order, with the first
    /// page of `coversheet` in front. A page at a time, with the main thread let go between pages, its progress told
    /// to `job`; throws `CancellationError` when cancelled, leaving nothing at `url`. Main thread: PDFKit draws pages.
    @MainActor
    public static func make(_ sections: [BundleSection], options: BundleOptions, coversheet: URL? = nil, to url: URL,
                            job: Job? = nil) async throws -> Made {
        let sections = sections.filter { !$0.documents.isEmpty }
        let documents = try sections.map { try $0.documents.map { try PDFProduction.open($0.url) } }
        let cover = try coversheet.map(PDFProduction.open)
        let plan = plan(documents.map { $0.map(\.pageCount) }, options: options)
        let index = IndexLayout(sections: sections, plan: plan, options: options)
        let output = NSMutableData()
        guard let context = PDFProduction.context(into: output) else { throw PDFProduction.ProductionError.cantWrite(url.lastPathComponent) }
        let a4 = CGSize(width: 595.28, height: 841.89)
        var page = 0
        // The cover sheet, then the index: unnumbered.
        if let first = cover?.page(at: 0) {
            PDFProduction.drawFlattened(first, into: context, markup: options.markup, handwriting: options.handwriting)
            page += 1
            if options.doubleSided { blank(a4, into: context); page += 1 }
        }
        let indexStart = page
        for (number, drawn) in index.pages.enumerated() {
            var media = CGRect(origin: .zero, size: a4)
            context.beginPage(mediaBox: &media)
            drawn(context, a4)
            footer(roman(number + 1), on: a4, in: context, options: options)
            context.endPage()
            page += 1
        }
        if options.doubleSided, index.pages.count % 2 == 1 { blank(a4, into: context); page += 1 }
        let front = page
        // The documents, each page stamped.
        let total = plan.labels.count
        var done = 0
        var flat = plan.entries.makeIterator()
        for (section, list) in documents.enumerated() {
            for (position, document) in list.enumerated() {
                guard let entry = flat.next() else { break }
                let name = sections[section].documents[position].title
                for at in 0..<document.pageCount {
                    if job?.isCancelled == true { throw CancellationError() }
                    job?.report(Double(done) / Double(max(total, 1)), "Page \(done + 1) of \(total): “\(name)”")
                    guard let source = document.page(at: at) else { continue }
                    let label = plan.labels[entry.start + at]
                    PDFProduction.drawFlattened(source, into: context, markup: options.markup, handwriting: options.handwriting) { size in
                        footer(label, on: size, in: context, options: options)
                    }
                    done += 1
                    try await Task.sleep(for: .milliseconds(1))
                }
                if entry.blank {
                    let size = document.page(at: document.pageCount - 1).map(PDFProduction.pageSize) ?? a4
                    var media = CGRect(origin: .zero, size: size)
                    context.beginPage(mediaBox: &media)
                    footer(plan.labels[entry.start + entry.pages], on: size, in: context, options: options)
                    context.endPage()
                    done += 1
                }
            }
        }
        context.closePDF()
        job?.report(1, "Linking the index")
        // Links from the index to each document, and bookmarks: PDFKit's, on the pages as written.
        // Links and bookmarks go to pages moved into a new document: to the pages a document was opened with, PDFKit
        // wrote them as going nowhere (seen on macOS 27; the bookmarks were left out altogether).
        guard let drawn = PDFDocument(data: output as Data) else {
            throw PDFProduction.ProductionError.cantWrite(url.lastPathComponent)
        }
        let bundle = PDFDocument()
        var pages: [PDFPage] = []
        while drawn.pageCount > 0, let page = drawn.page(at: 0) {
            drawn.removePage(at: 0)
            bundle.insert(page, at: bundle.pageCount)
            pages.append(page)
        }
        let root = PDFOutline()
        bundle.outlineRoot = root
        func top(of index: Int) -> PDFDestination? {
            guard pages.indices.contains(index) else { return nil }
            let page = pages[index]
            return PDFDestination(page: page, at: CGPoint(x: 0, y: page.bounds(for: .mediaBox).height))
        }
        for row in index.links {
            guard pages.indices.contains(indexStart + row.page) else { continue }
            let page = pages[indexStart + row.page]
            guard
                  let destination = top(of: front + plan.entries[row.entry].start) else { continue }
            let link = PDFAnnotation(bounds: row.rect, forType: .link, withProperties: nil)
            link.action = PDFActionGoTo(destination: destination)
            link.border = PDFBorder()
            link.border?.lineWidth = 0
            page.addAnnotation(link)
        }
        if let destination = top(of: indexStart) {
            let item = PDFOutline()
            item.label = "Index"
            item.destination = destination
            root.insertChild(item, at: root.numberOfChildren)
        }
        var entries = plan.entries.makeIterator()
        for (number, section) in sections.enumerated() {
            let parent: PDFOutline
            if sections.count > 1 || !section.title.isEmpty {
                parent = PDFOutline()
                parent.label = IndexLayout.heading(number, section, options)
                root.insertChild(parent, at: root.numberOfChildren)
            } else {
                parent = root
            }
            for document in section.documents {
                guard let entry = entries.next() else { break }
                let item = PDFOutline()
                item.label = "\(entry.tab). \(document.title)"
                    + (options.showDates && !document.date.isEmpty ? " (\(document.date))" : "")
                    + (options.numbering == .none ? "" : " · \(entry.range)")
                item.destination = top(of: front + entry.start)
                parent.insertChild(item, at: parent.numberOfChildren)
                if parent !== root, parent.destination == nil { parent.destination = item.destination }
            }
        }
        bundle.documentAttributes = [PDFDocumentAttribute.titleAttribute: options.title.isEmpty ? "Bundle" : options.title,
                                     PDFDocumentAttribute.creatorAttribute: "CiteChecker"]
        guard let data = bundle.dataRepresentation() else { throw PDFProduction.ProductionError.cantWrite(url.lastPathComponent) }
        if job?.isCancelled == true { throw CancellationError() }
        do { try data.write(to: url, options: .atomic) } catch {
            throw PDFProduction.ProductionError.cantWrite(url.lastPathComponent)
        }
        return Made(url: url, documents: plan.entries.count, pages: bundle.pageCount)
    }

    private static func blank(_ size: CGSize, into context: CGContext) {
        var media = CGRect(origin: .zero, size: size)
        context.beginPage(mediaBox: &media)
        context.endPage()
    }

    /// A page's number at its foot, on a white ground so whatever's printed there doesn't run into it.
    static func footer(_ label: String, on size: CGSize, in context: CGContext, options: BundleOptions) {
        guard !label.isEmpty else { return }
        let line = IndexLayout.line(label, IndexLayout.font(bold: false, size: max(options.fontSize, 5), serif: false))
        var ascent: CGFloat = 0, descent: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
        let margin: CGFloat = 28
        let x: CGFloat = switch options.position {
        case .left: margin
        case .centre: (size.width - width) / 2
        case .right: size.width - margin - width
        }
        let y: CGFloat = 18
        context.saveGState()
        context.setFillColor(CGColor.white)
        context.fill(CGRect(x: x - 3, y: y - descent - 2, width: width + 6, height: ascent + descent + 4))
        context.textPosition = CGPoint(x: x, y: y)
        CTLineDraw(line, context)
        context.restoreGState()
    }
}

/// The index, laid out on A4 pages: the bundle's names at the top of the first, then a table of tab, document, date
/// and pages, with a line for each section, carried over as many pages as it takes (its heading again on each).
struct IndexLayout {
    struct Link {
        let page: Int
        let entry: Int
        let rect: CGRect
    }

    private(set) var pages: [(CGContext, CGSize) -> Void] = []
    private(set) var links: [Link] = []

    static let size = CGSize(width: 595.28, height: 841.89)
    static let margin: CGFloat = 56

    init(sections: [BundleSection], plan: PDFBundle.Plan, options: BundleOptions) {
        let width = Self.size.width - 2 * Self.margin
        let body = Self.font(bold: false, size: 11, serif: options.serif)
        let bold = Self.font(bold: true, size: 11, serif: options.serif)
        let dates = options.showDates && sections.contains { $0.documents.contains { !$0.date.isEmpty } }
        let pagesShown = options.numbering != .none
        // Columns: tab, document, date, pages.
        let tabWidth: CGFloat = 34, dateWidth: CGFloat = dates ? 104 : 0, pagesWidth: CGFloat = pagesShown ? 70 : 0
        let titleWidth = width - tabWidth - dateWidth - pagesWidth - 3 * 8
        let left = Self.margin
        let columns = (tab: left, title: left + tabWidth + 8, date: left + tabWidth + 8 + titleWidth + 8,
                       pages: Self.size.width - Self.margin - pagesWidth)

        // Rows, measured: a section's heading or a document.
        enum Row { case section(String), document(Int, BundleDocument) }
        var rows: [Row] = []
        var number = 0
        let headed = sections.count > 1 || sections.contains { !$0.title.isEmpty }
        for (index, section) in sections.enumerated() {
            if headed { rows.append(.section(Self.heading(index, section, options))) }
            for document in section.documents {
                rows.append(.document(number, document))
                number += 1
            }
        }

        // Pages filled from the top: the first has the bundle's names above the table.
        var drawers: [(CGContext) -> Void] = []
        var y: CGFloat = 0
        var pageNumber = -1
        var linksMade: [Link] = []
        var made: [(CGContext, CGSize) -> Void] = []
        let bottom = Self.size.height - 64

        func newPage() {
            if pageNumber >= 0 { let drawn = drawers; made.append({ context, _ in drawn.forEach { $0(context) } }) }
            drawers = []
            pageNumber += 1
            y = 56
            if pageNumber == 0 {
                if options.confidential {
                    let text = Self.font(bold: true, size: 11, serif: false)
                    drawers.append(Self.text("CONFIDENTIAL", text, top: y, left: left, width: width, align: .center,
                                             colour: CGColor(red: 0.75, green: 0, blue: 0, alpha: 1)))
                    y += 22
                }
                if !options.claimNumber.isEmpty {
                    let claim = options.claimNumber.lowercased().contains("no") ? options.claimNumber
                        : "Claim No. " + options.claimNumber
                    drawers.append(Self.text(claim, body, top: y, left: left, width: width, align: .right))
                    y += Self.height(claim, body, width) + 14
                }
                if !options.caseName.isEmpty {
                    let font = Self.font(bold: true, size: 14, serif: options.serif)
                    drawers.append(Self.text(options.caseName, font, top: y, left: left, width: width, align: .center))
                    y += Self.height(options.caseName, font, width) + 12
                }
                if !options.title.isEmpty {
                    let font = Self.font(bold: true, size: 16, serif: options.serif)
                    drawers.append(Self.text(options.title.uppercased(), font, top: y, left: left, width: width,
                                             align: .center))
                    y += Self.height(options.title.uppercased(), font, width) + 12
                }
                let index = Self.font(bold: true, size: 12, serif: options.serif)
                drawers.append(Self.text("INDEX", index, top: y, left: left, width: width, align: .center))
                y += 30
            } else {
                let font = Self.font(bold: true, size: 11, serif: options.serif)
                drawers.append(Self.text("INDEX (continued)", font, top: y, left: left, width: width, align: .center))
                y += 28
            }
            // The table's heading, ruled under.
            let head = Self.font(bold: true, size: 10, serif: options.serif)
            drawers.append(Self.text("Tab", head, top: y, left: columns.tab, width: tabWidth, align: .left))
            drawers.append(Self.text("Document", head, top: y, left: columns.title, width: titleWidth, align: .left))
            if dates { drawers.append(Self.text("Date", head, top: y, left: columns.date, width: dateWidth, align: .left)) }
            if pagesShown {
                drawers.append(Self.text("Pages", head, top: y, left: columns.pages, width: pagesWidth, align: .right))
            }
            y += 16
            drawers.append(Self.rule(at: y, left: left, width: width))
            y += 8
        }

        newPage()
        for (index, row) in rows.enumerated() {
            switch row {
            case .section(let heading):
                let height = Self.height(heading, bold, width)
                // A heading isn't left alone at the foot of a page.
                let next = index + 1 < rows.count ? 28 : 0
                if y + 10 + height + CGFloat(next) > bottom { newPage() }
                y += 6
                drawers.append(Self.text(heading, bold, top: y, left: left, width: width, align: .left))
                y += height + 8
            case .document(let number, let document):
                let entry = plan.entries[number]
                let height = max(Self.height(document.title, body, titleWidth), 14)
                if y + height > bottom { newPage() }
                drawers.append(Self.text(String(entry.tab), body, top: y, left: columns.tab, width: tabWidth, align: .left))
                drawers.append(Self.text(document.title, body, top: y, left: columns.title, width: titleWidth, align: .left,
                                         colour: CGColor(red: 0, green: 0.2, blue: 0.55, alpha: 1)))
                if dates {
                    drawers.append(Self.text(document.date, body, top: y, left: columns.date, width: dateWidth, align: .left))
                }
                if pagesShown {
                    drawers.append(Self.text(entry.range, body, top: y, left: columns.pages, width: pagesWidth,
                                             align: .right))
                }
                linksMade.append(Link(page: pageNumber, entry: number,
                                      rect: CGRect(x: left, y: Self.size.height - y - height - 2, width: width,
                                                   height: height + 4)))
                y += height + 7
            }
        }
        newPage()   // the last one kept (the page it starts isn't)
        pages = made
        links = linksMade
    }

    /// "Section A: Statements of Case", "Part B", "C".
    static func heading(_ index: Int, _ section: BundleSection, _ options: BundleOptions) -> String {
        let letter = (options.sectionWord.isEmpty ? "" : options.sectionWord + " ") + PDFBundle.letter(index)
        return section.title.isEmpty ? letter : letter + ": " + section.title
    }

    static func font(bold: Bool, size: CGFloat, serif: Bool) -> CTFont {
        let name = serif ? (bold ? "TimesNewRomanPS-BoldMT" : "TimesNewRomanPSMT") : (bold ? "Helvetica-Bold" : "Helvetica")
        return CTFontCreateWithName(name as CFString, size, nil)
    }

    static func line(_ text: String, _ font: CTFont, colour: CGColor = .black) -> CTLine {
        CTLineCreateWithAttributedString(attributed(text, font, colour: colour))
    }

    static func attributed(_ text: String, _ font: CTFont, align: CTTextAlignment = .left,
                           colour: CGColor = .black) -> NSAttributedString {
        var alignment = align
        let style = withUnsafePointer(to: &alignment) { pointer in
            var setting = CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size,
                                                  value: pointer)
            return CTParagraphStyleCreate(&setting, 1)
        }
        return NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): colour,
            NSAttributedString.Key(kCTParagraphStyleAttributeName as String): style,
        ])
    }

    /// How tall `text` is, wrapped to `width`.
    static func height(_ text: String, _ font: CTFont, _ width: CGFloat) -> CGFloat {
        let setter = CTFramesetterCreateWithAttributedString(attributed(text, font))
        let size = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRange(), nil,
                                                                CGSize(width: width, height: .greatestFiniteMagnitude), nil)
        return ceil(size.height)
    }

    /// Draws `text` wrapped to `width`, its top `top` points down the page.
    static func text(_ text: String, _ font: CTFont, top: CGFloat, left: CGFloat, width: CGFloat, align: CTTextAlignment,
                     colour: CGColor = .black) -> (CGContext) -> Void {
        let string = attributed(text, font, align: align, colour: colour)
        let height = Self.height(text, font, width) + 2
        return { context in
            let setter = CTFramesetterCreateWithAttributedString(string)
            let rect = CGRect(x: left, y: size.height - top - height, width: width, height: height)
            let frame = CTFramesetterCreateFrame(setter, CFRange(), CGPath(rect: rect, transform: nil), nil)
            context.saveGState()
            context.textMatrix = .identity
            CTFrameDraw(frame, context)
            context.restoreGState()
        }
    }

    static func rule(at top: CGFloat, left: CGFloat, width: CGFloat) -> (CGContext) -> Void {
        { context in
            context.saveGState()
            context.setStrokeColor(CGColor(gray: 0, alpha: 1))
            context.setLineWidth(0.6)
            context.move(to: CGPoint(x: left, y: size.height - top))
            context.addLine(to: CGPoint(x: left + width, y: size.height - top))
            context.strokePath()
            context.restoreGState()
        }
    }
}
