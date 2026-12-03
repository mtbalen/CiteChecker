import AppKit

/// Pictures of the app's own window, drawn by its views (nothing else on screen is read), for checking a change
/// without a person clicking through it. `CITECHECKER_SNAP=<folder>` runs it: the window empty, then with
/// `CITECHECKER_SNAP_SKELETON` dropped (ready), checked (report) and its row `CITECHECKER_SNAP_ROW` chosen (detail),
/// then the bundle empty and with `CITECHECKER_SNAP_BUNDLE` dropped; `CITECHECKER_SNAP_DARK=1` in dark mode. The
/// window stays invisible (and never takes the keys), and the app quits after. Pair it with `CITECHECKER_FIXTURES` so
/// the report never reaches the web.
@MainActor
enum Snapshots {
    static func run(into folder: URL) {
        let environment = ProcessInfo.processInfo.environment
        NSApp.setActivationPolicy(.accessory)
        if environment["CITECHECKER_SNAP_DARK"] != nil { NSApp.appearance = NSAppearance(named: .darkAqua) }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let main = MainWindow.open()
        let window = main.window
        window?.setContentSize(NSSize(width: 980, height: 660))
        window?.alphaValue = 0
        window?.orderFrontRegardless()
        let state = main.state
        Task {
            func pause(_ ms: Int = 600) async { try? await Task.sleep(for: .milliseconds(ms)) }
            await pause()
            snap(window, folder, "empty")
            if let skeleton = environment["CITECHECKER_SNAP_SKELETON"] {
                state.take([URL(fileURLWithPath: skeleton)])
                await pause()
                snap(window, folder, "ready")
                state.check()
                for _ in 0..<120 {
                    await pause(250)
                    if let model = state.report, model.working == nil, !model.results.isEmpty { break }
                }
                await pause(400)
                snap(window, folder, "report")
                if let row = environment["CITECHECKER_SNAP_ROW"].flatMap(Int.init), let model = state.report,
                   row < model.results.count {
                    model.selected = model.results[row].id
                    await pause()
                    snap(window, folder, "detail")
                }
            }
            state.mode = .bundle
            await pause()
            snap(window, folder, "bundle-empty")
            if let bundle = environment["CITECHECKER_SNAP_BUNDLE"] {
                state.take([URL(fileURLWithPath: bundle)])
                await pause(800)
                snap(window, folder, "bundle")
            }
            let about = NSAttributedString(attributedString: AppDelegate.credits)
            try? about.string.write(to: folder.appendingPathComponent("about.txt"), atomically: true, encoding: .utf8)
            print("Snapshots in \(folder.path)")
            NSApp.terminate(nil)
        }
    }

    private static func snap(_ window: NSWindow?, _ folder: URL, _ name: String) {
        guard let view = window?.contentView?.superview ?? window?.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
    }
}
