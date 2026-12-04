// Proof: a PDF reader for writing LaTeX, and nothing else. The page alone in a window, read again whenever a build
// rewrites the file (at the same place), and linked to the source both ways by SyncTeX through TeX Live's own
// `synctex`: Neovim's vimtex shows its line here (\lv), and Cmd+click here puts Neovim's cursor on the line it came
// from. Keys are vim's. Built by build.sh into mac/.build/Proof.app (swiftc, signed ad hoc: this Mac's own). This file
// is the app: its window round a Reader (Reader.swift), the menus and the command line.
// Proof sync <pdf> <line> <tex> from vimtex: show <line> of <tex> in <pdf> (the running Proof shows it, or one starts)
// Proof open <pdf> open a PDF
// (Finder, `open -a Proof x.pdf`) open a PDF
import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// The app's own id: local.proof.reader, or a trial's copy's (build.sh trial), so a trial's requests reach the trial alone.
let bundleID = Bundle.main.bundleIdentifier ?? "local.proof.reader"
let syncNote = Notification.Name(bundleID == "local.proof.reader" ? "local.proof.request" : bundleID + ".request")

// ---------- a window: one PDF ----------

/// Proof's window round a Reader (Reader.swift), in the Capsule Mac apps' frame (Sidebar.swift): the page a card on the
/// app colour's wash, its header the buttons asked for and the search, the reader's contents a column beside it. A
/// loose PDF's document: only so the title can show macOS's own popover (Name, Tags, Where) and the system follow the
/// file. It reads nothing and never saves: Proof reads the PDF itself and writes its marks itself (Marks.swift). A
/// LaTeX build and a paper of Capsule Papers' have none: LaTeX writes the one again at each build, and Papers keeps the
/// other in its library's folder by name.
final class PDFFile: NSDocument {
    var moved: ((URL) -> Void)?
    override class var autosavesInPlace: Bool { false }
    override func read(from url: URL, ofType typeName: String) throws {}
    override func data(ofType typeName: String) throws -> Data { throw CocoaError(.featureUnsupported) }
    override var isDocumentEdited: Bool { false }
    /* renamed or moved: by the popover's Name or Where, or by another app while the system watches it */
    override var fileURL: URL? { didSet { if let u = fileURL, u.standardizedFileURL != oldValue?.standardizedFileURL { moved?(u) } } }
}

final class ReaderWindow: NSObject, NSWindowDelegate {
    let reader: Reader
    var url: URL { reader.url }

    // the window: the page's card, the column beside it
    let window: NSWindow
    let holder = NSViewController()
    let model = SidebarModel()
    private var swiping: Any?, escaping: Any?
    /// What has the keys, logged while the setting focusLog is on (defaults write local.proof.reader focusLog -bool
    /// true): each change, the view given them and the calls that gave them, to ~/Library/Logs/Proof/focus.log. Added
    /// 2026-11-23, when a click on the search button left the keys on the page in use and no trial could make it
    /// happen.
    private var keysLog: NSKeyValueObservation?
    /// The column out or away: it slides there (Frame.slide) unless a swipe has already brought it; the place marked in
    /// its lists, and the page's sidebar button put away while the column's own shows.
    var sidebarShown = false {
        didSet {
            guard sidebarShown != oldValue else { return }
            let to: CGFloat = sidebarShown ? 1 : 0
            if model.reveal != to {
                withAnimation(Frame.slide) { model.reveal = to }
            }
            look()
            if sidebarShown { reader.markContents() } else { reader.contentsHidden() }
        }
    }
    var onClose: (() -> Void)?
    private var fullScreen: FullScreenForm?   // full screen without the empty toolbar, the header sliding between its forms (mac/Text/Chrome.swift)
    var onMoved: ((URL, URL) -> Void)?   // the app's table of windows told: from, to

    /* an ordinary PDF's document (PDFFile), behind the window so its title can show the system's popover; none for a
       build or a paper of Papers' */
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
    /// The PDF renamed or moved while open, from its title's popover: the reader, the title, the Chat and the app's
    /// table follow it to its new place.
    private func followMove(to new: URL) {
        let old = reader.url
        reader.moved(to: new)
        model.pdf = new
        onMoved?(old, new)
    }

