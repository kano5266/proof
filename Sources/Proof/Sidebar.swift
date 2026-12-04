// Proof's window in the Capsule Mac apps' frame, built from their own pieces, nothing drawn again: the window's ground
// and the app colour's wash (mac/Text/Chrome.swift, WindowGround and BarWash), the pages lying on it with no card of
// their own, 8 apart; their view the whole window, as Preview's, and the column's room its left inset
// (Reader.leftInset): one rule, the page fitted, centred or zoomed by PDFKit in the room beside the column, what is
// wider running on under it; scrolling up to the window's top edge; over them a header as a Mac toolbar's. The
// contents, pages and marks a column beside the page, as Notes' list beside its note: a faint card on the wash
// (Card(faint:)), the window's one card, coming from past the window's left edge and going back there as Notes' list
// goes when the note is maximized (Frame.slide), on Notes' thin material, since it always lies over the pages' view; a
// two-finger swipe (mac/Frame/Swipe.swift, the window's monitor in Proof.swift); the views a GlassSwitch; the lists
// Proof's own with their keys, each chosen row on the frame's glass (mac/Frame/GlassRow.swift).
import AppKit
import PDFKit
import SwiftUI

/// What the window shows and what its controls ask of it: how far the column is out, the view shown, which of Proof's
/// buttons the View menu shows, the search.
final class SidebarModel: ObservableObject {
    struct Buttons: Equatable { var sidebar = true, zoom = true, search = true }
    @Published var reveal: CGFloat = 0
    @Published var fullScreen = false   // the window's buttons off the header's line, in the short strip that comes down with the menu bar
    @Published var pane: Pane = .contents
    @Published var buttons = Buttons()
    @Published var searching = false
    @Published var query = ""
    /// The column's width, dragged at its edge, kept; shown within what the window leaves it, the pages keeping 400
    /// beside it.
    @Published var columnWidth: CGFloat = UserDefaults.standard.object(forKey: "columnWidth") as? CGFloat ?? Frame.outline {
        didSet { UserDefaults.standard.set(Double(columnWidth), forKey: "columnWidth") }
    }
    @Published var windowWidth: CGFloat = 900
    static let narrowest: CGFloat = 220, widest: CGFloat = 420
    var widestColumn: CGFloat { max(Self.narrowest, min(Self.widest, windowWidth - 2 * Frame.inset - 400)) }
    var column: CGFloat { min(max(columnWidth, Self.narrowest), widestColumn) }
    /// The tools' rail (Tools.swift): expanded or folded (kept), the tool chosen, the colour, and whether this PDF
    /// takes marks at all (a build takes none: no rail).
    @Published var railOpen = UserDefaults.standard.bool(forKey: "markupOpen") { didSet { UserDefaults.standard.set(railOpen, forKey: "markupOpen") } }
    @Published var tool: Tool?
    /// Each tool's settings (Tools.swift, ToolStyle), kept by the tool and mirrored here for the rail to show.
    @Published var styles: [Tool: ToolStyle] = Dictionary(uniqueKeysWithValues: Tool.allCases.map { ($0, $0.style) })
    func style(_ t: Tool) -> ToolStyle { styles[t] ?? t.style }
    func setStyle(_ t: Tool, _ change: (inout ToolStyle) -> Void) { var s = t.style; change(&s); t.style = s; styles[t] = s }
    @Published var canMark = false
    /// A LaTeX build's tools in the markup tools' place (BuildTools): the diff open or opening, and a build to compare with.
    @Published var diffOn = false
    @Published var canDiff = false
    @Published var washHidden = false   // the diff's sides each on a wash of their own: the window's hidden, the under-page grey between them
    @Published var pageUp: CGFloat = 0   // how far the first page has gone up from its rest: the title goes up with it (Reader.titleMoved)
    var toggleDiff: () -> Void = {}
    @Published var pdf: URL?   // the PDF shown: its Chat's context (ProofChat.swift), and the title's
    @Published var document: NSDocument?   // an ordinary PDF's (PDFFile, Proof.swift): its title opens the system's popover
    var undoMarks: ([(PDFAnnotation, PDFPage)]) -> Void = { _ in }   // a turn's marks taken away (ProofChat.swift, AddedMarks)
    var chooseTool: (Tool?) -> Void = { _ in }
    /// Folded or expanded; folding puts the tool away. In withAnimation, as the glass morphs (Tools.swift, ToolRail).
    func toggleRail() { withAnimation(Self.glassMotion) { if railOpen { chooseTool(nil) }; railOpen.toggle() } }
    /// The glass's morph, as Capsule Slides' (Chrome.swift, GlassDrop.morph: a button grown into its card) so that
    /// glass morphs alike across the apps.
    static var glassMotion: Animation { .smooth(duration: 0.25 * MarkBar.slow) }
    var focusSearch: (() -> Void)?
    var choose: (Pane) -> Void = { _ in }
    var toggle: () -> Void = {}
    var zoom: (Bool) -> Void = { _ in }
    /// The search (Find.swift): how many matches and which is gone to; the field's Return, ⇧Return and arrows, and its Esc.
    @Published var foundAt = 0
    @Published var foundCount = 0
    @Published var seeking = false   // the search still finding: the field says nothing yet rather than "No Results"
    var step: (Int) -> Void = { _ in }
    var leaveField: () -> Void = {}
    /// The words typed: searched a moment after the last key.
    var typed: (String) -> Void = { _ in }
    var endSearch: () -> Void = {}
    /// The search opened by its button, as / and ⌘F open it (ReaderWindow.askSearch).
    var openSearch: () -> Void = {}
}

