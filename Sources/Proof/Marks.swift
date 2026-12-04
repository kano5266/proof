// Marks: highlights, underlines and notes on a PDF, saved into it as standard annotations, which Preview, Zotero and
// Capsule Note read. Proof's Reader has them, and so Papers' reader tab will. Decided on
// prototype/proof-annotate-compare.html: B, a bar over the selection (the five colours, Underline, Note); a noted
// mark's glass bubble on hover; the sidebar's third view, Highlights and Notes (⌥⌘4). Preview's keys, in Tools ›
// Annotate: ⌃⌘H, ⌃⌘U, ⌃⌘N, the colour used last used again. A build's PDF (one with SyncTeX data beside it) takes no
// marks: the next build writes it again.
import AppKit
import PDFKit
import SwiftUI

// ---------- the colours ----------

/// A mark's colour: Preview's five. Its yellow is read from a PDF Preview marked (0.980 0.804 0.353), the others drawn
/// to sit with it. Opaque, as Preview writes them: PDFKit, Preview and Zotero multiply a highlight onto the page. An
/// underline takes the colour's pen, the hue deep enough for a line to read on white. Black is the pen's alone: never a
/// mark's, so `allCases` is the five and `pens` the six.
enum Tone: String, CaseIterable {
    case yellow, green, blue, pink, purple, black
    static var allCases: [Tone] { [.yellow, .green, .blue, .pink, .purple] }
    static var pens: [Tone] { allCases + [.black] }
    var color: NSColor {
        switch self {
        case .yellow: return NSColor(srgbRed: 0.980, green: 0.804, blue: 0.353, alpha: 1)
        case .green: return NSColor(srgbRed: 0.553, green: 0.851, blue: 0.443, alpha: 1)
        case .blue: return NSColor(srgbRed: 0.475, green: 0.718, blue: 0.980, alpha: 1)
        case .pink: return NSColor(srgbRed: 0.980, green: 0.537, blue: 0.659, alpha: 1)
        case .purple: return NSColor(srgbRed: 0.761, green: 0.608, blue: 0.937, alpha: 1)
        case .black: return NSColor(srgbRed: 0.62, green: 0.62, blue: 0.64, alpha: 1)
        }
    }
    var pen: NSColor {
        switch self {
        case .yellow: return NSColor(srgbRed: 0.85, green: 0.62, blue: 0.0, alpha: 1)
        case .green: return NSColor(srgbRed: 0.16, green: 0.62, blue: 0.27, alpha: 1)
        case .blue: return NSColor(srgbRed: 0.04, green: 0.44, blue: 0.92, alpha: 1)
        case .pink: return NSColor(srgbRed: 0.88, green: 0.16, blue: 0.38, alpha: 1)
        case .purple: return NSColor(srgbRed: 0.58, green: 0.27, blue: 0.82, alpha: 1)
        case .black: return NSColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1)
        }
    }
    var title: LocalizedStringResource {
        switch self {
        case .yellow: return LocalizedStringResource("Yellow", comment: "Mark colour")
        case .green: return LocalizedStringResource("Green", comment: "Mark colour")
        case .blue: return LocalizedStringResource("Blue", comment: "Mark colour")
        case .pink: return LocalizedStringResource("Pink", comment: "Mark colour")
        case .purple: return LocalizedStringResource("Purple", comment: "Mark colour")
        case .black: return LocalizedStringResource("Black", comment: "Pen colour")
        }
    }
    /// The colour used last, used again by the keys.
    static var last: Tone {
        get { UserDefaults.standard.string(forKey: "markTone").flatMap(Tone.init) ?? .yellow }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "markTone") }
    }
    /// The tone nearest a colour: a mark Preview or Zotero made has a colour of its own.
    static func nearest(_ c: NSColor) -> Tone {
        guard let s = c.usingColorSpace(.sRGB) else { return .yellow }
        func d(_ x: NSColor) -> CGFloat { pow(x.redComponent - s.redComponent, 2) + pow(x.greenComponent - s.greenComponent, 2) + pow(x.blueComponent - s.blueComponent, 2) }
        return pens.min { min(d($0.color), d($0.pen)) < min(d($1.color), d($1.pen)) } ?? .yellow
    }
    /// A dot of the colour for an AppKit button (the note editor's), drawn as ToneDot is; the same size chosen or not.
    func dot(_ size: CGFloat, chosen: Bool = false) -> NSImage {
        let pad: CGFloat = 4, whole = size + pad * 2
        return NSImage(size: NSSize(width: whole, height: whole), flipped: false) { _ in
            let r = NSRect(x: pad, y: pad, width: size, height: size)
            self.color.setFill(); NSBezierPath(ovalIn: r).fill()
            NSColor.black.withAlphaComponent(0.18).setStroke(); let edge = NSBezierPath(ovalIn: r.insetBy(dx: 0.25, dy: 0.25)); edge.lineWidth = 0.5; edge.stroke()
            if chosen { self.pen.setStroke(); let o = NSBezierPath(ovalIn: NSRect(x: 1, y: 1, width: whole - 2, height: whole - 2)); o.lineWidth = 2; o.stroke() }
            return true
        }
    }
}

/// What a colour on the bar makes: a highlight or an underline, the one used last kept.
enum MarkKind: String {
    case highlight, underline
    var subtype: PDFAnnotationSubtype { self == .underline ? .underline : .highlight }
    static var last: MarkKind {
        get { UserDefaults.standard.string(forKey: "markKind").flatMap(MarkKind.init) ?? .highlight }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "markKind") }
    }
}

// ---------- a mark ----------

enum Marks {
    static let kinds: Set<String> = ["Highlight", "Underline", "StrikeOut"]
    static func isMark(_ a: PDFAnnotation) -> Bool { kinds.contains(a.type ?? "") && a.userName != flash }
    /// The signature of the line \lv shows for a moment (Reader.show): a highlight of Proof's own, never a mark.
    static let flash = "Proof: the line shown"
    /// Proof signs its marks as Preview does, with the Mac's user name; never "Capsule", which Capsule Note takes for
    /// its own and removes when it saves.
    static var author: String { let n = NSFullUserName(); return n.isEmpty || n == "Capsule" ? NSUserName() : n }

