import AppKit

/// CiteChecker driven by a script on screen, for checking a change without anyone at the Mac (scripts/probe.sh). Only
/// with `CITECHECKER_PROBE` set: the script's path. Each line is a step; what the window looks like and holds goes to
/// `CITECHECKER_PROBE_OUT`: pictures of its own window (drawn by its views, nothing else on the screen is read), its
/// state as JSON, and `log.txt` saying what each step did. Paths are from the repository's folder; `{out}` is the
/// run's own (scripts/probe.sh puts sample PDFs in `{out}/inputs`).
///
///     # a comment
///     size 1100 720              the window's size
///     drop 550 400 a.docx | b    files dragged onto a point of the window and let go there (points from its top
///                                left, as the pictures are), through the window's own drop handling
///     hover 550 400 a.docx       files dragged over a point and held (for a picture of the drop's highlight)
///     click 420 310              a click at a point; `click 420 310 2` a double click
///     key return                 a key: return, escape, tab, space, up, down…, or cmd+n and the like (a menu's
///                                shortcut runs its command)
///     menu File › New Window     a menu command (› or >)
///     wait 1.5                   seconds
///     waitfor checked            till the check has finished (up to 60 seconds)
///     snap report                report.png
///     state report               report.json
///     expect Smith v Jones       fails the run if the window doesn't show it within 3 seconds; `expect no X`, it does
///     expect mode bundle         the window is in that mode
///     expect selected Smith      the citation chosen starts so
///     expect file out/Report.docx   a file now exists (relative to the run's folder)
///
/// The save and folder panels can't be driven: in a probe, what they'd ask goes to the run's folder.
/// `CITECHECKER_PROBE_DARK=1` runs it in dark mode.
@MainActor
enum Probe {
    static var output: URL?
    private static var log = ""
    private static var failures = 0

