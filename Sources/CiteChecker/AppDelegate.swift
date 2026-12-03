import AppKit
import CiteKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.menu()
        let environment = ProcessInfo.processInfo.environment
        if let script = environment["CITECHECKER_PROBE"] {
            NSApp.setActivationPolicy(.regular)
            let out = environment["CITECHECKER_PROBE_OUT"].map { URL(fileURLWithPath: $0) }
                ?? FileManager.default.temporaryDirectory.appendingPathComponent("CiteChecker probe")
            Probe.run(script: URL(fileURLWithPath: script), output: out)
            return
        }
        if let snap = environment["CITECHECKER_SNAP"] {
            Snapshots.run(into: URL(fileURLWithPath: snap))
            return
        }
        NSApp.setActivationPolicy(.regular)
        if MainWindow.all.isEmpty { MainWindow.open() }
        NSApp.activate()
    }

    /// Files dropped on the Dock icon or opened with the app: to the window in front, as if dropped on it.
    func application(_ application: NSApplication, open urls: [URL]) {
        MainWindow.front.state.take(urls)
        MainWindow.front.showWindow(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { MainWindow.open() }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    @objc func newWindow(_ sender: Any?) { MainWindow.open() }
    @objc func chooseSkeleton(_ sender: Any?) { MainWindow.front.state.chooseSkeleton() }
    @objc func chooseForBundle(_ sender: Any?) { MainWindow.front.state.chooseForBundle() }

    /// The standard About panel, with who made CiteChecker, what it does, and the credits it owes.
    @objc func showAbout(_ sender: Any?) {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [.credits: Self.credits])
    }

    static var credits: NSAttributedString {
        let centred = NSMutableParagraphStyle()
        centred.alignment = .center
        centred.paragraphSpacing = 6
        let body: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.labelColor, .paragraphStyle: centred,
        ]
        var bold = body
        bold[.font] = NSFont.boldSystemFont(ofSize: NSFont.smallSystemFontSize)
        var small = body
        small[.font] = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize - 1)
        small[.foregroundColor] = NSColor.secondaryLabelColor
        let text = NSMutableAttributedString()
        func add(_ string: String, _ attributes: [NSAttributedString.Key: Any], link: String? = nil) {
            var attributes = attributes
            if let link { attributes[.link] = URL(string: link) }
            text.append(NSAttributedString(string: string + "\n", attributes: attributes))
        }
        add("By MT Balen", bold)
        add("Checks the authorities in a skeleton argument against The National Archives' Find Case Law, and "
            + "makes court bundles from PDFs.", body)
        add("Only the citations leave this Mac, never the document. No model reads the judgments.", body)
        add("Case law", bold)
        add("Contains information licensed under the Open Justice Licence v2.0.", body,
            link: "https://caselaw.nationalarchives.gov.uk/open-justice-licence")
        add("Find Case Law, The National Archives", small, link: "https://caselaw.nationalarchives.gov.uk")
        add("Built with", bold)
        add("DocxKit, MIT License, © 2026 MT Balen", small, link: "https://github.com/mtbalen/DocxKit")
        return text
    }

    /// Lets go of the judgments kept from Find Case Law, after asking.
    @objc func emptyKept(_ sender: Any?) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: Library.cache.path)) ?? []
        let count = names.filter { $0.hasSuffix(".xml") }.count
        let alert = NSAlert()
        alert.messageText = count == 0 ? "No judgments are kept" : "Forget the \(count) judgments kept?"
        alert.informativeText = "CiteChecker keeps each judgment it fetches from Find Case Law for 30 days, so a "
            + "skeleton checked again asks for nothing. Forgotten, they're fetched again when next needed."
        if count == 0 {
            alert.runModal()
            return
        }
        alert.addButton(withTitle: "Forget Them")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { CaseLawClient.empty(Library.cache) }
    }

    static func menu() -> NSMenu {
        func item(_ title: String, _ action: Selector?, _ key: String = "",
                  _ modifiers: NSEvent.ModifierFlags = [.command]) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            return item
        }
        func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
            let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            holder.submenu = menu
            return holder
        }
        let main = NSMenu()
        main.addItem(submenu("CiteChecker", [
            item("About CiteChecker", #selector(AppDelegate.showAbout(_:))),
            .separator(),
            item("Forget Kept Judgments…", #selector(AppDelegate.emptyKept(_:))),
            .separator(),
            item("Hide CiteChecker", #selector(NSApplication.hide(_:)), "h"),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item("Show All", #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            item("Quit CiteChecker", #selector(NSApplication.terminate(_:)), "q"),
        ]))
        main.addItem(submenu("File", [
            item("New Window", #selector(AppDelegate.newWindow(_:)), "n"),
            item("Open Skeleton…", #selector(AppDelegate.chooseSkeleton(_:)), "o"),
            item("Add PDFs to Bundle…", #selector(AppDelegate.chooseForBundle(_:)), "b", [.command, .shift]),
            .separator(),
            item("Close", #selector(NSWindow.performClose(_:)), "w"),
        ]))
        main.addItem(submenu("Edit", [
            item("Undo", Selector(("undo:")), "z"),
            item("Redo", Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
        ]))
        let window = submenu("Window", [
            item("Minimise", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:))),
        ])
        main.addItem(window)
        NSApp.windowsMenu = window.submenu
        return main
    }
}