    /// A selection's marks, one a page, each line of it one of the mark's quadrilaterals: relative to the mark's
    /// bounds, each line's top left, top right, bottom left and bottom right, as Preview writes them.
    static func make(_ sel: PDFSelection, _ type: PDFAnnotationSubtype, _ tone: Tone) -> [(PDFAnnotation, PDFPage)] {
        var out: [(PDFAnnotation, PDFPage)] = []
        let byLine = sel.selectionsByLine()
        for page in sel.pages {
            let lines = byLine.filter { $0.pages.first === page }.map { $0.bounds(for: page) }.filter { $0.width > 0.5 && $0.height > 0.5 }
            guard !lines.isEmpty else { continue }
            let box = lines.reduce(CGRect.null) { $0.union($1) }
            let a = PDFAnnotation(bounds: box, forType: type, withProperties: nil)
            a.quadrilateralPoints = lines.flatMap { r in
                [CGPoint(x: r.minX - box.minX, y: r.maxY - box.minY), CGPoint(x: r.maxX - box.minX, y: r.maxY - box.minY),
                 CGPoint(x: r.minX - box.minX, y: r.minY - box.minY), CGPoint(x: r.maxX - box.minX, y: r.minY - box.minY)]
            }.map { NSValue(point: $0) }
            a.color = type == .highlight ? tone.color : tone.pen
            a.userName = author
            a.modificationDate = Date()
            out.append((a, page))
        }
        return out
    }
    /// A mark's lines in the page's space, from its quadrilaterals; a mark with none, its bounds.
    static func lines(_ a: PDFAnnotation) -> [CGRect] {
        guard let q = a.quadrilateralPoints?.map({ $0.pointValue }), q.count >= 4 else { return [Drawn.shown(a)] }
        return stride(from: 0, through: q.count - 4, by: 4).map { i in
            let xs = q[i..<i + 4].map(\.x), ys = q[i..<i + 4].map(\.y)
            return CGRect(x: a.bounds.minX + xs.min()!, y: a.bounds.minY + ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
        }
    }
    /// The words a mark covers, each line read under it; a word broken at a line's end joined again.
    static func text(_ a: PDFAnnotation, on page: PDFPage) -> String {
        var out = ""
        for r in lines(a) {
            guard let s = page.selection(for: r.insetBy(dx: 0, dy: r.height * 0.3))?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { continue }
            if out.hasSuffix("-") { out.removeLast(); out += s } else { out += (out.isEmpty ? "" : " ") + s }
        }
        return out
    }
    /// A page's marks in reading order: the left column before the right, then down.
    static func onPage(_ page: PDFPage) -> [PDFAnnotation] {
        let half = page.bounds(for: .mediaBox).midX
        return page.annotations.filter { isMark($0) || Drawn.isDrawn($0) }.sorted { a, b in
            let ca = a.bounds.minX >= half ? 1 : 0, cb = b.bounds.minX >= half ? 1 : 0
            return ca != cb ? ca < cb : a.bounds.maxY > b.bounds.maxY
        }
    }
    /// The highlight or underline under a point of a page, the one put on last first (what the tools drew is taken by
    /// the press itself: Selected.swift, target).
    static func at(_ p: CGPoint, on page: PDFPage) -> PDFAnnotation? {
        page.annotations.reversed().first { isMark($0) && lines($0).contains { $0.insetBy(dx: -1, dy: -1).contains(p) } }
    }
    /// A mark's colour as one of the five: a text's is its words' (its own colour is its box's ground, clear).
    static func tone(_ a: PDFAnnotation) -> Tone { Tone.nearest(a.type == "FreeText" ? a.fontColor ?? .black : a.color) }
    /// Laid in the colour's fill (a highlight, a sticky note's sign), or drawn in its pen (the rest).
    static func filled(_ a: PDFAnnotation) -> Bool { a.type == "Highlight" || a.type == "Text" }
    static func hasNote(_ a: PDFAnnotation) -> Bool { !(a.contents ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

// ---------- B: the bar over a selection ----------

/// The bar a selection brings: the five colours, then the kind they make, Highlight or Underline (one chosen, kept), on
/// the system's glass. A colour marks the selection as the kind chosen; the bar goes when the selection does. Until
/// 2026-11-22 it was the colours, Underline and Note: any mark holds a note (a click on it opens it), and an underline
/// took the colour used last, with no way to give it one (section 13 of the page: "color first, highlighter|underline
/// follows", the dots kept as they are). Decided on prototype/proof-annotate-compare.html: one bar, as Capsule Slides'
/// diff bar's parts are made: 30 points tall, the dots 16, the symbols 13 semibold; B (26 tall) was hard to read, and
/// the parts each on a glass of their own were not wanted. Each button shows the pointer and a press itself
/// (BarButton), as that bar's parts do, and the glass answers a click with its bounce. It comes and goes as Capsule's
/// glass does, formed and taken away by SwiftUI's.materialize, the way mac/Editor/Footer.swift brings vim's footer
/// (AppKit's glass has no transition of its own): its AppKit row held in SwiftUI's glass (BarGlassView), shown by
/// show(_:).
final class MarkBar: NSView {
    /// Its measures, in points: its height, a colour's dot and the room it has, a symbol's size and room, the room at its ends.
    struct Metrics { var height: CGFloat, dot: CGFloat, dotRoom: CGFloat, symbol: CGFloat, symbolRoom: CGFloat, ends: CGFloat, line: CGFloat, weight: Font.Weight }
    static let metrics = Metrics(height: 30, dot: 16, dotRoom: 26, symbol: 13, symbolRoom: 28, ends: 7, line: 16, weight: .semibold)
    /// Its width: the ends, the five dots, the separator with its gaps (6 before, 4 after), the two kinds.
    static var width: CGFloat { let m = metrics; return m.ends * 2 + m.dotRoom * CGFloat(Tone.allCases.count) + 6 + 1 + 4 + m.symbolRoom * 2 }
    var onTone: ((Tone) -> Void)? { get { model.onTone } set { model.onTone = newValue } }
    /// The kind the colours make, chosen after them.
    var kind: MarkKind { get { model.kind } set { model.kind = newValue } }
    /// Its row in SwiftUI inside SwiftUI's glass, as Capsule Slides' diff bar is: an AppKit row held in the glass had
    /// its symbols drawn small until the glass had formed, since SwiftUI forms its own views with the glass but not an
    /// AppKit view inside it.
    let model = BarModel()
    private lazy var host: NSHostingView<ModifiedContent<BarGlassView, ProofGlassRoot>> = {
        let h = NSHostingView(rootView: BarGlassView(model: model).modifier(ProofGlassRoot()))   // the reader's, outside the frame: Proof's glass set here too
        h.sizingOptions = []   // no constraints of its own: the bar's size is its measures'
        h.safeAreaRegions = []
        return h
    }()
    /// Shown, or coming: what a click on the bar's place reaches.
    var isShown: Bool { model.on }

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: MarkBar.width, height: MarkBar.metrics.height))
        host.frame = bounds; host.autoresizingMask = [.width, .height]
        addSubview(host)
    }
    /// The bar brought or put away: its glass formed or taken away, the row with it, on the footer's curves (appearing
    /// fast then settling, 0.3 s; going, eased out, 0.2 s). How glass of Proof's own comes and goes, the bar's and the
    /// tools' rail's: formed fast then settling, 0.3 s; taken away eased out, 0.2 s.
    static let slow = 1.0
    static func motion(_ on: Bool) -> Animation {
        return on ? .timingCurve(0.2, 0.9, 0.25, 1, duration: 0.3 * slow) : .easeOut(duration: 0.2 * slow)
    }
    func show(_ on: Bool, animated: Bool = true) {
        guard on != model.on else { return }
        let motion: Animation? = !animated || window == nil ? nil : MarkBar.motion(on)
        var t = Transaction(animation: motion)
        t.disablesAnimations = motion == nil
        withTransaction(t) { model.on = on; if !on { model.over = nil } }
    }
    /// Away, the bar's place takes no click: the page under it has it.
    override func hitTest(_ p: NSPoint) -> NSView? { model.on ? super.hitTest(p) : nil }
    required init?(coder: NSCoder) { fatalError("the bar is made in code") }
}

/// What the bar shows: whether it is there, the kind chosen (kept), the button under the pointer (the five colours 0 to
/// 4, the kinds 5 and 6; set by the check hook too, as a capture cannot move the pointer).
@MainActor final class BarModel: ObservableObject {
    @Published var on = false
    @Published var kind = MarkKind.last { didSet { MarkKind.last = kind } }
    @Published var over: Int?
    var onTone: ((Tone) -> Void)?
}

/// The bar's glass and its row: a capsule of the system's glass, answering a click with its bounce, formed and taken
/// away by.materialize with what it holds.
struct BarGlassView: View {
    @ObservedObject var model: BarModel
    @Environment(\.cardGlass) private var glass   // Proof's floating glass, set on the bar's host (MarkBar)
    var body: some View {
        GlassEffectContainer(spacing: 0) {
            ZStack {
                Color.clear
                if model.on {
                    BarRow(model: model)
                        .frame(width: MarkBar.width, height: MarkBar.metrics.height)
                        .glassEffect((glass ?? .regular).interactive(), in: Capsule())
                        .glassEffectTransition(.materialize)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea()
    }
}

/// The five colours, a separator, the two kinds: each a plain button drawing its own state, as Slides' diff bar's parts
/// do (PageDiff.Part): under the pointer a circle of the text's colour at 9%, pressed 16%, 2 points inside its room;
/// the kind chosen on the app colour's tint, as the tools' rail shows its tool.
struct BarRow: View {
    @ObservedObject var model: BarModel
    var body: some View {
        let m = MarkBar.metrics
        HStack(spacing: 0) {
            ForEach(Array(Tone.allCases.enumerated()), id: \.offset) { i, t in
                part(i, help: t.title, width: m.dotRoom) { model.onTone?(t) } label: { ToneDot(tone: t) }
            }
            Divider().frame(height: m.line).padding(.leading, 6).padding(.trailing, 4)
            /* the kinds, their chosen tint one shape moving between them as the sidebar's switch moves its own */
            HStack(spacing: 0) {
                ForEach(Array(([(MarkKind.highlight, "highlighter", "Highlight"), (.underline, "underline", "Underline")] as [(MarkKind, String, LocalizedStringResource)]).enumerated()), id: \.offset) { i, k in
                    part(5 + i, help: k.2, width: m.symbolRoom) { model.kind = k.0 } label: {
                        Image(systemName: k.1).font(.system(size: m.symbol, weight: m.weight)).foregroundStyle(.primary)
                    }
                    .accessibilityAddTraits(model.kind == k.0 ? .isSelected : [])
                }
            }
            .background(alignment: .leading) {
                KindTint().offset(x: model.kind == .underline ? m.symbolRoom : 0)
                    .animation(.spring(duration: 0.3 * MarkBar.slow, bounce: 0.2), value: model.kind)
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, m.ends)
    }
    private func part<L: View>(_ n: Int, help: LocalizedStringResource, width: CGFloat, chosen: Bool = false, _ action: @escaping () -> Void, @ViewBuilder label: () -> L) -> some View {
        Button(action: action) { label().frame(width: width, height: MarkBar.metrics.height).contentShape(Rectangle()) }
            .buttonStyle(BarFill(over: model.over == n, chosen: chosen))
            .onHover { model.over = $0 ? n : (model.over == n ? nil : model.over) }
            .help(Text(help))
            .accessibilityLabel(Text(help))
    }
}

/// The chosen kind's tint: glass tinted with the app colour, as the sidebar switch's chosen item, a circle 2 points
/// inside a kind's room.
struct KindTint: View {
    var body: some View {
        let m = MarkBar.metrics, d = min(m.symbolRoom, m.height) - 4
        ChosenGlass().frame(width: d, height: d).frame(width: m.symbolRoom, height: m.height)
    }
}

/// A chosen part's ground everywhere in Proof's bars (the selection bar's kind, the tools rail's tool): the sidebar
/// switch's tinted glass, the app colour at 40%. Judged in the window in front: in one not in use macOS draws the tint
/// neutral, as every glass tint.
struct ChosenGlass: View {
    @Environment(\.appColour) private var colour   // set at Proof's roots (Sidebar.swift, ProofGlassRoot)
    var body: some View { Circle().fill(.clear).glassEffect(ProofGlass.chosenGlass(colour), in: Circle()) }
}

/// A colour's dot, everywhere in Proof (the selection bar, the tools rail, the note editor through Tone.dot): drawn as
/// the apps' Settings › Colour row draws its circles: its fill with a faint edge, and when chosen a ring in the
/// colour's pen, 2 thick, 4 out.
struct ToneDot: View {
    let tone: Tone
    var chosen = false
    var pen = false   // the colour's pen, for a tool that draws in it (the rail's pen, area and text): what is drawn is what is shown
    var body: some View {
        Circle().fill(Color(nsColor: pen ? tone.pen : tone.color)).overlay(Circle().strokeBorder(.black.opacity(0.18), lineWidth: 0.5))
            .frame(width: MarkBar.metrics.dot, height: MarkBar.metrics.dot).padding(4)
            .overlay { if chosen { Circle().strokeBorder(Color(nsColor: tone.pen), lineWidth: 2) } }
    }
}

struct BarFill: ButtonStyle {
    let over: Bool, chosen: Bool
    func makeBody(configuration c: Configuration) -> some View {
        c.label.background {
            GeometryReader { g in
                let d = min(g.size.width, g.size.height) - 4
                ZStack {
                    if chosen { ChosenGlass().frame(width: d, height: d) }
                    Circle().fill(Color.primary.opacity(c.isPressed ? 0.16 : over ? 0.09 : 0)).frame(width: d, height: d)
                }
                .frame(width: g.size.width, height: g.size.height)
            }
        }
    }
}

// ---------- over the page: the links' tint and the picked one's handles ----------

/// Drawn over each page by PDFKit's page overlays, so it scrolls and zooms with the page; asked for by PDFKit before
/// the document is set. A noted mark's corner was drawn here until the bubble on hover took its place.
final class Signs: NSObject, PDFPageOverlayViewProvider {
    weak var reader: Reader?
    private var shown: [ObjectIdentifier: SignsView] = [:]
    func pdfView(_ view: PDFView, overlayViewFor page: PDFPage) -> NSView? {
        let i = page.document.map { $0.index(for: page) } ?? -1
        let v = SignsView(page: page, reader: reader, seed: Signs.carryTints ? kept[i] : nil); shown[ObjectIdentifier(page)] = v; return v
    }
    /// Each page's links and mentions as last found, by page index: a reload's new page drawn with them at once, until
    /// its own are found a moment later. On only in the reload trial's variants for now (ReloadTrial.swift).
    static var carryTints = false
    private var kept: [Int: (mentions: [LinkFinder.Mention], links: [[CGRect]])] = [:]
    func keep(_ i: Int, _ mentions: [LinkFinder.Mention], _ links: [[CGRect]]) { kept[i] = (mentions, links) }
    /// What a build changed, flashed on the pages in the diff's green and faded (the reload trial's C and E): the rects
    /// by page index, in the page's points, and when the flash began.
    private(set) var flash: (rects: [Int: [CGRect]], start: Date)?
    private var flashTimer: Timer?
    static let flashHold: TimeInterval = 0.5, flashFade: TimeInterval = 1.0
    func flash(_ rects: [Int: [CGRect]]) {
        flash = (rects, Date()); flashTimer?.invalidate()
        flashTimer = Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self, let f = self.flash else { t.invalidate(); return }
                if Date().timeIntervalSince(f.start) > Signs.flashHold + Signs.flashFade { self.flash = nil; t.invalidate() }
                self.redraw()
            }
        }
    }
    /// The flash's strength now: whole while held, then eased out.
    var flashAlpha: CGFloat {
        guard let f = flash else { return 0 }
        let t = Date().timeIntervalSince(f.start) - Signs.flashHold
        if t <= 0 { return 1 }
        let k = min(1, t / Signs.flashFade); return CGFloat(1 - k * k * (3 - 2 * k))
    }
    func pdfView(_ view: PDFView, willEndDisplayingOverlayView overlayView: NSView, for page: PDFPage) { shown[ObjectIdentifier(page)] = nil }
    func refresh() { shown.values.forEach { $0.refresh() } }
    /// Drawn again with nothing read again: the picked one's selection moved or changed (Selected.swift).
    func redraw() { shown.values.forEach { $0.needsDisplay = true } }
    /// Settings changed (the mentions' marks on or off): drawn again.
    private var settings: NSObjectProtocol?
    override init() {
        super.init()
        settings = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self, Signs.marking != self.wasMarking else { return }
            self.wasMarking = Signs.marking; self.redraw()
        }
    }
    deinit { if let s = settings { NotificationCenter.default.removeObserver(s) } }
    private var wasMarking = Signs.marking
    /// Whether the links and the mentions without links are marked (Settings, Pages; on unless turned off).
    static var marking: Bool { UserDefaults.standard.object(forKey: "markMentions") as? Bool ?? true }
    /// The mentions found on a page shown, for Click with keyboard's labels (none yet while the page is still read).
    func mentions(on page: PDFPage) -> [LinkFinder.Mention] { shown[ObjectIdentifier(page)]?.mentions ?? [] }
}

final class SignsView: NSView {
    let page: PDFPage
    weak var reader: Reader?
    /// The page's marks that hold a note.
    private(set) var noted: [PDFAnnotation] = []
    /// The page's mentions with no link that find what they name (Cite.swift's CiteWork.marks), found whether marked or
    /// not, for Click with keyboard's labels too; while marked, each line laid on the app colour's faint tint, so that
    /// what opens a card shows at rest.
    private(set) var mentions: [LinkFinder.Mention] = []
    /// The page's links inside the PDF, a box a line each (a link standing in a mention its whole span), marked as the
    /// mentions are.
    private(set) var links: [[CGRect]] = []
    /// PDFKit draws a page's overlay in the page's own points and scales it: a size given on the screen is divided by this.
    private var scale: CGFloat { max(reader?.pdf.scaleFactor ?? 1, 0.01) }
    private var zooming: NSObjectProtocol?
    init(page: PDFPage, reader: Reader?, seed: (mentions: [LinkFinder.Mention], links: [[CGRect]])? = nil) {
        self.page = page; self.reader = reader
        if let seed { mentions = seed.mentions; links = seed.links }
        super.init(frame: .zero)
        zooming = NotificationCenter.default.addObserver(forName: .PDFViewScaleChanged, object: reader?.pdf, queue: .main) { [weak self] _ in
            self?.needsDisplay = true
        }
        refresh()
    }
    deinit { if let z = zooming { NotificationCenter.default.removeObserver(z) } }
    required init?(coder: NSCoder) { fatalError("made in code") }
    /// The overlay takes no click: the page under it keeps its own (a click on a mark opens its note, Reader.clicked).
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    func refresh() {
        noted = page.annotations.filter { Marks.isMark($0) && Marks.hasNote($0) }
        needsLayout = true; needsDisplay = true
        guard let reader, let doc = reader.pdf.document, page.document === doc else { mentions = []; links = []; return }
        let i = doc.index(for: page)
        reader.cite.work.marks(onPage: i, in: doc) { [weak self] found, links in
            guard let self, self.page.document === self.reader?.pdf.document else { return }
            self.mentions = found; self.links = links; self.needsDisplay = true
            self.reader?.signs.keep(i, found, links)
        }
    }
    /// The links' and the mentions' faint tint (10 %, half the hover's; drawn as by day at night too, a deeper one,
    /// since the page's filter turns it with the page).
    override func draw(_ dirty: NSRect) {
        let px = 1 / scale   // a point on the screen, in the overlay's points
        if Signs.marking, !mentions.isEmpty || !links.isEmpty {
            let box = page.bounds(for: .cropBox), k = bounds.width / max(box.width, 1)
            AppColour.chosen().toneNS.withAlphaComponent(reader?.inverted == true ? 0.22 : 0.10).setFill()
            for r in mentions.flatMap({ $0.lines.isEmpty ? [$0.rect] : $0.lines }) + links.flatMap({ $0 }) {
                let b = CGRect(x: (r.minX - box.minX) * k, y: (r.minY - box.minY) * k, width: r.width * k, height: r.height * k).insetBy(dx: -2 * px, dy: -1 * px)
                NSBezierPath(roundedRect: b, xRadius: 3 * px, yRadius: 3 * px).fill()
            }
        }
        drawFlash()
        drawPick()   // what the tools drew, picked: its selection and handles (Selected.swift)
    }
    /// What the build changed on this page, in the diff's green, multiplied into the page so the text stays black.
    private func drawFlash() {
        guard let signs = reader?.signs, let doc = page.document, let rects = signs.flash?.rects[doc.index(for: page)], !rects.isEmpty,
              let ctx = NSGraphicsContext.current else { return }
        let px = 1 / scale, box = page.bounds(for: .cropBox), k = bounds.width / max(box.width, 1)
        ctx.saveGraphicsState(); ctx.compositingOperation = .multiply
        DiffView.written.withAlphaComponent(signs.flashAlpha).setFill()
        for r in rects {
            let b = CGRect(x: (r.minX - box.minX) * k, y: (r.minY - box.minY) * k, width: max(r.width, 2) * k, height: r.height * k).insetBy(dx: -2 * px, dy: -1 * px)
            NSBezierPath(roundedRect: b, xRadius: 3 * px, yRadius: 3 * px).fill()
        }
        ctx.restoreGraphicsState()
    }
}

// ---------- a mark's note on the page: a glass bubble on hover ----------

/// Decided on prototype/proof-note-dot-compare.html, after the corner (a small triangle in the mark's pen,
/// proof-note-mark-compare.html) and a dot or a symbol on the mark (D1 to D5), every one of them covering something or
/// reading as part of the page: the page shows nothing, the sidebar's Highlights and Notes keeping the overview. The
/// pointer resting on a noted mark where a click would open its note brings a small glass bubble at the mark's top
/// right, the bar's Note symbol on the bar's glass, so the hover shows what a click brings; a click on it opens the
/// note. 24 points on the screen (the bar is 30), formed and taken away as the bar is.
final class NoteHover: NSView {
    let model = NoteHoverModel()
    static let side: CGFloat = 24
    static let rest: TimeInterval = 0.09   // the pointer's rest on a mark before it comes: a pointer passing lights nothing
    static let grace: TimeInterval = 0.22   // its stay once the pointer is off the mark, so the pointer can reach it
    /// The mark it stands for, and its page; nil while away.
    private(set) var mark: (PDFAnnotation, PDFPage)?
    /// Whether the pointer is on it, and told when that changes.
    private(set) var inside = false
    var onInside: () -> Void = {}
    private lazy var host: NSHostingView<ModifiedContent<NoteHoverGlass, ProofGlassRoot>> = {
        let h = NSHostingView(rootView: NoteHoverGlass(model: model).modifier(ProofGlassRoot()))
        h.sizingOptions = []; h.safeAreaRegions = []
        return h
    }()
    var isShown: Bool { model.on }
    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: NoteHover.side, height: NoteHover.side))
        host.frame = bounds; host.autoresizingMask = [.width, .height]
        addSubview(host)
    }
    required init?(coder: NSCoder) { fatalError("made in code") }
    /// Brought for a mark (moved to another at once, while shown), or taken away (nil).
    func show(_ m: (PDFAnnotation, PDFPage)?) {
        mark = m
        if m == nil { inside = false }
        guard (m != nil) != model.on else { return }
        withTransaction(Transaction(animation: window == nil ? nil : MarkBar.motion(m != nil))) { model.on = m != nil }
    }
    /// The mark's top right, in its page's points: a highlight's or an underline's first line's; an oval's curve at 45
    /// degrees; a line's or an arrow's higher end; a box's or a drawing's corner.
    static func corner(_ a: PDFAnnotation) -> CGPoint {
        if Marks.isMark(a), let l = Marks.lines(a).first { return CGPoint(x: l.maxX, y: l.maxY) }
        let r = Drawn.shown(a)
        switch a.type {
        case "Circle": return CGPoint(x: a.bounds.midX + a.bounds.width / 2 * 0.7071, y: a.bounds.midY + a.bounds.height / 2 * 0.7071)
        case "Line":
            let s = CGPoint(x: a.bounds.minX + a.startPoint.x, y: a.bounds.minY + a.startPoint.y), e = CGPoint(x: a.bounds.minX + a.endPoint.x, y: a.bounds.minY + a.endPoint.y)
            return s.y > e.y || (s.y == e.y && s.x > e.x) ? s : e
        default: return CGPoint(x: r.maxX, y: r.maxY)
        }
    }
    private var area: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = area { removeTrackingArea(a) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(a); area = a
    }
    override func mouseEntered(with e: NSEvent) { guard model.on else { return }; inside = true; onInside() }
    override func mouseExited(with e: NSEvent) { guard inside else { return }; inside = false; onInside() }
    override func hitTest(_ p: NSPoint) -> NSView? { model.on ? super.hitTest(p) : nil }
}

