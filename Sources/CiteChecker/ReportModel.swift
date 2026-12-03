import AppKit
import CiteKit
import UniformTypeIdentifiers

/// A skeleton's check (README): the citations read, each checked against Find Case Law as its judgment comes, and
/// what can be done with the result.
/// Find Case Law, or files standing in for it (`CITECHECKER_FIXTURES`: pictures of the windows never reach the web).
/// Judgments are kept in the app's folder for 30 days.
@MainActor
enum Library {
    static let client: CaseLawClient = {
        if let fixtures = ProcessInfo.processInfo.environment["CITECHECKER_FIXTURES"] {
            return CaseLawClient(source: FixtureCaseLaw(folder: URL(fileURLWithPath: fixtures)), cache: nil, spacing: .zero)
        }
        return CaseLawClient(cache: cache)
    }()

    /// `~/Library/Application Support/CiteChecker/Authorities`.
    nonisolated static var cache: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CiteChecker/Authorities", isDirectory: true)
    }
}

typealias CiteMark = CiteKit.Mark

@MainActor
final class AuthoritiesModel: ObservableObject {
    let url: URL
    @Published var results: [AuthorityResult] = []
    @Published var working: String?
    @Published var error: String?
    @Published var saved: String?
    @Published var problemsFirst = false
    @Published var selected: Int?
    private var task: Task<Void, Never>?

    init(url: URL) { self.url = url }

    var shown: [AuthorityResult] {
        problemsFirst ? results.enumerated().sorted { a, b in
            a.element.worst != b.element.worst ? a.element.worst > b.element.worst : a.offset < b.offset
        }.map(\.element) : results
    }

    var summary: String { results.isEmpty ? "" : AuthorityCheck.summary(results.filter { !$0.pending }) }

    /// Reads the skeleton again and checks each authority, asking Find Case Law once per citation.
    func run() {
        task?.cancel()
        error = nil
        saved = nil
        let url = url
        task = Task {
            working = "Reading “\(url.lastPathComponent)”…"
            do {
                let paragraphs = try await Task.detached(priority: .userInitiated) { try AuthoritiesReading.read(url) }.value
                let citings = CitationReader.read(paragraphs)
                results = citings.map(AuthorityCheck.pending)
                if citings.isEmpty { error = "No citations were found in this document." }
                let toAsk = results.filter(\.pending).compactMap(\.citing.citation)
                let unique = toAsk.reduce(into: [NeutralCitation]()) { list, c in if !list.contains(where: { $0.key == c.key }) { list.append(c) } }
                for (index, citation) in unique.enumerated() {
                    if Task.isCancelled { return }
                    working = "Checking \(index + 1) of \(unique.count): \(citation.text)"
                    let lookup = await Library.client.judgment(for: citation)
                    if Task.isCancelled { return }
                    for i in results.indices where results[i].pending && results[i].citing.citation?.key == citation.key {
                        results[i] = AuthorityCheck.check(results[i].citing, lookup)
                    }
                }
                // Law reports alone: the judgment found by the parties' names, in the report's year or the one before.
                var reports: [(key: String, citing: Citing)] = []
                for result in results where result.pending {
                    if let key = result.citing.reportKey, !reports.contains(where: { $0.key == key }) {
                        reports.append((key, result.citing))
                    }
                }
                for (index, report) in reports.enumerated() {
                    if Task.isCancelled { return }
                    working = "Looking for the judgment reported \(index + 1) of \(reports.count): \(report.citing.report ?? "")"
                    let candidates = await Library.client.judgments(named: report.citing.name,
                                                                              years: AuthorityCheck.years(report.citing)!)
                    if Task.isCancelled { return }
                    for i in results.indices where results[i].pending && results[i].citing.reportKey == report.key {
                        results[i] = AuthorityCheck.check(results[i].citing, candidates: candidates)
                    }
                }
                working = nil
            } catch {
                self.error = error.localizedDescription
                working = nil
            }
        }
    }

    func stop() { task?.cancel() }

    var markdown: String { AuthorityReport.markdown(results, skeleton: url.lastPathComponent) }

