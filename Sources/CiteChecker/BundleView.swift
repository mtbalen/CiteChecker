import AppKit
import BundleKit
import PDFKit
import SwiftUI

/// Make Bundle: PDFs dropped on the window (or chosen) made into one PDF with an index, as BunTool makes court bundles.
/// Each folder is a section of the bundle (its PDFs in name order); each document's title and date come from its name
/// and can be changed; they're dragged into order or sorted by date. More PDFs can be dropped on the list. The bundle
/// is shown in the Finder when it's made.
@MainActor
final class BundleModel: ObservableObject {
    struct Document: Identifiable, Equatable {
        let id = UUID()
        var url: URL
        var title: String
        var date: String
        var pages: Int?
    }

    struct Section: Identifiable, Equatable {
        let id = UUID()
        var title: String
        var documents: [Document]
    }

    @Published var sections: [Section] = []
    @Published var options = BundleOptions.saved
    @Published var coversheet: URL?
    @Published var dateStyle = DocumentDate.Day.Style.long
    @Published var working: String?
    @Published var error: String?
    var finished: ((URL) -> Void)?
    var cancel: (() -> Void)?
    /// Where the bundle is saved, to begin with: the folder it was made from.
    let folder: URL

    /// What goes in: PDFs only.
    static func takes(_ url: URL) -> Bool { url.pathExtension.lowercased() == "pdf" }

    /// The bundle being made, so it can be stopped.
    private var job: Job?

