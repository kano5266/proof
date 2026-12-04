// BackPill: the way back after a link, for the mouse alone. Proof's round glass button (the frame's CardButton, at the
// window's 36) in the middle of the window's foot, above the page number's place, which never moves for it; its arrow
// up when the place left is earlier in the document, down when it is later, worked out as the page moves; its help says
// where: "Back to page 1". It comes after a jump made by following a link (a citation, the reference card, a section's,
// a figure's or an equation's link; not gg, G or a search's steps, which Ctrl-o serves), and goes when it is used or
// Ctrl-o goes back, when the page has moved more than a window's height from where the link landed (read on: moved on),
// or when nothing is left to go back to. Another link followed makes it say the newest place, as Ctrl-o would go.
import AppKit
import SwiftUI

@MainActor final class BackModel: ObservableObject {
    @Published var on = false
    @Published var page = 0
    @Published var up = true   // the place left is earlier in the document
    var go: () -> Void = {}
}

final class BackPill: NSView {
    static let size: CGFloat = 36, margin: CGFloat = 10
    /// Above the page number's place (14 from the foot, 28 tall), 8 apart.
    static let bottom: CGFloat = 14 + 28 + 8
    let model = BackModel()
    private lazy var host: NSHostingView<ModifiedContent<BackPillView, ProofGlassRoot>> = {
        let h = NSHostingView(rootView: BackPillView(model: model).modifier(ProofGlassRoot()))
        h.sizingOptions = []; h.safeAreaRegions = []
        return h
    }()
    /// Where the link landed, in the scroll's points: the page moving a window's height from there puts it away.
    var landed: NSPoint?

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: BackPill.size + 2 * BackPill.margin, height: BackPill.size + 2 * BackPill.margin))
        host.frame = bounds; host.autoresizingMask = [.width, .height]
        addSubview(host)
    }
    required init?(coder: NSCoder) { fatalError("the capsule is made in code") }
    /// Only the capsule takes a click, and only while shown; the rest of its room is the page's.
    override func hitTest(_ p: NSPoint) -> NSView? {
        guard model.on, let v = super.hitTest(p) else { return nil }
        return v
    }

    func show(page: Int) {
        let t = Transaction(animation: model.on ? nil : MarkBar.motion(true))
        withTransaction(t) { model.page = page; model.on = true }
    }
    /// The arrow turned to where the place left lies.
    func point(up: Bool) {
        guard up != model.up else { return }; model.up = up
    }
    func hide() {
        landed = nil
        guard model.on else { return }
        withTransaction(Transaction(animation: MarkBar.motion(false))) { model.on = false }
    }
}

/// The button: Proof's round glass button at the window's size, its arrow up or down, its help the page it goes back to.
struct BackPillView: View {
    @ObservedObject var model: BackModel
    var body: some View {
        GlassEffectContainer(spacing: 0) {
            ZStack {
                Color.clear
                if model.on {
                    CardButton(symbol: model.up ? "arrow.up" : "arrow.down", help: "Back to page \(model.page)", name: "Back to page \(model.page)") { model.go() }
                        .glassEffectTransition(.materialize)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .environment(\.chrome, Chrome.window)
        .ignoresSafeArea()
    }
}

extension Reader {
    /// A link followed (ProofView.go(to:) told it came from a link): the capsule says the page it left.
    func linkJumped(from page: Int) {
        backPill.show(page: page)
        placeBack(); pointBack()
        // the place the link lands, once PDFKit has moved there
        DispatchQueue.main.async { [weak self] in self?.backPill.landed = self?.pdf.origin; self?.pointBack() }
    }
    /// The arrow up when the place Ctrl-o goes back to is above the place shown, down when below (the scroll's own
    /// points: PDFKit's document view is flipped, its y growing down the pages).
    func pointBack() {
        guard backPill.model.on, let to = pdf.back.last, let now = pdf.readingPlace, let doc = pdf.scroller?.documentView else { return }
        backPill.point(up: doc.isFlipped ? to.line < now.line : to.line > now.line)
    }
    /// The capsule's rules as the page moves: gone a window's height from where the link landed, or with nothing to go
    /// back to.
    func backMoved() {
        guard backPill.model.on else { return }
        if pdf.back.isEmpty { backPill.hide(); placeBack(); return }
        pointBack()
        guard let was = backPill.landed, let now = pdf.origin else { return }
        if abs(now.y - was.y) > pdf.pageStep || abs(now.x - was.x) > pdf.pageStep { backPill.hide(); placeBack() }
    }
    /// Back by the capsule, or by Ctrl-o and the Go menu: it is used.
    func wentBack() { backPill.hide(); placeBack() }
    /// The button in the middle of the window's foot, above the page number's place (which stays where it is).
    func placeBack() {
        let side = BackPill.size + 2 * BackPill.margin
        backPill.frame = NSRect(x: (view.bounds.width - side) / 2, y: BackPill.bottom - BackPill.margin, width: side, height: side)
    }
}
