/* ========================================================= Capsule Text: the window's frame, Papers' own as built: the
   desktop blurred under the window and washed with the bar's blue, cards floating on it, a card's header 52 tall with
   round glass buttons and a switch of the same glass, the text running on under it, blurred there. Copied rather than
   shared, as Slides' is: each app is built alone, and they may part as each is refined.
   ========================================================= */
import AppKit
import CoreImage
import SwiftUI

/* macOS 26's geometry for a floating sidebar, every corner concentric (the window's corner is 26): the cards inset 8,
   their corners 18; the outline's card as wide as Papers' sidebar */
enum Frame {
  /* the card's header 44 tall, its line 22 below the card's top, so that a round button of 28 has 8 above it to the
     card's edge, as a Mac toolbar's items have to the window's (Finder on 27.2: 38 tall from 7); asked 2026-11-02: at
     52, the buttons stood 12 from the card's edge and read as low */
  static let inset: CGFloat = 8, radius: CGFloat = 18, button: CGFloat = 28, header: CGFloat = 44
  static let outline: CGFloat = 232
  /* the window's buttons, in the first card's header: the room they take from its leading edge (their middles 26 in
     from the window's corner, a toolbar window's, which is the middle of the card's corner) */
  static let lights: CGFloat = 70
  static let slide = Animation.smooth(duration: 0.32)
  static let fold = Animation.smooth(duration: 0.3)   /* the tools opening and folding */
  /* Capsule Notes' header title going up off the card and coming back, the blur under it with it */
  static let liftSeconds = 0.26, lift = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: liftSeconds)
}

/* Capsule's colour carried by the window: the blur between and under the cards washed with the app's colour, the bar's
   blue unless another is chosen (Colour.swift) */
struct BarWash: View {
  @Environment(\.colorScheme) private var scheme
  @Environment(\.appColour) private var colour
  var body: some View {
    LinearGradient(stops: colour.wash(night: scheme == .dark), startPoint: .topLeading, endPoint: .bottomTrailing).allowsHitTesting(false)
  }
}


/* a round button of the system's glass, 28 across, as Papers' card buttons */
/* a choice of two or more on the same glass as the buttons beside it, as Papers' Info and Note: one capsule, 28 high,
   the one chosen under a pill of glass washed with the app's colour, sliding to it on a spring */
