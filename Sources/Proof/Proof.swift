// Proof sync <pdf> <line> <tex> from vimtex: show <line> of <tex> in <pdf> (the running Proof shows it, or one starts)
// Proof open <pdf> open a PDF
// (Finder, `open -a Proof x.pdf`) open a PDF
import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import ProofCore

let syncNote = Notification.Name(bundleID == "local.proof.reader" ? "local.proof.request" : bundleID + ".request")

// ---------- a window: one PDF ----------

/// Only so the title can show macOS's own popover (Name, Tags, Where) and the system follow the file. A LaTeX build and
/// a paper of Capsule Papers' have none: LaTeX writes the one again at each build, and Papers keeps the other by name.
final class PDFFile: NSDocument {
    var moved: ((URL) -> Void)?
    override class var autosavesInPlace: Bool { false }
    override func read(from url: URL, ofType typeName: String) throws {}
    override func data(ofType typeName: String) throws -> Data { throw CocoaError(.featureUnsupported) }
    override var isDocumentEdited: Bool { false }
    /* renamed or moved: by the popover's Name or Where, or by another app while the system watches it */
    override var fileURL: URL? { didSet { if let u = fileURL, u.standardizedFileURL != oldValue?.standardizedFileURL { moved?(u) } } }
}

final class ReaderWindow: ReaderPanel, NSWindowDelegate, TabbedWindow {
    let window: NSWindow
    /// On with defaults write local.proof.reader focusLog -bool true.
    private var keysLog: NSKeyValueObservation?
    var onClose: (() -> Void)?
    private var fullScreen: FullScreenForm?
    var onMoved: ((URL, URL) -> Void)?   // the app's table of windows told: from, to
    var onTabClosed: ((URL) -> Void)?   // the app's table told a PDF of this window has gone

    /* ---------- the window's tabs: the PDFs open in it (model.tabs), the reader reading the one shown
       (Reader.switchFile, which saves the one left and keeps a few read lately); each one's sidebar, list and search
       kept as it was left, as Capsule Papers' tabs keep theirs (ReaderTabs.swift) ---------- */
    private struct TabState { var pane: Pane?; var sidebarOut = false; var query = "" }
    private var states: [URL: TabState] = [:]

    /// A PDF put in this window as a tab, before another or at the end, and shown unless asked not to.
    func addTab(_ u: URL, before: URL? = nil, show: Bool = true) {
        let u = u.standardizedFileURL
        if !model.tabs.contains(u) { model.tabs.append(u) }
        if let before { model.tabs = model.tabs.moving([u], before: before.standardizedFileURL, id: { $0 }) }
        if show { showTab(u) }
    }
    /// A tab of this window shown: the reader switched to its PDF, the one left kept as it was.
    func showTab(_ u: URL) {
        let u = u.standardizedFileURL
        guard model.tabs.contains(u), u != url.standardizedFileURL else { return }
        states[url.standardizedFileURL] = TabState(pane: model.pane, sidebarOut: sidebarShown, query: model.searching ? model.query : "")
        if model.searching { endSearch() }
        document(false)
        reader.switchFile(to: u)
        model.pdf = u
        window.title = u.lastPathComponent
        window.representedURL = u
        let s = states[u] ?? TabState()
        let pane = s.pane.flatMap { $0 == .results ? nil : $0 } ?? Pane.remembered
        reader.contents.show(pane); model.pane = pane
        if sidebarShown != s.sidebarOut { sidebarShown = s.sidebarOut }
        if !s.query.isEmpty { askSearch(); model.query = s.query; typed(s.query) }
        window.makeFirstResponder(reader.pdf)
    }
    /// A tab closed: the one after it shown, else the one before (as Safari closes a tab); the last closes the window.
    func closeTab(_ u: URL) {
        let u = u.standardizedFileURL
        guard let i = model.tabs.firstIndex(of: u) else { return }
        guard model.tabs.count > 1 else { window.performClose(nil); return }
        if u == url.standardizedFileURL { showTab(model.tabs[i + 1 < model.tabs.count ? i + 1 : i - 1]) }
        model.tabs.removeAll { $0 == u }
        states[u] = nil
        onTabClosed?(u)
    }
    var onTabPut: ((URL) -> Void)?   // the app's table told a PDF from another window is in this one

