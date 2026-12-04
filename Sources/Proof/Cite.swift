// Cite: the reference under a citation. The pointer resting on a citation link shows its bibliography entry under it:
// the entry found from the PDF's own anchors and lines (CiteFinder.swift), and that region of the page drawn a little
// smaller than the page (85%), an aside to it. It sits on Proof's floating glass as B's card, the page's slip inside it
// concentric. It stays a moment after the pointer leaves the link, while the pointer crosses to it and while it is on
// it; a click on it goes to the entry as the link goes. It goes at once when the page moves or zooms, or a click or a
// key comes elsewhere. A link that is not a citation shows what it points to the same way, cut by its kind: a section's
// heading and paragraph, a statement, an equation, a figure or a table, a footnote, or the target's column with the
// target dotted; a link to a whole page, the top of its text. A mention in the text with no link ("Figure 3", "[12]",
// "(Pearl 2009)") shows the same, its target read from the text (LinkFinder.mention, resolve). The finding and the
// drawing are done off the main thread, on a copy of the document (CiteWork), as Skim and Zotero do. A card that is not
// a citation's says its page in a small capsule of the same glass beside it. What the pointer is on is tinted once it
// finds something, a mention given the hand and followed on a click (CiteTint; proof-mention-hover-compare.html, C).
import AppKit
import PDFKit
import SwiftUI

/// What the popup shows: the entry's picture and its size in points, and whether it is there.
@MainActor final class CiteModel: ObservableObject {
    @Published var on = false
    @Published var image: NSImage?
    @Published var size = CGSize.zero
    /// The page the card shows, as the PDF labels it, in a capsule of its own off the side away from the link; nil for
    /// a citation's reference.
    @Published var page: String?
    @Published var pageOnTop = false
}

/// The popup, a view of the reader's over the page (as the selection's bar is), sized to its card and a margin round it
/// for the glass's edge; the finder's caches, kept a document.
final class CitePopup: NSView {
    static let margin: CGFloat = 10, inset: CGFloat = 8
    static let pageHeight: CGFloat = 20, pageGap: CGFloat = 5   // the page's capsule, and its distance from the card
    let model = CiteModel()
    private lazy var host: NSHostingView<ModifiedContent<CiteCard, ProofGlassRoot>> = {
        let h = NSHostingView(rootView: CiteCard(model: model).modifier(ProofGlassRoot()))
        h.sizingOptions = []; h.safeAreaRegions = []
        return h
    }()
    /// The link the popup is for, shown or waited on; the wait (the pointer resting before it shows); the going (the
    /// pointer gone from the link and the card, a moment's grace before it goes).
    weak var link: PDFAnnotation?
    var waiting: DispatchWorkItem?
    private var going: DispatchWorkItem?
    static let grace = 0.4
    /// A click on the card, and a scroll over it: the reader's to answer (go to the entry; scroll the page).
    var onClick: (() -> Void)?
    var onScroll: ((NSEvent) -> Void)?
    /// The scroll's place when it was shown: the page moving from there takes it away (a bounds change that moves
    /// nothing does not).
    var shownAt: NSPoint?
    /// What the popup is for, shown or waited on (`link` the annotation itself, for a click; `jump` a mention's target,
    /// once found); the finding and drawing, off the main thread.
    var ask: CiteWork.Ask?
    var jump: CiteWork.Jump?
    let work = CiteWork()
    let tint = CiteTint()

