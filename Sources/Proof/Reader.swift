// Reader: one PDF read, the part of Proof a window holds: the page with vim's keys (ProofView), the sidebar's lists
// (the outline and the pages), the page number's badge, the file read again in place when a build rewrites it, the
// place remembered, SyncTeX both ways (SyncTeX.swift) and search. Proof's window holds it (ReaderWindow, Proof.swift),
// and Papers' reader tab is to: nothing here names a window's toolbar, title or menus.
import AppKit
import PDFKit
import CoreImage

extension NSLayoutConstraint { func named(_ id: String) -> NSLayoutConstraint { identifier = id; return self } }

// ---------- the look ----------

/// The Mac's own look: the system's color behind pages, as Preview's, by day and at night, and PDFKit's own page shadow
/// on it.
enum Look {
    static func ground(in appearance: NSAppearance) -> NSColor {
        var c = NSColor(srgbRed: 0.9, green: 0.9, blue: 0.9, alpha: 1)
        appearance.performAsCurrentDrawingAppearance { c = NSColor.underPageBackgroundColor.usingColorSpace(.sRGB) ?? c }
        return c
    }
    static let mark = NSColor(calibratedRed: 1.0, green: 0.84, blue: 0.25, alpha: 0.45)   // the line \lv shows
}

// ---------- the page ----------