    /* ---------- moved between windows by the app's WindowTabs: a tab is its PDF, open all the while ---------- */
    var tabWindow: NSWindow { window }
    var tabIDs: [URL] { model.tabs }
    var shownTab: URL? { url.standardizedFileURL }
    func takeTab(_ u: URL) -> URL? {
        let u = u.standardizedFileURL
        guard model.tabs.contains(u) else { return nil }
        if model.tabs.count == 1 { model.tabs = []; return u }
        let told = onTabClosed
        onTabClosed = nil; closeTab(u); onTabClosed = told
        return u
    }
    func putTab(_ u: URL, before: URL?, show: Bool) { addTab(u, before: before, show: show); onTabPut?(u.standardizedFileURL) }
    func closeEmptied() { model.tabs = []; window.close() }

    private var file: PDFFile?, filing: NSWindowController?
    private func document(_ on: Bool) {
        if on, file == nil {
            let d = PDFFile()
            d.fileURL = url; d.fileType = "com.adobe.pdf"
            d.moved = { [weak self] new in self?.followMove(to: new) }
            let wc = filing ?? NSWindowController(window: window)
            filing = wc
            d.addWindowController(wc)
            file = d
        } else if !on, let d = file, let wc = filing {
            d.removeWindowController(wc); file = nil
        }
        if model.document !== file { model.document = file }
    }
    private func followMove(to new: URL) {
        let old = reader.url
        reader.moved(to: new)
        model.pdf = new
        model.tabs = model.tabs.map { $0 == old.standardizedFileURL ? new.standardizedFileURL : $0 }
        MainActor.assumeIsolated { ProofChat.moved(from: old, to: new) }
        onMoved?(old, new)
    }

    init(url: URL) {
        let kind = NSWindow.self
        window = kind.init(contentRect: NSRect(x: 0, y: 0, width: 760, height: 980),
                           styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init(url: url, hosted: false)
        reader.keepsRecent = true   // its tabs' PDFs kept a while once left
        model.tabs = [url.standardizedFileURL]
        model.showTab = { [weak self] in self?.showTab($0) }
        model.closeTab = { [weak self] in self?.closeTab($0) }
        window.title = url.lastPathComponent
        // a toolbar of nothing, for the title bar's height alone
        window.toolbar = NSToolbar(identifier: "proof")
        window.toolbarStyle = .unified
        fullScreen = MainActor.assumeIsolated {
            let f = FullScreenForm(window)
            f.changed = { [weak self] on in self?.model.fullScreen = on }
            return f
        }
        window.titlebarSeparatorStyle = .none

        window.isReleasedWhenClosed = false
        window.delegate = self
        look()   // the page's inset waits for the page to be in the window (the next look)
        buildFrame()
        window.contentViewController = holder
        wire()
        window.setFrameAutosaveName("Proof")
        if UserDefaults.standard.bool(forKey: "focusLog") { keysLog = ReaderWindow.logKeys(of: window) }
        window.representedURL = url   // the Window menu and Mission Control know the window's file
        DispatchQueue.main.async { [weak self] in self?.look() }   // again once the window has its size

        restyle()
        reader.start()
    }

    override func look() {
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        super.look()
    }
    /// Before the page's inset is set: a document can change the window's title bar.
    override func file(marks: Bool) { document(marks && !isPaper(url)) }

    func restyle() {
        window.contentView?.layer?.backgroundColor = Look.ground(in: window.effectiveAppearance).cgColor
    }

    static func logKeys(of window: NSWindow) -> NSKeyValueObservation {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Proof")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("focus.log")
        let clock = DateFormatter(); clock.dateFormat = "HH:mm:ss.SSS"
        return window.observe(\.firstResponder, options: [.new]) { w, _ in
            let f = w.firstResponder
            var lines = ["\(clock.string(from: Date())) keys to \(f.map { String(describing: type(of: $0)) } ?? "none")"]
            for frame in Thread.callStackSymbols.dropFirst(1).prefix(30) {
                let parts = frame.split(separator: " ", omittingEmptySubsequences: true)
                guard parts.count > 3 else { continue }
                let name = parts.dropFirst(3).joined(separator: " ")
                guard parts[1] == "Proof" || name.contains("FirstResponder") || name.contains("Focus") || name.contains("mouseDown") || name.contains("becomeKey") else { continue }
                lines.append("    " + name.prefix(160))
            }
            let text = lines.joined(separator: "\n") + "\n"
            if let h = try? FileHandle(forWritingTo: file) { h.seekToEndOfFile(); h.write(text.data(using: .utf8)!); try? h.close() }
            else { try? text.write(to: file, atomically: true, encoding: .utf8) }
        }
    }

   // ---------- the window ----------

    func windowDidChangeEffectiveAppearance(_ n: Notification) { restyle() }
    func window(_ w: NSWindow, willUseFullScreenPresentationOptions o: NSApplication.PresentationOptions = []) -> NSApplication.PresentationOptions {
        FullScreenBar.options
    }
    func windowWillClose(_ n: Notification) {
        close(); onClose?()
        document(false)
    }
}

// ---------- the app ----------

final class App: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    var readers: [String: ReaderWindow] = [:]
    var front: ReaderWindow? { let w = NSApp.keyWindow ?? NSApp.mainWindow; return readers.values.first { $0.window === w } }

