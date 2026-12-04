/* ========================================================= The Mac apps' sidebar pieces, one for Papers, Notes and
   Slides: a list's row, a pinned tag's fold and the search field (a tag's chip is with its colours, TagColours.swift;
   its name's rules TagNames.swift). Each app gives what it shows (the names, the counts, its tag colours) and keeps
   what it does with them (menus, drops, help); these draw and choose, and say to VoiceOver what they show. Papers' own,
   which Slides' copied and Notes rebuilt without buttons (no keyboard or VoiceOver activation), its search without Esc
   or a label. ========================================================= */
import SwiftUI

/* a list's row, drawn by the app in a scroll view of SwiftUI's, not the system's sidebar list: rows 32 apart, the
   chosen one on clear glass inset 10 from the card's sides, icons centred 28 in, names at 46, counts ending 21 from the
   right. Its icon the app's colour's pen in the window in front, pale behind (`pen` for a colour of the caller's;
   `mark`, a pinned tag's own colour, dimmed behind unless `markDims` is off); its name bold while it is the one open;
   its count. Chosen as the mouse goes down, as the Finder's, Mail's and Zotero's sidebars choose: a button acts as it
   is let go, so every list came a click's length late. The button stays, for the keyboard and VoiceOver */
struct SidebarRow: View {
  let symbol: String
  let title: String
  let count: Int
  let chosen: Bool
  var depth = 0
  var mark: Color? = nil
  var markDims = true
  var pen: Color? = nil
  let choose: () -> Void
  @Environment(\.appColour) private var colour
  @Environment(\.controlActiveState) private var state

  var body: some View {
    let lit = state == .key || state == .active
    Button { if !chosen { choose() } } label: {
      HStack(spacing: 8) {
        Image(systemName: symbol).imageScale(.large)
          .foregroundStyle(mark.map { AnyShapeStyle($0.opacity(lit || !markDims ? 1 : 0.5)) }
                           ?? (lit ? AnyShapeStyle(pen ?? colour.pen) : AnyShapeStyle(.tertiary)))
          .frame(width: 20)
        Text(title).fontWeight(chosen ? .semibold : .regular).lineLimit(1)
          .foregroundStyle(lit ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))   /* dimmed behind, as the system's */
        Spacer(minLength: 6)
        if count > 0 {
          Text("\(count)").font(.subheadline).monospacedDigit().foregroundStyle(lit ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tertiary))
        }
      }
      .padding(.leading, 8 + CGFloat(depth) * 16).padding(.trailing, 11)
      .frame(height: 30)
      .background { if chosen { Color.clear.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 8)) } }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in if !chosen { choose() } })
    .padding(.vertical, 1)
    .accessibilityAddTraits(chosen ? .isSelected : [])
  }
}

/* a pinned tag's fold, laid over its row's leading edge: in the card's margin, left of the icon, so the icons stay in
   one column */
struct SidebarFold: View {
  let open: Bool
  let toggle: () -> Void
  var body: some View {
    Button(action: toggle) {
      Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(.tertiary)
        .frame(width: 10, height: 30).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .offset(x: -6)
    .accessibilityLabel(open ? String(localized: "Collapse") : String(localized: "Expand"))
  }
}

/* a search: a field on the same glass as the card's round buttons, 28 high (AppKit's search field draws a bezel of its
   own, which reads as a box beside them); a click anywhere on the glass starts typing, Esc empties it. `find` is handed
   what puts the keys in it, for an app's Find (⌘F) */
struct SearchField: View {
  @Binding var text: String
  let prompt: LocalizedStringResource
  var find: ((@escaping () -> Void) -> Void)? = nil
  @FocusState private var focused: Bool

  var body: some View {
    HStack(spacing: 6) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
      TextField(String(localized: prompt), text: $text).textFieldStyle(.plain).focused($focused)
        .onExitCommand { text = "" }
      if !text.isEmpty {
        Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.accessibilityLabel("Clear Search")
          .buttonStyle(.plain).help("Clear the search")
      }
    }
    .padding(.horizontal, 11)
    .frame(height: Frame.button)
    .contentShape(Capsule())
    .onTapGesture { focused = true }
    .glassEffect(.regular, in: Capsule())
    .onAppear { find?({ focused = true }) }
  }
}
