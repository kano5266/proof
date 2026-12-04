/* ========================================================= A chosen row of an AppKit table on glass, as Papers' tables
   draw it: the system's solid highlight off, and under the chosen row a pill of the system's glass washed with the
   app's colour, half clear, its text keeping its own colours; 8 round, 10 in from the row's sides and 1 from its top
   and bottom, where the system drew its highlight. Shared with Proof's sidebar lists, so the chosen row is the same
   glass in every Capsule Mac app. ========================================================= */
import AppKit

enum GlassRow {
  static let pill = NSUserInterfaceItemIdentifier("capsule.chosen")
  /* the app's colour at 40 %, the wash of a chosen row */
  static var tint: NSColor { AppColour.chosen().toneNS.withAlphaComponent(0.4) }

  /* every pill made, so that Settings' Colour changed re-tints the chosen rows at once: the tint was set only as a row
     was chosen or laid out, and a chosen row kept the old colour until another was chosen. The colour's key watched
     alone (key-value observed), not every setting written: it wakes only when the colour changes, from Settings or from
     outside the app */
  nonisolated(unsafe) private static let pills = NSHashTable<NSView>.weakObjects()
  nonisolated(unsafe) private static var watching: NSKeyValueObservation?
  private static func watch() {
    guard watching == nil else { return }
    watching = AppColourChanges.watch {   /* Frame.swift's */
      let t = tint
      for case let g as NSGlassEffectView in pills.allObjects where !g.isHidden && g.tintColor != nil { g.tintColor = t }   /* none: a row a drag left behind keeps none */
    }
  }

  /* the shown pills' tints, as hex with alpha, for a check (Proof's `check pills`) */
  static var shownTints: [String] {
    pills.allObjects.compactMap { $0 as? NSGlassEffectView }.filter { !$0.isHidden }.map { g in
      guard let c = g.tintColor?.usingColorSpace(.sRGB) else { return "none" }
      return String(format: "#%02X%02X%02X@%.2f", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255), c.alphaComponent)
    }
  }

  /* the row's pill shown while it is chosen, hidden when not; `tint` none for a row a drag has left behind */
  static func show(_ row: NSTableRowView, tint: NSColor?) {
    let glass = row.subviews.first { $0.identifier == pill }
    guard row.isSelected else { glass?.isHidden = true; return }
    let g = glass ?? {
      let g = NSGlassEffectView()
      g.identifier = pill
      g.cornerRadius = 8
      g.autoresizingMask = [.width, .height]
      row.addSubview(g, positioned: .below, relativeTo: nil)
      pills.add(g); watch()
      return g
    }()
    g.frame = row.bounds.insetBy(dx: 10, dy: 1)
    (g as? NSGlassEffectView)?.tintColor = tint
    g.isHidden = false
  }
}

/* a row view keeping its pill, for a table whose rows the app makes itself (its delegate's rowViewForRow); Papers'
   tables are SwiftUI's, their row views reached by TableLook.hook instead. The table's own highlight is to be off
   (selectionHighlightStyle.none) */
final class GlassRowView: NSTableRowView {
  /* washed with the app's colour while its list has the keys (emphasized, as AppKit says of a table that is first
     responder in the key window), clear glass when the keys are elsewhere, as the system's own selection turns grey */
  private var wash: NSColor? { isEmphasized ? GlassRow.tint : nil }
  override var isSelected: Bool { didSet { GlassRow.show(self, tint: wash) } }
  override var isEmphasized: Bool { didSet { GlassRow.show(self, tint: wash) } }
  override func layout() { super.layout(); GlassRow.show(self, tint: wash) }
}