final class ProofView: PDFView {
    var onBackward: ((Int, CGPoint) -> Void)?
    var onSearchKey: (() -> Void)?
    var onSearchEsc: (() -> Bool)?   // Esc on the page: the host's open search ended, if one is
    var onStep: (() -> Void)?   // a match gone to (n, N, ⌘G, the field's arrows): its count and its row told
    var selectingMatch = false   // the selection is the match a search went to, until the reader selects (no marking bar)
    var onInvert: (() -> Void)?
    var onRotate: ((Int) -> Void)?
    /// Tools › Rotate Left and Right, sent to the page (Reader.rotate).
    @objc func rotateLeft(_ sender: Any?) { onRotate?(-90) }
    @objc func rotateRight(_ sender: Any?) { onRotate?(90) }
    var onContents: (() -> Void)?
    var onPages: (() -> Void)?
    private var pendingG = false
    private var count = ""   // a count typed before G or gg: the page to go to (12G), as vim's line
    var matches: [PDFSelection] = [], matchAt = -1
    /* the matches highlighted a page at a time, only the pages shown and one either side, each page's in one selection:
       PDFKit's highlightedSelections costs per selection it is given (react-native-better-pdf #29 measured macOS
       PDFKit, 204 ms for 120,000; its #36 the fix), and every match given at once held the window 1.4 s on "e" in a
       550-page PDF */
    private var matchesOn: [Int: [Int]] = [:]   // a page's matches, by their place in matches
    private var pageMarks: [Int: PDFSelection] = [:]   // a page's matches as one selection, made when the page is shown
    private var marked: [Int] = []   // the pages whose matches are highlighted now
    /// The tool chosen on the rail (Tools.swift): the mouse is its, not the selection's, and the pointer its.
    var tool: Tool?
    var onToolDown: ((NSEvent) -> Void)?
    var onEsc: ((Bool) -> Void)?   // Esc on the page: true with a tool chosen (put away), false with nothing to clear (the rail folds)
    /// The pointer over the page, in the view's points; nil when a click, a key or a scroll comes (Cite.swift).
    var onPointer: ((NSPoint?) -> Void)?
    var onPointerLeft: (() -> Void)?   // gone from the view (out of the window)
    /// A press, first: true when it was answered (a mention found, followed as a link is: Cite.swift).
    var onPress: ((NSPoint) -> Bool)?
    private var pointerArea: NSTrackingArea?
    /// Its own tracking area, so that the pointer's leaving is told (PDFKit's own areas tell its moves), in any window
    /// state: Proof is read beside the editor, the editor in front.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = pointerArea { removeTrackingArea(a) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(a); pointerArea = a
    }
    override func mouseExited(with e: NSEvent) { super.mouseExited(with: e); onPointerLeft?(); onHover?(nil) }
    /// The pointer moved, in the window's points, with a tool or none; nil on a press or out of the view (NoteHover).
    var onHover: ((NSPoint?) -> Void)?
    override func scrollWheel(with e: NSEvent) { onPointer?(nil); super.scrollWheel(with: e) }

    override var acceptsFirstResponder: Bool { true }

    var scroller: NSScrollView? {
        func find(_ v: NSView) -> NSScrollView? { if let s = v as? NSScrollView { return s }; for c in v.subviews { if let s = find(c) { return s } }; return nil }
        return find(self)
    }

    /// The scroll's range: from the top, where the first page stands below the bar (the system's inset), to the end.
    /// The scroll view's insets in the page's points, as the scroll is: they are the screen's, and PDFKit zooms by the
    /// scroll view's magnification, so the clip's bounds are the page's.
    func pageInsets(_ s: NSScrollView) -> NSEdgeInsets {
        let m = max(0.01, s.magnification), i = s.contentInsets
        return NSEdgeInsets(top: i.top / m, left: i.left / m, bottom: i.bottom / m, right: i.right / m)
    }
    /// A place in the PDF as the reader sees it: across, the page's point at the middle of the pages' room (the window
    /// less the sidebar's), and down, the line of the pages at the window's top edge, both in the page's points, the
    /// same at any zoom. The middle, as Zathura and Sioyek keep it, so a place carried to another width (a resize, the
    /// sidebar, another screen, Ctrl-o after any of them) stays centred where the left edge would not. The pages fill
    /// the header everywhere but at the top, so a line above the first page's top is the top: put back as the first
    /// page on the header's line at the zoom and inset of the moment, which a line kept from another zoom is not. Every
    /// place kept and put back is one.
    struct ReadingPlace: Equatable { var x: CGFloat; var line: CGFloat }
    /// Inside a change of the view's size: PDFKit fits the page again there, before anyone is told of the new width,
    /// and the scroll that makes is not the reader's.
    private(set) var resizingFrame = false
    override func setFrameSize(_ s: NSSize) { resizingFrame = true; super.setFrameSize(s); resizingFrame = false }
    var readingPlace: ReadingPlace? {
        guard let s = scroller, let doc = s.documentView else { return nil }
        let o = s.contentView.bounds.origin
        return ReadingPlace(x: o.x + middleAcross(s), line: doc.isFlipped ? o.y : o.y + s.contentView.bounds.height)
    }
    func setReadingPlace(_ p: ReadingPlace) {
        guard let s = scroller, let doc = s.documentView else { return }
        let r = range(s, doc), atTop = doc.isFlipped ? p.line < 0 : p.line > doc.frame.height
        let y = atTop ? (doc.isFlipped ? r.top : r.end) : doc.isFlipped ? p.line : p.line - s.contentView.bounds.height
        setOrigin(NSPoint(x: p.x - middleAcross(s), y: min(max(r.top, y), r.end)))
    }
    /// From the scroll's x to the middle of the pages' room: the sidebar's inset and half the room.
    func middleAcross(_ s: NSScrollView) -> CGFloat {
        let ins = pageInsets(s)
        return ins.left + (s.contentView.bounds.width - ins.left - ins.right) / 2
    }
    func range(_ s: NSScrollView, _ doc: NSView) -> (top: CGFloat, end: CGFloat) {
        let ins = pageInsets(s), clip = s.contentView.bounds.height
        return (-ins.top, max(-ins.top, doc.frame.height - clip + ins.bottom))
    }
    /// Scrolls the text by `dy` points of the page (the scroll is in the page's points: zoomed in, a step shows larger), down for positive.
    func scrollBy(_ dy: CGFloat) {
        guard let s = scroller, let doc = s.documentView else { return }
        endGlide(finish: true)
        let clip = s.contentView, r = range(s, doc)
        var o = clip.bounds.origin
        o.y = min(max(r.top, o.y + (doc.isFlipped ? dy : -dy)), r.end)
        setOrigin(o)
    }
    /// Scrolls by `dy` as `scrollBy`, gliding there in `duration`, quick at first and settling. d, u and the space bar
    /// glide in 0.2 s: they move half a window or most of one, and the eye lost its line when the text jumped. j, k, h
    /// and l (`duration` nil) glide at d's speed instead, their time from how far they move on the screen, up to d's:
    /// unzoomed their step is over in a frame or three, as good as instant; zoomed in, where the same lines of the page
    /// are a long way on the screen, it glides as d does. A step smaller on the screen than `cutBelow` of the window is
    /// not glided at all but cut, as Preview's arrow keys: the eye follows a few lines' jump, and a cut keeps every
    /// picture sharp, where a held key's glide read as a blur. gg, G and the jumps arrive at once, as vim's. A press
    /// while it glides adds to where it is heading and goes on from where it is; the trackpad or a jump moving the
    /// scroll ends it. A key held (`held`: the key's repeats) moves at one steady speed, each repeat's step spread
    /// evenly until the next: glided, each step was over well before the next repeat came, and the text went in pulses.
    func glideBy(_ dy: CGFloat, in duration: CFTimeInterval? = 0.2, held: Bool = false) {
        guard let s = scroller, let doc = s.documentView else { return }
        let r = range(s, doc), heading = glide?.to ?? s.contentView.bounds.origin
        glide(to: NSPoint(x: heading.x, y: min(max(r.top, heading.y + (doc.isFlipped ? dy : -dy)), r.end)), in: duration, held: held, step: abs(dy))
    }
    /// Sideways by `dx` points, right for positive, as `glideBy`: only where the page is wider than the window (zoomed in).
    func glideSideways(_ dx: CGFloat, in duration: CFTimeInterval? = nil, held: Bool = false) {
        guard let s = scroller, let doc = s.documentView else { return }
        let ins = pageInsets(s), heading = glide?.to ?? s.contentView.bounds.origin
        let x = min(max(-ins.left, heading.x + dx), max(-ins.left, doc.frame.width - s.contentView.bounds.width + ins.right))
        glide(to: NSPoint(x: x, y: heading.y), in: duration, held: held, step: abs(dx))
    }
    /// d's speed on the screen, points a second: half a window of about 1000 in its 0.2 s.
    static let glideSpeed: CGFloat = 2500
    /// A key's step on the screen below which it is cut, as a share of the window's height: a fifth.
    static let cutBelow: CGFloat = 0.2
    private func glide(to: NSPoint, in duration: CFTimeInterval?, held: Bool, step: CGFloat) {
        guard let s = scroller else { return }
        let clip = s.contentView, at = clip.bounds.origin
        guard abs(to.x - at.x) > 0.5 || abs(to.y - at.y) > 0.5 else { return }
        // the scroll is in the page's points; the screen's are the clip's frame to its bounds
        let scale = clip.frame.height / max(1, clip.bounds.height)
        if duration == nil, step * scale < Self.cutBelow * clip.frame.height {
            endGlide()
            setOrigin(to); return
        }
        let onScreen = hypot(to.x - at.x, to.y - at.y) * scale
        // held: straight, over a little more than the repeat's interval, so the next repeat comes while it still moves;
        // what is left then is the same each time, and the speed is one step an interval
        let time = held ? NSEvent.keyRepeatInterval * 1.2 : duration ?? min(0.2, onScreen / Self.glideSpeed)
        glide = (at, to, CACurrentMediaTime(), time, held, at)
        if glideLink == nil { let l = displayLink(target: self, selector: #selector(glideStep(_:))); l.add(to: .main, forMode: .common); glideLink = l }
    }
    private var glide: (from: NSPoint, to: NSPoint, start: CFTimeInterval, duration: CFTimeInterval, steady: Bool, set: NSPoint)?
    private var glideLink: CADisplayLink?
    @objc private func glideStep(_ link: CADisplayLink) {
        guard let g = glide, let s = scroller else { endGlide(); return }
        let now = s.contentView.bounds.origin
        guard abs(now.x - g.set.x) < 0.5, abs(now.y - g.set.y) < 0.5 else { endGlide(); return }
        let t = min(1, (CACurrentMediaTime() - g.start) / g.duration), eased = g.steady ? t : 1 - pow(1 - t, 3)
        setOrigin(NSPoint(x: g.from.x + (g.to.x - g.from.x) * eased, y: g.from.y + (g.to.y - g.from.y) * eased))
        glide?.set = s.contentView.bounds.origin
        if t >= 1 { endGlide() }
    }
    /// The glide ended where it is; `finish`: at where it was heading, as a step goes on from there.
    func endGlide(finish: Bool = false) {
        if finish, let g = glide { setOrigin(g.to) }
        glide = nil; glideLink?.invalidate(); glideLink = nil
    }
    /// A rect of a page brought into view a third of the way down, by moving the scroll itself (PDFKit's go(to:)
    /// scrolls in its own animated way, which the keys then fought).
    func reveal(_ rect: CGRect, on page: PDFPage) {
        guard let s = scroller, let doc = s.documentView else { return }
        layoutDocumentView()
        let inDoc = doc.convert(convert(rect, from: page), from: self)
        let clip = s.contentView, r = range(s, doc)
        var o = clip.bounds.origin
        let target = doc.isFlipped ? inDoc.minY - clip.bounds.height / 3 : inDoc.maxY + clip.bounds.height / 3 - clip.bounds.height
        o.y = min(max(r.top, target), r.end)
        if inDoc.width < clip.bounds.width { o.x = clip.bounds.origin.x } else { o.x = max(0, inDoc.minX - 40) }
        setOrigin(o)
    }
    /// A rect of a page wholly in view: inside the window, below the toolbar's buttons.
    func inView(_ rect: CGRect, on page: PDFPage) -> Bool {
        guard let s = scroller, let doc = s.documentView else { return false }
        layoutDocumentView()
        let inDoc = doc.convert(convert(rect, from: page), from: self)
        var seen = s.contentView.bounds
        let under = pageInsets(s).top   // the part under the buttons is not counted as seen
        if doc.isFlipped { seen.origin.y += under }
        seen.size.height -= under
        return seen.contains(inDoc)
    }
    func scrollToEnd(_ end: Bool) {
        guard let s = scroller, let doc = s.documentView else { return }
        let r = range(s, doc)
        setOrigin(NSPoint(x: s.contentView.bounds.origin.x, y: end == doc.isFlipped ? r.end : r.top))
    }
    var debugScroll: String {
        guard let s = scroller, let doc = s.documentView else { return "none" }
        return "inset \(Int(s.contentInsets.top)) x \(Int(s.contentView.bounds.origin.x)) origin \(Int(s.contentView.bounds.origin.y)) clip \(Int(s.contentView.bounds.height)) doc \(Int(doc.frame.height)) flipped \(doc.isFlipped) \(type(of: doc))"
    }
    var pageStep: CGFloat { (scroller?.contentView.bounds.height ?? bounds.height) }

   // ---------- the jump list, as vim's: Ctrl-o back to where a jump left, Ctrl-i forward again ----------
    // A jump is a link followed (a \ref, a \cite), a search's match, gg and G, and \lv; the place is the scroll's own.
    var back: [ReadingPlace] = [], forward: [ReadingPlace] = []
    var origin: NSPoint? { scroller?.contentView.bounds.origin }
    /// The one way the page's view moves its scroll: through the clip view's constrainBoundsRect, which keeps it inside
    /// the pages' ends and centres pages narrower than the window, as Skim moves its own and Diff.swift its two.
    func setOrigin(_ o: NSPoint) {
        guard let s = scroller else { return }
        let clip = s.contentView
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: o, size: clip.bounds.size)).origin); s.reflectScrolledClipView(clip)
    }
    /// Remembers the place before a jump.
    func markJump(from place: ReadingPlace? = nil) {
        guard let o = place ?? readingPlace else { return }
        if let last = back.last, abs(last.line - o.line) < 1, abs(last.x - o.x) < 1 { return }
        back.append(o); if back.count > 100 { back.removeFirst() }
        forward.removeAll()
    }
    func jump(back goingBack: Bool) {
        guard let here = readingPlace else { return }
        if goingBack { guard let to = back.popLast() else { NSSound.beep(); return }; forward.append(here); setReadingPlace(to); onBack?() }
        else { guard let to = forward.popLast() else { NSSound.beep(); return }; back.append(here); setReadingPlace(to) }
    }
    /// A jump made by following a link (a click on one, the reference card, Click with keyboard), told with the page it
    /// left, for the way back's capsule (BackPill.swift); going back told too.
    var onLinkJump: ((Int) -> Void)?
    var onBack: (() -> Void)?
    private var fromLink = false
    /// A press on a link inside the PDF: where the page was, the page shown, the link's target page. PDFKit follows a
    /// clicked link by a way of its own, not through go(to:), so the jump is told from what happened: the click over,
    /// the page moved to the target's page.
    private var press: (place: ReadingPlace, page: Int, target: PDFPage)?
    /// The press looked at once the click is over, and again a turn later (PDFKit may follow the link after the release
    /// is handled): a jump told when the page has moved to the target's page; the press dropped at the last look.
    private func pressEnded(last: Bool) {
        guard let p = press else { return }
        if let now = readingPlace, abs(now.line - p.place.line) > 1 || abs(now.x - p.place.x) > 1,
           let doc = document, let shown = shownPage?.0, shown == doc.index(for: p.target) + 1 {
            press = nil
            markJump(from: p.place)
            onLinkJump?(p.page)
        } else if last { press = nil }
    }
    private func clickOver() {
        pressEnded(last: false)
        DispatchQueue.main.async { [weak self] in self?.pressEnded(last: true) }
    }
    /// A link followed inside the PDF (PDFKit's own navigation): a jump.
    override func go(to destination: PDFDestination) {
        let wasLink = fromLink, left = shownPage?.0
        fromLink = false
        markJump(); super.go(to: destination)
        if wasLink, let left { onLinkJump?(left) }
    }
    override func go(to page: PDFPage) { markJump(); super.go(to: page) }

    /// The page shown, by the place itself (the page under the middle of the window), and how many there are.
    var shownPage: (Int, Int)? {
        guard let s = scroller, let doc = s.documentView, let d = document, d.pageCount > 0 else { return nil }
        let c = s.contentView.bounds
        let mid = convert(NSPoint(x: c.midX, y: c.midY), from: doc)
        guard let p = page(for: mid, nearest: true) else { return nil }
        return (d.index(for: p) + 1, d.pageCount)
    }

    /// Chrome's zoom levels, its PDF viewer's too: gentle near 100%, wider further out. Past Chrome's 500%, the same
    /// widening on to 2000%, Skim's ceiling: a figure's labels, a subscript, need it.
    static let zoomLevels: [CGFloat] = [0.25, 1 / 3, 0.5, 2 / 3, 0.75, 0.8, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3, 4, 5,
                                        6, 8, 10, 12, 16, 20]
    /// Zoomed a level in (true) or out (the keys, the zoom buttons, the menus), eased (zoomEased): the next of Chrome's
    /// levels past the zoom now, as its PDF viewer's zoomIn does, one within 5% passed over, so a fitted page at 124%
    /// goes to 150%, 175%, 200%; a step while one eases goes on from where that one is heading, so quick presses add up
    /// rather than wait.
    func zoom(in bigger: Bool) {
        let now = zoomTarget ?? scaleFactor
        // the fitted width one of the levels, whatever it is now (the window's width, the column): stepped onto, the
        // page is fitted again, as Cmd+0 fits it; a level within 5% of it gives way
        let fit = autoScales ? scaleFactor : scaleFactorForSizeToFit
        let levels = (ProofView.zoomLevels.filter { max($0, fit) / min($0, fit) > 1.05 } + [fit]).sorted()
        // a level within 5% of the zoom now is passed over, so a press always shows (a fitted 124% went to 125%)
        let next = bigger ? levels.first { $0 > now * 1.05 } ?? levels.last! : levels.last { $0 < now / 1.05 } ?? levels.first!
        if next == fit { fitWidth() } else { zoomEased(to: next) }
    }
    /// The zoom eased to a scale in 0.2 s, easing out, as Preview's: the scroll view's magnification set through its
    /// animator (NSScrollView.magnification, Apple's way to animate a zoom, as TextEdit's ScalingScrollView does),
    /// which PDFKit's scale follows at every step, its pages drawn sharp throughout (tested the same day). Around the
    /// middle of what is in view, or the point given; `then` once it has arrived. PDFKit sends no scale change for it,
    /// so the zoom it heads for is told (onZoom: the badge).
    func zoomEased(to target: CGFloat, around point: NSPoint? = nil, then: (() -> Void)? = nil) {
        let t = min(max(target, ProofView.zoomLevels.first!), ProofView.zoomLevels.last!)
        guard let s = scroller, window != nil else { autoScales = false; scaleFactor = t; then?(); return }
        autoScales = false
        zoomTarget = t
        onZoom?(t)
        let clip = s.contentView.bounds, centre = point ?? NSPoint(x: clip.midX, y: clip.midY)   // the clip's bounds are the document's points
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = 0.2 * MarkBar.slow
            c.timingFunction = CAMediaTimingFunction(name: .easeOut)
            s.animator().setMagnification(t, centeredAt: centre)
        }, completionHandler: { [weak self] in
            guard let self, self.zoomTarget == t else { return }   // another zoom took over: its own end runs
            self.zoomTarget = nil
            then?()
        })
    }
    private(set) var zoomTarget: CGFloat?
    var onZoom: ((CGFloat) -> Void)?   // an eased zoom begun, the scale it heads for (Reader: the badge)
    /// Fit Width (0, Cmd+0, the menus): eased to the width's scale, then the fitting PDFKit's own again (a resize refits).
    func fitWidth() {
        guard !autoScales || zoomTarget != nil else { return }
        zoomEased(to: scaleFactorForSizeToFit) { [weak self] in self?.autoScales = true }
    }

   // ---------- the right-click menu: PDFKit's own, and the page's most used ----------
    var onFitWidth: (() -> Void)?
    /// PDFKit's own Zoom In and Zoom Out, eased: these names are what the View menu sends, and PDFKit's right-click
    /// menu and its Opt+Cmd shortcuts send them too.
    override func zoomIn(_ sender: Any?) { zoom(in: true) }
    override func zoomOut(_ sender: Any?) { zoom(in: false) }
    @objc func menuActualSize() { zoomEased(to: 1) }
    override func menu(for e: NSEvent) -> NSMenu? {
        let m = super.menu(for: e) ?? NSMenu()
        // PDFKit's Actual Size and Automatically Resize (private actions) pointed at Proof's eased ones
        for it in m.items {
            switch it.action.map(NSStringFromSelector) {
            case "_setActualSize:": it.target = self; it.action = #selector(menuActualSize)
            case "_setAutoSize:": it.target = self; it.action = #selector(menuFitWidth)
            default: break
            }
        }
        m.addItem(.separator())
        for (title, action) in [(String(localized: "Table of Contents"), #selector(menuContents)), (String(localized: "Thumbnails"), #selector(menuPages))] as [(String, Selector)] {
            let it = NSMenuItem(title: title, action: action, keyEquivalent: ""); it.target = self; m.addItem(it)
        }
        m.addItem(.separator())
        for (title, action) in [(String(localized: "Fit Width"), #selector(menuFitWidth)), (String(localized: "Whole Page"), #selector(menuWholePage)), (String(localized: "Dark Page"), #selector(menuDark))] as [(String, Selector)] {
            let it = NSMenuItem(title: title, action: action, keyEquivalent: ""); it.target = self; m.addItem(it)
        }
        return m
    }
    @objc func menuContents() { onContents?() }
    @objc func menuPages() { onPages?() }
    @objc func menuFitWidth() { fitWidth() }
    @objc func menuWholePage() { wholePage() }
    @objc func menuDark() { onInvert?() }

    /// Page n's top at the window's top, the page filling the header (12G, 12gg), held to the first and last page; a
    /// jump Ctrl-o comes back from, unless one is made already (a list gone through, Reader.browseList).
    func goToPage(_ n: Int, markingJump: Bool = true) {
        guard let d = document, d.pageCount > 0, let page = d.page(at: min(max(n, 1), d.pageCount) - 1), let s = scroller, let doc = s.documentView else { return }
        if markingJump { markJump() }
        layoutDocumentView()
        let r = doc.convert(convert(page.bounds(for: .mediaBox), from: page), from: self)
        setReadingPlace(ReadingPlace(x: readingPlace?.x ?? 0, line: doc.isFlipped ? r.minY : r.maxY))
    }

    /// The whole page shown in the window (z), its top at the window's top; 0 is back to the window's width.
    func wholePage() {
        guard let (n, _) = shownPage, let page = document?.page(at: n - 1) else { return }
        let size = page.bounds(for: .mediaBox).size
        let target = min(bounds.width / size.width, (bounds.height - 6) / size.height)
        let mid: NSPoint? = scroller?.documentView.map { doc in let r = doc.convert(convert(page.bounds(for: .mediaBox), from: page), from: self); return NSPoint(x: r.midX, y: r.midY) }
        // eased around the page's middle, then the page set at the top of the view
        zoomEased(to: target, around: mid) { [weak self] in
            guard let self, let s = self.scroller, let doc = s.documentView else { return }
            self.layoutDocumentView()
            let r = doc.convert(self.convert(page.bounds(for: .mediaBox), from: page), from: self)
            let range = self.range(s, doc)
            self.setOrigin(NSPoint(x: s.contentView.bounds.origin.x, y: min(max(range.top, doc.isFlipped ? r.minY : r.maxY - s.contentView.bounds.height), range.end)))
        }
    }

    /// Cmd+= or Cmd++, Cmd+-, Cmd+0: the zoom eased (zoomEased), caught here, the first a Cmd key reaches, so no way of
    /// pressing them reaches PDFKit's own zoom, which jumps.
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        guard window?.firstResponder === self, e.modifierFlags.intersection([.command, .control, .option]) == .command,
              let k = e.charactersIgnoringModifiers else { return super.performKeyEquivalent(with: e) }
        switch k {
        case "=", "+": zoom(in: true); return true
        case "-": zoom(in: false); return true
        case "0": fitWidth(); return true
        default: return super.performKeyEquivalent(with: e)
        }
    }
    override func keyDown(with e: NSEvent) {
        onPointer?(nil)
        if onPickKey?(e) == true { return }
        let mods = e.modifierFlags.intersection([.command, .control, .option])
        if VimKeys.on, mods == .control, let k = e.charactersIgnoringModifiers, k == "o" || k == "i" { pendingG = false; jump(back: k == "o"); return }
        guard mods.isEmpty, let k = e.charactersIgnoringModifiers else { pendingG = false; count = ""; super.keyDown(with: e); return }
        // Vim's keys off (Settings): Space and Esc alone, the rest as PDFKit has them (the arrows, Page Up and Down)
        if !VimKeys.on, k != " ", k != "\u{1b}" { pendingG = false; count = ""; super.keyDown(with: e); return }
        // a count: 1 to 9 begins one, 0 goes on one (0 alone is the window's width)
        if let c = k.first, k.count == 1, c.isNumber, c != "0" || !count.isEmpty { count.append(c); pendingG = false; return }
        let n = Int(count); count = ""
        if k == "g" {
            if pendingG { pendingG = false; if let n { goToPage(n) } else { markJump(); scrollToEnd(false) } }
            else { pendingG = true; if let n { count = String(n) } }   // 12gg: the count waits for the second g
            return
        }
        pendingG = false
        if k == "G", let n { goToPage(n); return }
        switch k {
        case "h": glideSideways(-60, held: e.isARepeat)
        case "l": glideSideways(60, held: e.isARepeat)
        case "j": glideBy(60, in: nil, held: e.isARepeat)
        case "k": glideBy(-60, in: nil, held: e.isARepeat)
        case "d": glideBy(pageStep / 2)
        case "u": glideBy(-pageStep / 2)
        case " ": glideBy(e.modifierFlags.contains(.shift) ? -pageStep * 0.9 : pageStep * 0.9)
        case "G": markJump(); scrollToEnd(true)
        case "+", "=": zoom(in: true)
        case "-": zoom(in: false)
        case "0": fitWidth()
        case "z": wholePage()
        case "t": onContents?()
        case "T": onPages?()
        case "/": onSearchKey?()
        case "n": step(1)
        case "N": step(-1)
        case "i": onInvert?()
        case "\u{1b}":
            if tool != nil { onEsc?(true) }
            else if onSearchEsc?() == true {}   // an open search ended (Find.swift)
            else { let had = !matches.isEmpty || currentSelection != nil; clearSearch(); if !had { onEsc?(false) } }
        default: super.keyDown(with: e)
        }
    }

    /// A search's marks cleared (Esc, on the page or in the search field).
    func clearSearch() {
        highlightedSelections = nil; matches = []; matchesOn = [:]; pageMarks = [:]; marked = []
        setCurrentSelection(nil, animate: false)
    }
    /// Matches added as the search finds them, in the document's order; their pages' highlights made again if shown.
    func addMatches(_ found: [PDFSelection]) {
        guard let doc = document else { return }
        var shownHit = false
        for m in found {
            let n = m.pages.first.map { doc.index(for: $0) } ?? 0
            matchesOn[n, default: []].append(matches.count); matches.append(m)
            pageMarks[n] = nil
            if marked.contains(n) { shownHit = true }
        }
        refreshMarks(force: shownHit || marked.isEmpty)
    }
    /// The matches on the pages shown and one either side highlighted, each page's as one selection; again only when
    /// those pages change (a scroll, a zoom) or a match lands on one.
    func refreshMarks(force: Bool = false) {
        guard !matches.isEmpty, let doc = document else { return }
        let shown = visiblePages.map { doc.index(for: $0) }
        guard let lo = shown.min(), let hi = shown.max() else { return }
        let pages = Array(max(0, lo - 1)...min(doc.pageCount - 1, hi + 1))
        guard force || pages != marked else { return }
        marked = pages
        var marks: [PDFSelection] = []
        for n in pages {
            if pageMarks[n] == nil, let on = matchesOn[n] {
                let s = PDFSelection(document: doc)
                for i in on { s.add(matches[i]) }   // a selection of its own: a match added to it, never changed itself
                s.color = Look.mark
                pageMarks[n] = s
            }
            if let s = pageMarks[n] { marks.append(s) }
        }
        highlightedSelections = marks.isEmpty ? nil : marks
    }

    func step(_ by: Int) {
        guard !matches.isEmpty else { return }
        matchAt = (matchAt + by + matches.count) % matches.count
        let m = matches[matchAt]
        markJump()
        selectingMatch = true
        setCurrentSelection(m, animate: false)
        if let page = m.pages.first { reveal(m.bounds(for: page), on: page) }
        onStep?()
    }

    /// The links on the pages shown, each with its following: what Click with keyboard labels in the PDF (Hints.swift),
    /// which the accessibility tree does not hold.
    func linkTargets() -> [Hints.Target] {
        guard let w = window else { return [] }
        var out: [Hints.Target] = []
        for page in visiblePages {
            for a in page.annotations where a.type?.contains("Link") == true {
                let r = convert(a.bounds, from: page)
                guard r.width > 1, r.height > 1, visibleRect.intersects(r) else { continue }
                let to = (a.destination ?? (a.action as? PDFActionGoTo)?.destination)?.page.flatMap { document?.index(for: $0) }.map { "page \($0 + 1)" } ?? "web"
                out.append(Hints.Target(frame: w.convertToScreen(convert(r, to: nil)), kind: .link, name: "link to " + to) { [weak self] _ in self?.follow(a) })
            }
        }
        return out
    }
    /// A link's destination gone to as a followed link goes: a jump, told as the link's (the way back offered).
    func followLink(to d: PDFDestination) { fromLink = true; go(to: d) }
    /// A link followed as a click follows it: within the PDF through go(to:), so Ctrl-o comes back; a web address in the browser.
    func follow(_ a: PDFAnnotation) {
        if let d = a.destination ?? (a.action as? PDFActionGoTo)?.destination { followLink(to: d) }
        else if let u = a.url ?? (a.action as? PDFActionURL)?.url { NSWorkspace.shared.open(u) }
    }

    /// A press with no tool, first: true when it was on something the tools drew, or on the picked one's handle, and
    /// was taken (picked, moved or resized: Selected.swift).
    var onPickDown: ((NSEvent) -> Bool)?
    /// A key while one is picked, first: true when it was taken (moved, deleted, put down: Selected.swift).
    var onPickKey: ((NSEvent) -> Bool)?
    override func mouseDown(with e: NSEvent) {
        onHover?(nil)
        // picking first, with any tool: a press on what the tools drew takes it, and one away from what is picked only
        // puts it down (Selected.swift, pickDown)
        if e.modifierFlags.intersection([.command, .option, .control]).isEmpty, onPickDown?(e) == true { return }
        if tool == nil, e.modifierFlags.intersection([.command, .option, .shift, .control]).isEmpty, e.clickCount == 1,
           onPress?(convert(e.locationInWindow, from: nil)) == true { return }
        onPointer?(nil)
        selectingMatch = false
        if tool != nil, !e.modifierFlags.contains(.command) { window?.makeFirstResponder(self); onToolDown?(e); return }
        if e.modifierFlags.contains(.option) { window?.performDrag(with: e); return }   // the window has no bar to be taken by
        if e.modifierFlags.contains(.command) {
            let p = convert(e.locationInWindow, from: nil)
            if let page = page(for: p, nearest: true), let doc = document {
                let at = convert(p, to: page), h = page.bounds(for: .mediaBox).height
                onBackward?(doc.index(for: page) + 1, CGPoint(x: at.x, y: h - at.y))
            }
            return
        }
        upHandled = false
        // a press on a link inside the PDF: the place kept, the jump told once the click is over (pressEnded)
        let at = convert(e.locationInWindow, from: nil)
        if let page = page(for: at, nearest: false), let a = page.annotation(at: convert(at, to: page)), a.type == "Link",
           let target = (a.destination ?? (a.action as? PDFActionGoTo)?.destination)?.page, let o = readingPlace, let shown = shownPage?.0 {
            press = (o, shown, target)
        } else { press = nil }
        super.mouseDown(with: e)
        // where the mouse was let go (PDFKit's tracking leaves its release as the current event), for the bar's end
        let up = NSApp.currentEvent.flatMap { $0.type == .leftMouseUp ? $0 : nil } ?? e
        letGo = (convert(up.locationInWindow, from: nil), ProcessInfo.processInfo.systemUptime)
        if NSEvent.pressedMouseButtons == 0 { clickOver() }   // PDFKit may have taken the release in its own tracking
        // PDFKit may follow the drag itself and take the mouse's release with it: the release handled here then
        if !upHandled, NSEvent.pressedMouseButtons == 0 { released(e) }
    }
    /// The cursor where a press would take a mark (Selected.swift, markCursor), over the tool's or PDFKit's own, so a
    /// press that picks is told from one that selects, places or draws.
    var onMarkCursor: ((NSPoint) -> NSCursor?)?
    /// The marks' cursor set when the pointer is on one; false on the page.
    private func markCursor(_ e: NSEvent) -> Bool {
        guard let c = onMarkCursor?(convert(e.locationInWindow, from: nil)) else { return false }
        c.set(); return true
    }
    override func mouseMoved(with e: NSEvent) {
        onHover?(e.locationInWindow)
        if let tool { if !markCursor(e) { tool.cursor.set() }; onPointer?(nil); return }
        super.mouseMoved(with: e)   // PDFKit's own cursor first, then the mark's over it
        onPointer?(markCursor(e) ? nil : convert(e.locationInWindow, from: nil))   // a link's card not over a mark
    }
    override func cursorUpdate(with e: NSEvent) {
        if markCursor(e) { return }
        if let tool { tool.cursor.set() } else { super.cursorUpdate(with: e) }
    }
    /// The mouse let go: the bar over a selection, a mark's note on a plain click (Marks.swift).
    var onRelease: ((NSEvent, NSPoint) -> Void)?
    /// Where a press on the page was last let go, in this view's points, and when.
    var letGo: (at: NSPoint, time: TimeInterval)?
    /// That point if it was just now: the end of a drag or a click the bar answers; none after keys.
    var pointer: NSPoint? { letGo.flatMap { ProcessInfo.processInfo.systemUptime - $0.time < 2 ? $0.at : nil } }
    private var upHandled = true
    override func mouseUp(with e: NSEvent) {
        letGo = (convert(e.locationInWindow, from: nil), ProcessInfo.processInfo.systemUptime)
        super.mouseUp(with: e); clickOver(); released(e)
    }
    private func released(_ e: NSEvent) { guard !upHandled else { return }; upHandled = true; onRelease?(e, convert(e.locationInWindow, from: nil)) }
}