    init(url: URL) {
        reader = Reader(url: url)
        let kind = NSWindow.self
        window = kind.init(contentRect: NSRect(x: 0, y: 0, width: 760, height: 980),
                           styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        window.title = url.lastPathComponent
        // no bar and no title: the window's own buttons where macOS puts them, Proof's (the sidebar's, zoom, search) on
        // their line over the page, each shown or not by View > Sidebar Button, Zoom Buttons, Search Button
        // (remembered); with none, the page alone to its card's top (look()). A toolbar of nothing, for the title bar's
        // height alone, as Notes' and Text's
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
        look()   // the buttons shown or hidden; the page's inset waits for the page to be in the window (the next look)

        // the frame (Sidebar.swift): the page a card on the wash, and the column parked past the left edge until asked
        // for (t, Ctrl+Cmd+S, the View menu, the button, a swipe), coming in beside the page, which gives it the room
        holder.addChild(reader)
        let lists = reader.contents.view
        // the pages' view, the whole window (Sidebar.swift, PageHost): the column's room its inset, set at every step
        // of the slide
        let page = PageHost(page: reader.view)
        page.setInset = { [weak self] l, r in self?.reader.setInsets(left: l, right: r) }
        reader.onCard = true
        // the lists on the card's own ground: cleared once their view is loaded, as loading sets their style
        for list in [reader.contents.list, reader.contents.pages, reader.contents.marks] as [NSTableView] { list.backgroundColor = .clear }
        let host = NSHostingView(rootView: ProofFrame(model: model, page: page, lists: lists, room: { [weak page] l, full in page?.room(l, full: full) }))
        host.sizingOptions = []
        host.frame = NSRect(x: 0, y: 0, width: 760, height: 980)
        holder.view = host
        window.contentViewController = holder
        swiping = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in self?.swipe(e) ?? e }
        // Esc in the search field ends the search, an empty one too (the field's own Esc only empties it)
        escaping = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, e.window === self.window, e.keyCode == 53, self.model.searching, self.window.firstResponder is NSText else { return e }
            self.endSearch(); return nil
        }
        window.setFrameAutosaveName("Proof")
        if UserDefaults.standard.bool(forKey: "focusLog") { keysLog = ReaderWindow.logKeys(of: window) }
        reader.onPane = { [weak self] p in self?.showPane(p) }
        reader.sidebarOpen = { [weak self] in self?.sidebarShown == true }
        reader.onSearchKey = { [weak self] in self?.askSearch() }
        let pane = Pane(rawValue: UserDefaults.standard.integer(forKey: "pane")) ?? .contents
        reader.contents.show(pane)
        model.pane = pane
        model.choose = { [weak self] p in self?.choosePane(p) }
        model.pdf = reader.url
        model.undoMarks = { [weak self] marks in if !marks.isEmpty { self?.reader.remove(marks, name: String(localized: "Claude's Marks", comment: "Undo action name: a chat turn's marks taken away")) } }
        model.toggle = { [weak self] in self?.toggleContents() }
        // a build's Diff button (Sidebar.swift, BuildTools): ⌘D's, lit while the diff is asked for, dimmed with nothing to compare
        model.toggleDiff = { [weak self] in self?.reader.toggleDiff() }
        reader.onWash = { [weak self] on in self?.model.washHidden = !on }
        reader.onPageUp = { [weak self] up in self?.model.pageUp = up }   // the title rides up with the page (Reader.titleMoved)
        window.representedURL = url   // the Window menu and Mission Control know the window's file
        reader.onDiffState = { [weak self] in guard let self else { return }; self.model.diffOn = self.reader.diffWanted; self.model.canDiff = self.reader.canDiff }
        model.zoom = { [weak self] bigger in guard let self else { return }; if self.reader.diffShown { self.reader.diff?.zoom(bigger ? 1.25 : 1 / 1.25) } else { self.reader.pdf.zoom(in: bigger) } }
        model.step = { [weak self] by in self?.stepFind(by) }
        model.leaveField = { [weak self] in self?.reader.backToPage() }   // the field stays, the keys the page's
        model.typed = { [weak self] q in self?.typed(q) }
        reader.onFound = { [weak self] in
            guard let self else { return }
            self.model.foundCount = self.reader.pdf.matches.count; self.model.foundAt = max(0, self.reader.pdf.matchAt); self.model.seeking = self.reader.seeking != nil
        }
        reader.onSearchEsc = { [weak self] in guard let self, self.model.searching else { return false }; self.endSearch(); return true }
        model.endSearch = { [weak self] in self?.endSearch() }
        model.openSearch = { [weak self] in self?.askSearch() }
        // the tools' rail (Tools.swift): a tool chosen there or by the menu, the colour shared with the marks
        model.chooseTool = { [weak self] t in self?.reader.setTool(t) }
        reader.onTool = { [weak self] t in if self?.model.tool != t { withAnimation(SidebarModel.glassMotion) { self?.model.tool = t } } }   // the colours morph in
        reader.onFold = { [weak self] in if self?.model.railOpen == true { self?.model.toggleRail() } }
        DispatchQueue.main.async { [weak self] in self?.look() }   // again once the window has its size