/// The window's content: the ground, the wash, the column's card and the pages side by side.
struct ProofFrame: View {
    @ObservedObject var model: SidebarModel
    let page: NSView
    let lists: NSView
    let room: (CGFloat, CGFloat) -> Void   // the column's room at each step of its slide, for the pages' inset, and its room when out

    var body: some View {
        ZStack {
            WindowGround().ignoresSafeArea()   // the frame's (mac/Frame/Frame.swift): full screen's short strip the system's own (FullScreenForm)
            BarWash().ignoresSafeArea().opacity(model.washHidden ? 0 : 1)
            /* the diff's ground between its sides' washes, the system's under-page grey (Preview's round its pages),
               never the white or black of a page, which a page lying by it would vanish into: drawn by the diff itself
               round the washes, never under them (DiffView.ground) */
            PageSheets(model: model, page: page)   // the whole window
            ZStack(alignment: .topLeading) {
                /* the column's room (its inset, itself and the gap after it), measured as it moves */
                HStack(spacing: 0) {
                    Color.clear.frame(width: (model.column + 2 * Frame.inset) * model.reveal)
                    RoomProbe(report: { [model] L in room(L, model.column + 2 * Frame.inset) })
                }
                /* always there, parked past the window's left edge while away, as Notes' list */
                ColumnCard(model: model, lists: lists).frame(width: model.column)
                    .background {   /* always over the pages' view, the whole window: what lies under it blurred, the system's thinnest
                                       tint, as Notes' list on its note; whole from the first step, the card coming from past the
                                       window's edge */
                        RoundedRectangle(cornerRadius: Frame.radius, style: .continuous).fill(.ultraThinMaterial)
                    }
                    .modifier(Card(faint: true))
                    .overlay(alignment: .trailing) {   /* the gap after it: its width dragged, the pages taking the rest */
                        ColumnEdge(side: .trailing, width: model.column, least: SidebarModel.narrowest, most: model.widestColumn,
                                   standard: Frame.outline, set: { model.columnWidth = $0 })
                            .allowsHitTesting(model.reveal == 1)
                    }
                    .offset(x: -(model.column + Frame.inset + 24) * (1 - model.reveal))
                    .padding(Frame.inset)
                    .allowsHitTesting(model.reveal > 0.5)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { model.windowWidth = $0 }
        .modifier(ProofGlassRoot())
    }
}

/// Proof's floating glass, all of it: every button and bar over the page tinted with the app colour at 10%, since clear
/// glass does not stand out on a white PDF (chosen in a test app, mac/.build/look/chrome-tint, from none, 10, 20 and
/// 30%). Set once at the root of Proof's views (ProofGlassRoot): the window's frame and the selection bar's host; every
/// piece reads it (CardButton through \.cardGlass, the find field, the rail, the bar, and the page's pill under its own
/// root, PagePill). The chosen part on it is the same colour at 40% (ChosenGlass).
enum ProofGlass {
    static let strength = 0.1, chosen = 0.4
    static func glass(_ c: AppColour) -> Glass { .regular.tint(c.tone.opacity(strength)) }
    static func chosenGlass(_ c: AppColour) -> Glass { .regular.tint(c.tone.opacity(chosen)) }
    /// A single button that is on (the diff's link): the app colour whole, its symbol white, as Capsule Slides'
    /// overview button on (the system's prominent glass, tinted). The chosen glass, 40%, is a part's among others (a
    /// tool on the rail); on a lone button it did not read as on.
    static func onGlass(_ c: AppColour) -> Glass { .regular.tint(c.tone) }
    static func tint(_ c: AppColour) -> NSColor { c.toneNS.withAlphaComponent(strength) }
}

/// Proof's glass and app colour set for everything under it, following Settings' Colour as it changes.
struct ProofGlassRoot: ViewModifier {
    @AppStorage("colour") private var colour = AppColour.blue.rawValue
    func body(content: Content) -> some View {
        let c = AppColour(rawValue: colour) ?? .blue
        content.environment(\.appColour, c).environment(\.cardGlass, ProofGlass.glass(c)).environment(\.onGlass, ProofGlass.onGlass(c))
    }
}

/// The pages, and over their top the header, as Notes' note's, its line 8 below the window's top as a card's would be.
struct PageSheets: View {
    @ObservedObject var model: SidebarModel
    let page: NSView
    @Namespace private var glass
    /* the search field's keys, held here, where the header stays, and asked for a turn after the search opens, once the
       field is in the window: as Capsule Slides' Ask (Agent.swift) asks for its field's. Asked in the field's own
       onAppear, as it was built, the asking was sometimes dropped in use, the page keeping the keys: the field was then
       being made inside the glass's morph, its AppKit view taken out and put back (seen in a trial's log) */
    @FocusState private var fieldKeys: Bool
    /* the row's inset at the window's edge: a card header's 18 past the window's 8 beside its buttons, the window's 8
       alone in full screen, where they are not on this line */
    private var edge: CGFloat { model.fullScreen ? Frame.inset : 18 + Frame.inset }
    /* the window's buttons' room as the pages reach them; none with the column out (the title the row's 8 after its
       card) and none in full screen (the buttons come down in a strip of their own over the header, ReaderWindow) */
    private var room: CGFloat { model.fullScreen ? 0 : 1 - model.reveal }
    /// The header's last button and the right column under it, this far in from the window's right edge: 3 beyond the
    /// page's scroll bar widened under the pointer, as the knob is 3 from the edge.
    static let right: CGFloat = 17

    var body: some View {
        ZStack(alignment: .top) {
            Hosted(view: page)
            /* the header's band the title bar's, over the page under it (Frame.swift, TitleBand): the page took a press
               there, a selection begun under the header and the page scrolled */
            TitleBand().frame(height: Frame.inset + Frame.header)
            HStack(spacing: 8) {
                /* the window's buttons' room as the pages reach them; with the column out it is nothing, and so is the
                   row's 8 after it, so the title stands the row's 8 after the column card, as after the sidebar button
                   with the column in */
                Color.clear.frame(width: (Frame.lights - 18) * room, height: 1)
                if model.buttons.sidebar && model.reveal < 0.5 {
                    CardButton(symbol: "sidebar.left", help: "Show Sidebar (⌥⌘1)") { model.toggle() }
                }
                /* the PDF's name and folder, as Text's title; none in the diff (its washes say which side is which) */
                if let url = model.pdf, !model.diffOn {
                    ProofTitle(url: url, model: model).offset(y: -model.pageUp)
                }
                Spacer(minLength: 8)
                /* the search's button and field one glass container, as the tools' rail and the selection bar are: the
                   search's button and its field one glass named "search", so opening morphs the button into the field
                   and the zoom buttons glide aside, closing the reverse, in withAnimation on the rail's motion
                   (SidebarModel.glassMotion; ReaderWindow's askSearch, find and endSearch too) */
                /* made afresh after each close's morph (Frame.swift, GlassDropContainer): two quick opens and closes
                   left the closed field's glass over the button, taking its clicks, and the button never opened again */
                /* F of mac/.build/trials/search-button: the button stays where it is and turns into the search's close,
                   a small ×; the field grows out of it to its left, joined to it as the rail's pieces are, so it opens
                   and closes in one place */
                GlassDropContainer(open: model.searching, spacing: 8, settle: 0.4 * MarkBar.slow) {
                    HStack(spacing: 0) {
                        if model.searching {   /* opened by its button, / or ⌘F; it stays until Esc on the page or its close (Find.swift) */
                            FindField(model: model, focused: $fieldKeys)
                                .onChange(of: model.query) { _, q in model.typed(q) }
                                .glassEffectID("field", in: glass).glassEffectUnion(id: "search", namespace: glass)
                        }
                        if model.searching || model.buttons.search {
                            CardButton(symbol: model.searching ? "xmark" : "magnifyingglass", help: model.searching ? "Done (Esc)" : "Search (/)", small: model.searching) {
                                if model.searching { model.endSearch() } else { model.openSearch() }
                            }
                            .glassEffectID("button", in: glass).glassEffectUnion(id: "search", namespace: glass)
                        }
                    }
                }
            }
            /* a toolbar's line, as the Mac's own windows have it, not a card's: the window's buttons where macOS puts
               them and these on their line, their middles 26 below the window's top, the middle of the header's 52. The
               last 17 from the window's edge, as the right column under it, which keeps clear of the page's scroll bar
               there. Beside the column while it is out, after the window's buttons' room as the pages reach them */
                        /* the row's 8 after an empty room taken off here: a negative padding on the room itself is
                           lost, SwiftUI keeping no frame below nothing */
            .padding(.leading, edge + (model.column + 2 * Frame.inset - edge) * model.reveal - 8 * (1 - room)).padding(.trailing, Self.right)
            .frame(height: Frame.inset + Frame.header)
        }
        .onChange(of: model.searching) { _, on in if on { DispatchQueue.main.async { fieldKeys = true } } }
        .onAppear { model.focusSearch = { fieldKeys = true } }
        /* the tools' rail (Tools.swift, D3): under the header's last button, one width with it (36), 17 in from the
           window's edge, clear of the page's scroll bar; 6 below it, as the column's groups are 6 apart */
        /* the zoom group (ZoomGroup) at the window's bottom right, on the rail's centre line, the frame's inset and 8
           above the bottom */
        /* the right column under the header's last button, one width with it, each group 6 apart as Maps' are: the zoom
           group, fixed, then the tools' rail, growing downward with nothing under it to push */
        .overlay(alignment: .topTrailing) {
            VStack(spacing: 6) {
                if model.buttons.zoom { ZoomGroup(model: model) }
                if model.canMark { ToolRail(model: model) } else { BuildTools(model: model) }
            }
            .padding(.top, (Frame.inset + Frame.header + Chrome.window.size) / 2 + 6).padding(.trailing, Self.right)
        }
        /* the page's header and its right column at the window's own level, so the Mac's size; the column's card keeps
           the card's 28 */
        .environment(\.chrome, Chrome.window)
    }
}

/// A LaTeX build's tools, in the markup tools' place (a build takes no marks), always shown: Show Diff, its symbol the
/// clock turning back, an earlier build (chosen the same day, mac/.build/look/diff-buttons; ± read as a third zoom
/// button under the zoom's + and −). Made as the rail's pieces are, on Proof's glass with the pointer's fill; lit while
/// the diff is open, its whole glass the app colour and its symbol white, as the diff's link (the frame's onGlass);
/// dimmed until there is a build before this one.
struct BuildTools: View {
    @ObservedObject var model: SidebarModel
    @Environment(\.cardGlass) private var glass
    @Environment(\.onGlass) private var on
    @Environment(\.appearsActive) private var active
    @Environment(\.chrome) private var chrome
    var body: some View {
        RailPart(help: model.diffOn ? "Hide Diff (⌘D)" : "Show Diff (⌘D)") { model.toggleDiff() } label: {
            Image(systemName: "clock.arrow.circlepath").font(.system(size: chrome.symbol ?? 15))
                .foregroundStyle(model.diffOn && active ? AnyShapeStyle(Color.white) : model.canDiff ? AnyShapeStyle(Color.primary) : AnyShapeStyle(.tertiary))
        }
        .disabled(!model.canDiff && !model.diffOn)
        .glassEffect(((model.diffOn ? on : glass) ?? .regular).interactive(), in: Capsule())
        .animation(.easeInOut(duration: 0.2), value: model.diffOn)
    }
}

/// The zoom, one set upright on Proof's glass, at the top of the right column under Search: Zoom In over Zoom Out, as
/// Maps keeps its zoom. The zoom itself shows on the page number's badge while it changes.
struct ZoomGroup: View {
    @ObservedObject var model: SidebarModel
    @Namespace private var glass
    var body: some View {
        /* two pieces of Proof's glass joined by the system, as the tools rail's (Tools.swift, glassPiece) */
        GlassEffectContainer(spacing: 8) {
            VStack(spacing: 0) {
                RailPart(help: "Zoom In (⌘=)") { model.zoom(true) } label: { RailSymbol(name: "plus") }.glassPiece("in", joined: "zoom", in: glass)
                RailPart(help: "Zoom Out (⌘-)") { model.zoom(false) } label: { RailSymbol(name: "minus") }.glassPiece("out", joined: "zoom", in: glass)
            }
        }
    }
}

/// The column's card: the window's buttons' room and its own button on the header's line, the switch, the lists.
struct ColumnCard: View {
    @ObservedObject var model: SidebarModel
    private var dotted: Set<Pane> { [] }
    let lists: NSView
    @State private var lightsLine: CGFloat = 0   // how far the window's buttons' middle lies from the row's (Update.swift)

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                // a newer Proof (Update.swift): by the window's buttons and on their line, which lies above the sidebar
                // button's, measured from the close button itself
                if !model.fullScreen { Color.clear.frame(width: Frame.lights - 18, height: 1).background(LightsLine(dy: $lightsLine)) }
                UpdateBadge().offset(y: model.fullScreen ? 0 : lightsLine)
                Spacer(minLength: 8)
                CardButton(symbol: "sidebar.left", help: "Hide Sidebar (⌥⌘1)") { model.toggle() }
            }
            .padding(.leading, 18).padding(.trailing, 12)
            .frame(height: Frame.header)
            .background(TitleBand())   /* its empty part the title bar's (Frame.swift) */
            /* Results while a search is on (Find.swift): its matches by page */
            GlassSwitch(chosen: Binding(get: { model.pane }, set: { model.choose($0) }), choices: [
                (Pane.contents, "list.bullet.indent", String(localized: "Table of Contents (⌥⌘3)")),
                (Pane.pages, "rectangle.portrait.on.rectangle.portrait", String(localized: "Thumbnails (⌥⌘2)")),
                (Pane.marks, "highlighter", String(localized: "Highlights and Notes (⌥⌘4)"))]
                + (model.canMark && proofHasChat ? [(Pane.chat, "text.bubble.badge.sparkles", String(localized: "Chat (⌥⌘5)"))] : [])   /* none on a build (ProofChat.swift); Slides' conversation card's symbol, the agent's chat one look in every app */
                + (model.searching ? [(Pane.results, "magnifyingglass", String(localized: "Search Results"))] : []),
                symbols: true, dotted: dotted)
                .padding(.bottom, 8)
            Hosted(view: lists)
        }
    }
}