// ---------- the contents: the PDF's own outline (hyperref's sections), in the Mac's sidebar ----------

/// Whether Proof's keys are Vim's: j k h l, d u, gg G and counts, / n N, t T, z, i, Ctrl-o Ctrl-i on the page, j k h l
/// t T in the sidebar's lists, bare f for Click with Keyboard. Off, the page keeps Space and Esc and everything else is
/// PDFKit's and the menus' (⌘[ ⌘] for back).
enum VimKeys { static var on: Bool { UserDefaults.standard.object(forKey: "vimKeys") as? Bool ?? true } }

final class ContentsList: NSOutlineView {
    var onEnter: ((PDFOutline) -> Void)?
    var onLeave: (() -> Void)?
    var onToggle: (() -> Void)?
    override func keyDown(with e: NSEvent) {
        let mods = e.modifierFlags.intersection([.command, .control, .option])
        guard mods.isEmpty, let k = e.charactersIgnoringModifiers, VimKeys.on || k == "\r" || k == "\u{1b}" else { super.keyDown(with: e); return }
        switch k {
        case "j": selectRow(min(numberOfRows - 1, selectedRow + 1))
        case "k": selectRow(max(0, selectedRow - 1))
        case "l": if let o = item(atRow: selectedRow) { expandItem(o) }
        case "h": if let o = item(atRow: selectedRow) { if isItemExpanded(o) { collapseItem(o) } else if let p = parent(forItem: o) { selectRow(row(forItem: p)) } }
        case "\r": if let o = item(atRow: selectedRow) as? PDFOutline { onEnter?(o) }
        case "\u{1b}": onLeave?()
        case "t": onToggle?()
        default: super.keyDown(with: e)
        }
    }
    func selectRow(_ r: Int) { guard r >= 0 else { return }; selectRowIndexes([r], byExtendingSelection: false); scrollRowToVisible(r) }
}

/// The sidebar: the contents, the pages (thumbnails) or the marks, one at a time, chosen from the sidebar's button, t
/// and T, or the View menu.
enum Pane: Int { case contents = 0, pages = 1, marks = 2, results = 3, chat = 4 }   // results: a search's matches, while one is on (Find.swift); chat: the PDF's Chat (ProofChat.swift), the column's own SwiftUI

/// The pages: a column of each page's picture with its number under it, as Preview's, drawn by Proof and not PDFKit's
/// thumbnail view, whose highlight followed only PDFKit's own navigation and stayed put as the keys moved the page. The
/// page highlighted is the page shown, by the same rule as the page number; a click goes there (a jump).
final class Pages: NSTableView, NSTableViewDataSource, NSTableViewDelegate {
    weak var document: PDFDocument? { didSet { pictures = [:]; reloadData() } }
    var onPick: ((Int) -> Void)?   // a page chosen: a click, the arrows, j, k
    var onEnter: ((Int) -> Void)?   // Return
    var onLeave: (() -> Void)?
    var onToggle: (() -> Void)?
    private var pictures: [Int: NSImage] = [:]
    private var quiet = false
    var width: CGFloat = 160 { didSet { if abs(width - oldValue) > 1 { pictures = [:]; reloadData() } } }