    init() {
        super.init(frame: .zero)
        host.frame = bounds; host.autoresizingMask = [.width, .height]
        addSubview(host)
    }
    required init?(coder: NSCoder) { fatalError("the popup is made in code") }
    /// The card, in the superview's points: the view less the margin its glass is given.
    var card: NSRect { frame.insetBy(dx: CitePopup.margin, dy: CitePopup.margin) }
    /// The link or mention it was shown for, in the superview's points.
    var from: NSRect?
    /// Whether a point is on the way from the link to the card: the gap between them, widening from the link's width to
    /// the card's, as a menu keeps its submenu while the pointer crosses to it.
    func onTheWay(_ p: NSPoint) -> Bool {
        guard model.on, let l = from else { return false }
        let c = card
        let (near, far): (CGFloat, CGFloat) = c.maxY <= l.minY + 1 ? (l.minY, c.maxY) : (l.maxY, c.minY)   // under it, or over
        guard near != far, (min(near, far)...max(near, far)).contains(p.y) else { return false }
        let t = (p.y - near) / (far - near)
        return p.x >= l.minX + t * (c.minX - l.minX) - 2 && p.x <= l.maxX + t * (c.maxX - l.maxX) + 2
    }
    /// The card takes the pointer while shown (a click on it, a scroll over it); its margin and the rest, never.
    override func hitTest(_ p: NSPoint) -> NSView? { model.on && card.contains(p) ? self : nil }
    override func mouseDown(with e: NSEvent) { onClick?() }
    override func scrollWheel(with e: NSEvent) { onScroll?(e) }
    override func resetCursorRects() { if model.on { addCursorRect(bounds.insetBy(dx: CitePopup.margin, dy: CitePopup.margin), cursor: .pointingHand) } }

    /// The pointer on the link or the card: it stays.
    func stay() { going?.cancel(); going = nil }
    /// The pointer gone from the link and the card: it goes after the grace, unless the pointer comes back; one only
    /// waited on goes at once.
    func leave() {
        guard model.on else { hide(); return }
        guard going == nil else { return }
        let w = DispatchWorkItem { [weak self] in self?.hide() }
        going = w
        DispatchQueue.main.asyncAfter(deadline: .now() + CitePopup.grace, execute: w)
    }

    /// The caches dropped: the file was read again.
    func forget() { work.forget() }

    func show(_ image: NSImage, size: CGSize, page: String? = nil, pageOnTop: Bool = false) {
        var t = Transaction(animation: model.on ? nil : MarkBar.motion(true)); t.disablesAnimations = model.on
        withTransaction(t) { model.image = image; model.size = size; model.page = page; model.pageOnTop = pageOnTop; model.on = true }
        stay(); window?.invalidateCursorRects(for: self)
    }
    /// Away if the page has moved since it was shown (the scroll's place, in the scroll's points).
    func pageMoved(to now: NSPoint?) {
        // the card once shown, or the tint before it
        guard let was = model.on ? shownAt : (tint.isHidden ? nil : tintAt), let now,
              abs(now.x - was.x) > 0.5 || abs(now.y - was.y) > 0.5 else { return }
        hide()
    }
    /// The scroll's place when the tint was laid, as `shownAt` is the card's.
    var tintAt: NSPoint?
    func hide() {
        waiting?.cancel(); waiting = nil; link = nil; ask = nil; jump = nil; stay(); tint.clear()
        guard model.on else { return }
        withTransaction(Transaction(animation: MarkBar.motion(false))) { model.on = false }
        window?.invalidateCursorRects(for: self)
    }
}

/// What the pointer is on, while it finds something and until its card goes: the mention's lines, or a link's box, on
/// the app colour's pale tint (its rows'), a box on each line; it takes no clicks.
final class CiteTint: NSView {
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true }
    required init?(coder: NSCoder) { fatalError("made in code") }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    private(set) var boxes: [NSRect] = []
    /// The boxes, in the superview's points; on the night's tone when the page is turned dark.
    func show(_ rects: [NSRect], night: Bool) {
        boxes = rects.map { $0.insetBy(dx: -2, dy: -1) }
        guard let first = boxes.first else { clear(); return }
        let all = boxes.dropFirst().reduce(first) { $0.union($1) }
        frame = all
        let colour = AppColour.chosen().rows(night: night).cgColor
        layer?.sublayers = boxes.map { b in
            let l = CALayer(); l.frame = b.offsetBy(dx: -all.minX, dy: -all.minY); l.backgroundColor = colour; l.cornerRadius = 3; return l
        }
        isHidden = false
    }
    func clear() { boxes = []; layer?.sublayers = nil; isHidden = true }
    func contains(_ p: NSPoint) -> Bool { boxes.contains { $0.contains(p) } }
}