/// The pages' holder, the whole window. The column's room is the reader's left inset (Reader.setInsets), set at every
/// step of its slide, so PDFKit draws what comes into view as it comes. The view keeps its size throughout: only its
/// inset changes, which for a zoomed page is a move and for a fitted one a fit to the room.
final class PageHost: NSView {
    let page: NSView
    var setInset: (CGFloat, CGFloat) -> Void = { _, _ in }   // the room given to the reader: its insets, left and right

    init(page: NSView) {
        self.page = page
        super.init(frame: NSRect(x: 0, y: 0, width: 760, height: 980))
        page.translatesAutoresizingMaskIntoConstraints = true
        page.autoresizingMask = []
        addSubview(page)
    }
    required init?(coder: NSCoder) { fatalError("made in code") }
    override var isFlipped: Bool { true }
    override func layout() { super.layout(); page.frame = NSRect(origin: .zero, size: bounds.size) }

    /// The column's room at this step of its slide (its right edge, the gap after it included, from the window's left;
    /// `full` the room when out), and as it comes, the frame's inset at the window's right too, so the window's two
    /// sides match: the column's 8 at the left, the pages' 8 at the right; none on either side with the column away.
    func room(_ L: CGFloat, full: CGFloat) { setInset(L, min(Frame.inset, L * Frame.inset / full)) }
}