    func setUp() {
        let column = NSTableColumn(identifier: .init("page")); column.resizingMask = .autoresizingMask
        addTableColumn(column)
        headerView = nil
        style = .sourceList
        selectionHighlightStyle = .none   // the page shown on the frame's glass (GlassRowView)
        intercellSpacing = NSSize(width: 0, height: 6)
        dataSource = self; delegate = self
        target = self; action = #selector(clicked)
    }
    private var pageAspect: CGFloat { let b = document?.page(at: 0)?.bounds(for: .mediaBox).size ?? NSSize(width: 612, height: 792); return b.height / max(b.width, 1) }
    func numberOfRows(in t: NSTableView) -> Int { document?.pageCount ?? 0 }
    func tableView(_ t: NSTableView, rowViewForRow r: Int) -> NSTableRowView? { GlassRowView() }
    /* the cell as tall as what it holds: 6 above the picture, the picture, 4 to its number, the number 14, 4 below; the
       row 3 more above and below it (the 6 between rows), the chosen glass 1 in, so 8 from the glass to the picture and
       6 from the number to the glass */
    func tableView(_ t: NSTableView, heightOfRow r: Int) -> CGFloat { width * pageAspect + 28 }
    func tableView(_ t: NSTableView, viewFor column: NSTableColumn?, row r: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("page")
        let cell = t.makeView(withIdentifier: id, owner: nil) as? NSTableCellView ?? {
            let c = NSTableCellView(); c.identifier = id
            let img = NSImageView(); img.imageScaling = .scaleProportionallyUpOrDown; img.translatesAutoresizingMaskIntoConstraints = false
            img.wantsLayer = true; img.layer?.shadowOpacity = 0.25; img.layer?.shadowRadius = 2; img.layer?.shadowOffset = NSSize(width: 0, height: -1)
            let n = NSTextField(labelWithString: ""); n.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular); n.textColor = .secondaryLabelColor
            n.translatesAutoresizingMaskIntoConstraints = false
            c.addSubview(img); c.addSubview(n); c.imageView = img; c.textField = n
            NSLayoutConstraint.activate([
                // the cell 3 in from the row's top and bottom and 16 from its sides (the list's style): the picture 6
                // from the cell's top and 2 from its sides, so 8 from the chosen glass (10 in from the row's sides, 1
                // from its top)
                img.topAnchor.constraint(equalTo: c.topAnchor, constant: 6), img.centerXAnchor.constraint(equalTo: c.centerXAnchor),
                img.widthAnchor.constraint(equalTo: c.widthAnchor, constant: -4), img.bottomAnchor.constraint(equalTo: n.topAnchor, constant: -4),
                n.centerXAnchor.constraint(equalTo: c.centerXAnchor), n.bottomAnchor.constraint(equalTo: c.bottomAnchor, constant: -4)
            ])
            return c
        }()
        cell.textField?.stringValue = "\(r + 1)"
        cell.imageView?.image = picture(r)
        return cell
    }
    /// A page's picture at the column's width, made when its row is first shown and kept until the file or the width changes.
    private func picture(_ r: Int) -> NSImage? {
        if let p = pictures[r] { return p }
        guard let page = document?.page(at: r) else { return nil }
        let scale = window?.backingScaleFactor ?? 2
        var img = page.thumbnail(of: NSSize(width: width * scale, height: width * pageAspect * scale), for: .mediaBox)
        img.size = NSSize(width: width, height: width * pageAspect)
        // rounded as the page is (Corners.swift), the radius at the picture's scale
        let corner = PageCorners.radius * width / max(page.bounds(for: .mediaBox).width, 1)
        if corner > 0 { let flat = img; img = NSImage(size: flat.size, flipped: false) { rect in NSBezierPath(roundedRect: rect, xRadius: corner, yRadius: corner).addClip(); flat.draw(in: rect); return true } }
        pictures[r] = img
        return img
    }
    /// The page shown, highlighted and brought into view, without going there.
    func mark(_ page: Int) {
        let r = page - 1
        guard r >= 0, r < numberOfRows, r != selectedRow else { return }
        quiet = true; selectRowIndexes([r], byExtendingSelection: false); scrollRowToVisible(r); quiet = false
    }
    @objc func clicked() { guard !quiet, clickedRow >= 0 else { return }; onPick?(clickedRow + 1) }
    func tableViewSelectionDidChange(_ n: Notification) { guard !quiet, selectedRow >= 0 else { return }; onPick?(selectedRow + 1) }   // the arrows, j, k
    override func keyDown(with e: NSEvent) {
        let mods = e.modifierFlags.intersection([.command, .control, .option])
        guard mods.isEmpty, let k = e.charactersIgnoringModifiers, VimKeys.on || k == "\r" || k == "\u{1b}" else { super.keyDown(with: e); return }
        switch k {
        case "j": let r = min(numberOfRows - 1, selectedRow + 1); selectRowIndexes([r], byExtendingSelection: false); scrollRowToVisible(r)
        case "k": let r = max(0, selectedRow - 1); selectRowIndexes([r], byExtendingSelection: false); scrollRowToVisible(r)
        case "\r": if selectedRow >= 0 { onEnter?(selectedRow + 1) }
        case "\u{1b}": onLeave?()
        case "T": onToggle?()
        default: super.keyDown(with: e)
        }
    }
}

final class Contents: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate {
    let list = ContentsList()
    let pages = Pages()
    let marks = MarkList()
    let results = ResultList()
    private var pagesScroll: NSScrollView!, marksScroll: NSScrollView!, resultsScroll: NSScrollView!
    let empty = NSTextField(labelWithString: String(localized: "No Contents"))
    var seeking = false   // a search still finding: Results says nothing yet rather than "No Results"
    var top: PDFOutline?
    var onPick: ((PDFOutline) -> Void)?
    private(set) var mode: Pane = .contents
    private var quiet = false
    private var listScroll: NSScrollView!

    func show(_ pane: Pane) {
        _ = view
        mode = pane
        listScroll.isHidden = pane != .contents
        pagesScroll.isHidden = pane != .pages
        marksScroll.isHidden = pane != .marks
        resultsScroll.isHidden = pane != .results
        showEmpty()
        fitPages()
    }
    /// A word where the list shown has nothing.
    func showEmpty() {
        guard isViewLoaded else { return }
        empty.stringValue = mode == .marks ? String(localized: "No Highlights or Notes") : mode == .results ? String(localized: "No Results") : String(localized: "No Contents")
        empty.isHidden = mode == .pages || mode == .chat || (mode == .contents ? (top?.numberOfChildren ?? 0) > 0 : mode == .results ? results.count > 0 || seeking : marks.marks > 0)
    }
    /// One column of pages, as wide as the sidebar allows: the picture as wide as the frame it is shown in, the row's
    /// width less the list's 16 and the picture's 2 each side.
    func fitPages() { pages.width = max(60, pagesScroll.contentView.bounds.width - 36) }
    /// The lists run up under the toolbar (Preview's sidebar: its rows pass under the window's buttons, the system
    /// blurring them there); each starts below it, the toolbar's height its inset, unless the system has set one
    /// itself.
    override func viewDidLayout() {
        super.viewDidLayout(); fitPages()
        let top = view.safeAreaInsets.top
        for s in [listScroll, pagesScroll, marksScroll, resultsScroll].compactMap({ $0 }) where s.contentInsets.top < 1 && top > 0 {
            s.automaticallyAdjustsContentInsets = false
            s.contentInsets = NSEdgeInsets(top: top, left: 0, bottom: 0, right: 0)
        }
    }
    var insets: String { "\(Int(listScroll?.contentInsets.top ?? -1))/\(Int(pagesScroll?.contentInsets.top ?? -1)) safe \(Int(view.safeAreaInsets.top))" }

    override func loadView() {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        let column = NSTableColumn(identifier: .init("title")); column.resizingMask = .autoresizingMask
        list.addTableColumn(column); list.outlineTableColumn = column
        list.headerView = nil
        list.style = .sourceList
        // the rows as the Mac apps' sidebar rows (mac/Frame/SidebarParts.swift, SidebarRow): 30 tall, 2 apart, the
        // chosen one on the frame's glass (GlassRowView)
        list.selectionHighlightStyle = .none
        list.rowSizeStyle = .custom; list.rowHeight = 30; list.intercellSpacing = NSSize(width: 0, height: 2)
        list.usesAutomaticRowHeights = true   // a long title on two lines
        list.dataSource = self; list.delegate = self
        list.target = self; list.action = #selector(clicked)
        scroll.documentView = list
        empty.textColor = .secondaryLabelColor; empty.translatesAutoresizingMaskIntoConstraints = false; empty.isHidden = true
        listScroll = scroll

        pages.setUp()
        let ps = NSScrollView()
        ps.hasVerticalScroller = true; ps.autohidesScrollers = true; ps.drawsBackground = false
        ps.translatesAutoresizingMaskIntoConstraints = false; ps.documentView = pages; ps.isHidden = true
        pagesScroll = ps

        marks.setUp()
        let ms = NSScrollView()
        ms.hasVerticalScroller = true; ms.autohidesScrollers = true; ms.drawsBackground = false
        ms.translatesAutoresizingMaskIntoConstraints = false; ms.documentView = marks; ms.isHidden = true
        marksScroll = ms

        results.setUp()
        let rs = NSScrollView()
        rs.hasVerticalScroller = true; rs.autohidesScrollers = true; rs.drawsBackground = false
        rs.translatesAutoresizingMaskIntoConstraints = false; rs.documentView = results; rs.isHidden = true
        resultsScroll = rs

        let v = NSView()
        v.addSubview(scroll); v.addSubview(ps); v.addSubview(ms); v.addSubview(rs); v.addSubview(empty)
        NSLayoutConstraint.activate([
            rs.topAnchor.constraint(equalTo: v.topAnchor), rs.bottomAnchor.constraint(equalTo: v.bottomAnchor),
            rs.leadingAnchor.constraint(equalTo: v.leadingAnchor), rs.trailingAnchor.constraint(equalTo: v.trailingAnchor),
            ms.topAnchor.constraint(equalTo: v.topAnchor), ms.bottomAnchor.constraint(equalTo: v.bottomAnchor),
            ms.leadingAnchor.constraint(equalTo: v.leadingAnchor), ms.trailingAnchor.constraint(equalTo: v.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: v.topAnchor), scroll.bottomAnchor.constraint(equalTo: v.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: v.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: v.trailingAnchor),
            ps.topAnchor.constraint(equalTo: v.topAnchor), ps.bottomAnchor.constraint(equalTo: v.bottomAnchor),
            ps.leadingAnchor.constraint(equalTo: v.leadingAnchor), ps.trailingAnchor.constraint(equalTo: v.trailingAnchor),
            empty.centerXAnchor.constraint(equalTo: v.centerXAnchor), empty.topAnchor.constraint(equalTo: v.safeAreaLayoutGuide.topAnchor, constant: 16)
        ])
        view = v
    }

    /// The outline (again, after a build): what was open stays open, by its titles.
    func show(_ root: PDFOutline?) {
        _ = view
        var open = Set<String>()
        for r in 0..<list.numberOfRows { if let o = list.item(atRow: r) as? PDFOutline, list.isItemExpanded(o) { open.insert(path(o)) } }
        top = root
        list.reloadData()
        func reopen(_ o: PDFOutline) { for i in 0..<o.numberOfChildren { if let c = o.child(at: i) { if open.contains(path(c)) || o.isOpen && c.isOpen { list.expandItem(c) }; reopen(c) } } }
        if let root { reopen(root) }
        showEmpty()
    }
    private func path(_ o: PDFOutline) -> String { var p = o.label ?? "", c = o.parent; while let x = c, x.parent != nil { p = (x.label ?? "") + "\u{1}" + p; c = x.parent }; return p }

    /// Where the page is: its section chosen in the list (its parents opened), without jumping there.
    func mark(_ o: PDFOutline?) {
        guard let o else { return }
        var chain: [PDFOutline] = [], c = o.parent
        while let x = c, x.parent != nil { chain.insert(x, at: 0); c = x.parent }
        for x in chain { list.expandItem(x) }
        let r = list.row(forItem: o)
        guard r >= 0, r != list.selectedRow else { return }
        quiet = true; list.selectRowIndexes([r], byExtendingSelection: false); list.scrollRowToVisible(r); quiet = false
    }

    @objc func clicked() { guard !quiet, list.clickedRow >= 0, let o = list.item(atRow: list.clickedRow) as? PDFOutline else { return }; onPick?(o) }
    func outlineViewSelectionDidChange(_ n: Notification) { guard !quiet, let o = list.item(atRow: list.selectedRow) as? PDFOutline else { return }; onPick?(o) }   // the arrows, j, k

    func outlineView(_ v: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int { ((item as? PDFOutline) ?? top)?.numberOfChildren ?? 0 }
    func outlineView(_ v: NSOutlineView, child i: Int, ofItem item: Any?) -> Any { ((item as? PDFOutline) ?? top)!.child(at: i)! }
    func outlineView(_ v: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? { GlassRowView() }
    func outlineView(_ v: NSOutlineView, isItemExpandable item: Any) -> Bool { ((item as? PDFOutline)?.numberOfChildren ?? 0) > 0 }
    func outlineView(_ v: NSOutlineView, viewFor column: NSTableColumn?, item: Any) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("title")
        let cell = v.makeView(withIdentifier: id, owner: nil) as? NSTableCellView ?? {
            let c = NSTableCellView(); c.identifier = id
            let t = NSTextField(wrappingLabelWithString: ""); t.maximumNumberOfLines = 2; t.lineBreakMode = .byWordWrapping; t.cell?.truncatesLastVisibleLine = true
            t.isSelectable = false; t.translatesAutoresizingMaskIntoConstraints = false
            c.addSubview(t); c.textField = t
            NSLayoutConstraint.activate([t.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 2), t.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -2),
                                         t.topAnchor.constraint(equalTo: c.topAnchor, constant: 6), t.bottomAnchor.constraint(equalTo: c.bottomAnchor, constant: -6)])
            return c
        }()
        cell.textField?.stringValue = (item as? PDFOutline)?.label ?? ""
        // wrapped at the title's own width: its cell's, read from the outline (after the level's indent and the
        // disclosure), less its 2 each side
        let r = v.row(forItem: item)
        cell.textField?.preferredMaxLayoutWidth = max(60, (r >= 0 ? v.frameOfCell(atColumn: 0, row: r).width : (column?.width ?? v.bounds.width)) - 4)
        return cell
    }
}

