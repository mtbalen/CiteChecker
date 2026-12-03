import AppKit
import CiteKit
import SwiftUI
import UniformTypeIdentifiers

/// What one window is doing: checking a skeleton or making a bundle, and the files it's been given.
@MainActor
final class WindowState: ObservableObject {
    enum Mode: String { case check, bundle }

    @Published var mode: Mode = .check
    /// The skeleton dropped, waiting for Check (and kept while its report shows).
    @Published var skeleton: URL?
    @Published var report: AuthoritiesModel?
    @Published var bundle: BundleModel?
    /// A line for a moment: a bundle made, a file that can't be used.
    @Published var notice: String?

    static func isSkeleton(_ url: URL) -> Bool { AuthoritiesReading.handles(url) }
    static func isFolder(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    /// Files dropped or opened: a Word file (or a PDF, checking) is a skeleton to check; PDFs and folders (or a PDF,
    /// bundling) go into the bundle.
    func take(_ urls: [URL]) {
        let words = urls.filter { Self.isSkeleton($0) && $0.pathExtension.lowercased() != "pdf" }
        let folders = urls.filter(Self.isFolder)
        let pdfs = urls.filter { $0.pathExtension.lowercased() == "pdf" }
        if let word = words.first {
            load(word)
        } else if mode == .check, folders.isEmpty, pdfs.count == 1 {
            load(pdfs[0])
        } else if !folders.isEmpty || !pdfs.isEmpty {
            addToBundle(folders + pdfs)
        } else {
            notice = "CiteChecker takes Word documents and PDFs, and folders of PDFs for a bundle."
        }
    }

    /// A skeleton, ready to check: nothing runs till Check is clicked.
    func load(_ url: URL) {
        report?.stop()
        report = nil
        skeleton = url
        mode = .check
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
    }

    func check() {
        guard let skeleton else { return }
        let model = AuthoritiesModel(url: skeleton)
        report = model
        model.run()
    }

    func clearSkeleton() {
        report?.stop()
        report = nil
        skeleton = nil
    }

    func addToBundle(_ urls: [URL]) {
        mode = .bundle
        if let bundle {
            bundle.add(urls)
            return
        }
        guard let first = urls.first else { return }
        let folder = urls.count == 1 && Self.isFolder(first) ? first : first.deletingLastPathComponent()
        let model = BundleModel(urls: urls, folder: folder)
        model.finished = { [weak self] made in
            self?.bundle = nil
            self?.notice = "Made “\(made.lastPathComponent)”."
            if Probe.output == nil { NSWorkspace.shared.activateFileViewerSelecting([made]) }
        }
        model.cancel = { [weak self] in self?.bundle = nil }
        bundle = model
    }

    func chooseSkeleton() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf] + ["docx", "docm"].compactMap { UTType(filenameExtension: $0) }
        panel.prompt = "Choose"
        panel.message = "Choose a skeleton argument or submissions, in Word or PDF."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        load(url)
    }

    func chooseForBundle() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Add to Bundle"
        panel.message = "Choose PDFs, or folders of them: each folder becomes a section of the bundle."
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        addToBundle(panel.urls)
    }
}

/// A CiteChecker window: one surface from the top, the title bar showing only its buttons beside the mode switch, as
/// Inkling's window is.
@MainActor
final class MainWindow: NSWindowController, NSWindowDelegate {
    private(set) static var all: [MainWindow] = []
    let state = WindowState()

    /// The window in front, or a new one.
    static var front: MainWindow {
        all.first { $0.window?.isKeyWindow == true } ?? all.first { $0.window?.isVisible == true } ?? open()
    }

    @discardableResult static func open() -> MainWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 640),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = "CiteChecker"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        // An empty toolbar makes the title bar as tall as the header's row: its buttons sit beside the switch.
        window.toolbar = NSToolbar(identifier: "CiteChecker")
        window.toolbarStyle = .unified
        window.titlebarSeparatorStyle = .none
        window.tabbingMode = .disallowed
        window.minSize = NSSize(width: 720, height: 460)
        let controller = MainWindow(window: window)
        let host = NSHostingView(rootView: MainView(state: controller.state).tint(Theme.accent))
        // The window's size is the user's: SwiftUI only sets its minimum.
        host.sizingOptions = [.minSize]
        window.contentView = host
        window.delegate = controller
        if all.isEmpty {
            window.setFrameAutosaveName("CiteChecker Window")
            if !window.setFrameUsingName("CiteChecker Window") { window.center() }
        } else if let last = all.last?.window {
            window.setFrameTopLeftPoint(NSPoint(x: last.frame.minX + 24, y: last.frame.maxY - 24))
        }
        all.append(controller)
        controller.showWindow(nil)
        return controller
    }

    func windowWillClose(_ notification: Notification) {
        state.report?.stop()
        Self.all.removeAll { $0 === self }
    }
}