/// A view that says where it begins across the window as it moves: the column's room, at every step of its slide.
struct RoomProbe: NSViewRepresentable {
    let report: (CGFloat) -> Void
    final class Probe: NSView {
        var report: (CGFloat) -> Void = { _ in }
        override func layout() { super.layout(); report(convert(NSPoint.zero, to: nil).x) }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> Probe { let p = Probe(); p.report = report; return p }
    func updateNSView(_ p: Probe, context: Context) { p.report = report }
}

/// An AppKit view of the reader's inside the frame: the page, the lists, with their keys.
struct Hosted: NSViewRepresentable {
    let view: NSView
    func makeNSView(context: Context) -> NSView { view }
    func updateNSView(_ v: NSView, context: Context) {}
}

/// The PDF's name and its folder in the header: the frame's title, as Capsule Text's (mac/Frame/Frame.swift,
/// FileTitle). An ordinary PDF's plain click opens the system's popover (Name, Tags, Where), as Text's; a LaTeX build's
/// and a paper of Papers' open nothing. ⌘-click or a right-click the system's path menu, on every PDF. On the wash
/// above the first page, it goes up with the page as it scrolls, and comes back with it.
struct ProofTitle: View {
    let url: URL
    @ObservedObject var model: SidebarModel
    @State private var open = false
    var body: some View {
        FileTitle(name: url.lastPathComponent, folder: FolderName.of(url.deletingLastPathComponent()), url: url,
                  opens: model.document != nil, open: open) { v in
            guard let d = model.document else { return }
            if SystemTitle.show(d, from: v, closed: { withAnimation(.easeOut(duration: 0.15)) { open = false } }) { open = true }
            else { d.move(nil) }   // a macOS without the popover: the system's Move To…
        }
        .help(model.document != nil ? String(localized: "Rename, tag or move the file") : url.path)
    }
}