    private func key(_ u: URL) -> String { (u.path as NSString).standardizingPath }
    /// every window, each once (the table names a window by each of its PDFs)
    var windows: [ReaderWindow] {
        var seen = Set<ObjectIdentifier>()
        return readers.values.sorted { $0.window.windowNumber < $1.window.windowNumber }.filter { seen.insert(ObjectIdentifier($0)).inserted }
    }
    /// the tabs' moves and the Window menu's tab items; a PDF moved between windows stays open
    lazy var tabs = WindowTabs<ReaderWindow>(windows: { [unowned self] in self.windows }, open: { [unowned self] u, frame in
        let w = self.window(for: u, opened: false)
        w.window.setFrame(frame, display: true)
        return w
    })

    /// The window showing the PDF at path, its tab brought forward; else the PDF opened, in a tab of the window last in
    /// front or a window of its own.
    func reader(for path: String) -> ReaderWindow? {
        let url = URL(fileURLWithPath: (path as NSString).standardizingPath)
        if let r = readers[url.path] { r.showTab(url); return r }
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        NSDocumentController.shared.noteNewRecentDocumentURL(url)   // File › Open Recent
        if let r = tabs.joining {
            r.addTab(url)
            readers[url.path] = r
            MainActor.assumeIsolated { ProofChat.opened(url) }
            return r
        }
        return window(for: url)
    }
    /// A window of its own for a PDF, put in front; opened false for a PDF moved from another window, open already.
    @discardableResult func window(for url: URL, opened: Bool = true) -> ReaderWindow {
        let r = ReaderWindow(url: url)
        readers[url.path] = r
        r.onClose = { [weak self, unowned r] in
            for u in r.model.tabs {
                self?.readers[self?.key(u) ?? u.path] = nil
                MainActor.assumeIsolated { ProofChat.closed(u) }
            }
        }
        r.onTabClosed = { [weak self] u in
            self?.readers[self?.key(u) ?? u.path] = nil
            MainActor.assumeIsolated { ProofChat.closed(u) }
        }
        r.onTabPut = { [weak self, unowned r] u in guard let self else { return }; self.readers[self.key(u)] = r }
        r.model.tearOff = { [weak self, unowned r] urls, at in self?.tabs.tearOff(urls.map(\.standardizedFileURL), from: r, at: at) }
        r.model.takeTabs = { [weak self, unowned r] urls, before in self?.tabs.take(urls.map(\.standardizedFileURL), into: r, before: before?.standardizedFileURL) }
        r.onMoved = { [weak self, unowned r] old, new in
            guard let self else { return }
            self.readers[self.key(old)] = nil; self.readers[self.key(new)] = r
        }
        if opened { MainActor.assumeIsolated { ProofChat.opened(url) } }
        r.window.makeKeyAndOrderFront(nil)
        r.window.makeFirstResponder(r.reader.pdf)
        asking?.cancel(nil); kept = false
        return r
    }

