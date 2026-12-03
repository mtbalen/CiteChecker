// swift-tools-version: 6.1
import PackageDescription

// CiteChecker: drop a skeleton argument (Word or PDF) on the window and every authority it cites is checked against
// The National Archives' Find Case Law; drop PDFs and folders and they're made into a court bundle. See README.md.
let package = Package(
    name: "CiteChecker",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "CiteChecker", targets: ["CiteChecker"]),
    ],
    dependencies: [
        // Word documents read as Word shows them (numbering, notes, tracked changes): our own package.
        .package(url: "https://github.com/mtbalen/DocxKit", from: "0.2.1"),
    ],
    targets: [
        // The checker: citations read from a skeleton's text, judgments from Find Case Law, the four checks, the
        // report. Foundation only.
        .target(name: "CiteKit"),
        // Court bundles from PDFs: an index, page numbers, links and bookmarks.
        .target(name: "BundleKit"),
        // The app: the window to drop files on, the report and the bundle's window.
        .executableTarget(name: "CiteChecker", dependencies: ["CiteKit", "BundleKit",
                                                              .product(name: "DocxKit", package: "DocxKit")]),
        .testTarget(name: "CiteKitTests", dependencies: ["CiteKit"], resources: [.copy("Fixtures")]),
        .testTarget(name: "BundleKitTests", dependencies: ["BundleKit"]),
        .testTarget(name: "CiteCheckerTests", dependencies: ["CiteChecker", "CiteKit",
                                                              .product(name: "DocxKit", package: "DocxKit")],
                    resources: [.copy("Fixtures")]),
    ],
    swiftLanguageModes: [.v5]
)