@MainActor final class NoteHoverModel: ObservableObject {
    @Published var on = false
    var onOpen: () -> Void = {}
}

struct NoteHoverGlass: View {
    @ObservedObject var model: NoteHoverModel
    @Environment(\.cardGlass) private var glass
    var body: some View {
        GlassEffectContainer(spacing: 0) {
            ZStack {
                Color.clear
                if model.on {
                    Button { model.onOpen() } label: {
                        Image(systemName: "text.bubble").font(.system(size: 12, weight: MarkBar.metrics.weight)).foregroundStyle(.primary)
                            .frame(width: NoteHover.side, height: NoteHover.side).contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(LocalizedStringResource("Note", comment: "A mark's note")))
                    .glassEffect((glass ?? .regular).interactive(), in: Circle())
                    .glassEffectTransition(.materialize)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea()
    }
}

extension Reader {
    /// The noted mark a click at a point of the view would open, and its page: a shape or a drawing where a press takes
    /// it (target); on the page, a highlight's or an underline's lines with no tool (a link under them is the link's,
    /// as a click is). Not a sticky note (all note) nor a text (its words are its contents); not the one picked or open
    /// (its bar or its popover is out).
    func notedMark(at p: NSPoint) -> (PDFAnnotation, PDFPage)? {
        guard let page = pdf.page(for: p, nearest: false) else { return nil }
        let at = pdf.convert(p, to: page)
        var found: PDFAnnotation?
        switch target(at: p) {
        case .mark(let a, _) where a.type != "Text" && a.type != "FreeText": found = a
        case .page where pdf.tool == nil && page.annotation(at: at)?.type != "Link": found = Marks.at(at, on: page)
        default: break
        }
        guard let a = found, Marks.hasNote(a), a !== pickedMark?.0, a !== noteMark?.0 else { return nil }
        return (a, page)
    }
    /// The pointer at a point of the window (kept, so that a scroll asks again what is under it), or gone (nil: a
    /// press, out of the view): the bubble brought for the noted mark under it after a short rest, moved with it as the
    /// page scrolls, and taken away a moment after the pointer is off the mark and off the bubble; at once on a press.
    func hoverNote(window q: NSPoint?) {
        hoverAt = q
        hoverLater?.cancel(); hoverLater = nil
        guard let q, pdf.document != nil else { noteHover.show(nil); return }
        let p = pdf.convert(q, from: nil)
        let under = NSEvent.pressedMouseButtons == 0 && pdf.bounds.contains(p) ? notedMark(at: p) : nil
        if let u = under, u.0 === noteHover.mark?.0 { placeNoteHover(); return }
        if under == nil, noteHover.inside { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, under != nil || !self.noteHover.inside else { return }
            self.noteHover.show(under); self.placeNoteHover()
        }
        hoverLater = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (under == nil ? NoteHover.grace : NoteHover.rest), execute: work)
    }
    /// The bubble's bottom left a little over the mark's top right, as a badge sits on an icon's corner; kept in the
    /// view, under the header's buttons.
    func placeNoteHover() {
        guard let (a, page) = noteHover.mark else { return }
        let q = view.convert(pdf.convert(NoteHover.corner(a), from: page), from: pdf), s = NoteHover.side
        let x = min(max(4, q.x + 0.2 * s - s / 2), view.bounds.width - s - 4), y = min(max(4, q.y + 0.2 * s - s / 2), view.bounds.height - barInset - s - 4)
        noteHover.setFrameOrigin(NSPoint(x: x, y: y))
    }
    /// The bubble's click: its mark's note opened, as a click on the mark opens it.
    func openHoveredNote() {
        guard let (a, page) = noteHover.mark else { return }
        hoverLater?.cancel(); hoverLater = nil
        noteHover.show(nil)
        present(a, on: page)
    }
}

// ---------- the note: a mark's popover ----------

/// A mark's popover: its note, written as typed; the colours, to change it; who made it and when; Delete. A note's
/// popover's ground: a click on it takes the keys (from the words), and Delete or ⌦ there deletes the mark.
final class NoteGround: NSView {
    var onDelete: (() -> Void)?
    override var acceptsFirstResponder: Bool { true }
    override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(self) }
    override func keyDown(with e: NSEvent) {
        let k = e.charactersIgnoringModifiers?.unicodeScalars.first.map { Int($0.value) }
        if e.modifierFlags.intersection([.command, .control, .option]).isEmpty, k == 0x7f || k == NSDeleteFunctionKey { onDelete?(); return }
        super.keyDown(with: e)
    }
}

final class NoteEditor: NSViewController, NSTextViewDelegate {
    let mark: PDFAnnotation, page: PDFPage
    weak var reader: Reader?
    let text = NSTextView()
    private var tones: [NSButton] = []
    private var isNote: Bool { mark.type == "Text" }
    private let placeholder = NSTextField(labelWithString: String(localized: "Note", comment: "Placeholder of a mark's note"))