    /// PDFs (and folders of them) dropped on the list: each folder a section of its own, the PDFs at the end of the
    /// last section (as Add Files… puts them: the next document, usually).
    func add(_ urls: [URL]) {
        var loose: [Document] = []
        for url in urls {
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                let documents = Self.files(under: url).map(document)
                if !documents.isEmpty { sections.append(Section(title: Self.sectionTitle(url), documents: documents)) }
            } else if Self.takes(url) {
                loose.append(document(url))
            }
        }
        guard !loose.isEmpty else { return }
        if sections.isEmpty { sections = [Section(title: "", documents: [])] }
        sections[sections.count - 1].documents += loose
    }

    /// Cancel: stops a bundle being made, else closes the window.
    func stopOrClose() {
        if let job { job.cancel() } else { cancel?() }
    }

    init(urls: [URL], folder: URL) {
        self.folder = folder
        let chosen = urls.isEmpty ? [folder] : urls
        var loose: [Document] = []
        for url in chosen {
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                // A folder chosen alone: its folders are the sections, its own files a section in front.
                let (files, folders) = Self.contents(of: url)
                if chosen.count == 1, !folders.isEmpty {
                    if !files.isEmpty { sections.append(Section(title: "", documents: files.map(document))) }
                    for inner in folders {
                        let documents = Self.files(under: inner).map(document)
                        if !documents.isEmpty { sections.append(Section(title: Self.sectionTitle(inner), documents: documents)) }
                    }
                } else {
                    let documents = Self.files(under: url).map(document)
                    if !documents.isEmpty { sections.append(Section(title: Self.sectionTitle(url), documents: documents)) }
                }
            } else if Self.takes(url) {
                loose.append(document(url))
            }
        }
        if !loose.isEmpty { sections.insert(Section(title: "", documents: loose), at: 0) }
        if sections.isEmpty { sections = [Section(title: "", documents: [])] }
        if options.title.isEmpty { options.title = "Bundle" }
    }

    /// "01 Pleadings" is the section "Pleadings".
    static func sectionTitle(_ folder: URL) -> String { DocumentDate.read(folder.lastPathComponent, hasExtension: false).title }

    /// A folder's files that go in, and its folders, each in name order (as Finder sorts: "2" before "10").
    static func contents(of folder: URL) -> (files: [URL], folders: [URL]) {
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey],
                                                                 options: [.skipsHiddenFiles])) ?? []
        let sorted = items.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        let isFolder = { (url: URL) in (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        return (sorted.filter { !isFolder($0) && takes($0) }, sorted.filter(isFolder))
    }

    /// Every file that goes in under `folder`, its own first, then each folder's in turn.
    static func files(under folder: URL, depth: Int = 0) -> [URL] {
        let (files, folders) = contents(of: folder)
        guard depth < 4 else { return files }
        return files + folders.flatMap { Self.files(under: $0, depth: depth + 1) }
    }

    func document(_ url: URL) -> Document {
        let read = DocumentDate.read(url.lastPathComponent)
        let pages = url.pathExtension.lowercased() == "pdf" ? PDFDocument(url: url)?.pageCount : nil
        return Document(url: url, title: read.title.isEmpty ? url.deletingPathExtension().lastPathComponent : read.title,
                        date: read.day?.formatted(dateStyle) ?? "", pages: pages)
    }

    var documentCount: Int { sections.reduce(0) { $0 + $1.documents.count } }
    var pageCount: Int { sections.reduce(0) { $0 + $1.documents.reduce(0) { $0 + ($1.pages ?? 1) } } }

    /// Each section's documents by date, oldest first; those without one stay in order after them.
    func sortByDate() {
        for index in sections.indices {
            let dated = sections[index].documents.enumerated().map { ($0.offset, $0.element, DocumentDate.Day($0.element.date)) }
            sections[index].documents = dated.sorted { a, b in
                switch (a.2, b.2) {
                case let (x?, y?): x == y ? a.0 < b.0 : x < y
                case (.some, nil): true
                case (nil, .some): false
                case (nil, nil): a.0 < b.0
                }
            }.map(\.1)
        }
    }

    /// The dates shown again in `style`, those that read as dates.
    func restyleDates(_ style: DocumentDate.Day.Style) {
        dateStyle = style
        for s in sections.indices {
            for d in sections[s].documents.indices {
                if let day = DocumentDate.Day(sections[s].documents[d].date) {
                    sections[s].documents[d].date = day.formatted(style)
                }
            }
        }
    }

    func addFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.directoryURL = folder
        panel.allowedContentTypes = [.pdf]
        panel.prompt = "Add to Bundle"
        guard panel.runModal() == .OK else { return }
        let added = panel.urls.filter(Self.takes).map(document)
        if sections.isEmpty { sections = [Section(title: "", documents: [])] }
        sections[sections.count - 1].documents += added
    }

    func addSection() {
        sections.append(Section(title: "Section \(PDFBundle.letter(sections.count))", documents: []))
    }

    func removeSection(_ id: Section.ID) {
        guard let index = sections.firstIndex(where: { $0.id == id }) else { return }
        let documents = sections[index].documents
        sections.remove(at: index)
        // Its documents go to the section before (or after): taking a section away doesn't take its documents out.
        if !documents.isEmpty {
            if sections.isEmpty { sections = [Section(title: "", documents: documents)] }
            else { sections[max(0, index - 1)].documents += documents }
        }
    }

    func remove(_ id: Document.ID) {
        for index in sections.indices { sections[index].documents.removeAll { $0.id == id } }
    }

    func move(_ id: Document.ID, to section: Section.ID) {
        guard let from = sections.firstIndex(where: { $0.documents.contains { $0.id == id } }),
              let to = sections.firstIndex(where: { $0.id == section }),
              let document = sections[from].documents.first(where: { $0.id == id }) else { return }
        sections[from].documents.removeAll { $0.id == id }
        sections[to].documents.append(document)
    }

    func chooseCoversheet() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        panel.directoryURL = folder
        panel.prompt = "Use as Cover Sheet"
        if panel.runModal() == .OK { coversheet = panel.url }
    }

    /// Asks where, then makes it.
    func make() {
        guard documentCount > 0 else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.directoryURL = folder
        panel.nameFieldStringValue = (options.title.isEmpty ? "Bundle" : PDFPages.fileName(options.title)) + ".pdf"
        guard let target = Probe.answer(panel) else { return }
        options.save()
        error = nil
        working = "Starting…"
        let job = Job { [weak self] _, detail in
            if let detail, self?.working != nil { self?.working = detail }
        }
        self.job = job
        let made = sections.filter { !$0.documents.isEmpty }.map { section in
            BundleSection(title: section.title, documents: section.documents.map {
                BundleDocument(url: $0.url, title: $0.title, date: $0.date)
            })
        }
        Task {
            defer { self.job = nil }
            do {
                working = "Numbering the pages…"
                _ = try await PDFBundle.make(made, options: options, coversheet: coversheet, to: target, job: job)
                working = nil
                finished?(target)
            } catch is CancellationError {
                working = nil
            } catch {
                working = nil
                self.error = error.localizedDescription
            }
        }
    }
}

