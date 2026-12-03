import AppKit
import CoreText
import Foundation

/// PDFs made in code, so tests need no binary fixtures.
enum Fixtures {
    /// Real text drawn with Core Text into a PDF context, so PDFKit can select and find it.
    static func textPDF(_ pages: [String]) -> Data {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(consumer: CGDataConsumer(data: data as CFMutableData)!, mediaBox: &box, nil)!
        for text in pages {
            context.beginPDFPage(nil)
            let string = NSAttributedString(string: text, attributes: [.font: NSFont(name: "Helvetica", size: 14)!])
            let framesetter = CTFramesetterCreateWithAttributedString(string)
            let path = CGPath(rect: CGRect(x: 72, y: 72, width: 468, height: 648), transform: nil)
            CTFrameDraw(CTFramesetterCreateFrame(framesetter, CFRange(), path, nil), context)
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }
}

/// A temp folder per test.
struct TestFolder {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("BundleKitTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func write(_ data: Data, _ name: String) throws -> URL {
        let file = url.appendingPathComponent(name)
        try data.write(to: file)
        return file
    }

    func remove() { try? FileManager.default.removeItem(at: url) }
}