    init(mark: PDFAnnotation, page: PDFPage, reader: Reader) {
        self.mark = mark; self.page = page; self.reader = reader
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("made in code") }

    override func loadView() {
        // a click on its ground, off the words, takes the keys from them: Delete then takes the mark away, as with its
        // bar
        let v = NoteGround(frame: NSRect(x: 0, y: 0, width: 300, height: 150))
        v.onDelete = { [weak self] in self?.delete() }
        let scroll = NSScrollView(); scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        text.drawsBackground = false; text.font = .systemFont(ofSize: 13); text.isRichText = false; text.allowsUndo = true
        text.textContainerInset = NSSize(width: 0, height: 2); text.textContainer?.lineFragmentPadding = 0
        text.isVerticallyResizable = true; text.autoresizingMask = [.width]; text.textContainer?.widthTracksTextView = true
        text.string = mark.contents ?? ""; text.delegate = self
        if mark.type == "FreeText" { placeholder.stringValue = String(localized: "Text", comment: "Markup tool: text written on the page") }   // the words shown on the page, not a note about them
        scroll.documentView = text
        placeholder.textColor = .placeholderTextColor; placeholder.font = .systemFont(ofSize: 13); placeholder.translatesAutoresizingMaskIntoConstraints = false
        placeholder.isHidden = !text.string.isEmpty

        let foot = NSStackView(); foot.orientation = .horizontal; foot.spacing = 4; foot.translatesAutoresizingMaskIntoConstraints = false
        for (i, t) in Tone.allCases.enumerated() {
            let b = NSButton(image: t.dot(14), target: self, action: #selector(tone(_:))); b.isBordered = false; b.tag = i; b.toolTip = String(localized: t.title)
            tones.append(b); foot.addArrangedSubview(b)
        }
        let who = NSTextField(labelWithString: [mark.userName, mark.modificationDate.map { $0.formatted(date: .abbreviated, time: .omitted) }].compactMap { $0 }.joined(separator: " · "))
        who.textColor = .tertiaryLabelColor; who.font = .systemFont(ofSize: 11); who.lineBreakMode = .byTruncatingTail
        who.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let spring = NSView(); spring.setContentHuggingPriority(.init(1), for: .horizontal)
        let trash = NSButton(image: NSImage(systemSymbolName: "trash", accessibilityDescription: String(localized: "Delete"))!, target: self, action: #selector(delete))
        trash.isBordered = false; trash.contentTintColor = .secondaryLabelColor
        trash.toolTip = isNote || mark.type == "FreeText" ? String(localized: "Delete") : String(localized: "Delete Note", comment: "Tooltip and undo name: a mark's note taken away, the mark kept")
        foot.setCustomSpacing(12, after: tones.last!)
        [who, spring, trash].forEach(foot.addArrangedSubview)
        let line = NSBox(); line.boxType = .separator; line.translatesAutoresizingMaskIntoConstraints = false
        [scroll, placeholder, line, foot].forEach(v.addSubview)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: v.topAnchor, constant: 12), scroll.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 14),
            scroll.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -14), scroll.heightAnchor.constraint(equalToConstant: 84),
            placeholder.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 2), placeholder.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            line.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 8), line.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 14), line.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -14),
            foot.topAnchor.constraint(equalTo: line.bottomAnchor, constant: 8), foot.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 12),
            foot.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -12), foot.bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: -10)
        ])
        view = v
        markTone()
    }
    override func viewDidAppear() { super.viewDidAppear(); view.window?.makeFirstResponder(text) }
    override func viewWillDisappear() {
        super.viewWillDisappear()
        if let e = NSApp.currentEvent, e.type == .leftMouseDown { reader?.noteClosedBy = e.timestamp }   // a click away closing it
    }
    override func viewDidDisappear() { super.viewDidDisappear(); reader?.noteClosed(mark, on: page) }
    private func markTone() {
        let now = Marks.tone(mark)
        for (i, t) in Tone.allCases.enumerated() { tones[i].image = t.dot(14, chosen: t == now) }
    }
    func textDidChange(_ n: Notification) { placeholder.isHidden = !text.string.isEmpty; reader?.setNote(mark, on: page, to: text.string) }
    @objc private func tone(_ b: NSButton) { reader?.setTone(mark, on: page, to: Tone.allCases[b.tag]); markTone() }
    /// Delete, the button or the key: the note first, the popover giving way to the bar, the mark itself then the bar's
    /// to delete; a sticky note, all note, or a text, its words its own, deleted whole.
    @objc fileprivate func delete() {
        guard let reader else { return }
        if isNote || mark.type == "FreeText" { reader.closeNote(); reader.remove([(mark, page)], name: Drawn.deleteName(mark)); return }
        reader.deleteNote(of: mark, on: page)
    }
    /// Esc closes it, as it closed a transient popover (it is closed by Proof now, Selected.swift's watchNote).
    func textView(_ v: NSTextView, doCommandBy s: Selector) -> Bool {
        guard s == #selector(NSResponder.cancelOperation(_:)) else { return false }
        reader?.closeNote(); return true
    }
    override func cancelOperation(_ sender: Any?) { reader?.closeNote() }
}

