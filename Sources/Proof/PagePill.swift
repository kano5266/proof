// PagePill: the small glass capsule at the page's foot that says where the page is ("3 / 12"), its zoom ("150%") or a
// word from Proof ("Built again · no changes"), for a moment. One for the reader (centred at the window's foot) and one
// for each side of the diff (at its outer bottom corner). Asked 2026-12-03, after the reload trial's L: the page number
// showed before the build's note and the glass changed in one frame; "page number, zoom, notifications should have a
// shared frame or code … this could be a root fix?", then "go ahead, notice that diff mode also uses these things but
// put them on corner, should handle this too". Before, the reader drew it in AppKit's glass with its own timer, and the
// diff kept a copy of that for each side; whichever wrote last won. Built as BackPill is: SwiftUI glass under Proof's
// glass root (Settings' Colour followed as it changes), its glass reshaping as its words change, numbers rolling
// (Apple's numeric text transition) and words cross-fading. It comes at once and fades in 0.3 s, as the AppKit pill
// before it did: the frame's Materialize, tried first, was not quiet enough for a page number or a zoom, nor for a
// word. As that one did, the view's own alpha shows and fades it, glass and words together: SwiftUI's opacity on the
// glass, tried first, left it on the screen (filmed: "1 / 2" stayed until a note took its place). The capsule stays in
// place while hidden, so its glass is never made again. It takes no click: the page under it has them. What it shows,
// by kind: a note outranks the page and the zoom while it shows; between the page and the zoom the newest shows, the
// page waiting only while a zoom is still changing; the page number is the reader's to ask for only when the reader
// moved the page (Reader.moved: not as a file is read again).
import AppKit
import SwiftUI

@MainActor final class PagePillModel: ObservableObject {
    @Published var on = false
    @Published var text = ""
    @Published var kind = PagePill.Kind.place
    @Published var alignment = Alignment.bottom
    /// An attention note in the app's colour whole, its words white (true), or at the chosen glass's 40% (the reload
    /// trial shows both, M and N).
    @Published var strong = true
    /// A notice's words, for the pill's colours to be judged: 0 the system's text colour, 1 white, 2 dark.
    @Published var noticeWords = 0
    /// A warning's and an error's strength: 1, at 70% as a notice; 0 the colour whole and 2 Proof's glass with the
    /// symbol alone in the colour kept to compare in Proof Trial's Pill Trial menu.
    @Published var signalStrength = 1
    /// The words' change rolls as a counter's: a page number to the next one alone.
    @Published var rolls = false
    var minWidth: CGFloat = 0
}

final class PagePill: NSView {
    /// `attention`: a note that asks to be read, on the app's colour.
    enum Kind {
        case place, zoom, note, attention
        /// Proposed, not yet in use: a notice on the app's colour at 70%, a warning on the system's yellow and an error
        /// on its red, whole, each with its symbol.
        case notice, warning, error
        var isMessage: Bool { ![.place, .zoom].contains(self) }
    }
    static let height: CGFloat = 28
    /// The room around the capsule inside the view, for the glass's edge and its materializing.
    static let margin: CGFloat = 10
    let model = PagePillModel()
    private lazy var host: NSHostingView<ModifiedContent<PagePillView, ProofGlassRoot>> = {
        let h = NSHostingView(rootView: PagePillView(model: model).modifier(ProofGlassRoot()))
        h.sizingOptions = []; h.safeAreaRegions = []
        return h
    }()
    private var hide: DispatchWorkItem?
    private var until: [Kind: Date] = [:]
    /// When the zoom last changed on it; the page waits this long after (PagePill.show).
    private var zoomAt = Date.distantPast
    static let zoomSettle: TimeInterval = 0.3

