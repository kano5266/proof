// ZoomWatch: a scroll view's zoom watched as its page moves: whether a pinch is under way on it, and the zoom read once
// it has changed, however it changed (a pinch's steps, a smart zoom, a zoom PDFKit takes itself). PDFKit tells no scale
// change for a pinch's steps: the scroll view's magnification moves alone, and PDFKit takes it into its scale after the
// fingers lift. Found for the diff on 2026-11-27 (8c41cf61: "the zoom's badge showed for ⌘+ and ⌘−, never for a
// pinch"), and found again for the reader on 2026-12-03 (0211fe61) and solved a second way there; one watch for both
// since. The reader's and each side of the diff's. The owner reads it from its own watch of the page's bounds, where a
// pinch's step has moved both the zoom and the place, so what it does with the zoom (the pill, the other side
// following) sees the page as it now is.
import AppKit

@MainActor final class ZoomWatch {
    let scroll: NSScrollView
    /// Between a pinch's start and its end on this view.
    private(set) var pinching = false
    private var last: CGFloat
    private var tokens: [NSObjectProtocol] = []

    /// `mine`: whether a gesture's start (true) or end (false) is this view's own; the diff hands a pinch on one side
    /// to the other (Diff.handOn), and that one's start and end are not the other's pinch. `started` and `ended` after
    /// them.
    init(_ scroll: NSScrollView, mine: @escaping (Notification, Bool) -> Bool = { _, _ in true },
         started: @escaping () -> Void = {}, ended: @escaping () -> Void = {}) {
        self.scroll = scroll
        last = scroll.magnification
        tokens = [
            NotificationCenter.default.addObserver(forName: NSScrollView.willStartLiveMagnifyNotification, object: scroll, queue: nil) { [weak self] n in
                MainActor.assumeIsolated { guard let self, mine(n, true) else { return }; self.pinching = true; started() }
            },
            NotificationCenter.default.addObserver(forName: NSScrollView.didEndLiveMagnifyNotification, object: scroll, queue: nil) { [weak self] n in
                MainActor.assumeIsolated { guard let self, mine(n, false) else { return }; self.pinching = false; ended() }
            }]
    }
    isolated deinit { tokens.forEach(NotificationCenter.default.removeObserver) }

    /// The zoom now, if it changed since it was last read or seen, or if PDFKit's scale (`scale`) has not yet taken it.
    func change(scale: CGFloat) -> CGFloat? {
        let z = scroll.magnification
        guard abs(z - scale) > 0.001 || abs(z - last) > 0.001 else { return nil }
        last = z
        return z
    }
    /// A zoom the owner set itself (the diff giving one side's zoom to the other): taken as read.
    func seen() { last = scroll.magnification }
}