// ---------- the list: Highlights and Notes, the sidebar's third view ----------

/// A row of the list: a page's heading, or a mark.
enum MarkRow { case page(Int), mark(PDFAnnotation, PDFPage) }

/// Highlights and Notes: each mark with its colour, its words and its note, under its page, in reading order. As the
/// Capsule apps' lists: a row chosen (a click, the arrows, j, k) is the mark chosen, shown on the page with the keys
/// left here; Return or a double-click goes in; Delete takes the mark away; Esc as the other views.
final class MarkList: NSTableView, NSTableViewDataSource, NSTableViewDelegate {
    private(set) var rows: [MarkRow] = []
    var onChoose: ((PDFAnnotation, PDFPage) -> Void)?   // a row chosen
    var onEnter: ((PDFAnnotation, PDFPage) -> Void)?   // Return or a double-click
    var onDelete: (() -> Void)?   // Delete on a chosen row
    var onLeave: (() -> Void)?
    private var quiet = false   // a row chosen by the page (choose), not by the reader: told to no one
    var marks: Int { rows.reduce(0) { if case .mark = $1 { return $0 + 1 }; return $0 } }

    func setUp() {
        let column = NSTableColumn(identifier: .init("mark")); column.resizingMask = .autoresizingMask
        addTableColumn(column)
        headerView = nil
        style = .sourceList
        selectionHighlightStyle = .none   // the mark chosen on the frame's glass (GlassRowView)
        usesAutomaticRowHeights = true
        dataSource = self; delegate = self
        target = self; doubleAction = #selector(entered)
    }
    func reload(_ doc: PDFDocument?) {
        rows = []
        if let doc { for i in 0..<doc.pageCount { if let p = doc.page(at: i) { let ms = Marks.onPage(p); if !ms.isEmpty { rows.append(.page(i + 1)); rows += ms.map { .mark($0, p) } } } } }
        quiet = true; reloadData(); quiet = false
    }
    func tableViewSelectionDidChange(_ n: Notification) {
        guard !quiet, selectedRow >= 0, case .mark(let a, let p) = rows[selectedRow] else { return }
        onChoose?(a, p)
    }
    func numberOfRows(in t: NSTableView) -> Int { rows.count }
    func tableView(_ t: NSTableView, rowViewForRow r: Int) -> NSTableRowView? { GlassRowView() }
    func tableView(_ t: NSTableView, isGroupRow r: Int) -> Bool { if case .page = rows[r] { return true }; return false }
    func tableView(_ t: NSTableView, shouldSelectRow r: Int) -> Bool { !self.tableView(t, isGroupRow: r) }
    func tableView(_ t: NSTableView, viewFor column: NSTableColumn?, row r: Int) -> NSView? {
        switch rows[r] {
        case .page(let n):
            let id = NSUserInterfaceItemIdentifier("pageHead")
            let c = t.makeView(withIdentifier: id, owner: nil) as? NSTableCellView ?? {
                let c = NSTableCellView(); c.identifier = id
                let l = NSTextField(labelWithString: ""); l.translatesAutoresizingMaskIntoConstraints = false; c.addSubview(l); c.textField = l
                NSLayoutConstraint.activate([l.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 2), l.centerYAnchor.constraint(equalTo: c.centerYAnchor)])
                return c
            }()
            c.textField?.stringValue = String(localized: "Page \(n)")
            return c
        case .mark(let a, let p):
            let id = NSUserInterfaceItemIdentifier("mark")
            let c = t.makeView(withIdentifier: id, owner: nil) as? MarkCell ?? { let c = MarkCell(); c.identifier = id; return c }()
            c.show(a, on: p, width: (column?.width ?? t.bounds.width) - 30)
            return c
        }
    }
    @objc func entered() {
        let r = clickedRow >= 0 ? clickedRow : selectedRow
        guard rows.indices.contains(r), case .mark(let a, let p) = rows[r] else { return }
        onEnter?(a, p)
    }
    /// The row a mark is on, chosen as the page picks it, told to no one.
    func choose(_ a: PDFAnnotation) {
        guard let r = rows.firstIndex(where: { if case .mark(let x, _) = $0 { return x === a }; return false }), r != selectedRow else { return }
        quiet = true; selectRowIndexes([r], byExtendingSelection: false); quiet = false
        scrollRowToVisible(r)
    }
    /// After a deletion: the mark now at a row, or the one before it, chosen as the reader chooses (the list goes on,
    /// as the Finder's does).
    func chooseRow(near r: Int) {
        let marks = rows.indices.filter { !tableView(self, isGroupRow: $0) }
        guard let next = marks.first(where: { $0 >= r }) ?? marks.last else { return }
        selectRowIndexes([next], byExtendingSelection: false); scrollRowToVisible(next)
    }
    private func step(_ by: Int) {
        var r = selectedRow
        repeat { r += by } while r >= 0 && r < rows.count && tableView(self, isGroupRow: r)
        guard r >= 0, r < rows.count else { return }
        selectRowIndexes([r], byExtendingSelection: false); scrollRowToVisible(r)
    }
    override func keyDown(with e: NSEvent) {
        let mods = e.modifierFlags.intersection([.command, .control, .option])
        guard mods.isEmpty, let k = e.charactersIgnoringModifiers else { super.keyDown(with: e); return }
        switch k {
        case "j": step(1)
        case "k": step(-1)
        case "\r": entered()
        case "\u{7f}", String(Character(UnicodeScalar(NSDeleteFunctionKey)!)): onDelete?()
        case "\u{1b}": onLeave?()
        default: super.keyDown(with: e)
        }
    }
}