/// File URLs from a drop, read off the item providers, handed over on the main thread.
enum FileDrop {
    static func urls(from providers: [NSItemProvider], _ done: @escaping @MainActor ([URL]) -> Void) {
        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [(Int, URL)] = []
        for (index, provider) in providers.enumerated() where provider.canLoadObject(ofClass: URL.self) {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url, url.isFileURL { lock.withLock { urls.append((index, url)) } }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            let ordered = lock.withLock { urls.sorted { $0.0 < $1.0 }.map(\.1) }
            MainActor.assumeIsolated { done(ordered) }
        }
    }
}

struct MainView: View {
    @ObservedObject var state: WindowState
    @State private var dropping = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onDrop(of: [.fileURL], isTargeted: $dropping) { providers in
                    FileDrop.urls(from: providers) { if !$0.isEmpty { state.take($0) } }
                    return true
                }
                .overlay {
                    // Over a report or a bundle, a frame says the drop is seen.
                    if dropping, state.report != nil || state.bundle != nil {
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(Theme.accent, lineWidth: 2)
                            .padding(6)
                            .allowsHitTesting(false)
                    }
                }
            if state.mode == .check, let report = state.report {
                Divider()
                ReportFooter(model: report)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 720, minHeight: 460)
        .background(.regularMaterial)
        .overlay(alignment: .bottom) {
            if let notice = state.notice {
                Text(notice)
                    .font(.callout)
                    .lineLimit(2)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.thickMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.25)))
                    .shadow(radius: 6, y: 2)
                    .padding(.bottom, state.report != nil ? 52 : 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task(id: notice) {
                        try? await Task.sleep(for: .seconds(3))
                        if state.notice == notice { withAnimation { state.notice = nil } }
                    }
            }
        }
        .animation(.easeOut(duration: 0.2), value: state.notice)
        .animation(.easeInOut(duration: 0.15), value: state.mode)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            Picker("Mode", selection: $state.mode) {
                Label("Check Authorities", systemImage: "text.magnifyingglass").tag(WindowState.Mode.check)
                Label("Make Bundle", systemImage: "books.vertical").tag(WindowState.Mode.bundle)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.large)
            .fixedSize()
            .help("Check a skeleton's authorities, or make a bundle of PDFs")
            if state.mode == .check, let skeleton = state.skeleton, let report = state.report {
                ReportHeader(state: state, model: report, skeleton: skeleton)
            } else {
                Spacer(minLength: 8)
            }
        }
        .padding(.leading, 78)
        .padding(.trailing, 14)
        .frame(height: 52)
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        switch state.mode {
        case .check:
            if let report = state.report {
                ReportView(model: report)
            } else if let skeleton = state.skeleton {
                ReadyCard(url: skeleton, dropping: dropping, check: state.check, choose: state.chooseSkeleton,
                          clear: state.clearSkeleton)
            } else {
                EmptyDrop(symbol: "doc.text.magnifyingglass", title: "Drop a Skeleton Argument",
                          detail: "A Word document or PDF. Each citation is checked against The National Archives' "
                              + "Find Case Law: the case exists, its name, the paragraphs cited and the quotations.",
                          button: "Choose File…", dropping: dropping, choose: state.chooseSkeleton)
            }
        case .bundle:
            if let bundle = state.bundle {
                BundleView(model: bundle)
            } else {
                EmptyDrop(symbol: "books.vertical", title: "Drop PDFs or Folders",
                          detail: "Each folder becomes a section. The bundle gets an index linked to each document, "
                              + "page numbers and bookmarks.",
                          button: "Choose PDFs…", dropping: dropping, choose: state.chooseForBundle)
            }
        }
    }
}

/// The title bar's controls while a report shows: watching the report, so they change as the check goes.
struct ReportHeader: View {
    @ObservedObject var state: WindowState
    @ObservedObject var model: AuthoritiesModel
    let skeleton: URL

    var body: some View {
        FileChip(url: skeleton) { state.clearSkeleton() }
        Toggle(isOn: $model.problemsFirst) {
            Label("Problems First", systemImage: "line.3.horizontal.decrease").lineLimit(1).fixedSize()
        }
        .toggleStyle(.button)
        .buttonStyle(ChipButtonStyle(active: model.problemsFirst))
        .font(.callout)
        .help("The citations to look at first, the worst at the top")
        Spacer(minLength: 8)
        Button { state.check() } label: { Label("Check Again", systemImage: "arrow.clockwise").fixedSize() }
            .buttonStyle(.quiet)
            .disabled(model.working != nil)
            .help("Read the skeleton again and check it (judgments already fetched aren't asked for again)")
    }
}