// ---------- the reader: one PDF, for a window to hold ----------

/// The reader's view: the page and its badge, telling the reader when the light or dark appearance changes.
final class ReaderRoot: NSView {
    var onAppearance: (() -> Void)?
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); onAppearance?() }
}

/// One PDF read: the page, the sidebar's lists (`contents`), the page number's badge, the file watched and read again
/// in place, the place remembered, SyncTeX both ways, and search's matches. What is a window's is its host's: the
/// toolbar, the search field, where the sidebar stands (`contents` is placed by the host), the window's look and the
/// menus. The host is Proof's own window (ReaderWindow, Proof.swift), and Papers' tab to come. The host places the
/// reader's view, then calls start(), and stop() when it closes.
final class Reader: NSViewController {
    // the file: where it is now (renamed or moved by its title's popover, moved(to:))
    private(set) var url: URL
    private var watcher: DispatchSourceFileSystemObject?
    private var stopped = false   // put away: nothing more is watched or looked for
    private var reloading: DispatchWorkItem?
    var stamp: (Date, Int)?   // the file as last read or written: its modification time and size
    var loads = 0
    var placed = false   // \lv has put the page somewhere: the place remembered does not move it after
    private var waitingSync: (Int, String)?   // a \lv come while a build was still writing: shown once its PDF is read
    /// Each build read, its bytes and when, the newest last (at most eight): the diff's (Diff.swift) previous build is
    /// the one before the newest, unless one is pinned. A build is told by its text: latexmk runs pdflatex more than
    /// once a build, each run writing the file anew (its dates and its ID changed), so a run whose text is the last
    /// build's takes that build's place rather than becoming a build of its own.
    var builds: [(time: Date, data: Data, text: String)] = []
    private var lastRun: Date?   // when the file was last written with new bytes (a build, or one of its passes)
    private var lastWritten: Date?   // that writing's own time, the file's (latexmk's record is compared with it)
    /// latexmk's record of a run beside the PDF (<name>.fdb_latexmk), written again only once the run's last pass is
    /// done: whether the run that wrote the PDF before this one had ended (nil: no record, not a latexmk build).
    private var runEnded: Bool? {
        let fdb = url.deletingPathExtension().appendingPathExtension("fdb_latexmk")
        guard let at = (try? FileManager.default.attributesOfItem(atPath: fdb.path))?[.modificationDate] as? Date else { return nil }
        guard let was = lastWritten else { return true }
        return at >= was
    }
    /// A pass whose references LaTeX has not resolved yet: a citation "(?)" or "[?]", a reference "??".
    static func unresolved(_ text: String) -> Bool { text.contains("??") || text.contains("(?") || text.contains("[?") }
    var pinned: (time: Date, data: Data, text: String)?
    /// The diff, made the first time it is asked for: over the page, which it hides while it shows.
    private(set) var diff: DiffView?

    // the page, the sidebar's lists, the page number's badge
    let pdf = ProofView()
    let contents = Contents()
    // the marks (Marks.swift): the bar over a selection, the signs beside notes, the note open, the writing
    let bar = MarkBar()
    let signs = Signs()
    let cite = CitePopup()   // the reference under a citation (Cite.swift)
    let backPill = BackPill()   // the way back after a link (BackPill.swift)
    let sketch = Sketch()   // a drawing or an area while it is drawn (Tools.swift)
    var pickedMark: (PDFAnnotation, PDFPage)?   // what the tools drew, picked by a click: moved, resized, its bar over it (Selected.swift)
    let pickBar = PickBar()
    let noteHover = NoteHover()   // a noted mark's bubble while the pointer rests on it (Marks.swift)
    var hoverAt: NSPoint?   // where the pointer last was, in the window's points
    var hoverLater: DispatchWorkItem?   // the bubble's coming or going, after the pointer's rest or its grace
    var typing: TypedText?   // a text typed on the page, while it is typed (Selected.swift)
    var onTool: ((Tool?) -> Void)?   // the tool chosen changed: the host's rail told
    var onFold: (() -> Void)?   // Esc with nothing to clear: the host's rail folds
    var notePopover: NSPopover?
    var pickLater: DispatchWorkItem?   // a drawing's pick, once the pen rests (Tools.swift)
    var inkGroup: (PDFAnnotation, PDFPage, TimeInterval)?   // the drawing written last and when its stroke ended: the next joins it
    var noteWatch: (NSPopover, Any)?   // the note popover's watch for presses and Esc (Selected.swift)
    var noteClosedBy: TimeInterval?   // the press that closed the note's popover, when one did (Tools.swift, toolDown)
    var notesMade = Set<ObjectIdentifier>()   // the sticky notes placed while the file is open, taken away if closed empty (Tools.swift)
    var noteMoving: PDFAnnotation?   // the mark whose popover is away while it is dragged (Selected.swift)
    var pickBarAnchor: CGPoint?   // the picked one's bar from its box's top left, kept while it is worked (Selected.swift)
    var selectionBarAtEnd = true   // the selection's bar at its end, not its start, chosen as it comes (Marks.swift)
    var browsingList = false   // a sidebar list gone through with the keys left in it, its one back jump made (browseList)
    var marksDirty = false, saves = 0
    var saving: DispatchWorkItem?
    /// The page number, the zoom and Proof's words, for a moment, at the window's foot (PagePill.swift).
    let pill = PagePill(alignment: .bottom)

    // what the host does for the reader
    var onSearchKey: (() -> Void)?   // /: the host's search field
    var onSearchEsc: (() -> Bool)?   // Esc on the page: the host's open search ended, if one is (Find.swift)
    var onFound: (() -> Void)?   // the search's count or the match gone to changed: the host's field told
    var onPane: ((Pane) -> Void)?   // t, T, the sidebar's own t and T: the sidebar shown on that pane, or hidden
    var sidebarOpen: () -> Bool = { false }   // the host's sidebar shown: the place marked in it as the page moves

    // the page: where it is, and what is read from it
    var inverted = false
    var barInset: CGFloat = 0   // the page's inset at the top, the host's: its toolbar's height, or none
    var onCard = false   // the host lays the pages on Capsule's frame, no ground of their own
    /// The room the host's sidebar takes at the pages' left (its card and the gaps round it): the scroll's left inset,
    /// as Preview's. The page view covers the whole window; the page is fitted, centred and zoomed in the room beside
    /// the inset by PDFKit itself, and what is wider than the room runs on under the sidebar (measured the same day:
    /// with an inset PDFKit fits a fitted page to the room, centres one zoomed out in it, and lets one zoomed in run
    /// past its left).
    private(set) var leftInset: CGFloat = 0
    private(set) var rightInset: CGFloat = 0   // the window's right margin while the sidebar is out, matching its left
    private var lastWidth: CGFloat = 0
    private var kept: ProofView.ReadingPlace?, resizing: DispatchWorkItem?   // the place to keep while the width changes, and the keeping
    private var afterResize: (() -> Void)?   // a jump made while the width was changing, made again once it settles
    private var picked: (PDFOutline, CGFloat)?   // a section just chosen, and the line that left at the window's top
    private var sections: [(PDFOutline, CGFloat)]?
    var sectionsSeen: [(PDFOutline, CGFloat)]? { sections }   // the outline in order, each with its place in the scroll (cached)
    private var firstTexts: [Int: CGFloat] = [:]   // each page's first text, in the scroll (cached)

    init(url: URL) {
        self.url = url
        _ = AnnotationScale.install   // macOS 27 draws annotations at one pixel a point (AnnotationScale.swift)
        _ = CommentBadge.install   // and lays its own bubble on a noted highlight (AnnotationScale.swift)
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("a Reader is made in code") }

    /// Two pages side by side (View › Two Pages, Preview's and Skim's; for a paper on a wide screen), kept for every PDF.
    static var twoPages: Bool { UserDefaults.standard.bool(forKey: "twoPages") }
    func showTwoPages() {
        let at = pdf.currentPage
        pdf.displayMode = Self.twoPages ? .twoUpContinuous : .singlePageContinuous
        pdf.layoutDocumentView()
        if pdf.autoScales { pdf.autoScales = false; pdf.autoScales = true }   // fitted again to one page's width or two
        if let at { pdf.go(to: at) }
    }
    /// The page in view turned a quarter (Tools › Rotate Left and Right, Preview's): written with the PDF as a mark is,
    /// where marks are (a build's turn is the view's alone, gone with the next build).
    func rotate(by degrees: Int) {
        guard let page = pdf.currentPage else { return }
        page.rotation = ((page.rotation + degrees) % 360 + 360) % 360
        pdf.layoutDocumentView()
        if canMark { marksChanged() }
    }

    override func loadView() {
        let root = ReaderRoot(frame: NSRect(x: 0, y: 0, width: 760, height: 980)); root.wantsLayer = true
        root.onAppearance = { [weak self] in self?.restyle() }
        pdf.translatesAutoresizingMaskIntoConstraints = false
        pdf.displayMode = Self.twoPages ? .twoUpContinuous : .singlePageContinuous
        pdf.displaysAsBook = false   // two pages side by side as a paper reads, 1 and 2, never the first alone
        pdf.displayDirection = .vertical
        pdf.autoScales = true
        pdf.displaysPageBreaks = true
        // edge to edge: the page at exactly the window's width, no ground down its sides; a thin line of it between pages
        pdf.pageBreakMargins = NSEdgeInsets(top: 0, left: 0, bottom: 6, right: 0)
        pdf.pageShadowsEnabled = true
        signs.reader = self
        pdf.pageOverlayViewProvider = signs   // before the document, or PDFKit never asks
        root.addSubview(pdf)

        // the page number, the zoom and Proof's words: a strip across the foot, the capsule centred in it, 14 from the edge
        pill.translatesAutoresizingMaskIntoConstraints = false
        sketch.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(sketch)
        root.addSubview(cite.tint)   // over the page, under everything else
        root.addSubview(pill)
        root.addSubview(bar)
        root.addSubview(noteHover)
        root.addSubview(pickBar)
        root.addSubview(cite)
        backPill.autoresizingMask = [.minXMargin, .maxXMargin, .maxYMargin]
        root.addSubview(backPill)
        backPill.model.go = { [weak self] in self?.pdf.jump(back: true) }
        pdf.onLinkJump = { [weak self] n in self?.linkJumped(from: n) }
        pdf.onBack = { [weak self] in self?.wentBack() }
        pdf.onPointer = { [weak self] p in self?.pointer(at: p) }
        pdf.onHover = { [weak self] q in self?.hoverNote(window: q) }
        noteHover.model.onOpen = { [weak self] in self?.openHoveredNote() }
        noteHover.onInside = { [weak self] in self?.hoverNote(window: self?.pdf.window?.mouseLocationOutsideOfEventStream) }
        pdf.onPointerLeft = { [weak self] in self?.pointerLeft() }
        pdf.onPress = { [weak self] p in self?.pressed(at: p) ?? false }
        cite.onClick = { [weak self] in self?.followCite() }
        cite.onScroll = { [weak self] e in self?.cite.hide(); self?.pdf.scrollWheel(with: e) }
        bar.onTone = { [weak self] t in guard let self else { return }; self.markSelection(self.bar.kind.subtype, tone: t) }

        NSLayoutConstraint.activate([
            pdf.topAnchor.constraint(equalTo: root.topAnchor, constant: 0).named("pageTop"),
            pdf.leadingAnchor.constraint(equalTo: root.safeAreaLayoutGuide.leadingAnchor),   // beside the sidebar, not under it
            pdf.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            pdf.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            sketch.topAnchor.constraint(equalTo: pdf.topAnchor), sketch.bottomAnchor.constraint(equalTo: pdf.bottomAnchor),
            sketch.leadingAnchor.constraint(equalTo: pdf.leadingAnchor), sketch.trailingAnchor.constraint(equalTo: pdf.trailingAnchor),
            pill.leadingAnchor.constraint(equalTo: root.leadingAnchor), pill.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            pill.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -(14 - PagePill.margin)),
            pill.heightAnchor.constraint(equalToConstant: PagePill.height + 2 * PagePill.margin)
        ])
        view = root