/// A mark's row: its colour as a bar at the left, its words (three lines at most), its note under them, or "Underline".
final class MarkCell: NSTableCellView {
    private let tone = NSView(), quote = NSTextField(wrappingLabelWithString: ""), note = NSTextField(wrappingLabelWithString: "")
    init() {
        super.init(frame: .zero)
        tone.wantsLayer = true; tone.layer?.cornerRadius = 2
        // wrapped, the last line shown cut short: a tail truncation alone draws one line
        for (l, size) in [(quote, 13.0), (note, 12.0)] {
            l.maximumNumberOfLines = 3; l.lineBreakMode = .byWordWrapping; l.cell?.truncatesLastVisibleLine = true; l.font = .systemFont(ofSize: size)
        }
        note.textColor = .secondaryLabelColor
        quote.isSelectable = false; note.isSelectable = false
        let stack = NSStackView(views: [quote, note]); stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 4
        [tone, stack].forEach { $0.translatesAutoresizingMaskIntoConstraints = false; addSubview($0) }
        NSLayoutConstraint.activate([
            tone.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4), tone.widthAnchor.constraint(equalToConstant: 4),
            tone.topAnchor.constraint(equalTo: stack.topAnchor, constant: 1), tone.bottomAnchor.constraint(equalTo: stack.bottomAnchor, constant: -1),
            stack.leadingAnchor.constraint(equalTo: tone.trailingAnchor, constant: 10), stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 7), stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -7)
        ])
    }
    required init?(coder: NSCoder) { fatalError("made in code") }
    func show(_ a: PDFAnnotation, on page: PDFPage, width: CGFloat) {
        let t = Marks.tone(a), drawn = Drawn.isDrawn(a)
        tone.layer?.backgroundColor = (Marks.filled(a) ? t.color : t.pen).cgColor
        quote.stringValue = drawn ? Drawn.quote(a, on: page) : Marks.text(a, on: page)
        quote.isHidden = quote.stringValue.isEmpty
        let n = a.type == "FreeText" ? "" : (a.contents ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        note.stringValue = !n.isEmpty ? n : drawn ? Drawn.title(a) : a.type == "Underline" ? String(localized: "Underline", comment: "Mark kind") : a.type == "StrikeOut" ? String(localized: "Strike Through", comment: "Mark kind") : ""
        note.isHidden = note.stringValue.isEmpty
        quote.preferredMaxLayoutWidth = max(60, width - 20); note.preferredMaxLayoutWidth = max(60, width - 20)
    }
}

