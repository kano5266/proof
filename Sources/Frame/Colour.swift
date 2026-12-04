/* ========================================================= The app's colour: one of Capsule's palette, chosen in
   Settings, each app its own so that the apps can be told apart. It is the frame's alone: the window's wash, the rows
   chosen, a right-click's ring, a chosen switch, the rings a drag is held in; a note's own marks keep the bar's blue
   (they are the note's look). Copied into Papers and Slides, as Chrome.swift is: each app is built alone.
   ========================================================= */
import AppKit
import SwiftUI

enum AppColour: String, CaseIterable, Identifiable {
  case blue, lavender, pink, butter, mint, aqua, sky
  var id: String { rawValue }
  var name: String {
    switch self {
    case .blue: String(localized: "Blue", comment: "the app's colour"); case .lavender: String(localized: "Lavender"); case .pink: String(localized: "Pink")
    case .butter: String(localized: "Butter"); case .mint: String(localized: "Mint"); case .aqua: String(localized: "Aqua"); case .sky: String(localized: "Sky")
    }
  }

  /* the one chosen, under the key Settings writes it by */
  static func chosen(_ key: String = "colour") -> AppColour { AppColour(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .blue }

  /* each colour's tone by day (its wash, its rows chosen, its circle in Settings: its hue in OKLCH at a lightness set
     by hand, since a yellow at the blue's lightness is olive), its wash's three stops at night (the blue's lightness
     and chroma, the hue turned: night N1, a dark butter brown as tokens.css's night butter is), its pen by day and at
     night (tokens.css: the bar itself for the blue), and how strongly its rows chosen are laid by day (the blue's 22 %,
     more as the tone is lighter, by the square root of how much) */
  private var spec: (tone: Int, night: [Int], pen: Int, penNight: Int, rows: CGFloat) {
    switch self {
    case .blue:     return (0x6f86dd, [0x3c4a8c, 0x282e5a, 0x323c78], 0x6f86dd, 0x6f86dd, 0.22)
    case .lavender: return (0x9478d7, [0x574185, 0x382a57, 0x483572], 0x5f3df5, 0x7f64f7, 0.22)
    case .pink:     return (0xe380a9, [0x7d3253, 0x512136, 0x6a2745], 0xf53d81, 0xf7649a, 0.249)
    case .butter:   return (0xeebb58, [0x6d4802, 0x482e00, 0x5b3b01], 0xc2780a, 0xf7d964, 0.311)
    case .mint:     return (0x6dc799, [0x00603d, 0x013f27, 0x005032], 0x089b45, 0x64f7a1, 0.269)
    case .aqua:     return (0x50bebe, [0x005656, 0x004040, 0x004c4c], 0x08968f, 0x64f7ef, 0.258)   /* the night Slides' posters had */
    case .sky:      return (0x86beee, [0x025487, 0x063758, 0x004672], 0x2a88f4, 0x64a9f7, 0.281)
    }
  }

  private static func rgb(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
  }
  private static func dynamic(_ make: @escaping (Bool) -> NSColor) -> NSColor {
    NSColor(name: nil) { a in make(a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua) }
  }

  /* the tone, in the circle Settings shows and a chosen switch's glass */
  var tone: Color { Color(nsColor: toneNS) }
  var toneNS: NSColor { Self.rgb(spec.tone) }
  /* the pen, for a ring: a right-click's, a drag's */
  func pen(night: Bool) -> NSColor { Self.rgb(night ? spec.penNight : spec.pen) }
  var pen: Color { let s = self; return Color(nsColor: Self.dynamic { s.pen(night: $0) }) }
  /* the fill under the rows chosen: the tone, 32 % at night as the blue's */
  func rows(night: Bool) -> NSColor { Self.rgb(spec.tone, night ? 0.32 : spec.rows) }
  var rows: Color { let s = self; return Color(nsColor: Self.dynamic { s.rows(night: $0) }) }
  /* the wash's three stops for a layer (Proof's diff, a wash of each side's own): the same colours and places as wash() */
  func washColours(night: Bool) -> [(NSColor, CGFloat)] {
    let s = spec
    return night ? zip(s.night, [(0.84, 0.0), (0.68, 0.6), (0.80, 1.0)]).map { (Self.rgb($0, CGFloat($1.0)), CGFloat($1.1)) }
                 : [(0.60, 0.0), (0.28, 0.6), (0.44, 1.0)].map { (Self.rgb(s.tone, CGFloat($0.0)), CGFloat($0.1)) }
  }
  /* the window's wash, BarWash's three stops: the tone at 60, 28 and 44 % by day, the night's own stops at 84, 68, 80 % */
  func wash(night: Bool) -> [Gradient.Stop] {
    let s = spec
    return night
      ? zip(s.night, [(0.84, 0.0), (0.68, 0.6), (0.80, 1.0)]).map { .init(color: Color(nsColor: Self.rgb($0, CGFloat($1.0))), location: $1.1) }
      : [(0.60, 0.0), (0.28, 0.6), (0.44, 1.0)].map { .init(color: Color(nsColor: Self.rgb(s.tone, CGFloat($0.0))), location: $0.1) }
  }
}

/* the app's colour as the window's views read it, set once at the window's root */
extension EnvironmentValues {
  @Entry var appColour: AppColour = .blue
}

/* Settings' row: the palette as circles, the one chosen ringed in its pen, its name under them */
struct ColourPicker: View {
  let title: LocalizedStringResource
  @Binding var colour: String
  var body: some View {
    let chosen = AppColour(rawValue: colour) ?? .blue
    LabeledContent(String(localized: title)) {
      VStack(alignment: .trailing, spacing: 2) {
        HStack(spacing: 1) {
          ForEach(AppColour.allCases) { c in
            Button { colour = c.rawValue } label: {
              Circle().fill(c.tone).overlay(Circle().strokeBorder(.black.opacity(0.18), lineWidth: 0.5))
                .frame(width: 18, height: 18).padding(4)
                .overlay { if c == chosen { Circle().strokeBorder(c.pen, lineWidth: 2) } }
                .contentShape(Circle())
            }
            .buttonStyle(.plain).help(c.name).accessibilityLabel(c.name)
            .accessibilityAddTraits(c == chosen ? .isSelected : [])
          }
        }
        Text(chosen.name).font(.caption).foregroundStyle(.secondary)
      }
    }
  }
}
