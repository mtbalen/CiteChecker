import AppKit
import PDFKit

/// What a bundle needs to draw PDFs afresh: each page drawn into a new PDF upright ("flattened"), its markup
/// (highlights, notes, drawings) drawn in only when asked for, handwriting (ink) only when asked for on its own.
public enum PDFProduction {
    public enum ProductionError: LocalizedError, Equatable {
        case unreadable(String)
        case locked(String)
        case cantWrite(String)

        public var errorDescription: String? {
            switch self {
            case .unreadable(let name): "“\(name)” couldn’t be opened as a PDF"
            case .locked(let name): "“\(name)” needs its password"
            case .cantWrite(let name): "“\(name)” couldn’t be written"
            }
        }
    }

    /// Opens `url` to draw its pages: unlocked, or an error that says why not.
    static func open(_ url: URL) throws -> PDFDocument {
        guard let document = PDFDocument(url: url) else { throw ProductionError.unreadable(url.lastPathComponent) }
        guard !document.isLocked else { throw ProductionError.locked(url.lastPathComponent) }
        return document
    }

    /// A new PDF context writing into `data`, with no document details but who made it.
    static func context(into data: NSMutableData) -> CGContext? {
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else { return nil }
        return CGContext(consumer: consumer, mediaBox: nil, [kCGPDFContextCreator: "CiteChecker"] as CFDictionary)
    }

    /// Draws `page` as a new page of `context`, upright: the page's rotation is drawn in, so the new page has none.
    /// `over` draws on top, in the new page's space, which runs from (0, 0) to the size returned. The page's
    /// annotations that aren't to be drawn are taken off it: use a copy of the document.
    @discardableResult static func drawFlattened(_ page: PDFPage, into context: CGContext, markup: Bool,
                                                 handwriting: Bool = false,
                                                 over: (CGSize) -> Void = { _ in }) -> CGSize {
        for annotation in page.annotations where !drawn(annotation, markup: markup, handwriting: handwriting) {
            page.removeAnnotation(annotation)
        }
        let size = pageSize(page)
        var media = CGRect(origin: .zero, size: size)
        context.beginPage(mediaBox: &media)
        context.saveGState()
        // PDFKit turns and moves the page into place itself, as `page.transform(for: .cropBox)` says.
        page.draw(with: .cropBox, to: context)
        context.restoreGState()
        over(size)
        context.endPage()
        return size
    }

    /// Whether a flattened page keeps `annotation` drawn in: links and form fields always; note popups never; ink
    /// with `handwriting`; other markup with `markup`.
    static func drawn(_ annotation: PDFAnnotation, markup: Bool, handwriting: Bool) -> Bool {
        switch annotation.type ?? "" {
        case "Link", "Widget": return true
        case "Popup": return false
        case "Ink": return handwriting
        default: return markup
        }
    }

    /// The crop box's size as the page is shown: sideways pages swap width and height.
    static func pageSize(_ page: PDFPage) -> CGSize {
        let box = page.bounds(for: .cropBox)
        return (page.rotation / 90) % 2 == 0 ? box.size : CGSize(width: box.height, height: box.width)
    }

    /// Writes `data` to `url` without replacing anything there.
    static func write(_ data: Data, to url: URL) throws {
        do { try data.write(to: url, options: .withoutOverwriting) } catch {
            throw ProductionError.cantWrite(url.lastPathComponent)
        }
    }
}

/// A long piece of work's progress, reported from any thread, and whether it's been asked to stop.
public final class Job: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    /// Called with each report, on the main thread.
    private let onReport: @MainActor (Double?, String?) -> Void

    public init(onReport: @escaping @MainActor (Double?, String?) -> Void = { _, _ in }) {
        self.onReport = onReport
    }

    public var isCancelled: Bool { lock.withLock { cancelled } }
    public func cancel() { lock.withLock { cancelled = true } }

    public func report(_ fraction: Double?, _ detail: String? = nil) {
        let onReport = onReport
        Task { @MainActor in onReport(fraction, detail) }
    }
}
