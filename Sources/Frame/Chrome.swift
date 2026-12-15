/* Text's own part of the window's frame, Notes' and Proof's too; the measures shared are
   mac/CommonUI/Frame/Measures.swift's */
import AppKit
import CoreImage
import SwiftUI

extension Frame {
  static let fold = Animation.smooth(duration: 0.3)   /* the tools opening and folding */
  /* the header's title going up off the card and coming back, the blur with it */
  static let liftSeconds = 0.26, lift = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: liftSeconds)
}

/* the text scrolls on under the card's header, as Papers' tables and note (TableLook.edge); bottom: the room for vim's
   footer */
final class UnderBar: NSScrollView {
  var top: CGFloat = 0 { didSet { inset() } }
  var bottom: CGFloat = 0 { didSet { inset() } }
  /* moved: the step, the distance from the text's top (0 under the header) and whether by hand, inside AppKit's live
     scroll (a swipe with its momentum, the scroller dragged); told by a scroll monitor alone, the title moved only once
     a long swipe had stopped */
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
    /* macOS's own scroll edge, which AppKit gives a scroll view under the window's title bar by itself: a blur near the
       window's buttons, drawn by a BackdropView AppKit lays beside the pocket */
    for v in subviews where ["NSScrollPocket", "BackdropView"].contains(String(describing: type(of: v))) && !v.isHidden { v.isHidden = true }
    HeaderFrost.show(self, height: top, on: top > 0 && shown, lifted: lifted, keepPlace: ProcessInfo.processInfo.systemUptime < slidingUntil)

  }
}