    static func run(script: URL, output: URL) {
        self.output = output
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let lines = (try? String(contentsOf: script, encoding: .utf8))?.components(separatedBy: .newlines) ?? []
        if ProcessInfo.processInfo.environment["CITECHECKER_PROBE_DARK"] != nil {
            NSApp.appearance = NSAppearance(named: .darkAqua)
        }
        let main = MainWindow.open()
        NSApp.activate()
        main.window?.makeKeyAndOrderFront(nil)
        Task {
            try? await Task.sleep(for: .milliseconds(800))
            for (number, raw) in lines.enumerated() {
                let line = raw.trimmingCharacters(in: .whitespaces)
                guard !line.isEmpty, !line.hasPrefix("#") else { continue }
                let problem = await step(line, main)
                note("\(number + 1): \(line)" + (problem.map { "  ✗ \($0)" } ?? ""))
                if let problem {
                    failures += 1
                    snap(main.window, "failed-\(number + 1)")
                    write(state(main), "failed-\(number + 1).json")
                    _ = problem
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
            note(failures == 0 ? "done" : "done, \(failures) failed")
            try? log.write(to: output.appendingPathComponent("log.txt"), atomically: true, encoding: .utf8)
            print(log)
            NSApp.terminate(nil)
        }
    }

    private static func note(_ line: String) { log += line + "\n" }

    /// A save or folder panel's answer: in a probe, without showing it, the run's folder (with the name the panel
    /// suggests, for a save); otherwise the user's.
    static func answer(_ panel: NSSavePanel) -> URL? {
        if let output {
            let saved = output.appendingPathComponent("saved", isDirectory: true)
            try? FileManager.default.createDirectory(at: saved, withIntermediateDirectories: true)
            if let open = panel as? NSOpenPanel, open.canChooseDirectories { return saved }
            return saved.appendingPathComponent(panel.nameFieldStringValue)
        }
        return panel.runModal() == .OK ? panel.url : nil
    }

    static var root: URL { URL(fileURLWithPath: FileManager.default.currentDirectoryPath) }

    static func path(_ text: String) -> URL {
        let expanded = (text.replacingOccurrences(of: "{out}", with: output?.path ?? "") as NSString).expandingTildeInPath
        return expanded.hasPrefix("/") ? URL(fileURLWithPath: expanded) : root.appendingPathComponent(expanded)
    }

    // MARK: Steps

    private static func step(_ line: String, _ main: MainWindow) async -> String? {
        let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
        let verb = parts[0], rest = parts.count > 1 ? parts[1] : ""
        let words = rest.split(separator: " ").map(String.init)
        guard let window = main.window else { return "no window" }
        switch verb {
        case "size":
            guard words.count == 2, let w = Double(words[0]), let h = Double(words[1]) else { return "size W H" }
            window.setContentSize(NSSize(width: w, height: h))
            window.center()
        case "drop", "hover":
            guard words.count >= 3, let x = Double(words[0]), let y = Double(words[1]) else { return "\(verb) X Y FILES" }
            let files = words.dropFirst(2).joined(separator: " ").components(separatedBy: "|")
                .map { path($0.trimmingCharacters(in: .whitespaces)) }
            if let missing = files.first(where: { !FileManager.default.fileExists(atPath: $0.path) }) {
                return "no file \(missing.path)"
            }
            return ProbeDrag.drag(files, onto: window, at: NSPoint(x: x, y: y), letGo: verb == "drop")
        case "click":
            guard words.count >= 2, let x = Double(words[0]), let y = Double(words[1]) else { return "click X Y" }
            click(window, at: NSPoint(x: x, y: y), count: words.count > 2 ? Int(words[2]) ?? 1 : 1)
            try? await Task.sleep(for: .milliseconds(300))
        case "key":
            return key(rest)
        case "menu":
            return menu(rest)
        case "wait":
            try? await Task.sleep(for: .seconds(Double(rest) ?? 1))
        case "waitfor":
            for _ in 0..<240 {
                if let report = main.state.report, report.working == nil, !report.results.isEmpty { return nil }
                try? await Task.sleep(for: .milliseconds(250))
            }
            return "the check didn't finish"
        case "snap":
            try? await Task.sleep(for: .milliseconds(300))
            snap(window, rest)
        case "views":
            var text = ""
            func walk(_ view: NSView, _ depth: Int) {
                text += String(repeating: "  ", count: depth) + String(describing: type(of: view))
                    + (view.registeredDraggedTypes.isEmpty ? "" : "  drops: \(view.registeredDraggedTypes.map(\.rawValue))")
                    + "  \(view.frame)\n"
                view.subviews.forEach { walk($0, depth + 1) }
            }
            if let frame = window.contentView?.superview { walk(frame, 0) }
            try? text.write(to: (output ?? root).appendingPathComponent(rest + ".txt"), atomically: true, encoding: .utf8)
        case "state":
            write(state(main), rest + ".json")
        case "expect":
            for _ in 0..<12 {
                if let problem = expect(rest, main) {
                    try? await Task.sleep(for: .milliseconds(250))
                    if problem.hasPrefix("!") { return String(problem.dropFirst()) }
                    continue
                }
                return nil
            }
            return expect(rest, main).map { $0.hasPrefix("!") ? String($0.dropFirst()) : $0 }
        default:
            return "no step “\(verb)”"
        }
        return nil
    }

    /// Nil when it holds; else why not.
    private static func expect(_ what: String, _ main: MainWindow) -> String? {
        let state = main.state
        if what.hasPrefix("mode ") {
            let mode = String(what.dropFirst(5))
            return state.mode.rawValue == mode ? nil : "mode is \(state.mode.rawValue), not \(mode)"
        }
        if what.hasPrefix("selected ") {
            let wanted = String(what.dropFirst(9))
            guard let report = state.report, let id = report.selected,
                  let chosen = report.results.first(where: { $0.id == id }) else { return "nothing chosen" }
            return chosen.title.hasPrefix(wanted) ? nil : "chosen is “\(chosen.title)”"
        }
        if what.hasPrefix("file ") {
            let file = (output ?? root).appendingPathComponent(String(what.dropFirst(5)))
            return FileManager.default.fileExists(atPath: file.path) ? nil : "no file \(file.lastPathComponent)"
        }
        if what.hasPrefix("no ") {
            let text = String(what.dropFirst(3))
            return texts(main).contains { $0.contains(text) } ? "“\(text)” shows" : nil
        }
        return texts(main).contains { $0.contains(what) } ? nil : "“\(what)” doesn't show"
    }

    /// What the window shows, as text: SwiftUI draws it without AppKit views to read, so it's taken from what's
    /// behind it.
    static func texts(_ main: MainWindow) -> [String] {
        let state = main.state
        var out: [String] = [state.mode == .check ? "Check Authorities" : "Make Bundle"]
        if let notice = state.notice { out.append(notice) }
        switch state.mode {
        case .check:
            if let skeleton = state.skeleton {
                out.append(skeleton.lastPathComponent)
                if state.report == nil { out.append("Check Authorities"); out.append("ready") }
            } else {
                out.append("Drop a Skeleton Argument")
            }
            if let report = state.report {
                out += [report.working, report.error, report.saved].compactMap { $0 }
                if report.working == nil { out.append(report.summary) }
                if report.problemsFirst { out.append("Problems First on") }
                if let first = report.shown.first { out.append("first: " + first.title) }
                for result in report.shown {
                    out.append(result.title)
                    out.append(result.citing.place)
                    if let headline = result.headline { out.append(headline) }
                }
                if let id = report.selected, let chosen = report.results.first(where: { $0.id == id }) {
                    out += [chosen.exists.note, chosen.name.note, chosen.paragraphs.note]
                    out += chosen.quotes.flatMap { [$0.quote, $0.note] }
                }
            }
        case .bundle:
            if let bundle = state.bundle {
                out.append(bundle.options.title)
                for section in bundle.sections {
                    out.append(section.title)
                    out += section.documents.flatMap { [$0.title, $0.date] }
                }
                out.append("\(bundle.documentCount) documents")
                out += [bundle.working, bundle.error].compactMap { $0 }
            } else {
                out.append("Drop PDFs or Folders")
            }
        }
        return out.filter { !$0.isEmpty }
    }

    private static func state(_ main: MainWindow) -> [String: Any] {
        var info: [String: Any] = ["mode": main.state.mode.rawValue, "texts": texts(main)]
        if let window = main.window {
            info["window"] = ["width": window.frame.width, "height": window.frame.height, "key": window.isKeyWindow]
        }
        if let report = main.state.report {
            info["report"] = ["working": report.working ?? "", "results": report.results.count,
                              "selected": report.selected.map { $0 } ?? -1, "problemsFirst": report.problemsFirst]
        }
        info["responder"] = main.window?.firstResponder.map { String(describing: type(of: $0)) } ?? "none"
        return info
    }

    private static func write(_ info: [String: Any], _ name: String) {
        guard let output, let data = try? JSONSerialization.data(withJSONObject: info, options: [.prettyPrinted, .sortedKeys])
        else { return }
        try? data.write(to: output.appendingPathComponent(name))
    }

    static func snap(_ window: NSWindow?, _ name: String) {
        guard let output, let view = window?.contentView?.superview ?? window?.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: output.appendingPathComponent(name + ".png"))
    }

    // MARK: Mouse and keys

    /// A click at `point` (window points from the top left), both halves into the queue at once.
    private static func click(_ window: NSWindow, at point: NSPoint, count: Int) {
        let location = NSPoint(x: point.x, y: window.frame.height - point.y)
        for click in 1...max(1, count) {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                guard let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                                                     timestamp: ProcessInfo.processInfo.systemUptime,
                                                     windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                     clickCount: click, pressure: type == .leftMouseDown ? 1 : 0)
                else { continue }
                NSApp.postEvent(event, atStart: false)
            }
        }
    }

    static let named: [String: (String, UInt16)] = [
        "return": ("\r", 36), "escape": ("\u{1b}", 53), "tab": ("\t", 48), "space": (" ", 49),
        "delete": ("\u{7f}", 51), "up": ("\u{F700}", 126), "down": ("\u{F701}", 125),
        "left": ("\u{F702}", 123), "right": ("\u{F703}", 124),
    ]
    static let codes: [Character: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13,
        "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "9": 25, "7": 26,
        "8": 28, "0": 29, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46,
    ]

    /// A key: a menu's shortcut runs its command (a made key doesn't reach the menus); any other is sent as typed.
    private static func key(_ spec: String) -> String? {
        var modifiers: NSEvent.ModifierFlags = []
        let parts = spec.lowercased().split(separator: "+").map(String.init)
        for part in parts.dropLast() {
            switch part {
            case "cmd": modifiers.insert(.command)
            case "shift": modifiers.insert(.shift)
            case "option", "alt": modifiers.insert(.option)
            case "ctrl": modifiers.insert(.control)
            default: return "no modifier \(part)"
            }
        }
        guard let last = parts.last else { return "key what?" }
        if !modifiers.isEmpty, let bar = NSApp.mainMenu, let (menu, index) = find(last, modifiers, in: bar) {
            guard menu.items[index].isEnabled else { return "“\(menu.items[index].title)” is greyed out" }
            nonisolated(unsafe) let menu = menu
            RunLoop.main.perform(inModes: [.default]) { MainActor.assumeIsolated { menu.performActionForItem(at: index) } }
            return nil
        }
        let (characters, code): (String, UInt16) = named[last] ?? (last, codes[last.first ?? " "] ?? 0)
        var flags: CGEventFlags = []
        if modifiers.contains(.command) { flags.insert(.maskCommand) }
        if modifiers.contains(.shift) { flags.insert(.maskShift) }
        let events = [true, false].compactMap { down -> NSEvent? in
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else { return nil }
            event.flags = flags
            let units = Array(characters.utf16)
            event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            return NSEvent(cgEvent: event)
        }
        nonisolated(unsafe) let made = events
        RunLoop.main.perform(inModes: [.default, .modalPanel, .eventTracking]) {
            MainActor.assumeIsolated { for event in made { NSApp.sendEvent(event) } }
        }
        return nil
    }

    private static func find(_ key: String, _ modifiers: NSEvent.ModifierFlags, in menu: NSMenu) -> (NSMenu, Int)? {
        menu.update()
        for (index, item) in menu.items.enumerated() {
            if let submenu = item.submenu {
                if let found = find(key, modifiers, in: submenu) { return found }
                continue
            }
            guard !item.keyEquivalent.isEmpty else { continue }
            var mask = item.keyEquivalentModifierMask.intersection([.command, .shift, .option, .control])
            if item.keyEquivalent != item.keyEquivalent.lowercased() { mask.insert(.shift) }
            if item.keyEquivalent.lowercased() == key, mask == modifiers { return (menu, index) }
        }
        return nil
    }

    /// Runs the menu command at `path` ("File › New Window").
    private static func menu(_ path: String) -> String? {
        let names = path.components(separatedBy: CharacterSet(charactersIn: "›>")).map { $0.trimmingCharacters(in: .whitespaces) }
        var menu = NSApp.mainMenu
        for (position, name) in names.enumerated() {
            guard let current = menu else { return "no menu for \(name)" }
            current.update()
            guard let index = current.items.firstIndex(where: { $0.title == name }) else { return "no “\(name)”" }
            if position == names.count - 1 {
                guard current.items[index].isEnabled else { return "“\(name)” is greyed out" }
                nonisolated(unsafe) let current = current
                RunLoop.main.perform(inModes: [.default]) { MainActor.assumeIsolated { current.performActionForItem(at: index) } }
                return nil
            }
            menu = current.items[index].submenu
        }
        return "an empty path"
    }
}