// ---------- the reader's marks ----------

extension Reader {
    /// A build's PDF takes no marks: the next build writes it again.
    var canMark: Bool { !hasSyncTeX }

    /// The bar shown over a selection once the mouse is up, and gone with it.
    func updateBar() {
        let words = pdf.currentSelection?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        // not over the match a search went to: that selection is the search's, not the reader's (Find.swift)
        let on = canMark && !words.isEmpty && NSEvent.pressedMouseButtons == 0 && !pdf.selectingMatch
        if on { positionBar(coming: true) }   // in its place before it forms there
        bar.show(on)
    }
    /// At the selection's end nearer the pointer (wordsBar), the end chosen as it comes and kept as the page moves.
    func positionBar(coming: Bool = false) {
        guard coming || bar.isShown, let sel = pdf.currentSelection, let first = sel.pages.first, let last = sel.pages.last else { return }
        let lines = sel.selectionsByLine()
        let top = (lines.first { $0.pages.first === first } ?? sel).bounds(for: first)
        let bottom = (lines.last { $0.pages.first === last } ?? sel).bounds(for: last)
        let a = view.convert(pdf.convert(top, from: first), from: pdf), z = view.convert(pdf.convert(bottom, from: last), from: pdf)
        if coming { selectionBarAtEnd = nearerEnd(first: a, last: z) }
        bar.setFrameOrigin(wordsBar(bar.frame.size, first: a, last: z, atEnd: selectionBarAtEnd))
    }
    /// Whether the pointer, where a drag was let go or a click fell just now, is nearer the words' end than their start
    /// (their first line's left, their last line's right); with none, as after keys extending a selection, the end.
    func nearerEnd(first: NSRect, last: NSRect) -> Bool {
        guard let p = pdf.pointer.map({ view.convert($0, from: pdf) }) else { return true }
        return hypot(p.x - last.maxX, p.y - last.midY) < hypot(p.x - first.minX, p.y - first.midY)
    }
    /// A bar's place by a mark (first and last: its first and last lines, in the view's points; a box's top and bottom
    /// edges): at the end chosen, above the first line or below the last, beside the mark and never over it; the other
    /// side where the window has no room. Across, near the words' start or end, or, for a box, centred on the pointer
    /// (across) within its width.
    func wordsBar(_ s: NSSize, first: NSRect, last: NSRect, atEnd: Bool, across: CGFloat? = nil) -> NSPoint {
        let above = first.maxY + 8, below = last.minY - 8 - s.height
        var y = atEnd ? below : above
        if y + s.height > view.bounds.height - barInset - 4 { y = below } else if y < 4 { y = above }
        let mid = across.map { min(max($0, first.minX), first.maxX) } ?? (atEnd ? last.maxX - min(last.width, 160) / 2 : first.minX + min(first.width, 160) / 2)
        return NSPoint(x: min(max(8, mid - s.width / 2), view.bounds.width - s.width - 8), y: y)
    }

