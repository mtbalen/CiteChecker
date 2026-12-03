import Foundation
import PDFKit

/// Pages taken out of PDFs and put together again: several PDFs combined into one, pages copied out into a PDF of
/// their own, a PDF split into its pages or at its bookmarks. The pages go as they are (their text, links and markup
/// with them), not drawn afresh; the files they come from aren't changed. New files are named so as never to replace
/// one already there.
public enum PDFPages {
    /// `urls` one after another in a new PDF at `url` (replacing what's there: a save panel asked), with a bookmark for each going to its first page (titled
    /// `titles`, else the file's name). Its own bookmarks go under it.
    @MainActor
    public static func combine(_ urls: [URL], titles: [String]? = nil, to url: URL) throws {
        let documents = try urls.map(PDFProduction.open)
        let combined = PDFDocument()
        let root = PDFOutline()
        combined.outlineRoot = root
        for (number, (source, document)) in zip(urls, documents).enumerated() {
            let start = combined.pageCount
            let moved = copy(document, pages: Array(0..<document.pageCount), into: combined)
            guard let first = combined.page(at: start) else { continue }
            let item = PDFOutline()
            item.label = titles?[safe: number] ?? source.deletingPathExtension().lastPathComponent
            item.destination = PDFDestination(page: first, at: CGPoint(x: 0, y: first.bounds(for: .mediaBox).maxY))
            root.insertChild(item, at: root.numberOfChildren)
            if let own = document.outlineRoot { carry(own, into: item, pages: moved) }
        }
        try write(combined, to: url, replacing: true)
    }

    /// `pages` (from 0) of `document` copied into a new PDF at `url`, in the order given, its bookmarks to them kept.
    @MainActor
    public static func extract(_ pages: [Int], of document: PDFDocument, to url: URL) throws {
        let made = PDFDocument()
        let moved = copy(document, pages: pages, into: made)
        if let own = document.outlineRoot {
            let root = PDFOutline()
            made.outlineRoot = root
            carry(own, into: root, pages: moved)
        }
        try write(made, to: url)
    }

    /// Each page of `url` as a PDF of its own, in `folder`: "<name> p1.pdf"… The files made, in order.
    @MainActor
    public static func splitIntoPages(_ url: URL, into folder: URL) throws -> [URL] {
        let document = try PDFProduction.open(url)
        let name = url.deletingPathExtension().lastPathComponent
        let digits = String(document.pageCount).count
        return try (0..<document.pageCount).map { index in
            let number = String(repeating: "0", count: max(0, digits - String(index + 1).count)) + String(index + 1)
            let target = free(folder.appendingPathComponent("\(name) p\(number).pdf"))
            try extract([index], of: document, to: target)
            return target
        }
    }

    /// `url` split where its top-level bookmarks start (a bundle back into its documents), each part named by its
    /// bookmark, in `folder`; pages before the first bookmark go into a part of their own. Nil when it has fewer than
    /// two bookmarks to split at.
    @MainActor
    public static func splitAtBookmarks(_ url: URL, into folder: URL) throws -> [URL]? {
        let document = try PDFProduction.open(url)
        let starts = bookmarkStarts(document)
        guard starts.count >= 2 else { return nil }
        var parts = starts
        if let first = starts.first, first.page > 0 {
            parts.insert((url.deletingPathExtension().lastPathComponent + " (front)", 0), at: 0)
        }
        var made: [URL] = []
        for (index, part) in parts.enumerated() {
            let end = index + 1 < parts.count ? parts[index + 1].page : document.pageCount
            guard end > part.page else { continue }
            let target = free(folder.appendingPathComponent(fileName(part.title) + ".pdf"))
            try extract(Array(part.page..<end), of: document, to: target)
            made.append(target)
        }
        return made
    }

    /// The top-level bookmarks that go to a page, by page, without two at the same page.
    static func bookmarkStarts(_ document: PDFDocument) -> [(title: String, page: Int)] {
        guard let root = document.outlineRoot else { return [] }
        var starts: [(title: String, page: Int)] = []
        for index in 0..<root.numberOfChildren {
            guard let item = root.child(at: index),
                  let page = (item.destination ?? (item.action as? PDFActionGoTo)?.destination)?.page else { continue }
            let number = document.index(for: page)
            if !starts.contains(where: { $0.page == number }) { starts.append((item.label ?? "Part", number)) }
        }
        return starts.sorted { $0.page < $1.page }
    }

    /// "Tab 1: Claim / Defence" made fit for a file name.
    public static func fileName(_ title: String) -> String {
        let cleaned = title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: " -")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Part" : String(cleaned.prefix(150))
    }

    /// `url`, or "<name> 2.pdf"… if that's taken.
    public static func free(_ url: URL) -> URL {
        var candidate = url, number = 2
        let base = url.deletingPathExtension().lastPathComponent, ext = url.pathExtension
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = url.deletingLastPathComponent().appendingPathComponent("\(base) \(number).\(ext)")
            number += 1
        }
        return candidate
    }

    // MARK: Pieces

    /// Copies `pages` of `document` to the end of `target`; each source page (by identity) and its copy.
    private static func copy(_ document: PDFDocument, pages: [Int], into target: PDFDocument) -> [ObjectIdentifier: PDFPage] {
        var moved: [ObjectIdentifier: PDFPage] = [:]
        for index in pages {
            guard let page = document.page(at: index), let copy = page.copy() as? PDFPage else { continue }
            target.insert(copy, at: target.pageCount)
            moved[ObjectIdentifier(page)] = copy
        }
        return moved
    }

    /// `outline`'s items that go to pages copied, under `parent`, going to the copies.
    private static func carry(_ outline: PDFOutline, into parent: PDFOutline, pages: [ObjectIdentifier: PDFPage],
                              depth: Int = 0) {
        guard depth < 32 else { return }
        for index in 0..<outline.numberOfChildren {
            guard let item = outline.child(at: index) else { continue }
            let destination = item.destination ?? (item.action as? PDFActionGoTo)?.destination
            let made = PDFOutline()
            made.label = item.label
            if let destination, let page = destination.page, let copy = pages[ObjectIdentifier(page)] {
                made.destination = PDFDestination(page: copy, at: destination.point)
            }
            carry(item, into: made, pages: pages, depth: depth + 1)
            // Kept if it goes somewhere here, or holds something that does.
            if made.destination != nil || made.numberOfChildren > 0 { parent.insertChild(made, at: parent.numberOfChildren) }
        }
    }

    private static func write(_ document: PDFDocument, to url: URL, replacing: Bool = false) throws {
        guard let data = document.dataRepresentation() else {
            throw PDFProduction.ProductionError.cantWrite(url.lastPathComponent)
        }
        if !replacing { return try PDFProduction.write(data, to: url) }
        do { try data.write(to: url, options: .atomic) } catch {
            throw PDFProduction.ProductionError.cantWrite(url.lastPathComponent)
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