    /* ---------- the Window menu's tab items (WindowTabs) ---------- */
    @objc func closeTab(_ sender: Any?) { tabs.closeShown() }
    @objc func showNextTab(_ sender: Any?) { tabs.step(1) }
    @objc func showPreviousTab(_ sender: Any?) { tabs.step(-1) }
    @objc func moveTabOut(_ sender: Any?) { tabs.moveOut() }
    @objc func gatherWindows(_ sender: Any?) { tabs.merge() }

    /// A request, from the command line or another Proof: ["sync", pdf, line, tex], ["open", pdf], or ["cite", pdf,
    /// page, quoted (1 or 0), words…], a chat's citation lit on its page (ProofChat.swift).
    func handle(_ req: [String]) {
        guard req.count >= 2 else { return }
        if req[0] == "sync", req.count >= 4, let r = reader(for: req[1]) {
            noteEditor()   // the app in front asked: Cmd+click gives it the keys back (SyncTeX.swift)
            r.window.orderFront(nil)   // in front of its own windows, behind the editor: the hand stays in the text
            r.reader.show(line: Int(req[2]) ?? 1, tex: req[3])
        } else if req[0] == "open", let r = reader(for: req[1]) {
            NSApp.activate(ignoringOtherApps: true); r.window.makeKeyAndOrderFront(nil)
        }
    }


    /* the public Proof's Chat is off until it is turned on in Settings › Chat: no agent runs unasked */
    func applicationWillFinishLaunching(_ n: Notification) { UserDefaults.standard.register(defaults: [ChatSwitch.key: false]) }

