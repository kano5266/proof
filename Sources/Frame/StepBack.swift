/* ========================================================= Capsule Notes: the note stepped back while the sidebar is
   out, by the compositor; Proof's page too, under its sidebar, so it is the frame's. The note's card, in a view of its
   own, is scaled by a transform on that view's layer, and Core Animation moves it: SwiftUI's scaleEffect, and any
   transform set a frame at a time, made AppKit render the text again at each new scale (the text view's layer given a
   contentsScale of 1.96, 1.94 for the transform above it), so a slide with a long note scrolled ran at half rate.
   AppKit sees only where the step ends, so the text is rendered once, at that scale, and the frames between are the
   render server's, the layers scaled as they are drawn. A click's slide is a spring, SwiftUI's own
   (Frame.slide,.smooth: a spring of no bounce, which Core Animation has as
   CASpringAnimation(perceptualDuration:bounce:)); a swipe's fingers are followed by the same step held paused at their
   place, and its finish after the lift is the spring again, of the swipe's length (stepSeconds).
   ========================================================= */
import SwiftUI
import AppKit
import QuartzCore

/* how long a step animated by this change takes: a click's slide by default, a swipe's finish shorter */
struct StepSeconds: TransactionKey { static let defaultValue: Double = 0.32 }
extension Transaction {
  var stepSeconds: Double {
    get { self[StepSeconds.self] }
    set { self[StepSeconds.self] = newValue }
  }
}

/* the content at `scale` about its centre, the scale moved by Core Animation */
struct StepBack<Content: View>: NSViewRepresentable {
  var scale: CGFloat
  @ViewBuilder let content: () -> Content
  func makeNSView(context: Context) -> StepBackHost {
    let v = StepBackHost()
    let h = NSHostingView(rootView: content())
    h.sizingOptions = []
    h.frame = v.bounds; h.autoresizingMask = [.width, .height]
    v.addSubview(h)
    return v
  }
  func updateNSView(_ v: StepBackHost, context: Context) {
    v.step(to: scale, seconds: context.transaction.animation == nil ? nil : context.transaction.stepSeconds)
  }
}

final class StepBackHost: NSView {
  /* the step's far end, and how far a value is along it (0 the note at its size, 1 stepped back whole) */
  static let back: CGFloat = 0.97
  private func along(_ s: CGFloat) -> Double { Double(max(0, min(1, (1 - s) / (1 - Self.back)))) }

  override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true }
  required init?(coder: NSCoder) { fatalError("made in code") }

  private var scale: CGFloat = 1        /* where the step is going, or is */
  private var following = false         /* a swipe's fingers followed: the step held paused at their place */

  private func transform(_ s: CGFloat) -> CATransform3D {
    let cx = bounds.midX, cy = bounds.midY
    return CATransform3DTranslate(CATransform3DScale(CATransform3DMakeTranslation(cx, cy, 0), s, s, 1), -cx, -cy, 0)
  }
  private func put(_ t: CATransform3D) {
    CATransaction.begin(); CATransaction.setDisableActions(true); layer?.sublayerTransform = t; CATransaction.commit()
  }
  /* a new size (the note maximized, the window resized): the transform about the new centre, unless a step is moving */
  override func layout() {
    super.layout()
    if layer?.animationKeys()?.isEmpty ?? true { put(transform(following ? Self.back : scale)) }
  }

  /* to `s`: in `seconds` as a spring; with none, at once (a change not animated), or, between the ends or during a
     swipe, the step held paused at that place, its layers given the far end's scale once */
  func step(to s: CGFloat, seconds: Double?) {
    guard let l = layer else { scale = s; return }
    if let seconds {
      guard s != scale || following else { return }
      let from = l.presentation()?.sublayerTransform ?? l.sublayerTransform
      l.removeAnimation(forKey: "follow"); following = false
      scale = s
      put(transform(s))
      let a = CASpringAnimation(perceptualDuration: seconds, bounce: 0)
      a.keyPath = "sublayerTransform"
      a.fromValue = NSValue(caTransform3D: from); a.toValue = NSValue(caTransform3D: transform(s))
      a.duration = a.settlingDuration
      l.add(a, forKey: "step")
      return
    }
    let atEnd = s >= 1 || s <= Self.back
    if atEnd && !following {   /* not animated, and nothing to follow: at once */
      guard s != scale else { return }
      l.removeAnimation(forKey: "step"); scale = s; put(transform(s)); return
    }
    if atEnd && following && abs(s - scale) < 0.0001 { return }
    if !following {
      following = true
      l.removeAnimation(forKey: "step")
      put(transform(Self.back))   /* what AppKit sees: the far end, the text rendered once at its scale */
    }
    scale = s
    let a = CABasicAnimation(keyPath: "sublayerTransform")
    a.fromValue = NSValue(caTransform3D: transform(1)); a.toValue = NSValue(caTransform3D: transform(Self.back))
    a.duration = 1; a.speed = 0; a.timeOffset = along(s)
    a.fillMode = .both; a.isRemovedOnCompletion = false
    l.add(a, forKey: "follow")
    /* a swipe that stays at an end with no animated finish: the step put there once the fingers have rested, the text
       rendered at that scale */
    held += 1
    if atEnd { let k = held; DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.settle(k) } }
  }
  private var held = 0   /* the changes followed, so that a settle waits for the last */
  private func settle(_ k: Int) {
    guard k == held, following, let l = layer, scale >= 1 || scale <= Self.back else { return }
    l.removeAnimation(forKey: "follow"); following = false
    put(transform(scale))
  }
}