        restyle()
        reader.start()
    }

   // ---------- the sidebar: the contents or the pages ----------

    /// Opt+Cmd+1, Ctrl+Cmd+S, the buttons: the sidebar opened, showing what it showed last, or closed.
    func toggleContents() {
        let opening = !sidebarShown
        sidebarShown = opening
        if opening { reader.focusContents() } else { reader.backToPage() }
    }
    /// The card's switch, Opt+Cmd+2, 3 and 4: the sidebar open on that pane (chosen again while shown, it stays, as Preview's).
    func choosePane(_ p: Pane) {
        reader.contents.show(p); if p != .results { UserDefaults.standard.set(p.rawValue, forKey: "pane") }   // a search's results not kept
        model.pane = p
        sidebarShown = true
        reader.focusContents()
    }
    /// t, T: the same, but asked for the pane it already shows, the sidebar closes (the key a toggle, as vim's).
    func showPane(_ p: Pane) {
        if sidebarShown && reader.contents.mode == p { toggleContents(); return }
        choosePane(p)
    }

    /// The two-finger swipe across: to the right the column comes, to the left it goes, following the fingers. Begun
    /// over the column, or over the page unless the page is wider than its card.
    private var swipeBegan = false
    private func swipe(_ e: NSEvent) -> NSEvent? {
        guard e.window === window, e.hasPreciseScrollingDeltas, NSEvent.isSwipeTrackingFromScrollEventsEnabled else { return e }
        if e.phase.contains(.began) {
            let overSidebar = model.reveal > 0.5 && e.locationInWindow.x <= Frame.inset + model.column
            let across = reader.pdf.scroller.map { ($0.documentView?.frame.width ?? 0) > $0.contentView.bounds.width + 1 } ?? false
            swipeBegan = overSidebar || !across
            return e
        }
        guard swipeBegan, e.phase.contains(.changed), abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) else {
            if e.phase.contains(.changed) { swipeBegan = false }   // a scroll down: not a swipe
            return e
        }
        swipeBegan = false
        Swipe.follow(e, from: model.reveal.rounded(), least: 0, most: 1) { [weak self] v, t in
            guard let self else { return }
            withTransaction(t) { self.model.reveal = v }
            if v == 0 || v == 1 { self.sidebarShown = v == 1 }   // at a stop: the lists marked, the button, the keys
        }
        return nil
    }

   // ---------- the look: no bar, no title, the buttons asked for ----------

    /// Proof's buttons, each shown or not as the View menu says (all shown at first, for a stranger to find things).
    static let buttons = ["sidebarButton", "zoomButtons", "searchButton"]
    static func shows(_ key: String) -> Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    /// The look: no bar and no title, the buttons asked for on the header over the pages. With any of them, the first
    /// page starts below the header and scrolls up under it to the window's top; with none, the frame's inset above it.
    func look() {
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        let b = SidebarModel.Buttons(sidebar: ReaderWindow.shows("sidebarButton"), zoom: ReaderWindow.shows("zoomButtons"), search: ReaderWindow.shows("searchButton"))
        if model.buttons != b { model.buttons = b }
        let can = reader.canMark   // a build takes no marks: no rail, no tool, no Chat
        if !can, model.pane == .chat { choosePane(.contents) }
        if model.canMark != can { model.canMark = can; if !can { reader.setTool(nil) } }
        document(can && !isPaper(url))
        let any = b.sidebar || b.search   // the header's own: the zoom group is at the bottom right
        guard let root = reader.pdf.superview else { return }
        root.layoutSubtreeIfNeeded()
        let was = reader.barInset, keep = reader.pdf.readingPlace
        reader.barInset = Frame.inset + (any ? Frame.header : 0)
        reader.noInset()
        pocketGone()
        // the text that was at the header's line stays there, at the new inset, and the reader keeps that place
        if let k = keep, abs(reader.barInset - was) > 0.5 { reader.keep(k) }
    }
    /// The system's strip under a bar (its scroll pocket, the band a toolbar gives the scroll view under it) kept clear
    /// over the page's card, whose header is the frame's, as Papers keeps it under its cards' headers: AppKit sets it
    /// again as the page scrolls, so it is cleared again then.
    private var pocketWatched = false
    func pocketGone() {
        guard let sv = reader.pdf.scroller else { return }
        for v in sv.subviews where String(describing: type(of: v)) == "NSScrollPocket" && v.alphaValue != 0 { v.alphaValue = 0 }
        guard !pocketWatched else { return }
        pocketWatched = true
        sv.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: sv.contentView, queue: .main) { [weak self] _ in self?.pocketGone() }
    }
    /// The window's ground, the pages' own: the reader's ground behind the window's buttons too.
    func restyle() {
        let ground = Look.ground(in: window.effectiveAppearance)
        window.backgroundColor = ground
        window.contentView?.layer?.backgroundColor = ground.cgColor
    }

    /// The focusLog's watch: each line the time, the view now with the keys, then the calls from Proof's own code and
    /// AppKit's that moved them (SwiftUI's own left out but for its focus).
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

   // ---------- search: /, Cmd+F, the header's search ----------

    /// /: the field opens in the page card's header (with the Search Button off too, put away after), the caret in it.
    func askSearch() {
        if model.searching { model.focusSearch?() } else { withAnimation(SidebarModel.glassMotion) { model.searching = true } }
    }
    /// The words typed in the field (Find.swift): searched a moment after the last key, so a long document is not
    /// searched at every letter.
    private var searching: DispatchWorkItem?, searched = ""
    func typed(_ q: String) {
        searching?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.search(q) }
        searching = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }
    private func search(_ q: String) { searching?.cancel(); searching = nil; searched = q; reader.find(q) }
    /// Return, ⇧Return and the field's arrows: the next or previous match, the words searched first if not yet.
    func stepFind(_ by: Int) {
        if model.query != searched { search(model.query); return }
        if reader.pdf.matches.isEmpty { if reader.seeking == nil { NSSound.beep() }; return }   // none yet while it finds
        reader.pdf.step(by)
    }
    /// Esc on the page, or the field's close: the search ended, its marks and its list cleared, the field put back into
    /// its button.
    func endSearch() {
        searching?.cancel(); searching = nil; searched = ""
        withAnimation(SidebarModel.glassMotion) { model.searching = false }; model.query = ""
        reader.endFind()
        if model.pane == .results { choosePane(Pane(rawValue: UserDefaults.standard.integer(forKey: "pane")) ?? .contents) }
        reader.backToPage()
    }

   // ---------- the window ----------

    func windowDidChangeEffectiveAppearance(_ n: Notification) { restyle() }
    /// In full screen the page has the screen; the window's buttons and the menu bar come down when the pointer reaches the top.
    func window(_ w: NSWindow, willUseFullScreenPresentationOptions o: NSApplication.PresentationOptions = []) -> NSApplication.PresentationOptions {
        FullScreenBar.options
    }
    func windowWillClose(_ n: Notification) {
        if let s = swiping { NSEvent.removeMonitor(s); swiping = nil }
        if let s = escaping { NSEvent.removeMonitor(s); escaping = nil }
        reader.stop(); onClose?()
        document(false)
    }
}