    func applicationDidFinishLaunching(_ n: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false   // macOS's default, tabs in full screen, puts a second window's tab bar over the header
        Appearance.apply()
        MainActor.assumeIsolated { SettingsWindow.tabs = ProofSettings.tabs }
        ProofChat.clean()
        BuildStore.clean()
        SparkleUpdates.start(name: "Proof") { [weak self] in
            guard let w = self?.front ?? self?.readers.values.first else { return false }   // the key window's, else any
            if !w.sidebarShown { w.toggleContents() }
            return true
        }
        var rounded = PageCorners.radius
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            guard PageCorners.radius != rounded else { return }
            rounded = PageCorners.radius
            self?.readers.values.forEach { $0.reader.cornersChanged() }
        }
        MainActor.assumeIsolated { menus() }
        MainActor.assumeIsolated {
            Hints.shared.windowSources = [{ [weak self] w in
                guard let r = self?.readers.values.first(where: { $0.window === w })?.reader else { return [] }
                return r.pdf.linkTargets() + r.mentionTargets()
            }]
            Hints.shared.bareKey = { VimKeys.on }
            Hints.shared.install()
        }
        DistributedNotificationCenter.default().addObserver(forName: syncNote, object: nil, queue: .main) { [weak self] note in
            if let req = note.userInfo?["request"] as? [String] { self?.handle(req) }
        }
        let args = Array(CommandLine.arguments.dropFirst()).filter { !$0.hasPrefix("-NS") && !$0.hasPrefix("-Apple") }
        if let i = args.firstIndex(where: { $0 == "sync" || $0 == "open" }) { handle(Array(args[i...])) }
        // after the open event of a launch on a PDF; never on a trial's launch, which the panel would hold up
        if !ProcessInfo.processInfo.environment.keys.contains(where: { $0.hasPrefix("PROOF_") || $0.hasPrefix("CAPSULE_") }) {
            DispatchQueue.main.async { [self] in if readers.isEmpty { askForFile() } }
        }
    }
    func application(_ app: NSApplication, open urls: [URL]) {
        for u in urls { _ = reader(for: u.path) }
    }
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        guard !hasVisibleWindows, readers.isEmpty else { return true }
        askForFile()
        return false
    }
    /// Opened with nothing to show, the Open panel, as Preview and Capsule Text. Not modal: a modal panel holds
    /// vimtex's sync back until it closes. A PDF opened meanwhile closes it (window(for:)).
    private var asking: NSOpenPanel?
    /// Since the panel asked, until a PDF opens: its Cancel leaves Proof running, as Preview's does.
    private var kept = false
    private func askForFile() {
        if let asking { asking.makeKeyAndOrderFront(nil); return }
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.pdf]
        asking = panel; kept = true
        panel.begin { [weak self] answer in
            self?.asking = nil
            if answer == .OK, let u = panel.url { _ = self?.reader(for: u.path) }
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { !kept }

    func applicationWillTerminate(_ n: Notification) { readers.values.forEach { $0.reader.remember() } }

   // ---------- the menus' actions, in the menus' order ----------

    @objc func showHelp(_ sender: Any?) {
        if let readme = Bundle.main.url(forResource: "README", withExtension: "md") { NSWorkspace.shared.open(readme) }
    }
    @objc func openDocument(_ sender: Any?) {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.pdf]
        if panel.runModal() == .OK, let u = panel.url { _ = reader(for: u.path) }
    }
    @objc func findMenu(_ sender: Any?) { front?.askSearch() }
    @objc func findNext(_ sender: Any?) { front?.findNext() }
    @objc func findPrevious(_ sender: Any?) { front?.findPrevious() }
    @objc func toggleContents(_ sender: Any?) { front?.toggleContents() }
    /// Check for Updates… after About, where Apple puts it.
    private func proofMenu(_ m: [AppCommands.Entry]) -> [AppCommands.Entry] {
        var m = m
        m.insert(.command(.init(id: "app.updates", title: "Check for Updates…", action: "checkForUpdates:")), at: 1)
        return m
    }
    @objc func checkForUpdates(_ sender: Any?) { MainActor.assumeIsolated { SparkleUpdates.shared.checkByHand() } }
    @objc func showChat(_ sender: Any?) { guard proofChatOn, let r = front, r.model.canMark else { return }; r.showPane(.chat) }
    @objc func toggleDiff(_ sender: Any?) { front?.reader.toggleDiff() }
    /// The sidebar's item titled Show or Hide, as Preview's.
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if let ok = tabs.validate(item) { return ok }
        if item.action == #selector(toggleContents(_:)), let r = front { item.title = r.sidebarShown ? String(localized: "Hide Sidebar") : String(localized: "Show Sidebar") }
        if item.action == #selector(toggleDiff(_:)) {
            item.title = front?.reader.diffShown == true ? String(localized: "Hide Diff") : String(localized: "Show Diff")
            return front?.model.canMark == false
        }
        if item.action == #selector(showChat(_:)) {
            item.isHidden = !proofChatOn
            return proofChatOn && front?.model.canMark == true
        }
        return true
    }

    /// ⌘P is the palette's in every Capsule app, so Print is on ⇧⌘P.
    @MainActor func menus() {
        func c(_ id: String, _ title: LocalizedStringResource, _ action: String, _ key: String = "", _ mods: NSEvent.ModifierFlags = .command,
               tag: Int = 0) -> AppCommands.Entry {
            .command(.init(id: id, title: title, action: action, key: key, mods: mods, tag: tag))
        }
        // the sidebar's second key, Ctrl+Cmd+S, the Mac's common one, from an item not shown: no command of its own
        let sidebarKey = NSMenuItem(title: String(localized: "Hide Sidebar"), action: #selector(toggleContents(_:)), keyEquivalent: "s")
        sidebarKey.keyEquivalentModifierMask = [.control, .command]; sidebarKey.isHidden = true; sidebarKey.allowsKeyEquivalentWhenHidden = true
        // the arrows as a menu's keys (Previous and Next Page, Preview's Up and Down)
        let r = Dictionary(uniqueKeysWithValues: ReaderCommandList.make(front: { [weak self] in self?.front }, allKeys: true, liveMenus: true).map { ($0.id, $0) })
        func rc(_ id: String) -> AppCommands.Entry { .command(r[id]!) }
        let made = AppCommands.shared.menuBar([
            ("Proof", proofMenu(AppCommands.appMenu("Proof"))),
            ("File", [c("file.open", "Open…", "openDocument:", "o"), .item(RecentMenu.shared.item), WindowTabs<ReaderWindow>.close, .separator,
                      rc("file.print")]),
            // copy: and selectAll: are PDFKit's own
            ("Edit", [c("edit.undo", "Undo", "undo:", "z"), c("edit.redo", "Redo", "redo:", "z", [.shift, .command]), .separator,
                      c("edit.copy", "Copy", "copy:", "c"), c("edit.selectAll", "Select All", "selectAll:", "a"), .separator,
                      rc("edit.deleteMark"), .separator,
                      c("edit.find", "Find…", "findMenu:", "f"), c("edit.findNext", "Find Next", "findNext:", "g"),
                      c("edit.findPrevious", "Find Previous", "findPrevious:", "g", [.shift, .command])]),
            // the sidebar's three as Preview's View menu has them
            ("View", [AppCommands.paletteItem, .separator,
                      c("view.sidebar", "Hide Sidebar", "toggleContents:", "1", [.option, .command]), .item(sidebarKey),
                      rc("view.thumbnails"), rc("view.contents"), rc("view.marks")]
                     + (proofHasChat ? [c("view.chat", "Chat", "showChat:", "5", [.option, .command])] : [])
                     + [rc("view.markup"),
                      c("view.diff", "Show Diff", "toggleDiff:", "d"),   // Capsule Slides' ⌘D, the word Diff as there
                      .separator,
                      rc("view.zoomIn"), rc("view.zoomOut"), rc("view.fitWidth"), rc("view.wholePage"),
                      .separator,
                      rc("view.darkPage"), .command(AppCommands.hintsCommand),
                      .separator,
                      rc("view.vimKeys"), rc("view.markMentions"),
                      .separator,
                      c("view.fullScreen", "Enter Full Screen", "toggleFullScreen:", "f", [.control, .command])]),
            ("Go", [rc("go.back"), rc("go.forward"), .separator,
                    rc("go.previousPage"), rc("go.nextPage"), rc("go.firstPage"), rc("go.lastPage"), rc("go.page")]),
            ("Tools", [.submenu("Annotate", [rc("annotate.highlight"), rc("annotate.underline"), .separator, rc("annotate.note"), .separator]
                                            + Tool.allCases.map { rc("tool.\($0.rawValue)") }),
                       .separator, rc("tools.rotateLeft"), rc("tools.rotateRight")]),
            ("Window", AppCommands.windowStart + [.separator] + WindowTabs<ReaderWindow>.menu + [.separator, AppCommands.bringAllToFront]),
            ("Help", [c("help.proof", "Proof Help", "showHelp:", "?")]),
        ])
        NSApp.mainMenu = made.bar
        NSApp.windowsMenu = made.menus["Window"]
        NSApp.helpMenu = made.menus["Help"]
        Frame.setUpKeys()
        AppCommands.shared.answerCheck()   // --commands: the registry and its problems printed, then exit
    }
}