/// Files dragged onto the window, as the Finder drags them: a pasteboard of their URLs, given to the view under the
/// point that takes files, through the same calls a real drag makes (entered, updated, then the drop).
final class ProbeDrag: NSObject, NSDraggingInfo {
    private let pasteboard: NSPasteboard
    private let window: NSWindow
    private let point: NSPoint

    @MainActor private init(_ urls: [URL], window: NSWindow, point: NSPoint) {
        pasteboard = NSPasteboard(name: NSPasteboard.Name("CiteChecker probe \(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.writeObjects(urls as [NSURL])
        self.window = window
        self.point = point
    }

    @MainActor static func drag(_ urls: [URL], onto window: NSWindow, at point: NSPoint, letGo: Bool) -> String? {
        let location = NSPoint(x: point.x, y: window.frame.height - point.y)
        guard let content = window.contentView else { return "no content" }
        // The frontmost view under the point that takes data (SwiftUI's drop target lies beside the views it covers,
        // so a hit test doesn't find it).
        var found: [NSView] = []
        func walk(_ view: NSView) {
            guard !view.isHidden else { return }
            let types = view.registeredDraggedTypes.map(\.rawValue)
            if types.contains(where: { $0.hasPrefix("public.") }),
               view.bounds.contains(view.convert(location, from: nil)) { found.append(view) }
            view.subviews.forEach(walk)
        }
        walk(content)
        guard let view = found.last else { return "nothing there takes files" }
        let drag = ProbeDrag(urls, window: window, point: location)
        guard view.draggingEntered(drag) != [] else { return "the window refused the files" }
        _ = view.draggingUpdated(drag)
        guard letGo else { return nil }
        guard view.prepareForDragOperation(drag), view.performDragOperation(drag) else {
            return "the drop wasn't taken"
        }
        view.concludeDragOperation(drag)
        return nil
    }

    var draggingDestinationWindow: NSWindow? { window }
    var draggingSourceOperationMask: NSDragOperation { [.copy, .generic, .link] }
    var draggingLocation: NSPoint { point }
    var draggedImageLocation: NSPoint { point }
    var draggedImage: NSImage? { nil }
    var draggingPasteboard: NSPasteboard { pasteboard }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    var draggingFormation: NSDraggingFormation { get { .default } set {} }
    var animatesToDestination: Bool { get { false } set {} }
    var numberOfValidItemsForDrop: Int { get { 1 } set {} }
    func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions = [], for view: NSView?,
                                            classes classArray: [AnyClass],
                                            searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:],
                                            using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {
        var stop: ObjCBool = false
        for (index, item) in (pasteboard.pasteboardItems ?? []).enumerated() {
            guard let text = item.string(forType: .fileURL), let url = URL(string: text) else { continue }
            block(NSDraggingItem(pasteboardWriter: url as NSURL), index, &stop)
            if stop.boolValue { break }
        }
    }
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func resetSpringLoading() {}
}