    /// `alignment`: where in its room the capsule sits (the reader's foot centred; a diff side's corner).
    init(alignment: Alignment, minWidth: CGFloat = 0) {
        super.init(frame: .zero)
        model.alignment = alignment; model.minWidth = minWidth
        host.frame = bounds; host.autoresizingMask = [.width, .height]
        addSubview(host)
        alphaValue = 0
    }
    required init?(coder: NSCoder) { fatalError("the capsule is made in code") }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }


    /// `text` for `seconds`, unless a message that outranks it is showing; `then` once it has gone.
    func show(_ text: String, _ kind: Kind, for seconds: Double, then: (() -> Void)? = nil) {
        let now = Date()
        /* a message outranks the page and the zoom for as long as it shows; between the page and the zoom the newest
           shows, but the page waits while a zoom is still changing and a moment after (its own moves, as it zooms, are
           not a scroll). Before 2026-12-03 the zoom kept the pill for its whole 1.2 s, and a scroll just after a zoom
           showed no page */
        let message = model.on && model.kind.isMessage && (until[model.kind] ?? .distantPast) > now
        let zooming = model.on && model.kind == .zoom && now.timeIntervalSince(zoomAt) < PagePill.zoomSettle
        if (kind == .place || kind == .zoom) && message { return }
        if kind == .place && zooming { return }
        if kind == .zoom { zoomAt = now }
        until[kind] = now.addingTimeInterval(seconds)
        if model.on {   // already there: the glass reshapes to the new words
            if model.text != text || model.kind != kind {
                if kind == .zoom, model.kind == .zoom {   // a zoom follows the fingers: at once, never behind them
                    var t = Transaction(animation: nil); t.disablesAnimations = true
                    withTransaction(t) { model.rolls = false; model.text = text }
                } else {   // a page to a page rolls; anything else (the page to the zoom, a message) cross-fades
                    model.rolls = kind == .place && model.kind == .place
                    withAnimation(.smooth(duration: 0.25 * MarkBar.slow)) { model.text = text; model.kind = kind }
                }
            }
        } else {   // at once, as before
            var t = Transaction(animation: nil); t.disablesAnimations = true
            withTransaction(t) { model.text = text; model.kind = kind; model.on = true }
            NSAnimationContext.runAnimationGroup { c in c.duration = 0; animator().alphaValue = 1 }   // a fade under way stopped
        }
        hide?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.close(); then?() }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
    /// Gone, fading in 0.3 s, or at once (the diff hidden, the sides flown).
    func close(animated: Bool = true) {
        hide?.cancel(); hide = nil; until = [:]
        guard model.on else { return }
        model.on = false
        NSAnimationContext.runAnimationGroup { c in c.duration = animated && window != nil ? 0.3 * MarkBar.slow : 0; animator().alphaValue = 0 }
    }
}

/// The capsule: the words on Proof's glass, 28 tall, 14 either side of them.
struct PagePillView: View {
    @ObservedObject var model: PagePillModel
    @Environment(\.cardGlass) private var glass
    @Environment(\.appColour) private var colour
    private var attention: Bool { model.kind == .attention }
    private var fill: Glass {
        switch model.kind {
        case .attention: model.strong ? ProofGlass.onGlass(colour) : ProofGlass.chosenGlass(colour)
        case .notice: .regular.tint(colour.tone.opacity(0.7))
        case .warning, .error:
            model.signalStrength == 2 ? glass ?? .regular : .regular.tint(signal.opacity(model.signalStrength == 1 ? 0.7 : 1))
        default: glass ?? .regular
        }
    }
    private var words: AnyShapeStyle {
        switch model.kind {
        case .attention where model.strong: AnyShapeStyle(.white)
        case .notice: [AnyShapeStyle(.primary), AnyShapeStyle(.white), AnyShapeStyle(.black.opacity(0.86))][min(2, max(0, model.noticeWords))]
        case .warning where model.signalStrength != 2: AnyShapeStyle(.black.opacity(0.86))
        case .error where model.signalStrength != 2: AnyShapeStyle(.white)
        default: AnyShapeStyle(.primary)
        }
    }
    private var signal: Color { Color(nsColor: model.kind == .error ? .systemRed : .systemYellow) }
    /// The symbol in the signal's colour when the glass is Proof's own (the strength "symbol alone"), else as the words.
    private var symbolStyle: AnyShapeStyle { model.signalStrength == 2 ? AnyShapeStyle(signal) : words }
    private var symbol: String? { model.kind == .warning ? "exclamationmark.triangle.fill" : model.kind == .error ? "xmark.octagon.fill" : nil }
    var body: some View {
        GlassEffectContainer(spacing: 0) {
            ZStack(alignment: model.alignment) {
                Color.clear
                if !model.text.isEmpty {
                    HStack(spacing: 5) {
                        if let symbol { Image(systemName: symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(symbolStyle) }
                        Text(model.text)
                            .font(.system(size: 13, weight: .medium).monospacedDigit())
                            .contentTransition(model.rolls ? .numericText() : .opacity)
                            .lineLimit(1).fixedSize()
                    }
                        .foregroundStyle(words)
                        .padding(.horizontal, 14)
                        .frame(minWidth: model.minWidth, minHeight: PagePill.height, maxHeight: PagePill.height)
                        .glassEffect(fill, in: Capsule())
                }
            }
            .padding(PagePill.margin)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