// ---------- the command line: hand the request to the running Proof, or start one with it ----------

/// The program's start, as Swift asks of a program in more than one file.
@main enum ProofMain {
    static func main() {
        AppColour.offeringClear()
        let args = Array(CommandLine.arguments.dropFirst())
        let verbs = ["sync", "open"]
        if let verb = args.first, verbs.contains(verb), Bundle.main.bundleIdentifier != nil,
           ProcessInfo.processInfo.environment["PROOF_GUI"] == nil {
            var req = args
            // a path as given, "~" or relative to where Proof was run (AUCTeX names the PDF without its folder, %o)
            func absolute(_ p: String) -> String {
                let e = (p as NSString).expandingTildeInPath
                return ((e.hasPrefix("/") ? e : (FileManager.default.currentDirectoryPath as NSString).appendingPathComponent(e)) as NSString).standardizingPath
            }
            req[1] = absolute(req[1])
            if verb == "sync", req.count >= 4 { req[3] = absolute(req[3]) }
            let me = ProcessInfo.processInfo.processIdentifier
            if NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).contains(where: { $0.processIdentifier != me }) {
                DistributedNotificationCenter.default().postNotificationName(syncNote, object: nil, userInfo: ["request": req], deliverImmediately: true)
                exit(0)
            }
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.arguments = req
            cfg.activates = verb == "open" || verb == "cite"
            cfg.environment = ["PROOF_GUI": "1"]
            let done = DispatchSemaphore(value: 0)
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: cfg) { _, _ in done.signal() }
            _ = done.wait(timeout: .now() + 10)
            exit(0)
        }

        let app = NSApplication.shared
        let delegate = App()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
}



