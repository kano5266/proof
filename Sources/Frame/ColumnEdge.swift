/* ========================================================= The edge of a column whose width is dragged, the Capsule
   Mac apps'. The gap beside the column is the handle: the column-resize pointer over it, a grab bar in its middle under
   the pointer and while dragged; dragged, the column's width between `least` and `most`, what is beside it taking the
   rest; double-clicked, the standard width again. ========================================================= */
import SwiftUI

struct ColumnEdge: View {
  enum Side { case leading, trailing }   // the column's side the gap is on: Notes' list and Proof's column trailing, Papers' card leading
  let side: Side
  let width: CGFloat   // the column's width as shown
  let least: CGFloat, most: CGFloat, standard: CGFloat
  let set: (CGFloat) -> Void
  var ended: () -> Void = {}   // the drag let go
  var reset: () -> Void = {}   // the standard width given back, after the double-click
  @State private var lit: Bool
  @State private var from: CGFloat?

  init(side: Side, width: CGFloat, least: CGFloat, most: CGFloat, standard: CGFloat, lit: Bool = false,
       set: @escaping (CGFloat) -> Void, ended: @escaping () -> Void = {}, reset: @escaping () -> Void = {}) {
    self.side = side; self.width = width; self.least = least; self.most = most; self.standard = standard
    self.set = set; self.ended = ended; self.reset = reset
    _lit = State(initialValue: lit)   /* the grab bar shown from the start: for a look */
  }

  var body: some View {
    let w = Frame.inset + 6, way: CGFloat = side == .trailing ? 1 : -1
    ZStack {
      Color.clear
      Capsule().fill(.secondary).frame(width: 4, height: 36).opacity(lit || from != nil ? 0.7 : 0)
        .animation(.easeOut(duration: 0.15), value: lit || from != nil)
    }
    .frame(width: w)
    .contentShape(Rectangle())
    .offset(x: way * (Frame.inset / 2 + w / 2))   /* its middle at the gap's middle, half the gap past the column's edge */
    .pointerStyle(.columnResize)
    .onHover { lit = $0 }
    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
      .onChanged { g in
        let start = from ?? width
        from = start
        set(min(most, max(least, start + way * g.translation.width)))
      }
      .onEnded { _ in from = nil; ended() })
    .onTapGesture(count: 2) { withAnimation(.smooth(duration: 0.25)) { set(standard) }; reset() }
    .help("Drag to resize. Double-click to reset.")
  }
}