struct BundleView: View {
    @ObservedObject var model: BundleModel
    @State private var showsOptions = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            names
                .padding(.horizontal, 18)
                .padding(.top, 16)
                .padding(.bottom, 10)
            Divider()
            documents
            Divider()
            options
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
            Divider()
            footer
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
        }
        .disabled(model.working != nil)
    }

    /// What's printed at the top of the index.
    private var names: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
            GridRow {
                Text("Bundle title").foregroundStyle(.secondary)
                TextField("Trial Bundle", text: $model.options.title)
                Text("Claim number").foregroundStyle(.secondary)
                TextField("HT-2025-000418", text: $model.options.claimNumber).frame(maxWidth: 180)
            }
            GridRow {
                Text("Case name").foregroundStyle(.secondary)
                TextField("Harbour View Developments Ltd v Oakridge Construction Ltd", text: $model.options.caseName)
                    .gridCellColumns(2)
                Toggle("Confidential", isOn: $model.options.confidential)
                    .help("CONFIDENTIAL at the top of the index")
            }
        }
        .textFieldStyle(.roundedBorder)
    }

    /// The sections and their documents, in the bundle's order.
    private var documents: some View {
        VStack(spacing: 0) {
            List {
                ForEach($model.sections) { $section in
                    Section {
                        ForEach($section.documents) { $document in row($document, in: section) }
                            .onMove { from, to in section.documents.move(fromOffsets: from, toOffset: to) }
                        if section.documents.isEmpty {
                            Text("No documents: add some, or move them here with a right-click.")
                                .font(.callout).foregroundStyle(.tertiary)
                        }
                    } header: {
                        sectionHeader($section)
                    }
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
            HStack(spacing: 8) {
                Button { model.addFiles() } label: { Label("Add Files…", systemImage: "plus") }
                Button { model.addSection() } label: { Label("Add Section", systemImage: "rectangle.stack.badge.plus") }
                Button { model.sortByDate() } label: { Label("Sort by Date", systemImage: "calendar") }
                    .help("Each section's documents by date, oldest first (those without a date after them)")
                Spacer()
                if let cover = model.coversheet {
                    Text("Cover sheet: \(cover.lastPathComponent)").font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                    Button("Remove") { model.coversheet = nil }.controlSize(.small)
                } else {
                    Button("Cover Sheet…") { model.chooseCoversheet() }
                        .help("A page in front of the index (the first page of the PDF chosen)")
                }
            }
            .controlSize(.small)
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
        }
    }

    private func sectionHeader(_ section: Binding<BundleModel.Section>) -> some View {
        let index = model.sections.firstIndex { $0.id == section.wrappedValue.id } ?? 0
        let word = model.options.sectionWord.isEmpty ? "" : model.options.sectionWord + " "
        return HStack(spacing: 8) {
            Text(word + PDFBundle.letter(index)).font(.headline)
            TextField("Section title (none)", text: section.title)
                .textFieldStyle(.plain)
                .font(.headline)
            Spacer()
            Text("\(section.wrappedValue.documents.count) document\(section.wrappedValue.documents.count == 1 ? "" : "s")")
                .font(.caption).foregroundStyle(.secondary)
            if model.sections.count > 1 {
                Button { model.removeSection(section.wrappedValue.id) } label: { Image(systemName: "xmark.circle") }
                    .buttonStyle(.borderless)
                    .help("Take the section away (its documents go to the one before)")
            }
        }
        .padding(.vertical, 2)
    }

    private func row(_ document: Binding<BundleModel.Document>, in section: BundleModel.Section) -> some View {
        let value = document.wrappedValue
        return HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary).help("Drag to put it in order")
            Image(nsImage: NSWorkspace.shared.icon(forFile: value.url.path)).resizable().frame(width: 18, height: 18)
            TextField("Title", text: document.title).textFieldStyle(.plain)
                .help(value.url.path)
            TextField("Date", text: document.date).textFieldStyle(.plain).frame(width: 130)
                .foregroundStyle(value.date.isEmpty || DocumentDate.Day(value.date) != nil ? .primary : Color.orange)
                .help("The date as the index shows it (left empty: none)")
            Group {
                if let pages = value.pages { Text("\(pages) p.") } else { Text("to PDF").help("Made into a PDF on the way") }
            }
            .font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 52, alignment: .trailing)
            Button { model.remove(value.id) } label: { Image(systemName: "minus.circle") }
                .buttonStyle(.borderless)
                .help("Leave it out of the bundle")
        }
        .contextMenu {
            Menu("Move to Section") {
                ForEach(Array(model.sections.enumerated()), id: \.element.id) { index, target in
                    Button(PDFBundle.letter(index) + (target.title.isEmpty ? "" : ": " + target.title)) {
                        model.move(value.id, to: target.id)
                    }
                    .disabled(target.id == section.id)
                }
            }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([value.url]) }
            Button("Leave Out") { model.remove(value.id) }
        }
    }

    /// How pages are numbered and the index looks.
    private var options: some View {
        DisclosureGroup(isExpanded: $showsOptions) {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    Text("Page numbers").foregroundStyle(.secondary)
                    Picker("", selection: $model.options.numbering) {
                        ForEach(BundleOptions.Numbering.allCases, id: \.self) { Text($0.example).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                    Picker("", selection: $model.options.position) {
                        Text("Left").tag(BundleOptions.Position.left)
                        Text("Centre").tag(BundleOptions.Position.centre)
                        Text("Right").tag(BundleOptions.Position.right)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                    TextField("Before the number (e.g. Bundle A)", text: $model.options.prefix)
                        .textFieldStyle(.roundedBorder).frame(width: 220)
                }
                GridRow {
                    Text("Sections").foregroundStyle(.secondary)
                    Picker("", selection: $model.options.sectionWord) {
                        Text("Section A").tag("Section")
                        Text("Part A").tag("Part")
                        Text("A").tag("")
                    }
                    .labelsHidden().fixedSize()
                    Toggle("Number each section from 1 (A1, B1…)", isOn: $model.options.restartPerSection)
                        .gridCellColumns(2)
                }
                GridRow {
                    Text("Index").foregroundStyle(.secondary)
                    Picker("", selection: $model.options.serif) {
                        Text("Times").tag(true)
                        Text("Helvetica").tag(false)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                    Toggle("Dates", isOn: $model.options.showDates)
                    Picker("Dates as", selection: Binding(get: { model.dateStyle }, set: { model.restyleDates($0) })) {
                        Text("14 March 2024").tag(DocumentDate.Day.Style.long)
                        Text("14 Mar 2024").tag(DocumentDate.Day.Style.short)
                        Text("14.03.2024").tag(DocumentDate.Day.Style.numeric)
                        Text("2024-03-14").tag(DocumentDate.Day.Style.iso)
                    }
                    .fixedSize()
                }
                GridRow {
                    Text("Printing").foregroundStyle(.secondary)
                    Toggle("Double-sided: each document starts on a right-hand page", isOn: $model.options.doubleSided)
                        .gridCellColumns(2)
                    Toggle("Include markup", isOn: $model.options.markup)
                        .help("Highlights and notes on the PDFs' pages drawn into the bundle's pages")
                }
                GridRow {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]).gridCellColumns(2)
                    Toggle("Include handwriting", isOn: $model.options.handwriting)
                        .help("Handwriting on the pages (a Pencil's or a pen tool's) drawn into the bundle")
                }
            }
            .padding(.top, 8)
        } label: {
            Text("Numbering and Layout").font(.callout.weight(.medium))
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if let working = model.working {
                ProgressView().controlSize(.small)
                Text(working).foregroundStyle(.secondary).lineLimit(1)
            } else if let error = model.error {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red).lineLimit(2)
            } else {
                Text("\(model.documentCount) documents, about \(model.pageCount) pages. The index links to each, and "
                     + "each has a bookmark.")
                    .foregroundStyle(.secondary).font(.callout)
            }
            Spacer()
            Button(model.working == nil ? "Clear" : "Stop") { model.stopOrClose() }.keyboardShortcut(.cancelAction)
            Button("Make Bundle…") { model.make() }
                .keyboardShortcut(.defaultAction)
                .disabled(model.documentCount == 0)
        }
    }
}
