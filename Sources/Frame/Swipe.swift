/* ========================================================= The two-finger swipe that brings a sidebar and puts it
   away, Capsule Notes', shared with Proof's sidebar. The system's own swipe tracking (NSEvent.trackSwipeEvent, Safari's
   back and forward): the app hands it a trackpad gesture that moves more across than down at its first move, and from
   then on the gesture is the tracking's alone, wherever the pointer goes. A value between stops one apart follows the
   fingers, one stop a swipe, kept between `least` and `most`; after the lift the system's next step says whether it
   completes or goes back, and the rest is the app's, a smooth spring of 0.26 s, quicker than the system's own, with a
   step back (StepBack.swift) as long. Needs "Swipe between pages" on (System Settings, Trackpad), as Safari's does.
   ========================================================= */
import AppKit
import SwiftUI

enum Swipe {
  /* `e` the gesture's first move across; `from` the stop it began at; `set` given each value with the transaction to
     set it in (none while the fingers are down, the spring after the lift) */
  static func follow(_ e: NSEvent, from: CGFloat, least: CGFloat, most: CGFloat, set: @escaping (CGFloat, Transaction) -> Void) {
    /* the way the fingers go, from the event itself (right is more); the amount's size from the system, which locks the
       direction */
    let way: CGFloat = (e.isDirectionInvertedFromDevice ? e.scrollingDeltaX : -e.scrollingDeltaX) > 0 ? 1 : -1
    var lifted: CGFloat? = nil
    e.trackSwipeEvent(options: [.lockDirection, .clampGestureAmount], dampenAmountThresholdMin: -1, max: 1) { amount, phase, done, stop in
      let size = abs(amount)
      if let at = lifted {   /* the first step after the lift: its way decides */
        stop.pointee = true
        let completes = size >= at && size > 0.02
        var t = Transaction(animation: .smooth(duration: 0.26)); t.stepSeconds = 0.26   /* the step back as long */
        set(max(least, min(most, completes ? from + way : from)), t)
        lifted = nil
        return
      }
      if phase.contains(.ended) || phase.contains(.cancelled) { lifted = size }
      let to = max(least, min(most, from + way * size))
      var t = Transaction(); t.disablesAnimations = true
      set(done ? to.rounded() : to, t)
    }
  }
}