/// NSDocumentController's list, which a PDF opened through its document adds itself to.
@MainActor final class RecentMenu: NSObject, NSMenuDelegate {
    static let shared = RecentMenu()
    lazy var item: NSMenuItem = {
        let i = NSMenuItem(title: String(localized: "Open Recent"), action: nil, keyEquivalent: "")
        let m = NSMenu(title: String(localized: "Open Recent")); m.delegate = self; i.submenu = m
        return i
    }()
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for u in NSDocumentController.shared.recentDocumentURLs where FileManager.default.fileExists(atPath: u.path) {
            let i = NSMenuItem(title: FileManager.default.displayName(atPath: u.path), action: #selector(open(_:)), keyEquivalent: "")
            i.target = self; i.representedObject = u
            i.image = { let im = NSWorkspace.shared.icon(forFile: u.path); im.size = NSSize(width: 16, height: 16); return im }()
            menu.addItem(i)
        }
        if menu.items.isEmpty { menu.addItem(withTitle: String(localized: "No Recent Files"), action: nil, keyEquivalent: "").isEnabled = false }
        menu.addItem(.separator())
        let clear = NSMenuItem(title: String(localized: "Clear Menu"), action: #selector(clear(_:)), keyEquivalent: ""); clear.target = self
        menu.addItem(clear)
    }
    @objc func open(_ sender: NSMenuItem) {
        guard let u = sender.representedObject as? URL else { return }
        NSApp.delegate.flatMap { $0 as? NSApplicationDelegate }?.application?(NSApp, open: [u])
    }
    @objc func clear(_ sender: Any?) { NSDocumentController.shared.clearRecentDocuments(sender) }
}


/// A page's links for the trial's commands: those landing on an entry of the reference list, or the others.
private func trialLinks(on page: PDFPage, in doc: PDFDocument, citations: Bool) -> [PDFAnnotation] {
    let list = CiteIndex(doc).list
    return page.annotations.filter { a in
        a.type == "Link" && LinkFinder.target(of: a) != nil && ((list?.entry(for: a, on: page) != nil) == citations)
    }
}