struct GlassSwitch<Choice: Hashable>: View {
  @Binding var chosen: Choice
  let choices: [(Choice, String, String)]   /* the choice, its word, its help */
  /* each choice an SF Symbol, its word the symbol's name, named for VoiceOver by its help without the shortcut: Proof's
     column, four views at its width */
  var symbols = false
  /* choices with news in them, a dot at their top right (Proof's Chat: a reply not yet seen) */
  var dotted: Set<Choice> = []
  @State private var frames: [Choice: CGRect] = [:]
  @Environment(\.accessibilityReduceMotion) private var still
  @Environment(\.appColour) private var colour
  var body: some View {
    HStack(spacing: 2) {
      ForEach(choices, id: \.0) { c in
        Button { chosen = c.0 } label: {
          Group {
            if symbols { Image(systemName: c.1).accessibilityLabel(c.2.replacingOccurrences(of: #"\s*\(.*\)$"#, with: "", options: .regularExpression)) }
            else { Text(c.1) }
          }
            .foregroundStyle(c.0 == chosen ? .primary : .secondary)
            .padding(.horizontal, 12).frame(height: Frame.button - 4)
            .contentShape(Capsule())
          .overlay(alignment: .topTrailing) {   /* news on that choice: a reply unseen (ChatUnread.swift) */
            if dotted.contains(c.0) { Circle().fill(colour.pen).frame(width: 6, height: 6).offset(x: -6, y: 3).allowsHitTesting(false) }
          }
        }
        .buttonStyle(.plain).help(c.2)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("switch")) } action: { frames[c.0] = $0 }
        .accessibilityAddTraits(c.0 == chosen ? .isSelected : [])
      }
    }
    .background(alignment: .topLeading) {
      if let f = frames[chosen] {
        Capsule().fill(.clear)
          .frame(width: f.width, height: f.height)
          .glassEffect(.regular.tint(colour.tone.opacity(0.4)), in: Capsule())
          .offset(x: f.minX, y: f.minY)
          .allowsHitTesting(false)
          .animation(.spring(duration: 0.3, bounce: still ? 0 : 0.2), value: chosen)
      }
    }
    .coordinateSpace(.named("switch"))
    .padding(2)
    .glassEffect(.regular, in: Capsule())
  }
}

/* the text's scroll view under the card's header: the text starts below the header and scrolls on under it, blurred
   there by one Core Image blur with a line under it, shown only while something lies under the header, as Papers'
   tables and note (TableLook.edge); the room below the text's last line for vim's footer */
final class UnderBar: NSScrollView {
  var top: CGFloat = 0 { didSet { inset() } }
  var bottom: CGFloat = 0 { didSet { inset() } }
  /* Capsule Notes: the blur slid up off the card with the header's title, and back down; the scroll as it moves, by how
     much, how far from the top (the text's top, under the header, is 0) and whether by hand: inside AppKit's live
     scroll, a trackpad's swipe with its momentum or the scroller dragged; the pointer come onto the header's line. Text
     the same since 2026-11-28 */
  var lifted = false { didSet { if lifted != oldValue { slide() } } }
  var moved: ((CGFloat, CGFloat, Bool) -> Void)? { didSet { if moved != nil { watch() } } }
  private var live = false, watching = false
  private func watch() {
    guard !watching else { return }
    watching = true
    contentView.postsBoundsChangedNotifications = true
    let center = NotificationCenter.default
    center.addObserver(self, selector: #selector(clipMoved), name: NSView.boundsDidChangeNotification, object: contentView)
    center.addObserver(self, selector: #selector(liveBegan), name: NSScrollView.willStartLiveScrollNotification, object: self)
    center.addObserver(self, selector: #selector(liveEnded), name: NSScrollView.didEndLiveScrollNotification, object: self)
  }
  @objc private func liveBegan() { live = true }
  @objc private func liveEnded() { live = false }
  @objc private func clipMoved() {
    let y = contentView.bounds.minY
    if let was = lastY, y != was { moved?(y - was, y + top, live) }
    lastY = y
  }
  var onTop: (() -> Void)? { didSet { updateTrackingAreas() } }
  private var lastY: CGFloat?, slidingUntil: TimeInterval = 0, topArea: NSTrackingArea?

  func inset() {
    automaticallyAdjustsContentInsets = false
    let i = NSEdgeInsets(top: top, left: 0, bottom: bottom, right: 0)
    if contentInsets.top != i.top || contentInsets.bottom != i.bottom { contentInsets = i; scrollerInsets = i }
    edge()
  }
  override func tile() { super.tile(); edge() }
  override func reflectScrolledClipView(_ c: NSClipView) {
    super.reflectScrolledClipView(c); edge()
  }
  /* the blur under the header: over the text's top, or, lifted, just above the card's edge (the card clips it), sliding
     there with the title */
  private var shown: Bool { HeaderFrost.covered(self, height: top) }
  private func slide() {
    slidingUntil = ProcessInfo.processInfo.systemUptime + Frame.liftSeconds + 0.05
    HeaderFrost.show(self, height: top, on: shown, lifted: lifted, slide: Frame.liftSeconds)
  }
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let a = topArea { removeTrackingArea(a); topArea = nil }
    guard onTop != nil, top > 0 else { return }
    let line = NSRect(x: 0, y: isFlipped ? 0 : bounds.height - top, width: bounds.width, height: top)
    let a = NSTrackingArea(rect: line, options: [.mouseEnteredAndExited, .activeInKeyWindow], owner: self, userInfo: nil)
    addTrackingArea(a); topArea = a
  }
  override func mouseEntered(with e: NSEvent) {
    if let a = topArea, e.trackingArea === a { onTop?() } else { super.mouseEntered(with: e) }
  }

  private func edge() {
    /* macOS's own scroll edge, which AppKit gives a scroll view lying under the window's title bar by itself: a blur
       near the window's buttons with the toolbar folded, drawn by the pocket's BackdropView, which AppKit lays beside
       the pocket in the scroll view; both hidden, as Papers' TableLook.edge hides the pocket */
    for v in subviews where ["NSScrollPocket", "BackdropView"].contains(String(describing: type(of: v))) && !v.isHidden { v.isHidden = true }   /* the pocket, and the blur AppKit lays beside it */
    HeaderFrost.show(self, height: top, on: top > 0 && shown, lifted: lifted, keepPlace: ProcessInfo.processInfo.systemUptime < slidingUntil)

  }
}