    func copyReport() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown, forType: .string)
        saved = "The report is on the clipboard."
    }

    /// Saved beside the skeleton by default, as "Authorities check – <skeleton>.docx".
    func saveWord() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Authorities check – \(url.deletingPathExtension().lastPathComponent).docx"
        panel.allowedContentTypes = [UTType(filenameExtension: "docx") ?? .data]
        panel.directoryURL = url.deletingLastPathComponent()
        guard let target = Probe.answer(panel) else { return }
        do {
            try Self.word(results, skeleton: url.lastPathComponent).write(to: target, options: .atomic)
            saved = "Saved as “\(target.lastPathComponent)”."
        } catch {
            self.error = error.localizedDescription
        }
    }

    static func word(_ results: [AuthorityResult], skeleton: String) throws -> Data {
        WordReport.data(results, skeleton: skeleton)
    }

    /// The skeleton, in the app that opens it (Word, Preview), with the citation's words on the clipboard to find.
    func showInSkeleton(_ result: AuthorityResult) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(result.citing.written, forType: .string)
        NSWorkspace.shared.open(url)
        saved = "Opened the skeleton: “\(result.citing.written)” is on the clipboard, at \(result.citing.place)."
    }

    // MARK: Downloading the authorities

    /// The judgments found, each once, in the skeleton's order.
    var judgments: [Judgment] {
        var seen = Set<String>()
        return results.compactMap(\.judgment).filter { seen.insert($0.slug).inserted }
    }

    /// One judgment's PDF, saved where the user chooses (the skeleton's folder to begin with).
    func download(_ result: AuthorityResult) {
        guard let judgment = result.judgment else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = judgment.fileName
        panel.allowedContentTypes = [.pdf]
        panel.directoryURL = url.deletingLastPathComponent()
        guard let target = Probe.answer(panel) else { return }
        Task {
            working = "Downloading \(judgment.citation)…"
            defer { working = nil }
            do {
                try await Library.client.pdf(of: judgment).write(to: target, options: .atomic)
                saved = "Saved “\(target.lastPathComponent)”."
            } catch {
                self.error = "\(judgment.citation): \(error.localizedDescription)"
            }
        }
    }

    /// Every judgment found, as PDFs into a folder the user chooses.
    func downloadAll() {
        let all = judgments
        guard !all.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Download Here"
        panel.message = "Choose where to put the \(all.count) \(all.count == 1 ? "judgment" : "judgments") as PDFs."
        panel.directoryURL = url.deletingLastPathComponent()
        guard let folder = Probe.answer(panel) else { return }
        task = Task {
            let outcome = await Self.download(all, to: folder, client: Library.client) { [weak self] done, judgment in
                self?.working = "Downloading \(done + 1) of \(all.count): \(judgment.citation)"
            }
            working = nil
            saved = outcome.summary(in: folder)
            if !outcome.failed.isEmpty { error = outcome.failed.joined(separator: "; ") }
        }
    }

    struct Downloaded: Equatable {
        var saved: [String] = []
        var existing: [String] = []
        var failed: [String] = []

        func summary(in folder: URL) -> String {
            var parts = ["Downloaded \(saved.count) \(saved.count == 1 ? "judgment" : "judgments") to “\(folder.lastPathComponent)”"]
            if !existing.isEmpty { parts.append("\(existing.count) already there") }
            if !failed.isEmpty { parts.append("\(failed.count) couldn't be") }
            return parts.joined(separator: "; ") + "."
        }
    }

    /// Each judgment's PDF into `folder`, one after another; a file of the same name already there is left alone.
    static func download(_ judgments: [Judgment], to folder: URL, client: CaseLawClient,
                         progress: @MainActor (Int, Judgment) -> Void = { _, _ in }) async -> Downloaded {
        var outcome = Downloaded()
        for (index, judgment) in judgments.enumerated() {
            if Task.isCancelled { break }
            let target = folder.appendingPathComponent(judgment.fileName)
            if FileManager.default.fileExists(atPath: target.path) {
                outcome.existing.append(judgment.fileName)
                continue
            }
            progress(index, judgment)
            do {
                try await client.pdf(of: judgment).write(to: target, options: .atomic)
                outcome.saved.append(judgment.fileName)
            } catch {
                outcome.failed.append("\(judgment.citation): \(error.localizedDescription)")
            }
        }
        return outcome
    }

    func openJudgment(_ result: AuthorityResult, paragraph: Int? = nil) {
        guard let link = result.link(paragraph: paragraph ?? result.citing.pinpoints.first?.lowerBound) else { return }
        NSWorkspace.shared.open(link)
    }
}