/// Whether this Proof has the Chat: not the public one, compiled without its files at all.
let proofHasChat = false
/// A paper of Papers': a.bib of the PDF's name beside it, as Papers lays a paper's folder out (its window is the
/// library's, not a document of its own).
func isPaper(_ pdf: URL) -> Bool { FileManager.default.fileExists(atPath: pdf.deletingPathExtension().appendingPathExtension("bib").path) }

// ---------- the app ----------

final class App: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    var readers: [String: ReaderWindow] = [:]
    /// The window in front: what the menus act on.
    var front: ReaderWindow? { let w = NSApp.keyWindow ?? NSApp.mainWindow; return readers.values.first { $0.window === w } }

    func reader(for path: String) -> ReaderWindow? {
        let url = URL(fileURLWithPath: (path as NSString).standardizingPath)
        if let r = readers[url.path] { return r }
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let r = ReaderWindow(url: url)
        readers[url.path] = r
        NSDocumentController.shared.noteNewRecentDocumentURL(url)   // File › Open Recent
        func key(_ u: URL) -> String { (u.path as NSString).standardizingPath }
        r.onClose = { [weak self, unowned r] in
            self?.readers[key(r.url)] = nil
        }
        r.onMoved = { [weak self, unowned r] old, new in self?.readers[key(old)] = nil; self?.readers[key(new)] = r }
        r.window.makeKeyAndOrderFront(nil)
        r.window.makeFirstResponder(r.reader.pdf)
        return r
    }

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


    func applicationDidFinishLaunching(_ n: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false   // no window tabs, as Slides: macOS's default, tabs in full screen, put a second window's tab bar over the header
        Appearance.apply()   // the appearance Settings chose, before any window
        BuildStore.clean()   // the builds kept for the diff, of PDFs unopened 30 days (Diff.swift)
        Updates.shared.start()   // a newer Proof on GitHub, at most once a day (Update.swift)
        // Settings' Rounded corners followed in every window as it changes
        var rounded = PageCorners.radius
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            guard PageCorners.radius != rounded else { return }
            rounded = PageCorners.radius
            self?.readers.values.forEach { $0.reader.cornersChanged() }
        }
        MainActor.assumeIsolated { menus() }
        // Click with keyboard: f in the page or the sidebar, ⌥F anywhere; the PDF's links added, and the mentions with
        // no link the marks found
        MainActor.assumeIsolated {
            Hints.shared.tone = { NSColor(srgbRed: 0x6f / 255.0, green: 0x86 / 255.0, blue: 0xdd / 255.0, alpha: 1) }
            Hints.shared.windowSources = [{ [weak self] w in
                guard let r = self?.readers.values.first(where: { $0.window === w })?.reader else { return [] }
                return r.pdf.linkTargets() + r.mentionTargets()
            }]
            Hints.shared.bareKey = { VimKeys.on }   // bare f is a Vim key too; ⌥F stays
            Hints.shared.install()
        }
        DistributedNotificationCenter.default().addObserver(forName: syncNote, object: nil, queue: .main) { [weak self] note in
            if let req = note.userInfo?["request"] as? [String] { self?.handle(req) }
        }
        let args = Array(CommandLine.arguments.dropFirst()).filter { !$0.hasPrefix("-NS") && !$0.hasPrefix("-Apple") }
        if let i = args.firstIndex(where: { $0 == "sync" || $0 == "open" }) { handle(Array(args[i...])) }
    }
    func application(_ app: NSApplication, open urls: [URL]) {
        for u in urls { _ = reader(for: u.path) }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ n: Notification) { readers.values.forEach { $0.reader.remember() } }

   // ---------- the menus' actions, in the menus' order ----------

    /// Cmd+,: the Settings window, the Capsule Mac apps' (Settings.swift).
    @objc func showSettings(_ sender: Any?) { MainActor.assumeIsolated { ProofSettings.show() } }
    @objc func showHelp(_ sender: Any?) {
        if let readme = Bundle.main.url(forResource: "README", withExtension: "md") { NSWorkspace.shared.open(readme) }
    }
    @objc func toggleTwoPages(_ sender: Any?) {
        UserDefaults.standard.set(!Reader.twoPages, forKey: "twoPages")
        readers.values.forEach { $0.reader.showTwoPages() }
    }
    @objc func toggleVimKeys(_ sender: Any?) { UserDefaults.standard.set(!VimKeys.on, forKey: "vimKeys") }
    @objc func toggleMentionMarks(_ sender: Any?) { UserDefaults.standard.set(!Signs.marking, forKey: "markMentions") }
    @objc func openDocument(_ sender: Any?) {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.pdf]
        if panel.runModal() == .OK, let u = panel.url { _ = reader(for: u.path) }
    }
    /// Cmd+P: the PDF to the Mac's own print panel, as PDFKit prints it.
    @objc func printDocument(_ sender: Any?) { front?.reader.pdf.print(with: NSPrintInfo.shared, autoRotate: true) }
    @objc func findMenu(_ sender: Any?) { front?.askSearch() }
    @objc func findNext(_ sender: Any?) { front?.reader.pdf.step(1) }
    @objc func findPrevious(_ sender: Any?) { front?.reader.pdf.step(-1) }
    @objc func toggleContents(_ sender: Any?) { front?.toggleContents() }
    /// The Proof menu: the frame's, and in the public Proof Check for Updates… after About, where Apple puts it (Update.swift)
    private func proofMenu(_ m: [AppCommands.Entry]) -> [AppCommands.Entry] {
        var m = m
        m.insert(.command(.init(id: "app.updates", title: "Check for Updates…", action: "checkForUpdates:")), at: 1)
        return m
    }
    @objc func checkForUpdates(_ sender: Any?) { Task { await Updates.shared.check(byHand: true) } }
    @objc func showPages(_ sender: Any?) { front?.showPane(.pages) }
    @objc func showContents(_ sender: Any?) { front?.showPane(.contents) }
    @objc func showMarks(_ sender: Any?) { front?.showPane(.marks) }
    @objc func showChat(_ sender: Any?) { guard proofHasChat, let r = front, r.model.canMark else { return }; r.showPane(.chat) }
    /// Tools › Annotate, Preview's items and keys: the selection marked in the colour used last; Note opens its note.
    @objc func highlightText(_ sender: Any?) { front?.reader.markSelection(.highlight) }
    @objc func underlineText(_ sender: Any?) { front?.reader.markSelection(.underline) }
    @objc func addNote(_ sender: Any?) { guard let r = front?.reader else { return }; r.markSelection(r.bar.kind.subtype, note: true) }
    /// ⇧⌘A: the tools' rail expanded or folded.
    @objc func toggleMarkup(_ sender: Any?) { guard let r = front, r.model.canMark else { return }; r.model.toggleRail() }
    /// Tools › Annotate › a tool: chosen (the rail expanded to show it), or put away when chosen already.
    @objc func pickTool(_ sender: NSMenuItem) {
        guard let r = front, Tool.allCases.indices.contains(sender.tag) else { return }
        let t = Tool.allCases[sender.tag]
        if !r.model.railOpen { r.model.railOpen = true }
        r.reader.setTool(r.model.tool == t ? nil : t)
    }
    /// The zoom: the diff's two sides while it shows (Diff.swift), else the page. Delete Mark, ⌘⌫ as the Capsule apps'
    /// Move to Trash, in the front window (Reader.deleteMarkCommand).
    @objc func deleteMark(_ sender: Any?) { front?.reader.deleteMarkCommand() }
    @objc func zoomIn(_ sender: Any?) { guard let r = front?.reader else { return }; if r.diffShown { r.diff?.zoom(1.25) } else { r.pdf.zoom(in: true) } }
    @objc func zoomOut(_ sender: Any?) { guard let r = front?.reader else { return }; if r.diffShown { r.diff?.zoom(1 / 1.25) } else { r.pdf.zoom(in: false) } }
    @objc func fitWidth(_ sender: Any?) { guard let r = front?.reader else { return }; if r.diffShown { r.diff?.zoom(nil) } else { r.pdf.fitWidth() } }
    /// ⌘D: what the last build changed, the build before and this one at once (Diff.swift), or the page again.
    @objc func toggleDiff(_ sender: Any?) { front?.reader.toggleDiff() }
    @objc func wholePage(_ sender: Any?) { front?.reader.pdf.wholePage() }
    @objc func darkPage(_ sender: Any?) { front?.reader.toggleInvert() }
    /// View > Sidebar Button, Zoom Buttons, Search Button: each shown or not, in every window, remembered.
    @objc func toggleButton(_ sender: NSMenuItem) {
        guard Self.buttons.indices.contains(sender.tag) else { return }
        let key = Self.buttons[sender.tag].key
        UserDefaults.standard.set(!ReaderWindow.shows(key), forKey: key)
        readers.values.forEach { $0.look() }
    }
    @objc func goBack(_ sender: Any?) { front?.reader.pdf.jump(back: true) }
    @objc func goForward(_ sender: Any?) { front?.reader.pdf.jump(back: false) }
    @objc func firstPage(_ sender: Any?) { guard let v = front?.reader.pdf else { return }; v.markJump(); v.scrollToEnd(false) }
    @objc func lastPage(_ sender: Any?) { guard let v = front?.reader.pdf else { return }; v.markJump(); v.scrollToEnd(true) }
    /// Opt+Cmd+G: a page by its number, asked in a sheet on the window.
    @objc func goToPage(_ sender: Any?) {
        guard let r = front, let d = r.reader.pdf.document else { return }
        let ask = NSAlert(); ask.messageText = String(localized: "Go to Page")
        ask.informativeText = String(localized: "1 to \(d.pageCount)", comment: "Go to Page: the page numbers there are")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 120, height: 24))
        field.stringValue = r.reader.pdf.shownPage.map { String($0.0) } ?? ""
        ask.accessoryView = field; ask.addButton(withTitle: String(localized: "Go", comment: "Go to Page: the button")); ask.addButton(withTitle: String(localized: "Cancel"))
        ask.window.initialFirstResponder = field
        ask.beginSheetModal(for: r.window) { answer in
            if answer == .alertFirstButtonReturn, let n = Int(field.stringValue.trimmingCharacters(in: .whitespaces)) { r.reader.pdf.goToPage(n) }
            r.window.makeFirstResponder(r.reader.pdf)
        }
    }
    /// The toggles checked as they are; the sidebar's item titled Show or Hide as the sidebar is (Preview's).
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(deleteMark(_:)) { return front?.reader.pickedMark != nil || (NSApp.keyWindow?.firstResponder as? NSTextView)?.isEditable == true }
        if item.action == #selector(toggleTwoPages(_:)) { item.state = Reader.twoPages ? .on : .off }
        if item.action == #selector(toggleVimKeys(_:)) { item.state = VimKeys.on ? .on : .off }
        if item.action == #selector(toggleMentionMarks(_:)) { item.state = Signs.marking ? .on : .off }
        if item.action == #selector(toggleButton(_:)), Self.buttons.indices.contains(item.tag) { item.state = ReaderWindow.shows(Self.buttons[item.tag].key) ? .on : .off }
        if item.action == #selector(toggleContents(_:)), let r = front { item.title = r.sidebarShown ? String(localized: "Hide Sidebar") : String(localized: "Show Sidebar") }
        if item.action == #selector(toggleDiff(_:)) { item.title = front?.reader.diffShown == true ? String(localized: "Hide Diff") : String(localized: "Show Diff") }
        if item.action == #selector(toggleMarkup(_:)) {
            item.title = front?.model.railOpen == true ? String(localized: "Hide Markup Tools") : String(localized: "Show Markup Tools")
            return front?.model.canMark == true
        }
        if item.action == #selector(pickTool(_:)) {
            item.state = Tool.allCases.indices.contains(item.tag) && front?.model.tool == Tool.allCases[item.tag] ? .on : .off
            return front?.model.canMark == true
        }
        return true
    }

    /// The menu bar, made from the Mac apps' registry, so that the palette offers every item and tools/commands.sh
    /// checks the keys: each command once, by id, with its title, key and action, the items and their keys as they
    /// were, but ⌘P: the palette's, as in every Capsule app, and Print on ⇧⌘P, the two swapped.
    @MainActor func menus() {
        func c(_ id: String, _ title: LocalizedStringResource, _ action: String, _ key: String = "", _ mods: NSEvent.ModifierFlags = .command,
               tag: Int = 0) -> AppCommands.Entry {
            .command(.init(id: id, title: title, action: action, key: key, mods: mods, tag: tag))
        }
        // the sidebar's second key, Ctrl+Cmd+S, the Mac's common one, from an item not shown: no command of its own
        let sidebarKey = NSMenuItem(title: String(localized: "Hide Sidebar"), action: #selector(toggleContents(_:)), keyEquivalent: "s")
        sidebarKey.keyEquivalentModifierMask = [.control, .command]; sidebarKey.isHidden = true; sidebarKey.allowsKeyEquivalentWhenHidden = true
        // the arrows as a menu's keys (Previous and Next Page, Preview's Up and Down)
        let up = String(Character(UnicodeScalar(NSUpArrowFunctionKey)!)), down = String(Character(UnicodeScalar(NSDownArrowFunctionKey)!))
        let made = AppCommands.shared.menuBar([
            ("Proof", proofMenu(AppCommands.appMenu("Proof"))),
            ("File", [c("file.open", "Open…", "openDocument:", "o"), .item(RecentMenu.shared.item), c("file.close", "Close", "performClose:", "w"), .separator,
                      c("file.print", "Print…", "printDocument:", "p", [.shift, .command])]),
            // Edit: copying what is selected and finding, with the Mac's keys (copy: and selectAll: are PDFKit's own;
            // undo, the window's: a mark made or taken away)
            ("Edit", [c("edit.undo", "Undo", "undo:", "z"), c("edit.redo", "Redo", "redo:", "z", [.shift, .command]), .separator,
                      c("edit.copy", "Copy", "copy:", "c"), c("edit.selectAll", "Select All", "selectAll:", "a"), .separator,
                      c("edit.deleteMark", "Delete Mark", "deleteMark:", "\u{8}"), .separator,
                      c("edit.find", "Find…", "findMenu:", "f"), c("edit.findNext", "Find Next", "findNext:", "g"),
                      c("edit.findPrevious", "Find Previous", "findPrevious:", "g", [.shift, .command])]),
            // View: every key of the page's a menu item too, for a hand without them; the sidebar's three as Preview's
            // View menu has them: Hide or Show Sidebar Opt+Cmd+1, Thumbnails Opt+Cmd+2, Table of Contents Opt+Cmd+3
            ("View", [AppCommands.paletteItem, .separator,
                      c("view.sidebar", "Hide Sidebar", "toggleContents:", "1", [.option, .command]), .item(sidebarKey),
                      c("view.thumbnails", "Thumbnails", "showPages:", "2", [.option, .command]),
                      c("view.contents", "Table of Contents", "showContents:", "3", [.option, .command]),
                      c("view.marks", "Highlights and Notes", "showMarks:", "4", [.option, .command])]
                     + (proofHasChat ? [c("view.chat", "Chat", "showChat:", "5", [.option, .command])] : [])   // none in the public Proof
                     + [c("view.markup", "Show Markup Tools", "toggleMarkup:", "a", [.shift, .command]),   // Preview's key for its Markup toolbar
                      c("view.diff", "Show Diff", "toggleDiff:", "d"),   // Capsule Slides' ⌘D, the word Diff as there
                      .separator,
                      c("view.zoomIn", "Zoom In", "zoomIn:", "="), c("view.zoomOut", "Zoom Out", "zoomOut:", "-"),
                      c("view.fitWidth", "Fit Width", "fitWidth:", "0"), c("view.wholePage", "Whole Page", "wholePage:"),
                      .separator,
                      c("view.darkPage", "Dark Page", "darkPage:"), .command(Hints.command),
                      .separator,
                      // Settings' switches a click away, and two pages side by side
                      c("view.twoPages", "Two Pages", "toggleTwoPages:"),
                      c("view.vimKeys", "Vim Keys", "toggleVimKeys:"), c("view.markMentions", "Mark Links and References", "toggleMentionMarks:"),
                      .separator]
                      + Self.buttons.enumerated().map { i, b in c("view.\(b.key)", b.title, "toggleButton:", tag: i) }
                      + [c("view.fullScreen", "Enter Full Screen", "toggleFullScreen:", "f", [.control, .command])]),
            // Go: moving through the document, Safari's and Preview's keys
            ("Go", [c("go.back", "Back", "goBack:", "["), c("go.forward", "Forward", "goForward:", "]"), .separator,
                    c("go.previousPage", "Previous Page", "goToPreviousPage:", up, [.option]), c("go.nextPage", "Next Page", "goToNextPage:", down, [.option]),   // PDFKit's own
                    c("go.firstPage", "First Page", "firstPage:"), c("go.lastPage", "Last Page", "lastPage:"),
                    c("go.page", "Go to Page…", "goToPage:", "g", [.option, .command])]),
            // Tools › Annotate: marking the selection, Preview's items and keys, then the rail's tools (Tools.swift),
            // each a toggle
            ("Tools", [.submenu("Annotate", [
                c("annotate.highlight", "Highlight Text", "highlightText:", "h", [.control, .command]),
                c("annotate.underline", "Underline Text", "underlineText:", "u", [.control, .command]), .separator,
                c("annotate.note", "Note", "addNote:", "n", [.control, .command]), .separator]
                + Tool.allCases.enumerated().map { i, t in c("tool.\(t.rawValue)", t.title, "pickTool:", tag: i) }),
                       .separator,
                       // the page turned, Preview's items and keys
                       c("tools.rotateLeft", "Rotate Left", "rotateLeft:", "l"), c("tools.rotateRight", "Rotate Right", "rotateRight:", "r")]),
            ("Window", [c("window.minimize", "Minimize", "performMiniaturize:", "m"), c("window.zoom", "Zoom", "performZoom:"), .separator,
                        c("window.front", "Bring All to Front", "arrangeInFront:")]),
            // Help: its search finds any menu's command; Proof Help, the README (keys, the editor's setup)
            ("Help", [c("help.proof", "Proof Help", "showHelp:", "?")]),
        ])
        NSApp.mainMenu = made.bar
        NSApp.windowsMenu = made.menus["Window"]
        NSApp.helpMenu = made.menus["Help"]
        AppCommands.shared.answerCheck()   // --commands: the registry and its problems printed, then exit (tools/commands.sh)
    }
    /// The header's buttons View shows or hides, by the setting each is kept under; a menu item's tag is its place here.
    static let buttons: [(key: String, title: LocalizedStringResource)] = [("sidebarButton", "Sidebar Button"), ("zoomButtons", "Zoom Buttons"), ("searchButton", "Search Button")]
}

// ---------- the command line: hand the request to the running Proof, or start one with it ----------

/// The program's start, as Swift asks of a program in more than one file (Hints.swift beside this one): the code that
/// was this file's top level, unchanged.
@main enum ProofMain {
    static func main() {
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



/// File › Open Recent: the PDFs Proof opened, newest first, as the Mac keeps them (NSDocumentController's list, which a
/// PDF opened through its document adds itself to, and Proof adds each one it reads); Clear Menu at the foot.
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