    /// The selection marked (⌃⌘H, ⌃⌘U, a colour on the bar), in the colour given or the one used last; ⌃⌘N marks it as
    /// the bar's kind in the colour used last and opens its note.
    @discardableResult func markSelection(_ type: PDFAnnotationSubtype, tone: Tone? = nil, note: Bool = false) -> Bool {
        guard canMark else { NSSound.beep(); say(String(localized: "No marks on a build: the next build writes it again", comment: "A LaTeX build's PDF is rewritten at each build, so it takes no highlights")); return false }
        guard let sel = pdf.currentSelection, !(sel.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { NSSound.beep(); return false }
        let t = tone ?? Tone.last
        Tone.last = t
        let made = Marks.make(sel, type, t)
        guard !made.isEmpty else { NSSound.beep(); return false }
        add(made, name: type == .underline ? String(localized: "Underline", comment: "Mark kind") : String(localized: "Highlight", comment: "Mark kind"))
        pdf.clearSelection(); updateBar()
        if note, let (a, p) = made.last { openNote(a, on: p) }
        return true
    }
    func add(_ marks: [(PDFAnnotation, PDFPage)], name: String) {
        marks.forEach { $0.1.addAnnotation($0.0) }
        undoable(name) { $0.remove(marks, name: name) }
        marksChanged()
    }
    func remove(_ marks: [(PDFAnnotation, PDFPage)], name: String) {
        marks.forEach { $0.1.removeAnnotation($0.0) }
        undoable(name) { $0.add(marks, name: name) }
        marksChanged()
    }
    func setTone(_ a: PDFAnnotation, on page: PDFPage, to t: Tone) {
        Tone.last = t
        recolor(a, Marks.filled(a) ? t.color : t.pen)
    }
    /// A mark's colour changed, its old colour the undo's (a colour Preview or Zotero gave it comes back as it was).
    func recolor(_ a: PDFAnnotation, _ c: NSColor) {
        let text = a.type == "FreeText", was = text ? a.fontColor ?? .black : a.color   // a text's colour is its words'
        if text { a.fontColor = c } else { a.color = c }
        a.modificationDate = Date()
        undoable(String(localized: "Change Colour", comment: "Undo action name")) { $0.recolor(a, was) }
        marksChanged()
    }
    /// A change's undo, a step of its own. AppKit groups by event; a change made with no group open (from a timer, say)
    /// gets a group of its own here rather than one left open until the next event.
    func undoable(_ name: String, _ undo: @escaping (Reader) -> Void) {
        guard let u = undoManager else { return }
        let own = u.groupingLevel == 0
        if own { u.beginUndoGrouping() }
        u.registerUndo(withTarget: self, handler: undo)
        u.setActionName(name)
        if own { u.endUndoGrouping() }
    }
    /// The note as typed: kept on the mark, the list and the signs told, the file written a moment after the typing
    /// stops. A mark's note taken away, the mark kept and picked with its bar; the words the undo's.
    func deleteNote(of a: PDFAnnotation, on page: PDFPage) {
        let was = a.contents
        closeNote()
        a.contents = nil; a.modificationDate = Date()
        undoable(String(localized: "Delete Note", comment: "Tooltip and undo name: a mark's note taken away, the mark kept")) { r in
            a.contents = was; r.marksChanged(); r.undoable(String(localized: "Delete Note", comment: "Tooltip and undo name: a mark's note taken away, the mark kept")) { $0.deleteNote(of: a, on: page) }
        }
        marksChanged()
        pick(a, on: page)
    }
    func setNote(_ a: PDFAnnotation, on page: PDFPage, to text: String) {
        // no note at all when it has no words: blank, PDFKit (macOS 27) still puts its bubble on a highlight (Marks.hasNote)
        a.contents = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text; a.modificationDate = Date()
        if a.type == "FreeText" { Drawn.fit(a) }   // the words on the page, its box grown with them
        marksChanged()
    }
    func openNote(_ a: PDFAnnotation, on page: PDFPage) {
        closeNote()
        let editor = NoteEditor(mark: a, page: page, reader: self)
        let pop = NSPopover(); pop.contentViewController = editor; pop.contentSize = NSSize(width: 300, height: 150)
        // closed by Proof, not by itself: a transient popover took the press that closed it, so its own mark could not
        // be dragged; a press elsewhere closes it and goes on where it went, one on its mark goes on to the drag
        // (Selected.swift, follow); Esc in it closes it (NoteEditor)
        pop.behavior = .applicationDefined
        pop.delegate = self
        watchNote(pop)
        // under the mark's last line, the text above it left in view (the bottom edge is maxY in a flipped view)
        pop.show(relativeTo: noteAnchor(a, on: page), of: pdf, preferredEdge: pdf.isFlipped ? .maxY : .minY)
        notePopover = pop
        if sidebarOpen(), contents.mode == .marks { contents.marks.choose(a) }
    }
    /// Where a mark's popover points: its last line, in the page view's points.
    func noteAnchor(_ a: PDFAnnotation, on page: PDFPage) -> NSRect { pdf.convert(Marks.lines(a).last ?? a.bounds, from: page) }
    func closeNote() { let p = notePopover; notePopover = nil; p?.close(); signs.refresh() }   // gone before it closes: its mark is put down (Tools.swift, noteClosed) // a flag's line back to rest (M3, L2)
    /// A click on a mark, with no text selected by it: its note opened (a link under the click is the link's).
    func clicked(at p: NSPoint) {
        guard (pdf.currentSelection?.string ?? "").isEmpty else { unpick(); return }   // text selected from a picked highlight: its bar the selection's
        guard let page = pdf.page(for: p, nearest: false) else { return }
        let at = pdf.convert(p, to: page)
        if page.annotation(at: at)?.type == "Link" { return }
        if let a = Marks.at(at, on: page) { present(a, on: page) }   // its bar, or its popover when it has a note
    }

    func marksChanged() {
        // what is picked, open or typed follows the document: a mark taken away by any change (an undo, a redo, a
        // delete) is put down with it, its bar, its popover or its editor with it
        func gone(_ a: PDFAnnotation, _ p: PDFPage) -> Bool { !p.annotations.contains { $0 === a } }
        if let t = typing, gone(t.mark, t.page) { typing = nil; t.frame.removeFromSuperview(); t.mark.shouldDisplay = true; view.window?.makeFirstResponder(pdf) }   // shown, for a redo to bring it back
        if let (a, p) = noteMark, gone(a, p) { closeNote() }
        if let (a, p) = pickedMark, gone(a, p) { unpick() }
        if noteHover.isShown { hoverNote(window: hoverAt) }   // its mark's note taken away, or the mark: asked again
        contents.marks.reload(pdf.document); contents.showEmpty()
        signs.refresh()
        marksDirty = true
        scheduleSave()
    }
    /// The file written a moment after the last change (a note is written as typed), and when the reader is put away.
    func scheduleSave() {
        saving?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        saving = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }
    /// The PDF written whole, coordinated (iCloud may hold it), its new stamp taken so the watch does not read it back.
    @discardableResult func saveNow() -> Bool {
        saving?.cancel(); saving = nil
        guard marksDirty, let doc = pdf.document else { return false }
        // a passage lit for a moment (\lv's line, a chat's citation) is never written: taken off while the file is made
        let lit = (0..<doc.pageCount).compactMap { doc.page(at: $0) }.flatMap { p in p.annotations.filter { $0.userName == Marks.flash }.map { (p, $0) } }
        lit.forEach { $0.0.removeAnnotation($0.1) }
        // the text being typed written as it will be when the typing ends: shown (hidden meanwhile under its editor),
        // or left out while it has no words
        let typed = typing.map { ($0.page, $0.mark) }
        let blank = typed.flatMap { (p, t) in (t.contents ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? (p, t) : nil }
        typed?.1.shouldDisplay = true
        if let (p, t) = blank { p.removeAnnotation(t) }
        let made = doc.dataRepresentation()
        if let (p, t) = blank { p.addAnnotation(t) }
        typed?.1.shouldDisplay = false
        lit.forEach { $0.0.addAnnotation($0.1) }
        guard let data = made else { return false }
        var ok = false, error: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: [.forReplacing], error: &error) { u in ok = (try? data.write(to: u, options: .atomic)) != nil }
        if ok { stamp = stampNow; marksDirty = false; saves += 1 } else { say(String(localized: "The marks could not be saved")) }
        return ok
    }
}