/// B's card: the page's slip, its corners concentric with the glass's (18 less the inset), on Proof's floating glass.
struct CiteCard: View {
    @ObservedObject var model: CiteModel
    @Environment(\.cardGlass) private var glass
    var body: some View {
        GlassEffectContainer(spacing: 0) {
            ZStack {
                Color.clear
                if model.on, let image = model.image {
                    VStack(alignment: .trailing, spacing: CitePopup.pageGap) {
                        if model.pageOnTop, let page = model.page { pageCapsule(page) }
                        Image(nsImage: image).resizable().interpolation(.high)
                            .frame(width: model.size.width, height: model.size.height)
                            .clipShape(RoundedRectangle(cornerRadius: Frame.radius - CitePopup.inset, style: .continuous))
                            .padding(CitePopup.inset)
                            .glassEffect(glass ?? .regular, in: RoundedRectangle(cornerRadius: Frame.radius, style: .continuous))
                            .glassEffectTransition(.materialize)
                        if !model.pageOnTop, let page = model.page { pageCapsule(page) }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea()
    }
    /// G: a drop of the same glass, 20 points high, the label in 10.5-point type, 5 points from the card.
    private func pageCapsule(_ page: String) -> some View {
        Text("Page \(page)").font(.system(size: 10.5, weight: .semibold))
            .padding(.horizontal, 8).frame(height: CitePopup.pageHeight)
            .glassEffect(glass ?? .regular, in: Capsule())
            .glassEffectTransition(.materialize)
    }
}

extension Reader {
    /// The pointer over the page (nil: gone from it, or a click, a key, a scroll): on a link that goes somewhere in the
    /// PDF, or on a mention in its text with no link ("Figure 3", "[12]"), the popup after a moment's rest; anywhere
    /// else, none.
    func pointer(at p: NSPoint?) {
        guard let p, pdf.tool == nil else { cite.hide(); return }
        // on the way to the card: it stays, and nothing crossed is asked for
        if cite.onTheWay(view.convert(p, from: pdf)) { cite.stay(); return }
        // on the card (PDFKit's tracking tells the moves over it too): it stays, the pointer a hand
        if cite.model.on, cite.card.contains(view.convert(p, from: pdf)) { cite.stay(); NSCursor.pointingHand.set(); return }
        guard let page = pdf.page(for: p, nearest: false), let doc = pdf.document else { cite.leave(); return }
        let at = pdf.convert(p, to: page), index = doc.index(for: page)
        // a mention standing on a link of the PDF's own is that link, its tint the whole mention ("Figure 1" with its
        // "1" linked: one target, the author's; LinkFinder.link(for:on:)), the pointer on its word or its number
        let ask: CiteWork.Ask, link: PDFAnnotation?, lines: [CGRect], hand: Bool
        func span(_ m: LinkFinder.Mention) -> [CGRect] { m.lines.isEmpty ? [m.rect] : m.lines }
        if let a = page.annotation(at: at), a.type == "Link", LinkFinder.target(of: a) != nil {
            let around = LinkFinder.mention(around: a, on: page)
            link = around?.link ?? a; ask = .link(page: index, bounds: link!.bounds); lines = around.map { LinkFinder.span(of: $0.mention, on: page) } ?? [a.bounds]; hand = false
        } else if let m = LinkFinder.mention(at: at, on: page) {
            if let a = LinkFinder.link(for: m, on: page) { ask = .link(page: index, bounds: a.bounds); link = a; lines = LinkFinder.span(of: m, on: page) }
            else { ask = .mention(page: index, m); link = nil; lines = span(m) }
            hand = true
        } else { cite.leave(); return }
        if cite.ask == ask {   // the same link: shown, or still waited on; a mention found, the hand
            cite.stay()
            if hand, !cite.tint.isHidden { NSCursor.pointingHand.set() }
            return
        }
        cite.hide()
        cite.ask = ask; cite.link = link
        // the tint, and for a mention the hand, once it finds something: a word like "In 2005" looks like a citation
        // and finds nothing (Zotero's way: a citation is one only when it resolves)
        cite.work.check(ask, in: doc) { [weak self] jump in
            guard let self, let jump, self.cite.ask == ask, self.pdf.document === doc else { return }
            if link == nil { self.cite.jump = jump.page < 0 ? nil : jump }
            if hand { NSCursor.pointingHand.set() }
            self.cite.tint.show(lines.map { self.view.convert(self.pdf.convert($0, from: page), from: self.pdf) }, night: self.inverted)
            self.cite.tintAt = self.pdf.scroller?.contentView.bounds.origin
        }
        let wait = DispatchWorkItem { [weak self] in guard let self, self.cite.ask == ask else { return }; self.showCite(ask) }
        cite.waiting = wait
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: wait)
    }

    /// The mentions with no link on the pages shown ("Figure 3", "Algorithm 1", "(Pearl 2009)"), for Click with
    /// keyboard beside the PDF's own links (Reader.linkTargets): the ones the marks found, a label at each's first
    /// line; pressed, its target found again (kept by the card's finder) and gone to as a link goes, Ctrl-o coming
    /// back.
    func mentionTargets() -> [Hints.Target] {
        guard let w = pdf.window, let doc = pdf.document else { return [] }
        var out: [Hints.Target] = []
        for page in pdf.visiblePages {
            let i = doc.index(for: page)
            for m in signs.mentions(on: page) {
                let r = pdf.convert(m.lines.first ?? m.rect, from: page)
                guard r.width > 1, r.height > 1, pdf.visibleRect.intersects(r) else { continue }
                out.append(Hints.Target(frame: w.convertToScreen(pdf.convert(r, to: nil)), kind: .link, name: "mention \(m.label)") { [weak self] _ in
                    guard let self else { return }
                    self.cite.hide()
                    self.cite.work.check(.mention(page: i, m), in: doc) { [weak self] jump in
                        guard let self, let jump, jump.page >= 0, self.pdf.document === doc, let to = doc.page(at: jump.page) else { return }
                        self.pdf.followLink(to: PDFDestination(page: to, at: jump.point))
                    }
                })
            }
        }
        return out
    }

    /// A press on the page: on a mention found (tinted), to its target as a link's click goes, and nothing else done;
    /// on a mention's word beside its link ("Figure" of a linked "1"), the link followed. On the link itself, PDFKit's.
    func pressed(at p: NSPoint) -> Bool {
        guard cite.link != nil || cite.jump != nil, cite.tint.contains(view.convert(p, from: pdf)) else { return false }
        if cite.link != nil, let page = pdf.page(for: p, nearest: false), let a = page.annotation(at: pdf.convert(p, to: page)), a.type == "Link" { return false }
        followCite()
        return true
    }
    /// The pointer gone from the page's view (out of the window): as gone from the link, a moment's grace.
    func pointerLeft() { cite.leave() }
    /// The card clicked: to the entry, as the link goes (through PDFKit's go(to:), so Ctrl-o comes back); a mention's
    /// target the same way.
    func followCite() {
        let link = cite.link, jump = cite.jump
        cite.hide()
        if let link { pdf.follow(link) }
        else if let jump, let page = pdf.document?.page(at: jump.page) { pdf.followLink(to: PDFDestination(page: page, at: jump.point)) }
    }

    /// A link's card, as the pointer resting on it asks.
    func showCite(_ a: PDFAnnotation, on page: PDFPage) {
        guard let doc = pdf.document else { return }
        cite.hide()
        let ask = CiteWork.Ask.link(page: doc.index(for: page), bounds: a.bounds)
        cite.ask = ask; cite.link = a
        showCite(ask)
    }
    /// What the link or the mention points at, found and drawn off the main thread, then placed under it (above it when
    /// there is no room below); an answer for what is no longer asked is dropped.
    func showCite(_ ask: CiteWork.Ask) {
        cite.waiting = nil
        guard let doc = pdf.document, let window = view.window else { return }
        let fit = CiteWork.Fit(scale: pdf.scaleFactor, room: view.bounds.width - leftInset - 2 * (8 + CitePopup.margin + CitePopup.inset),
                               height: view.bounds.height, backing: window.backingScaleFactor, inverted: inverted)
        cite.work.answer(ask, in: doc, fit: fit) { [weak self] drawn in
            guard let self, self.cite.ask == ask, let drawn, let page = doc.page(at: ask.page), self.pdf.document === doc else { return }
            let size = drawn.size
            let card = CGSize(width: size.width + 2 * CitePopup.inset, height: size.height + 2 * CitePopup.inset)
            let link = self.view.convert(self.pdf.convert(ask.rect, from: page), from: self.pdf)
            // the page's capsule on the side away from the link: under the card shown under it, over the card shown over it
            let extra = drawn.page == nil ? 0 : CitePopup.pageHeight + CitePopup.pageGap
            var y = link.minY - 6 - card.height - extra, over = false
            if y < 8 { y = min(link.maxY + 6, self.view.bounds.height - self.barInset - card.height - extra - 4); over = true }
            let x = min(max(self.leftInset + 8, link.midX - card.width / 2), self.view.bounds.width - 8 - card.width)
            self.cite.frame = NSRect(x: x - CitePopup.margin, y: y - CitePopup.margin, width: card.width + 2 * CitePopup.margin, height: card.height + extra + 2 * CitePopup.margin)
            self.cite.jump = drawn.jump
            self.cite.shownAt = self.pdf.scroller?.contentView.bounds.origin
            self.cite.from = link
            self.cite.show(drawn.image, size: size, page: drawn.page, pageOnTop: over)
        }
    }
}

/// The card's finding and drawing, on a queue of its own: on a second, read-only PDFDocument of the same file (PDFKit's
/// document is not to be shared across threads), with the finder's caches, kept a document. A document with no file is
/// read where it is, on main.
final class CiteWork {
    /// What a card is asked for: a link, found again in the copy by its page and box, or a mention in the text.
    enum Ask: Equatable {
        case link(page: Int, bounds: CGRect)
        case mention(page: Int, LinkFinder.Mention)
        var page: Int { switch self { case .link(let p, _), .mention(let p, _): return p } }
        var rect: CGRect { switch self { case .link(_, let r): return r; case .mention(_, let m): return m.rect } }
    }
    struct Jump { let page: Int; let point: CGPoint }
    /// The view's measures when asked: the page's scale, the room across, the view's height, the screen's pixels.
    struct Fit { let scale, room, height, backing: CGFloat; let inverted: Bool }
    struct Drawn { let image: NSImage; let size: CGSize; let text: String; let jump: Jump?; let page: String? }

    static let shrink: CGFloat = 0.85   // the card's type to the page's
    private let queue = DispatchQueue(label: "proof.cite", qos: .userInitiated)
    private var copy: Finder?   // the queue's alone
    // the pages' marks, on a queue and a copy of their own: a page read for its marks never holds up a card
    private let marking = DispatchQueue(label: "proof.cite.marks", qos: .utility)
    private var marksCopy: Finder?   // marking's alone
    private var here: Finder?   // main's, for a document with no file

    /// The card for what is asked, handed back on main (nil: nothing found).
    func answer(_ ask: Ask, in doc: PDFDocument, fit: Fit, then: @escaping (Drawn?) -> Void) {
        run(doc, { $0.drawn(ask, fit: fit) }, then)
    }
    /// Whether what is asked finds anything, handed back on main: nil for nothing, else a mention's target (a page of
    /// -1 for a link, which goes where it goes); what is found is kept, for the card that follows.
    func check(_ ask: Ask, in doc: PDFDocument, then: @escaping (Jump?) -> Void) {
        run(doc, { f in f.find(ask).map { $0.jump ?? Jump(page: -1, point: .zero) } }, then)
    }
    private func run<T>(_ doc: PDFDocument, _ work: @escaping (Finder) -> T?, _ then: @escaping (T?) -> Void) {
        guard let url = doc.documentURL else {
            if here?.doc !== doc { here = Finder(doc) }
            then(work(here!)); return
        }
        queue.async { [weak self] in
            guard let self else { return }
            if self.copy?.url != url { self.copy = PDFDocument(url: url).map { Finder($0, url: url) } }
            let d = self.copy.flatMap(work)
            DispatchQueue.main.async { then(d) }
        }
    }
    /// The mentions on a page that name something and stand on no link of the PDF's own, and the page's links inside
    /// the PDF, handed back on main: their marks and, the mentions, Click with keyboard's labels; each page read once.
    /// A document with no file has none.
    func marks(onPage i: Int, in doc: PDFDocument, then: @escaping (_ mentions: [LinkFinder.Mention], _ links: [[CGRect]]) -> Void) {
        guard let url = doc.documentURL else { then([], []); return }
        marking.async { [weak self] in
            guard let self else { return }
            if self.marksCopy?.url != url { self.marksCopy = PDFDocument(url: url).map { Finder($0, url: url) } }
            let found = self.marksCopy?.marks(onPage: i)
            DispatchQueue.main.async { then(found?.mentions ?? [], found?.links ?? []) }
        }
    }
    /// The copies and the caches dropped: the file was read again.
    func forget() { here = nil; queue.async { [weak self] in self?.copy = nil }; marking.async { [weak self] in self?.marksCopy = nil } }

    /// One document's finder: its anchors, each page's text and drawing, read once, and what each ask found.
    final class Finder {
        let doc: PDFDocument, url: URL?
        private let anchors: CiteFinder.Anchors
        private var texts: [ObjectIdentifier: CiteFinder.PageText] = [:]
        private var inks: [ObjectIdentifier: LinkFinder.InkMap] = [:]   // a page's drawing, rendered once (LinkFinder's floats)
        private var found: [String: Found?] = [:]
        /// What an ask found: the entry, a mention's target, the page's label (nil for a citation's reference).
        typealias Found = (entry: CiteFinder.Entry, jump: Jump?, page: String?)
        init(_ doc: PDFDocument, url: URL? = nil) { self.doc = doc; self.url = url; anchors = CiteFinder.Anchors(doc) }

        private func text(_ p: PDFPage) -> CiteFinder.PageText {
            if let t = texts[ObjectIdentifier(p)] { return t }
            let t = CiteFinder.PageText(p); texts[ObjectIdentifier(p)] = t; return t
        }
        private func ink(_ p: PDFPage, _ t: CiteFinder.PageText) -> LinkFinder.InkMap {
            if let m = inks[ObjectIdentifier(p)] { return m }
            let m = LinkFinder.InkMap(p, text: t); inks[ObjectIdentifier(p)] = m; return m
        }

        /// What is asked, found once: a link's annotation in this document (its page, its box), a mention's target read
        /// from the text and taken as a link to it.
        func find(_ ask: Ask) -> Found? {
            let key = "\(ask)"
            if let known = found[key] { return known }
            var out: Found?
            switch ask {
            case .link(let i, let bounds):
                let close = { (r: CGRect) in abs(r.minX - bounds.minX) < 0.01 && abs(r.minY - bounds.minY) < 0.01 && abs(r.width - bounds.width) < 0.01 && abs(r.height - bounds.height) < 0.01 }
                if let page = doc.page(at: i), let a = page.annotations.first(where: { $0.type == "Link" && close($0.bounds) }),
                   let e = entry(for: a, on: page) { out = (e.entry, nil, e.page) }
            case .mention(_, let m) where m.isCited:
                // an author-year citation: its entry read from the bibliography's text, a citation's card (no page)
                if let r = LinkFinder.reference(for: m, in: doc) { out = (r.entry, Jump(page: doc.index(for: r.page), point: r.point), nil) }
            case .mention(let i, let m):
                if let page = doc.page(at: i), let t = LinkFinder.resolve(m, in: doc, from: page) {
                    let a = PDFAnnotation(bounds: m.rect, forType: .link, withProperties: nil)
                    a.destination = PDFDestination(page: t.page, at: t.point)
                    if let e = entry(for: a, on: page) { out = (e.entry, Jump(page: doc.index(for: t.page), point: t.point), e.page) }
                }
            }
            found[key] = out
            return out
        }
        private var marked: [Int: (mentions: [LinkFinder.Mention], links: [[CGRect]])] = [:]
        private var names: [String: Bool] = [:]   // whether a mention's kind and label find anything, read once
        /// A page's mentions that find what they name (none standing on one of the PDF's own links), and its links.
        func marks(onPage i: Int) -> (mentions: [LinkFinder.Mention], links: [[CGRect]]) {
            if let known = marked[i] { return known }
            guard let page = doc.page(at: i) else { return ([], []) }
            let out = (LinkFinder.marks(on: page, in: doc, known: &names), LinkFinder.linkMarks(on: page))
            marked[i] = out
            return out
        }

        /// A citation's entry; any other link's cut by its kind, with its page's label; a link landing on a
        /// bibliography's entry the entry, as a citation's (the window when none is found). A reference's page says
        /// nothing: no label.
        private func entry(for a: PDFAnnotation, on page: PDFPage) -> (entry: CiteFinder.Entry, page: String?)? {
            if anchors.isCitation(a, on: page) { return CiteFinder.entry(for: a, on: page, in: doc, anchors: anchors, text: text).map { ($0, nil) } }
            guard let cut = LinkFinder.cut(for: a, on: page, text: text, ink: ink) else { return nil }
            if cut.kind == .reference { return (CiteFinder.entry(for: a, on: page, in: doc, anchors: anchors, force: true, text: text) ?? cut.entry, nil) }
            let p = cut.entry.pieces.first?.page
            return (cut.entry, p.map { $0.label ?? "\(doc.index(for: $0) + 1)" })
        }

        /// The card's picture: a little smaller than the page, an aside to it, but not under the PDF's printed size
        /// unless the page itself is shown smaller; smaller still only where it would not fit the window.
        func drawn(_ ask: Ask, fit: Fit) -> Drawn? {
            guard let (e, jump, page) = find(ask) else { return nil }
            let wide = e.pieces.map(\.rect.width).max() ?? 0, white: CGFloat = 4   // page points of paper above and below the lines
            let tall = e.pieces.reduce(2 * white) { $0 + $1.rect.height }
            let k = min(max(fit.scale * CiteWork.shrink, min(fit.scale, 1)), fit.room / max(wide, 1), fit.height * 0.6 / max(tall, 1))
            guard let image = Self.draw(e, scale: k * fit.backing, white: white, inverted: fit.inverted) else { return nil }
            return Drawn(image: image, size: CGSize(width: wide * k, height: tall * k), text: e.text, jump: jump, page: page)
        }

        /// One Core Image context for every citation turned dark: a context is costly to make, and one was made for each.
        private static let inverting = CIContext()
        /// The entry's pieces drawn one under the other on white, at `scale` pixels a page point; turned dark with the
        /// page when it is (Reader.toggleInvert's filters, the popup lying outside the page's view).
        static func draw(_ e: CiteFinder.Entry, scale s: CGFloat, white: CGFloat, inverted: Bool) -> NSImage? {
            let w = (e.pieces.map(\.rect.width).max() ?? 0), h = e.pieces.reduce(2 * white) { $0 + $1.rect.height }
            guard w > 0, let ctx = CGContext(data: nil, width: Int((w * s).rounded(.up)), height: Int((h * s).rounded(.up)), bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.setFillColor(.white); ctx.fill(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
            ctx.scaleBy(x: s, y: s)
            var top = h - white
            for p in e.pieces {
                ctx.saveGState()
                ctx.translateBy(x: 0, y: top - p.rect.height)
                ctx.clip(to: CGRect(x: 0, y: 0, width: p.rect.width, height: p.rect.height))
                ctx.translateBy(x: -p.rect.minX, y: -p.rect.minY)
                p.page.draw(with: .mediaBox, to: ctx)
                // the window's target, dotted as the prototype's (a link to no kind of thing: where it lands)
                if let m = e.mark, p.page === e.pieces.first?.page, p.rect.contains(m) {
                    ctx.setFillColor(CGColor(red: 0.96, green: 0.48, blue: 0.48, alpha: 0.9))
                    ctx.fillEllipse(in: CGRect(x: m.x - 3, y: m.y - 3, width: 6, height: 6))
                }
                ctx.restoreGState()
                top -= p.rect.height
            }
            guard var cg = ctx.makeImage() else { return nil }
            if inverted, let inv = CIFilter(name: "CIColorInvert"), let hue = CIFilter(name: "CIHueAdjust") {
                inv.setValue(CIImage(cgImage: cg), forKey: kCIInputImageKey)
                hue.setValue(inv.outputImage, forKey: kCIInputImageKey); hue.setValue(Double.pi, forKey: kCIInputAngleKey)
                if let out = hue.outputImage, let made = Self.inverting.createCGImage(out, from: out.extent) { cg = made }
            }
            return NSImage(cgImage: cg, size: NSSize(width: w * s, height: h * s))
        }
    }
}