/// Nothing here yet: what to drop, and a button to choose instead. A soft well that takes the accent while files are
/// over it.
struct EmptyDrop: View {
    let symbol: String
    let title: String
    let detail: String
    let button: String
    let dropping: Bool
    let choose: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 52, weight: .thin))
                .foregroundStyle(dropping ? Theme.accent : Color.secondary)
                .symbolEffect(.bounce, value: dropping)
            Text(title).font(.title2.weight(.semibold))
            Text(detail)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
                .fixedSize(horizontal: false, vertical: true)
            Button(button, action: choose)
                .controlSize(.large)
                .padding(.top, 4)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(dropping ? Theme.accent.opacity(0.08) : Color.clear)
                .strokeBorder(dropping ? Theme.accent : Theme.stroke,
                              style: StrokeStyle(lineWidth: dropping ? 2 : 1, dash: dropping ? [] : [6, 4]))
                .padding(24)
        )
        .animation(.easeOut(duration: 0.15), value: dropping)
    }
}

/// A skeleton dropped, waiting: its icon, name and details, and Check.
struct ReadyCard: View {
    let url: URL
    let dropping: Bool
    let check: () -> Void
    let choose: () -> Void
    let clear: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 96, height: 96)
                .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
            VStack(spacing: 4) {
                Text(url.lastPathComponent)
                    .font(.title3.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                Text(FileFacts.line(url)).foregroundStyle(.secondary)
                Text(url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: 520)
            Button(action: check) {
                Label("Check Authorities", systemImage: "checkmark.seal")
                    .padding(.horizontal, 10)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            HStack(spacing: 4) {
                Button("Choose Another…", action: choose)
                Text("·").foregroundStyle(.tertiary)
                Button("Clear", action: clear)
            }
            .buttonStyle(.quiet)
            .font(.callout)
            Text("Only the citations go to Find Case Law, never the document.")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .padding(.top, 8)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(dropping ? Theme.accent.opacity(0.08) : Color.clear)
                .strokeBorder(dropping ? Theme.accent : Color.clear, lineWidth: 2)
                .padding(24)
        )
    }
}

/// The skeleton in the header while its report shows: its icon and name, and ✕ to put it away.
struct FileChip: View {
    let url: URL
    let clear: () -> Void

    var body: some View {
        Chip {
            HStack(spacing: 6) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .frame(width: 16, height: 16)
                Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                Button(action: clear) { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.quietIcon)
                    .help("Close this skeleton")
                    .accessibilityLabel("Close this skeleton")
            }
            .font(.callout)
            .foregroundStyle(.primary)
        }
        .frame(maxWidth: 320)
        .help(url.path)
    }
}

/// The line under a file's name: "Word document · 58 KB · modified 2 Nov 2026".
enum FileFacts {
    static func line(_ url: URL) -> String {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .localizedTypeDescriptionKey])
        var parts: [String] = []
        if let kind = values?.localizedTypeDescription { parts.append(kind) }
        if let size = values?.fileSize { parts.append(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)) }
        if let date = values?.contentModificationDate {
            parts.append("modified " + date.formatted(.dateTime.day().month(.abbreviated).year()))
        }
        return parts.joined(separator: " · ")
    }
}

/// Under a report: how far the check has got, or what it found, and what can be done with the whole.
struct ReportFooter: View {
    @ObservedObject var model: AuthoritiesModel

    var body: some View {
        HStack(spacing: 10) {
            if let working = model.working {
                ProgressView().controlSize(.small)
                Text(working).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            } else if let error = model.error {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.look).lineLimit(1)
            } else if let saved = model.saved {
                Label(saved, systemImage: "checkmark").foregroundStyle(.secondary).lineLimit(1)
            } else {
                Text(model.summary).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
            }
            Spacer(minLength: 8)
            HStack(spacing: 2) {
                Button { model.downloadAll() } label: { Label("Download All…", systemImage: "arrow.down.doc").fixedSize() }
                    .disabled(model.judgments.isEmpty || model.working != nil)
                    .help("Every judgment found, as PDFs from Find Case Law, into a folder you choose")
                Button { model.copyReport() } label: { Label("Copy Report", systemImage: "doc.on.doc").fixedSize() }
                    .disabled(model.results.isEmpty)
                Button { model.saveWord() } label: { Label("Save as Word…", systemImage: "square.and.arrow.down").fixedSize() }
                    .disabled(model.results.isEmpty || model.working != nil)
            }
            .buttonStyle(.quiet)
        }
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
    }
}