        // the sidebar's lists as the Capsule apps': a row chosen goes there, the keys left in the list; Return gives
        // the page the keys
        contents.onPick = { [weak self] o in self?.browseList { self?.go(to: o, markingJump: false) } }
        contents.list.onEnter = { [weak self] o in self?.browseList { self?.go(to: o, markingJump: false) }; self?.backToPage() }
        contents.list.onLeave = { [weak self] in self?.backToPage() }
        contents.list.onToggle = { [weak self] in self?.onPane?(.contents) }
        contents.pages.onPick = { [weak self] n in self?.browseList { self?.pdf.goToPage(n, markingJump: false) } }
        contents.pages.onEnter = { [weak self] n in self?.browseList { self?.pdf.goToPage(n, markingJump: false) }; self?.backToPage() }
        contents.pages.onLeave = { [weak self] in self?.backToPage() }
        contents.pages.onToggle = { [weak self] in self?.onPane?(.pages) }
        pdf.onBackward = { [weak self] page, at in
            guard let self else { return }
            guard self.hasSyncTeX else { NSSound.beep(); self.say(Self.noSyncTeX); return }
            guard let hit = backwardSearch(pdf: self.url.path, page: page, x: at.x, y: at.y) else { NSSound.beep(); return }
            guard FileManager.default.fileExists(atPath: hit.file) else { NSSound.beep(); self.say(String(localized: "Not found: \((hit.file as NSString).lastPathComponent)", comment: "The source file SyncTeX names is not on disk")); return }
            showInEditor(file: hit.file, line: hit.line) { [weak self] why in if let why { NSSound.beep(); self?.say(why) } }
        }
        pdf.onSearchKey = { [weak self] in self?.onSearchKey?() }
        pdf.onInvert = { [weak self] in self?.toggleInvert() }
        pdf.onRotate = { [weak self] d in self?.rotate(by: d) }
        pdf.onContents = { [weak self] in self?.onPane?(.contents) }
        pdf.onPages = { [weak self] in self?.onPane?(.pages) }
        pdf.onRelease = { [weak self] e, p in self?.updateBar(); if e.clickCount == 1 { self?.clicked(at: p) } }
        pdf.onToolDown = { [weak self] e in self?.toolDown(e) }
        pdf.onPickDown = { [weak self] e in self?.pickDown(e) ?? false }
        pdf.onPickKey = { [weak self] e in self?.pickKey(e) ?? false }
        pdf.onMarkCursor = { [weak self] p in self?.markCursor(at: p) }
        pdf.onEsc = { [weak self] toolOn in if toolOn { self?.setTool(nil) } else { self?.onFold?() } }
        NotificationCenter.default.addObserver(forName: .PDFViewSelectionChanged, object: pdf, queue: .main) { [weak self] _ in self?.updateBar() }
        NotificationCenter.default.addObserver(forName: .PDFViewScaleChanged, object: pdf, queue: .main) { [weak self] _ in self?.scaleChanged() }
        pdf.onZoom = { [weak self] s in self?.showZoom(s) }
        contents.marks.onChoose = { [weak self] a, p in self?.browse(to: a, on: p) }
        contents.marks.onEnter = { [weak self] a, p in self?.enter(a, on: p) }
        contents.marks.onDelete = { [weak self] in self?.deleteChosen() }
        contents.marks.onLeave = { [weak self] in self?.backToPage() }
        contents.results.onPick = { [weak self] i in self?.goToMatch(i); self?.backToPage() }
        contents.results.onLeave = { [weak self] in self?.backToPage() }
        pdf.onStep = { [weak self] in guard let self else { return }; self.contents.results.choose(self.pdf.matchAt); self.onFound?() }
        pdf.onSearchEsc = { [weak self] in self?.onSearchEsc?() ?? false }
        // the search's matches as PDFKit finds them, and its end (find); the highlights as the pages shown change
        NotificationCenter.default.addObserver(forName: .PDFDocumentDidFindMatch, object: nil, queue: .main) { [weak self] n in
            guard let self, self.seeking != nil, (n.object as? PDFDocument) === self.pdf.document,
                  let m = n.userInfo?["PDFDocumentFoundSelection"] as? PDFSelection else { return }
            if HiddenText.hides(m) { return }   // a copy the page clips away (HiddenText.swift): never shown, never found
            self.found.append(m); self.flushSoon()
        }
        NotificationCenter.default.addObserver(forName: .PDFDocumentDidEndFind, object: nil, queue: .main) { [weak self] n in
            // a search cancelled for the next ends too: the next one, already running, is not ended by it
            guard let self, self.seeking != nil, let doc = n.object as? PDFDocument, doc === self.pdf.document, !doc.isFinding else { return }
            self.flush(); self.seeking = nil; self.foundAll()
        }
        NotificationCenter.default.addObserver(forName: .PDFViewVisiblePagesChanged, object: pdf, queue: .main) { [weak self] _ in self?.pdf.refreshMarks() }
    }

    /// The file read and watched, the page number followed: once the host has placed the view.
    func start() {
        stopped = false
        restyle()
        cornersChanged()
        if builds.isEmpty { builds = BuildStore.load(for: url) }   // the builds of earlier launches (a LaTeX build's)
        load(keepPlace: false)
        /* the column's Diff button told at once, and the comparison made ahead: the file read may be the last build
           kept, and then nothing new told it */
        buildsChanged()
        noInset()
        watch()
        follow()
    }
    /// The reader put away: its place remembered, the file no longer watched.
    func stop() { closeNote(); saveNow(); remember(); stopped = true; watcher?.cancel(); watcher = nil }

   // ---------- the page number, while the page moves ----------

    func follow() {
        guard let clip = pdf.scroller?.contentView else { DispatchQueue.main.async { [weak self] in self?.follow() }; return }
        clip.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: .main) { [weak self] _ in self?.moved() }
        // the page's width changed (the sidebar opened or closed, the window resized): PDFKit fits the page again and
        // keeps its middle; the top line is kept instead, as the reader left it
        pdf.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: pdf, queue: .main) { [weak self] _ in self?.widthChanged() }
        // the zoom as it changes, a pinch's with it (ZoomWatch, the diff's too): read as the page moves (moved)
        if let s = pdf.scroller {
            zoomWatch = ZoomWatch(s, ended: { [weak self] in DispatchQueue.main.async { self?.fitted(ended: true) } })   // PDFKit takes a pinch a turn later
        }
    }
    private var zoomWatch: ZoomWatch?
    private var pinching: Bool { zoomWatch?.pinching == true }
    /// The zoom changed, as the page moved: fitting left or taken again, and the zoom on the pill, live, from the start
    /// of a pinch to its end; not a fitted page fitting itself again, a resize, Proof placing the page, nor a zoom
    /// eased by a key or a button (its target shows: zoomEased).
    private func zoomMoved() {
        guard let z = zoomWatch?.change(scale: pdf.scaleFactor) else { return }
        fitted(ended: false)
        guard !pdf.autoScales || pinching, pdf.zoomTarget == nil, Date() >= placingUntil, Date() >= quietUntil, resizing == nil, !pdf.resizingFrame else { return }
        showZoom(z)
    }
    /// A zoom PDFKit is not told of leaves it fitted to the width: the scroll view's magnification changed by itself,
    /// as a smart zoom (two fingers tapped twice) or a pinch on its way does. Any change off the fitted width leaves
    /// the fitting, as a zoom by key does; a pinch that ends on it fits again, as a key's step onto it does
    /// (zoom(in:)), never in the middle of one. Judged by the zoom that shows, the scroll view's, which PDFKit's scale
    /// follows only once a pinch is over.
    private func fitted(ended: Bool) {
        let fit = pdf.scaleFactorForSizeToFit, z = pdf.scroller?.magnification ?? pdf.scaleFactor
        guard fit > 0 else { return }
        let off = abs(z - fit) / fit > 0.01
        if off, pdf.autoScales { pdf.autoScales = false } else if ended, !off, !pdf.autoScales { pdf.autoScales = true }
    }
    /// A jump from the sidebar's lists, made at once, and again once the page's width has settled if it is still
    /// changing: the width's settling puts back the place it kept, which would undo the jump.
    func jump(_ go: @escaping () -> Void) {
        go()
        if resizing != nil { afterResize = go }
    }
    /// The sidebar's room set as the inset at once: PDFKit fits, centres or lets the page run on as the rule says, and
    /// the line at the top of the pages (below the header) stays where it was (the scroll in the page's points, the
    /// insets in the screen's).
    func setInsets(left l: CGFloat, right r: CGFloat) {
        guard abs(l - leftInset) > 0.25 || abs(r - rightInset) > 0.25 else { return }
        let keep = pdf.readingPlace
        leftInset = l; rightInset = r
        noInset()
        diff?.needsLayout = true
        pdf.layoutDocumentView()
        // the line stays, the x PDFKit's own as it fits or centres the page in the new room
        if let k = keep { pdf.setReadingPlace(ProofView.ReadingPlace(x: pdf.readingPlace?.x ?? k.x, line: k.line)) }
        kept = pdf.readingPlace
        titleMoved()
        if let jump = afterResize { afterResize = nil; jump() }
    }
    func widthChanged() {
        guard abs(pdf.frame.width - lastWidth) > 0.5 else { return }   // moved, not resized
        lastWidth = pdf.frame.width
        guard let keep = kept else { return }
        sections = nil; firstTexts = [:]
        resizing?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            // the place as it is when this runs, not as it was when the width began to change: a restore may have come between
            self.pdf.layoutDocumentView(); self.pdf.setReadingPlace(self.kept ?? keep); self.resizing = nil; self.kept = self.pdf.readingPlace
            if let jump = self.afterResize { self.afterResize = nil; jump() }
        }
        resizing = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: work)
        pdf.setReadingPlace(keep)
    }
    /// A word on the page's pill, for a few seconds: what Proof could not do, or what a build brought. It outranks the
    /// page number and the zoom while it shows (PagePill).
    func say(_ text: String, for seconds: Double = 3, kind: PagePill.Kind = .note) {
        pill.show(text, kind, for: seconds)
    }
    static var noSyncTeX: String { String(localized: "No SyncTeX data: build with -synctex=1", comment: "Keep -synctex=1 as it is: the LaTeX option") }
    /// TeX's SyncTeX file beside the PDF (written when built with -synctex=1).
    var hasSyncTeX: Bool {
        let base = url.deletingPathExtension().path
        return [".synctex.gz", ".synctex", ".synctex(busy)"].contains { FileManager.default.fileExists(atPath: base + $0) }
    }
    /// The zoom on the badge, for the moment it is changed: zoomed by hand (the buttons, the keys, a pinch, Whole Page)
    /// or fitted again from a zoom; not a fitted page fitting itself again to a new width (the window resized, the
    /// column sliding), nor a file read.
    private var wasFitted = true, quietUntil = Date.distantPast
    /// While Proof itself places the page as a file is read (Reader.load), and a moment after: the page's moves then
    /// are not the reader's, and show no page number (moved). A flag, not a time from the reading: the reader's own
    /// keys a moment after a file opened showed no number while it was a second's quiet (tools/proof.sh, jjj and d
    /// after opening).
    private var placingUntil = Date.distantPast
    /// Proof's placing done: its last moves (told a turn later) let through, then the reader's own show the number again.
    private func donePlacing() { placingUntil = Date().addingTimeInterval(0.15) }
    private func scaleChanged() {
        cite.hide()
        let fitted = pdf.autoScales
        defer { wasFitted = fitted }
        guard Date() >= quietUntil, !fitted || !wasFitted else { return }
        showZoom(pdf.scaleFactor)
    }
    /// The zoom on the badge, the page number waiting while it shows: a pinch (scaleChanged), an eased zoom (its target).
    private func showZoom(_ scale: CGFloat) {
        pill.show("\(Int((scale * 100).rounded()))%", .zoom, for: 1.2) { [weak self] in self?.remember() }
    }
   // ---------- the title riding up with the page ----------

    /// How far the first page has gone up from where it rests, in the window's points (0 at the top): the host's title,
    /// on the wash above it, goes up with it, and no blur under the header.
    var onPageUp: ((CGFloat) -> Void)?
    private var told: CGFloat = -1
    private func titleMoved() {
        guard let sv = pdf.scroller, let doc = sv.documentView else { return }
        let top = doc.convert(NSPoint(x: 0, y: doc.isFlipped ? doc.bounds.minY : doc.bounds.maxY), to: sv)   // the document's top
        let rest = sv.isFlipped ? barInset : sv.bounds.height - barInset
        let up = min(max(0, sv.isFlipped ? rest - top.y : top.y - rest), barInset + 8)   // past the header, gone: no more to tell
        guard abs(up - told) > 0.1 else { return }
        told = up
        onPageUp?(up)
    }

    func moved() {
        titleMoved()
        cite.pageMoved(to: pdf.scroller?.contentView.bounds.origin)
        backMoved()
        PageCorners.apply(to: pdf.scroller?.documentView)   // pages come into view in views of their own: rounded as they come
        zoomMoved()
        guard pdf.document != nil, let (n, of) = pdf.shownPage else { return }
        if resizing == nil, !pdf.resizingFrame { kept = pdf.readingPlace }   // where the reader is, unless a resize is moving it
        if sidebarOpen() { if contents.mode == .contents { contents.mark(section()) } else if contents.mode == .pages { contents.pages.mark(n) } }
        positionBar()
        positionPickBar()
        if hoverAt != nil { hoverNote(window: hoverAt) }   // the page moved under a still pointer
        /* the page number when the reader moved the page, not when Proof put it back as the file was read again, nor
           while a resize moves it; a zoom or a note showing keeps the pill (PagePill) */
        if Date() >= placingUntil, !pinching, resizing == nil, !pdf.resizingFrame { pill.show("\(n) / \(of)", .place, for: 1.0) { [weak self] in self?.remember() } }
    }

   // ---------- the sidebar's lists ----------

    /// The keys the page's again (from the sidebar's lists, the search field).
    func backToPage() { browsingList = false; view.window?.makeFirstResponder(pdf) }
    /// A row of a sidebar list chosen with the keys left in the list: gone there, the whole going through one back
    /// jump, so Ctrl-o returns to where it began, not to each row.
    func browseList(_ go: @escaping () -> Void) {
        if !browsingList { pdf.markJump(); browsingList = true }
        jump(go)
    }
    /// The keys the sidebar's list shown, the place marked in it: once the host has shown the sidebar.
    func focusContents() {
        if contents.mode == .chat { return }   // the chat's field takes the keys itself (ChatCard)
        if contents.mode == .contents { contents.mark(section()); view.window?.makeFirstResponder(contents.list) }
        else if contents.mode == .marks { view.window?.makeFirstResponder(contents.marks) }
        else { contents.fitPages(); if let (n, _) = pdf.shownPage { contents.pages.mark(n) }; view.window?.makeFirstResponder(contents.pages) }
    }
    /// The place marked in the sidebar's lists, without going there: the host's sidebar just shown.
    func markContents() { if let (n, _) = pdf.shownPage { contents.mark(section()); contents.pages.mark(n) } }
    /// The keys on the page again if a list of the sidebar had them: the host's sidebar just hidden.
    func contentsHidden() {
        if view.window?.firstResponder === contents.list || view.window?.firstResponder === contents.pages { view.window?.makeFirstResponder(pdf) }
    }

    /// Where an outline entry points, in the scroll: its destination's point, or its page's top.
    func place(of o: PDFOutline) -> CGFloat? {
        guard let d = o.destination ?? (o.action as? PDFActionGoTo)?.destination, let page = d.page,
              let s = pdf.scroller, let doc = s.documentView else { return nil }
        let b = page.bounds(for: .mediaBox)
        let y = d.point.y >= CGFloat(kPDFDestinationUnspecifiedValue) / 2 || d.point.y > b.maxY ? b.maxY : d.point.y
        let r = doc.convert(pdf.convert(CGRect(x: 0, y: y, width: 1, height: 1), from: page), from: view)
        return doc.isFlipped ? r.minY : doc.frame.height - r.maxY
    }
    /// The first text on the page at a point of the scroll (its top, in the scroll), when that point is above it: a
    /// page's top margin belongs to what follows.
    func firstText(at y: CGFloat) -> CGFloat? {
        guard let s = pdf.scroller, let doc = s.documentView, let d = pdf.document else { return nil }
        let at = pdf.convert(NSPoint(x: s.contentView.bounds.midX, y: doc.isFlipped ? y + 8 : y - 8), from: doc)   // past the gap between pages
        guard let page = pdf.page(for: at, nearest: true) else { return nil }
        let i = d.index(for: page)
        if let t = firstTexts[i] { return t }
        guard let text = page.string, let k = text.firstIndex(where: { !$0.isWhitespace }) else { return nil }
        let b = page.characterBounds(at: text.distance(from: text.startIndex, to: k))
        let r = doc.convert(pdf.convert(b, from: page), from: view)
        let top = doc.isFlipped ? r.minY : doc.frame.height - r.maxY
        firstTexts[i] = top
        return top
    }

    /// The room a section chosen gives its heading below the window's top, and how far the page may then move with the
    /// section still the one chosen: one length for both, as the scrollspies' fix has it (Anytype's table of contents
    /// named a neighbour when its jump and its highlight used two offsets).
    static let headingRoom: CGFloat = 12
    /// A section chosen: its heading at the top of the window, a jump Ctrl-o comes back from, unless one is made
    /// already (a list gone through, browseList).
    func go(to o: PDFOutline, markingJump: Bool = true) {
        guard let y = place(of: o), let x = pdf.readingPlace?.x else { NSSound.beep(); return }
        if markingJump { pdf.markJump() }
        pdf.setReadingPlace(ProofView.ReadingPlace(x: x, line: y - Self.headingRoom))
        if let here = pdf.readingPlace?.line { picked = (o, here) }
        if sidebarOpen() { contents.mark(o) }
    }
    /// The section the page is in: the last whose heading is above the text read (from the window's top, 60 points on).
    func section() -> PDFOutline? {
        guard let root = pdf.document?.outlineRoot, let s = pdf.scroller else { return nil }
        // a section just chosen stays chosen until the reader moves the page away: further than its heading's room (the
        // rule below would name a subsection starting just under it, and at the end, where a heading may not reach the
        // top, the last one in view). Not to the point: a sidebar sliding out refits the page, which moves it a few
        // points on the way.
        if let (o, at) = picked, let here = pdf.readingPlace?.line, abs(here - at) < Self.headingRoom { return o }
        picked = nil
        // read each time, not kept: an outline is short, and positions read before PDFKit had laid the pages out were wrong
        var all: [(PDFOutline, CGFloat)] = []
        func walk(_ o: PDFOutline) { for i in 0..<o.numberOfChildren { if let c = o.child(at: i) { if let y = place(of: c) { all.append((c, y)) }; walk(c) } } }
        walk(root)
        sections = all
        // the text read: from the window's top, which the pages fill (the reading place's line), or, when the top is in
        // a page's empty margin, from that page's first text; 60 points of the page more, so a heading coming up is
        // taken a little before it reaches the top. At the end of the scroll a last heading may never reach the top:
        // then the last in pdf.
        let c = s.contentView.bounds, atEnd = c.minY >= pdf.range(s, s.documentView ?? pdf).end - 1
        let line = atEnd ? c.maxY - 24 : max(c.minY, firstText(at: c.minY) ?? c.minY) + 60   // 60 points of the page, at any zoom
        return sections?.last(where: { $0.1 <= line })?.0 ?? sections?.first?.0
    }

   // ---------- the place, remembered for the next time the file is opened ----------

    static let placesKey = "places"
    /// The place's middle point across is kept as "mid"; "x", the scroll's left edge, as places were kept before
    /// 2026-12-03 and are still read.
    func remember() {
        guard let o = pdf.origin, let p = pdf.readingPlace else { return }
        var all = UserDefaults.standard.dictionary(forKey: Reader.placesKey) ?? [:]
        all[url.path] = ["x": Double(o.x), "mid": Double(p.x), "y": Double(p.line), "scale": Double(pdf.scaleFactor),
                         "auto": pdf.autoScales]   // y: the line at the window's top
        if all.count > 300 { all.removeValue(forKey: all.keys.first!) }
        UserDefaults.standard.set(all, forKey: Reader.placesKey)
    }
    /// The file renamed or moved while open (the title's popover, ReaderWindow.followMove): read and written, watched
    /// and remembered at its new place, nothing read again for the move itself.
    func moved(to new: URL) {
        let old = url
        guard new.standardizedFileURL != old.standardizedFileURL else { return }
        url = new
        var all = UserDefaults.standard.dictionary(forKey: Reader.placesKey) ?? [:]
        if let p = all.removeValue(forKey: old.path) { all[new.path] = p; UserDefaults.standard.set(all, forKey: Reader.placesKey) }
        reloading?.cancel(); reloading = nil
        watch()
    }
    /// Where the file was left, if it was: its place and its scale.
    func restorePlace() -> Bool {
        guard let p = UserDefaults.standard.dictionary(forKey: Reader.placesKey)?[url.path] as? [String: Any],
              let left = p["x"] as? Double, let y = p["y"] as? Double, let s = pdf.scroller else { return false }
        if (p["auto"] as? Bool) == false, let k = p["scale"] as? Double { pdf.autoScales = false; pdf.scaleFactor = CGFloat(k) }
        pdf.layoutDocumentView()
        let x = (p["mid"] as? Double).map { CGFloat($0) } ?? CGFloat(left) + pdf.middleAcross(s)
        pdf.setReadingPlace(ProofView.ReadingPlace(x: x, line: y))   // above the first page's top: the top, at this zoom
        kept = pdf.readingPlace   // the place to keep if the window's width settles after this (its remembered size): this one
        return true
    }

    /// The page moved by the host (its toolbar's inset changed): the place kept while the window's width settles moves
    /// with it, or a resize just after puts the page back where it was, under the buttons.
    func keep(_ p: ProofView.ReadingPlace) { pdf.setReadingPlace(p); kept = pdf.readingPlace }

    /// Settings' Rounded corners, as it is now (Corners.swift): PDFKit's square shadow off under rounded pages, the
    /// pages' views given the radius, the pages' pictures made again.
    func cornersChanged() {
        diff?.corners()
        let round = PageCorners.radius > 0
        if pdf.pageShadowsEnabled == round { pdf.pageShadowsEnabled = !round }
        PageCorners.apply(to: pdf.scroller?.documentView)
        if let d = pdf.document { contents.pages.document = d }   // the pictures made again
    }

    /// The ground behind the pages, the system's (Look), by day and at night; the window's own is its host's.
    func restyle() {
        if onCard {   // the pages on the host's ground: the view's colour and its scroll view's grounds cleared, the pages
            // the frame's inset apart (8, as the host's cards and their edges)
            pdf.backgroundColor = .clear
            if pdf.pageBreakMargins.bottom != 8 { pdf.pageBreakMargins = NSEdgeInsets(top: 0, left: 0, bottom: 8, right: 0) }
            if let sv = pdf.scroller { sv.drawsBackground = false; sv.backgroundColor = .clear; sv.contentView.drawsBackground = false; sv.contentView.backgroundColor = .clear }
            if pdf.scroller == nil { DispatchQueue.main.async { [weak self] in self?.restyle() } }   // PDFKit makes its scroll view a turn later
            return
        }
        let ground = Look.ground(in: view.effectiveAppearance)
        // inverted pages invert the ground with them: given its inverse, it shows as itself
        pdf.backgroundColor = inverted ? NSColor(red: 1 - ground.redComponent, green: 1 - ground.greenComponent, blue: 1 - ground.blueComponent, alpha: 1) : ground
    }

    /// The page's inset at the top is Proof's, fixed (barInset): none with every button off; else the toolbar's height,
    /// so the first page starts below the floating buttons and every page scrolls up under them (Preview's). The scroll
    /// bar starts there too: in a window AppKit keeps it below the top inset whatever its own inset says. The system's
    /// own inset kept changing, and PDFKit laid the pages out again each time, the place and the scale moving under the
    /// reader.
    func noInset() {
        guard let s = pdf.scroller else { DispatchQueue.main.async { [weak self] in self?.noInset() }; return }
        s.automaticallyAdjustsContentInsets = false
        if abs(s.contentInsets.top - barInset) > 0.5 || abs(s.contentInsets.left - leftInset) > 0.25 || s.contentInsets.bottom != 0 || abs(s.contentInsets.right - rightInset) > 0.25 {
            s.contentInsets = NSEdgeInsets(top: barInset, left: leftInset, bottom: 0, right: rightInset)
            /* the scroll bar at the window's edge all the same: the right inset is the page's margin with the column
               out (the window's two sides matching), not something lying over the pages, as the scroll view takes an
               inset to be */
            s.scrollerInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: -rightInset)
        }
    }

    func toggleInvert() {
        cite.hide()
        inverted.toggle()
        pdf.wantsLayer = true
        if inverted, let inv = CIFilter(name: "CIColorInvert"), let hue = CIFilter(name: "CIHueAdjust") {
            hue.setValue(Double.pi, forKey: kCIInputAngleKey)   // inverted, then turned back round: a figure's colors keep their hue
            pdf.contentFilters = [inv, hue]
        } else { pdf.contentFilters = [] }
        signs.refresh()   // the mentions' tint, deeper at night
        for side in [diff?.before, diff?.now] { side?.contentFilters = pdf.contentFilters }
        restyle()
    }

   // ---------- the diff: what a rebuild changed (Diff.swift) ----------

    var diffShown: Bool { diff?.showing ?? false }
    /// The diff asked for: from ⌘D, the column's Diff button or the bar until it is hidden (shown or still being compared).
    private(set) var diffWanted = false
    /// A build before this one to compare with (BuildTools: the button dimmed until there is).
    var canDiff: Bool { pinned != nil || builds.count >= 2 }
    var onDiffState: (() -> Void)?   // the host told: the diff asked for or hidden, a build read
    var onWash: ((Bool) -> Void)?   // the window's own wash shown, or hidden while the diff's sides have their own (Diff.swift)
    /// The build compared against: the one pinned, or the one before the newest.
    private var baseline: (time: Date, data: Data, text: String)? { pinned ?? (builds.count >= 2 ? builds[builds.count - 2] : nil) }
    /// A build named by when it was made: its time today, "yesterday" after it, or its day before that.
    static func when(_ t: Date) -> String {
        let cal = Calendar.current, f = DateFormatter()
        if cal.isDateInToday(t) { f.dateFormat = "HH:mm"; return f.string(from: t) }
        if cal.isDateInYesterday(t) { f.dateFormat = "HH:mm"; return String(localized: "\(f.string(from: t)) yesterday", comment: "A build's time made yesterday") }
        f.setLocalizedDateFormatFromTemplate("dMMM HH:mm"); return f.string(from: t)
    }
    func toggleDiff() { if diffShown { hideDiff() } else { showDiff() } }
    /// ⌘D: the diff over the page, its keys; said on the badge when there is nothing to compare yet.
    func showDiff() {
        guard let cur = builds.last, let base = baseline else { NSSound.beep(); say(String(localized: "No earlier build to compare")); return }
        let d = diff ?? makeDiff()
        guard !d.opening else { return }   // asked again while it compares
        diffWanted = true; onDiffState?()
        cite.hide(); bar.show(false, animated: false)
        // the page stays until the comparison is done, then moves into the diff's Now (Diff.swift, open)
        d.show(before: base.data, now: cur.data, pinned: pinned.map { Self.when($0.time) }, keepPlace: false, opening: true, ready: readyDiff)
        d.keys()
    }
    func hideDiff() {
        guard let d = diff, d.showing else { return }
        diffWanted = false; onDiffState?()
        d.dismiss()   // the page shown again once Now has grown back into it (Diff.swift)
        backToPage()
    }
    /// The bar's menu: this build pinned, compared against until Previous Build is chosen again.
    func pinBuild(_ on: Bool) { pinned = on ? builds.last : nil; if diffShown { refreshDiff() }; buildsChanged() }
    /// A kept build chosen in the bar's list: pinned, compared against until Previous Build is chosen again.
    func pinBuild(at time: Date) { if let b = builds.first(where: { $0.time == time }) { pinned = b; if diffShown { refreshDiff() }; buildsChanged() } }
    /// A build read, kept or chosen: the column's Diff button told, and the comparison made ahead.
    func buildsChanged() { onDiffState?(); prepareDiff() }
    /// The comparison of the build compared against with the newest, made in the background as soon as both are known,
    /// so ⌘D finds it made. Known by the two builds' times: latexmk's second run of a build keeps its time and its
    /// text.
    private var prepared: (key: String, result: BuildDiff.Result)?
    private var preparing: String?
    private var diffKey: String? {
        guard let cur = builds.last, let base = baseline else { return nil }
        return "\(base.time.timeIntervalSince1970)|\(cur.time.timeIntervalSince1970)"
    }
    private var readyDiff: BuildDiff.Result? { prepared.flatMap { $0.key == diffKey ? $0.result : nil } }
    func prepareDiff() {
        guard let key = diffKey, prepared?.key != key, preparing != key, let cur = builds.last, let base = baseline else { return }
        preparing = key
        let old = base.data, new = cur.data
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let a = PDFDocument(data: old), let b = PDFDocument(data: new) else { return }
            let r = BuildDiff.compare(before: a, now: b)
            DispatchQueue.main.async {
                guard let self else { return }; if self.preparing == key { self.preparing = nil }; self.prepared = (key, r)
            }
        }
    }
    /// A new build, or another one compared against, while the diff shows: compared again, the place kept.
    func refreshDiff() {
        guard let d = diff, let cur = builds.last, let base = baseline else { return }
        d.show(before: base.data, now: cur.data, pinned: pinned.map { Self.when($0.time) }, keepPlace: true, ready: readyDiff)
    }
    private func makeDiff() -> DiffView {
        let d = DiffView(); d.reader = self
        d.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(d)   // over everything of the reader's: the page number's badge, invisible between showings, took the bar's clicks
        NSLayoutConstraint.activate([d.topAnchor.constraint(equalTo: view.topAnchor), d.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                                     d.leadingAnchor.constraint(equalTo: view.leadingAnchor), d.trailingAnchor.constraint(equalTo: view.trailingAnchor)])
        diff = d
        return d
    }

   // ---------- the file, and the file again ----------

    /// The file read (again): the place kept is the scroll's own position, not the page PDFKit reports, which is off by
    /// the bar's inset and moved the text on every build. The file as it is on disk now: its modification time and
    /// size.
    var stampNow: (Date, Int)? {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return attrs.flatMap { a in (a[.modificationDate] as? Date).map { ($0, (a[.size] as? Int) ?? 0) } }
    }
    /// The file on disk is not the one shown (written since it was read).
    var stale: Bool { guard let n = stampNow, let was = stamp else { return stamp == nil }; return n != was }

    func load(keepPlace: Bool) {
        let now = stampNow
        if keepPlace, let n = now, let was = stamp, n == was { return }   // nothing written: the page stays as it is
        guard let doc = PDFDocument(url: url) else { return }   // written halfway (PDFKit refuses it): the next change reads it again
        doc.delegate = ProofAnnotations.shared   // its sticky notes and texts drawn as Proof draws them (Tools.swift), before a page is read
        var mended = Reader.mendHidden(doc)   // texts left hidden by an earlier Proof, shown again (Selected.swift)
        if StickyNote.mend(doc) { mended = true }   // notes saved with the shrunk picture, drawn again (Tools.swift)
        PageText.readStyles(doc, from: url)   // each text's font and colour, which PDFKit drops on reading (Tools.swift)
        stamp = now; loads += 1
        if let data = try? Data(contentsOf: url), builds.last?.data != data {   // a build kept for the diff, which follows it
            let text = (0..<doc.pageCount).map { doc.page(at: $0)?.string ?? "" }.joined(separator: "\u{c}")
            let again = builds.last?.text == text   // the same build, run again: in the newest's place
            /* a pass of the same build, the newest one an earlier pass of the same run: in its place too, at its own
               time, so the diff made ahead for the pass (known by the builds' times) is made again. Told by latexmk's
               record when there is one: its run had not ended when the newest was written; else by the newest's text, a
               reference not yet resolved ("??", "(?" or "[?", as latexmk's first run writes) */
            let soon = Date().timeIntervalSince(lastRun ?? .distantPast) < 30
            let pass = !again && soon && (runEnded.map { !$0 } ?? (builds.last.map { Self.unresolved($0.text) } == true))
            lastRun = Date(); lastWritten = now?.0
            let b = again ? (builds[builds.count - 1].time, data, text) : (Date(), data, text)
            if again || pass { builds[builds.count - 1] = b } else { builds.append(b); if builds.count > BuildStore.kept { builds.removeFirst() } }
            if hasSyncTeX { BuildStore.save(b, for: url, replacing: again || pass) }   // a LaTeX build's kept for the next launch
            if !again, diffShown { refreshDiff() }
            buildsChanged()
        }
        cite.hide(); cite.forget()
        quietUntil = Date().addingTimeInterval(1)   // the place and zoom put back as the file is read: no zoom on the badge
        if let (line, tex) = waitingSync { waitingSync = nil; DispatchQueue.main.async { [weak self] in self?.show(line: line, tex: tex) } }
        sections = nil; firstTexts = [:]
        // the build put in: at once, or (the reload trial's I) once the page has faded out
        func swapIn() {
            placingUntil = .distantFuture   // Proof places the page as the file is read: no page number for that (moved)
            let origin = keepPlace ? pdf.scroller?.contentView.bounds.origin : nil
            let scale = pdf.scaleFactor, auto = pdf.autoScales
            pdf.document = doc
            contents.show(doc.outlineRoot)
            contents.pages.document = doc
            contents.marks.reload(doc); contents.showEmpty()
            if mended { marksChanged() }   // written again, mended
            if !auto { pdf.scaleFactor = scale }
            noInset()
            guard let o = origin else {   // opened: where it was left, or the first page's top (unless \lv put it somewhere)
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    defer { self.donePlacing() }
                    guard !self.placed else { return }
                    /* the first page's top, kept as the place a settling width puts back, as restorePlace keeps its own */
                    if !self.restorePlace() { self.pdf.scrollToEnd(false); self.kept = self.pdf.readingPlace }
                }
                return
            }
            let put = { [weak self] in
                self?.pdf.layoutDocumentView(); self?.pdf.setOrigin(o)
            }
            put(); DispatchQueue.main.async { [weak self] in put(); self?.donePlacing() }   // and once PDFKit has laid the new pages out
        }
        swapIn()
    }

    func watch() {
        watcher?.cancel(); watcher = nil
        guard !stopped else { return }
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { awaitFile(); return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend, .delete, .rename], queue: .main)
        src.setEventHandler { [weak self] in
            guard let self else { return }
            let gone = src.data.contains(.delete) || src.data.contains(.rename)
            self.reloading?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.load(keepPlace: true); if gone { self?.watch() } }
            self.reloading = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)   // a build writes in bursts: read once it has stopped
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        watcher = src
    }
    /// The file not there (a build cleaning, a rename): its folder watched, and the file looked for again when the
    /// folder changes. It was looked for twice a second, for ever, even after the reader was put away; with the folder
    /// gone too, every five seconds.
    private func awaitFile() {
        let dir = open(url.deletingLastPathComponent().path, O_EVTONLY)
        guard dir >= 0 else { DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.watch() }; return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: dir, eventMask: [.write, .delete, .rename], queue: .main)
        src.setEventHandler { [weak self] in self?.watch() }
        src.setCancelHandler { close(dir) }
        src.resume()
        watcher = src
    }

   // ---------- SyncTeX, forward ----------

    func show(line: Int, tex: String, tries: Int = 0) {
        // a build may have just ended: its PDF read now, before the line is found (the watch waits a moment, and its
        // reading took the mark away with the old pages); a build still running (TeX's.synctex(busy) there) or a PDF
        // not yet whole (PDFKit refuses it): the line shown once the new PDF is read, by load, or tried again a little
        // later
        let busy = FileManager.default.fileExists(atPath: url.deletingPathExtension().path + ".synctex(busy)")
        if !busy { reloading?.cancel(); load(keepPlace: pdf.document != nil) }
        if busy || stale {
            waitingSync = (line, tex)
            if tries < 40 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                guard let self, let w = self.waitingSync, w == (line, tex) else { return }
                self.show(line: line, tex: tex, tries: tries + 1) } }
            return
        }
        waitingSync = nil
        guard hasSyncTeX else { say(Self.noSyncTeX); return }
        guard let doc = pdf.document,
              let (n, found) = pickBoxes(forwardSearch(pdf: url.path, tex: tex, line: line),
                                         pageSize: { doc.page(at: $0 - 1)?.bounds(for: .mediaBox).size }),
              let page = doc.page(at: n - 1), let first = found.first else { say(String(localized: "Line \(line) is not in this PDF", comment: "A source line SyncTeX does not place in the PDF")); return }
        let h = page.bounds(for: .mediaBox).height
        let rects = found.map { CGRect(x: $0.minX, y: h - $0.maxY, width: $0.width, height: $0.height) }   // the page's own points
        placed = true
        // the line brought a third of the way down, a jump Ctrl-o comes back from; left where it is when already in
        // view, so a sync on a line on screen does not move the page (Skim's and Sioyek's way)
        let target = CGRect(x: first.minX, y: h - first.maxY, width: first.width, height: first.height)
        if !pdf.inView(target, on: page) { pdf.markJump(); pdf.reveal(target, on: page) }
        let marks = rects.filter { $0.height > 0 }.map { r -> PDFAnnotation in
            let m = PDFAnnotation(bounds: r.insetBy(dx: -3, dy: -1), forType: .highlight, withProperties: nil); m.color = Look.mark; m.userName = Marks.flash; return m
        }
        marks.forEach(page.addAnnotation)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { marks.forEach(page.removeAnnotation) }
    }

    /// The words found (Find.swift), as typed: every match marked, listed in the column's Results, the first at or
    /// below what is shown gone to; any case, accent or width, as Capsule's editor finds. Nothing for no words. By
    /// PDFKit's own search as it goes (beginFindString, Apple's way not to hold the window): the matches come as found,
    /// a few times a second, and the next words typed cancel it.
    func find(_ q: String) {
        guard let doc = pdf.document else { return }
        if doc.isFinding { doc.cancelFindString() }
        seeking = nil; found = []; wentToMatch = false
        pdf.clearSearch(); pdf.matchAt = -1
        contents.results.reload([], in: doc)
        guard !q.isEmpty else { contents.seeking = false; contents.showEmpty(); onFound?(); return }
        seeking = q; contents.seeking = true; contents.showEmpty(); onFound?()
        doc.beginFindString(q, withOptions: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive])
    }
    /// The words a search is still finding, nil when none is.
    private(set) var seeking: String?
    private var found: [PDFSelection] = [], flushing = false, wentToMatch = false
    private func flushSoon() {
        guard !flushing else { return }
        flushing = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.flush() }
    }
    /// The matches found since last time: highlighted where shown, listed, counted; the first at or below what is shown
    /// gone to as soon as it is found.
    private func flush() {
        flushing = false
        guard !found.isEmpty, let doc = pdf.document else { return }
        let batch = found, from = pdf.matches.count; found = []
        pdf.addMatches(batch)
        if contents.results.count < ResultList.most { contents.results.reload(pdf.matches, in: doc); contents.results.choose(pdf.matchAt) }
        if !wentToMatch, let i = batch.firstIndex(where: belowTop) { wentToMatch = true; pdf.matchAt = from + i - 1; pdf.step(1) }
        else { onFound?() }
    }
    /// The search finished: with no match at or below what is shown, the first; with none, nothing chosen.
    private func foundAll() {
        contents.seeking = false; contents.showEmpty()
        if !wentToMatch {
            wentToMatch = true
            if pdf.matches.isEmpty { pdf.setCurrentSelection(nil, animate: false) } else { pdf.matchAt = -1; pdf.step(1); return }
        }
        onFound?()
    }
    /// A match at or below the top of what is shown (by where it is, not the page PDFKit reports).
    private func belowTop(_ m: PDFSelection) -> Bool {
        guard let p = m.pages.first, let s = pdf.scroller, let d = s.documentView else { return false }
        let r = d.convert(pdf.convert(m.bounds(for: p), from: p), from: pdf)
        return d.isFlipped ? r.minY >= s.contentView.bounds.minY : true
    }
    /// The search ended: its marks and its list cleared.
    func endFind() {
        if let doc = pdf.document, doc.isFinding { doc.cancelFindString() }
        seeking = nil; found = []
        pdf.clearSearch(); contents.results.reload([], in: nil); contents.seeking = false; contents.showEmpty(); onFound?()
    }
    /// The match at `i` gone to, from the column's list.
    func goToMatch(_ i: Int) { guard i >= 0, i < pdf.matches.count else { return }; pdf.matchAt = i - 1; pdf.step(1) }
}
