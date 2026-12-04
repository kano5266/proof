/* ========================================================= The Mac apps' frame, shared: what Capsule Text, Capsule
   Papers and Capsule Slides draw alike, compiled into each app by its build.sh as mac/Vim is, so that a fix is made
   once. Each app keeps its own Frame (the card's radius among its values, 18 in all) and what is its own. The card and
   its button alone, so that an app with no editor compiles them; the editor's conflict is ConflictMessage.swift.
   ========================================================= */
import CoreImage
import SwiftUI

/* a card floating on the desktop's blur: a tint of white by day and of black at night, strong where text is read (it
   wants the steadiest ground: a note, a paper's card, a deck's source and page), faint for what lies beside it; a
   bright hairline edge, a light along its top, a soft shadow */
struct Card: ViewModifier {
  var faint = false
  @Environment(\.colorScheme) private var scheme
  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: Frame.radius, style: .continuous)
    let day = scheme == .light, amount = faint ? 0.30 : 0.80
    let ground = day ? Color.white.opacity(amount) : Color(white: 0.11).opacity(amount)
    let top = LinearGradient(colors: [.white.opacity(day ? 0.9 : 0.22), .clear], startPoint: .top, endPoint: .center)
    return content
      .clipShape(shape)
      /* the shadow cast by the ground alone, one rounded shape, not by the whole card: cast by the card, its text and
         edges with it, the window server worked its shape out from everything the card holds, again on every frame a
         card changed size. The look the same but for the text's own shadow, a haze of 1 to 2 in 255 under it that could
         not be seen */
      .background(shape.fill(ground).shadow(color: .black.opacity(day ? 0.10 : 0.30), radius: 16, y: 6))
      .overlay(shape.strokeBorder(Color.white.opacity(day ? 0.7 : 0.14), lineWidth: 0.75))
      /* the light along the top edge: the gradient masked to the border, not stroked with it. A stroke with a gradient
         is drawn by SwiftUI on the CPU, at the card's whole size, on every frame the card changes size; a gradient
         filled and a mask are the GPU's. The same to 1 in 255 */
      .overlay(top.mask(shape.strokeBorder(lineWidth: 1)).allowsHitTesting(false))
  }
}

/* the glass an app's floating buttons and bars take, set once at the root of its views; none, the system's plain glass,
   as every other app */
extension EnvironmentValues {
  @Entry var cardGlass: Glass? = nil
  /* the glass of a button that is on (CardButton's lit), set with cardGlass by an app with glass of its own (Proof's:
     the app colour whole, its label white); none, the system's prominent glass */
  @Entry var onGlass: Glass? = nil
  @Entry var chrome = Chrome()
}

/* the size of a place's floating buttons, set once at its root: in a card 28 (the frame's own, Frame.button: a card
   sits in the window with margins on both sides), at the window's own level the Mac's 36 with symbols of 15 */
struct Chrome: Equatable {
  var size: CGFloat = Frame.button
  var symbol: CGFloat? = nil   // the symbols' size; none, the button's own
  var weight: Font.Weight = .regular   // and their weight
  static let window = Chrome(size: 36, symbol: 15)
}

/* a round glass button on a card's header, Apple's own (its press, hover and hit area the system's); its symbol named
   for VoiceOver, a tint when a button carries a colour. Or a capsule of words (`title`, a symbol after them if given:
   Proof's diff's Previous Build and Hide Diff); `lit`, a button that is on, its whole glass lit, never a chip inside
   it, as Capsule Slides' overview button */
struct CardButton: View {
  var symbol: String? = nil
  var title: LocalizedStringResource? = nil
  var trailing: String? = nil   // a symbol after the title (a menu's chevron)
  let help: LocalizedStringResource
  var name: LocalizedStringResource? = nil
  var tint: Color? = nil
  var small = false   // on an app's glass, a close drawn small, as a field's own parts (Proof's search open: its ×)
  var lit = false
  @Environment(\.cardGlass) private var glass   // an app's own glass, set once at its window's root (Proof's tinted)
  @Environment(\.onGlass) private var chosen   // and its glass while on (lit)
  @Environment(\.chrome) private var chrome   // its size, set once where it sits (a card 28, a window 36)
  @Environment(\.appearsActive) private var active
  let action: () -> Void
  var body: some View {
    /* Apple's glass button, its press, hover and hit area the system's: the symbol given 20 pt, which the button pads 4
       round to come to 28; named for VoiceOver by its label */
    Button(action: action) {
      /* untinted, the glass button's own colour: any style given, even the inherited one, draws brighter */
      /* on an app's lit glass, the label white, as the system's prominent glass draws it (in a window not in use the
         glass's tint drops, and the label stays the text's colour) */
      Group { if let tint { face.foregroundStyle(tint) } else if lit && glass != nil && active { face.foregroundStyle(.white) } else { face } }
    }
    .modifier(CardGlass(glass: glass, chosen: chosen, lit: lit, small: small)).buttonBorderShape(title == nil ? .circle : .capsule).help(Text(help))
    .animation(.easeInOut(duration: 0.2), value: lit)   /* on and off crossfaded, as Slides' overview */
  }
  @ViewBuilder private var face: some View {
    if let title {
      HStack(spacing: 4) {
        Text(title)
        if let trailing { Image(systemName: trailing).font(.system(size: 9, weight: .bold)) }
      }
      .padding(.horizontal, glass == nil ? 0 : 12).frame(height: glass == nil ? nil : chrome.size).contentShape(Capsule())
    } else { label.modifier(Round(size: glass == nil ? nil : chrome.size)) }
  }
  /* on an app's glass, the label the whole circle, which then takes the click: a plain button answers on its label
     alone, and the symbol's box was all a click found; a symbol changed (Proof's search: its magnifying glass into ×)
     replaced as the rail's are */
  private struct Round: ViewModifier {
    let size: CGFloat?
    func body(content: Content) -> some View {
      if let size { content.contentTransition(.symbolEffect(.replace)).frame(width: size, height: size).contentShape(Circle()) } else { content }
    }
  }
  /* the system's glass button; with an app's own glass (Proof's tinted), a plain button on that glass, answering the
     pointer (.interactive), as the app's bars are drawn: the system's glass button ignores the tint of a glass it is
     given, and.tint() turns it into the filled, prominent kind with a white symbol */
  /* on an app's glass: the hover and the press of the app's bars (Proof's BarFill), a circle 4 in, 22 round on a small
     close; the glass a capsule, which 36 by 36 is the circle: a circle's glass and a field's capsule did not morph, the
     glass a circle at once in the field's middle, sliding to the button */
  private struct CardGlass: ViewModifier {
    let glass: Glass?, chosen: Glass?, lit: Bool, small: Bool
    @State private var over = false
    func body(content: Content) -> some View {
      if let glass {
        content.buttonStyle(CardFill(over: over, diameter: small ? 22 : nil)).onHover { over = $0 }
          .glassEffect((lit ? chosen ?? glass : glass).interactive(), in: Capsule())
      } else if lit { content.buttonStyle(.glassProminent) } else { content.buttonStyle(.glass) }
    }
  }
  /* the symbols' size where a place gives one (Chrome.symbol); else nothing set, the button's own as before */
  private struct SymbolSize: ViewModifier {
    let size: CGFloat?
    var weight: Font.Weight = .regular
    var small = false   // a small close: 11 semibold, as a field's own parts
    func body(content: Content) -> some View {
      if small { content.font(.system(size: 11, weight: .semibold)) } else if let size { content.font(.system(size: size, weight: weight)) } else { content }
    }
  }
  private var label: some View {
    Label(name.map { String(localized: $0) } ?? String(localized: help).replacingOccurrences(of: #"\s*\(.*\)$"#, with: "", options: .regularExpression), systemImage: symbol ?? "circle")
      .labelStyle(.iconOnly).modifier(SymbolSize(size: chrome.symbol, weight: chrome.weight, small: small)).frame(width: chrome.size - 8, height: chrome.size - 8)
  }
}

/* on an app's glass, the pointer's fill of a plain button: the text's colour at 9% under the pointer, 16% pressed, a
   capsule 2 in from the button's edge (a circle on a round one, as it was), or a circle of `diameter` (a small close) */
struct CardFill: ButtonStyle {
  let over: Bool
  var diameter: CGFloat? = nil
  var inset: CGFloat = 2   // a group's part: none, its fill its whole room
  var lit: Color? = nil   // a part that is on: filled with this, a little lighter pressed
  func makeBody(configuration c: Configuration) -> some View {
    let fill = lit.map { $0.opacity(c.isPressed ? 0.85 : 1) } ?? Color.primary.opacity(c.isPressed ? 0.16 : over ? 0.09 : 0)
    c.label.background {
      if let diameter { Circle().fill(fill).frame(width: diameter, height: diameter) } else { Capsule().fill(fill).padding(inset) }
    }
  }
}

/* a part of a group's one glass (a step's arrows, a half of Before | Now): a plain button with the pointer's fill, the
   glass the group's; `lit`, a part that is on, filled with `litFill` and its words white; `hovers` false where the
   pointer itself does the work. Capsule Slides' diff bar's parts and Proof's diff's step */
struct CardPart<Label: View>: View {
  var lit = false
  var litFill: Color = .accentColor
  var hovers = true
  let help: LocalizedStringResource
  let action: () -> Void
  @ViewBuilder let label: () -> Label
  @State private var over = false
  @Environment(\.appearsActive) private var active   /* a window not in front: faded, as the system's buttons */
  var body: some View {
    Button(action: action) { label().foregroundStyle(active ? (lit ? AnyShapeStyle(Color.white) : AnyShapeStyle(Color.primary)) : AnyShapeStyle(.tertiary)).contentShape(Capsule()) }
      .buttonStyle(CardFill(over: over && hovers, inset: 0, lit: lit && active ? litFill : nil)).onHover { over = $0 }.help(Text(help))
  }
}

/* ---------- a glass button that opens into a card of its own, in place: the button and the card one glassEffectID in a
   GlassEffectContainer, opened and closed in withAnimation, as WWDC25's "Build a SwiftUI app with the new design"
   shows; and what the Mac needs beyond that, found 2026-11-07: GlassDrop.set($open, on) open or close, the morph's own
   timing GlassDropContainer(open: open) { … } the container, made afresh once each morph back has ended: a click
   landing on the glass while it morphs left a glass of the system's stuck over the button, taking every click after
   (reproduced by clicks half a second apart) card.glassDropCard(open) the card takes no click on its way out
   GlassDropBackdrop(open: $open) in the window's frame, over its cards and under the controls: a click anywhere else
   closes the card, as one outside a menu closes the menu (and does nothing more); Esc too, as Cancel
   ========================================================= */
enum GlassDrop {
  static let morph = Animation.smooth(duration: 0.25)
  static func set(_ open: Binding<Bool>, _ on: Bool) { withAnimation(morph) { open.wrappedValue = on } }
}
struct GlassDropContainer<Content: View>: View {
  let open: Bool
  var spacing: CGFloat = 12
  var settle: Double = 0.4   /* after a close, when the morph back has ended (an app's slowed trial passes its own) */
  @ViewBuilder let content: () -> Content
  @State private var epoch = 0
  var body: some View {
    GlassEffectContainer(spacing: spacing) { content() }
      .id(epoch)
      .onChange(of: open) { _, on in
        guard !on else { return }
        let e = epoch
        DispatchQueue.main.asyncAfter(deadline: .now() + settle) { if epoch == e && !open { epoch += 1 } }
      }
  }
}
extension View {
  func glassDropCard(_ open: Bool) -> some View { allowsHitTesting(open) }
}
struct GlassDropBackdrop: View {
  @Binding var open: Bool
  var body: some View {
    if open {
      Color.clear.contentShape(Rectangle()).onTapGesture { GlassDrop.set($open, false) }
        .background { Button("") { GlassDrop.set($open, false) }.keyboardShortcut(.cancelAction).hidden() }
    }
  }
}

/* ---------- a header's empty part is the window's title bar ---------- The apps' headers lie in the title bar's band
   over a full-size content view, so the window's own title bar never has a press there: a drag moved the window
   (SwiftUI's empty parts let it) but a double press did nothing, and in Proof the page under the header took the press
   (a selection begun, the page scrolled). Each header row lies on a TitleBand, a SwiftUI ground with the title bar's
   behaviour (the way SwiftUI apps give a drawn bar its window's: WindowDragGesture, macOS 15, with a double tap, as
   Nook's and Bridge Commander's fixes did): SwiftUI gives a press on a button to the button and one on the empty part
   to the band. A double press does what the Mac's setting says for a title bar. */
@MainActor enum TitleBar {
  /* Desktop & Dock, "Double-click a window's title bar to": unset is Fill, the default since macOS 15; Fill the
     window's own action where it answers it (`_zoomFill:`, as Chromium's handler asks for it), else Zoom */
  static func doubleClick(_ w: NSWindow?) {
    guard let w else { return }
    switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") ?? "Fill" {
    case "Minimize": w.performMiniaturize(nil)
    case "None": break
    case "Maximize": w.performZoom(nil)
    default:
      let fill = NSSelectorFromString("_zoomFill:")
      if w.responds(to: fill) { w.perform(fill, with: nil) } else { w.performZoom(nil) }
    }
  }
}
struct TitleBand: View {
  var body: some View {
    Color.clear.contentShape(Rectangle())
      .onTapGesture(count: 2) { TitleBar.doubleClick(NSApp.keyWindow) }
      .gesture(WindowDragGesture())
      .allowsWindowActivationEvents(true)
  }
}

/* ---------- in full screen, a titled window's toolbar kept, on no white of the system's ---------- The bar that comes
   down with the menu bar in full screen is a window of its own (NSToolbarFullScreenWindow), out of reach of the
   window's transparent title bar: its title bar background, white, hidden, so a window that keeps its toolbar in full
   screen shows its own wash under it. Given again whenever the app updates while in full screen, since the bar's window
   is made and laid out again as it comes and goes, and at every frame of the system's motion into full screen and out
   (cleared only once in, the deck's bar came down white and then went clear). Once it also narrowed the bar to the
   window's buttons, for Papers' and the Slides library's; they hide their toolbar in full screen now (WindowGround's
   hidesToolbar), as the other apps take theirs away, and the system draws the short strip. */
@MainActor enum FullScreenBar {
  private static var following: NSObjectProtocol?, frames: Timer?, until: TimeInterval = 0
  private static var owners: [() -> NSWindow?] = []
  /// Every full screen of `window` followed, its bar cleared of the system's white and kept whole. Once a window.
  static func watch(_ window: NSWindow) {
    let center = NotificationCenter.default
    center.addObserver(forName: NSWindow.willEnterFullScreenNotification, object: window, queue: .main) { [weak window] _ in
      MainActor.assumeIsolated { follow(true, window: window); motion() }
    }
    center.addObserver(forName: NSWindow.didEnterFullScreenNotification, object: window, queue: .main) { _ in
      MainActor.assumeIsolated { clear() }
    }
    center.addObserver(forName: NSWindow.willExitFullScreenNotification, object: window, queue: .main) { _ in
      MainActor.assumeIsolated { motion() }
    }
    center.addObserver(forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main) { [weak window] _ in
      MainActor.assumeIsolated { follow(false, window: window) }
    }
    if window.styleMask.contains(.fullScreen) { follow(true, window: window) }
  }
  private static func follow(_ on: Bool, window: NSWindow?) {
    owners.removeAll { $0() == nil || $0() === window }
    if on, let window { owners.append({ [weak window] in window }) }
    if owners.isEmpty, let f = following { NotificationCenter.default.removeObserver(f); following = nil }
    guard !owners.isEmpty else { return }
    clear()
    if following == nil {
      following = NotificationCenter.default.addObserver(forName: NSApplication.didUpdateNotification, object: nil, queue: .main) { _ in
        MainActor.assumeIsolated { clear() }
      }
    }
  }
  /* the system's motion into full screen and out: the bar cleared each frame, as it is made and laid out */
  private static func motion() {
    until = ProcessInfo.processInfo.systemUptime + 1.5
    guard frames == nil else { return }
    let t = Timer(timeInterval: 1.0 / 120, repeats: true) { t in
      MainActor.assumeIsolated {
        clear()
        if ProcessInfo.processInfo.systemUptime > until { t.invalidate(); frames = nil }
      }
    }
    RunLoop.main.add(t, forMode: .common)
    frames = t
  }
  /// The options a window hiding its toolbar in full screen gives (an AppKit window's delegate; SwiftUI's say.onHover).
  static let options: NSApplication.PresentationOptions = [.fullScreen, .autoHideToolbar, .autoHideMenuBar, .autoHideDock]
  private static func clear() {
    guard !owners.isEmpty else { return }
    for w in NSApp.windows where String(describing: type(of: w)) == "NSToolbarFullScreenWindow" && w.isOnActiveSpace {
      w.backgroundColor = .clear
      func walk(_ v: NSView) {
        let n = String(describing: type(of: v))
        if (n.hasPrefix("NSTitlebarBackground") || n.hasPrefix("_NSTitlebarDecoration")) && !v.isHidden { v.isHidden = true }
        v.subviews.forEach(walk)
      }
      if let f = w.contentView?.superview { walk(f) }
    }
  }
}

/* ---------- the window's ground, the same in every app ---------- The desktop behind the window, blurred, under the
   wash and the cards; being the window's own first view, it also sets the window up: no title shown, the title bar's
   area (a toolbar window's height, so the window's buttons sit in the first card's corner) given back to the cards,
   which macOS counts as the window's top safe area (SwiftUI stretched a scroll view starting inside it up to the
   window's top, over the cards' headers, where it took their clicks). Given back at each layout, and again into and out
   of full screen, where the toolbar comes and goes with no layout of this view. In full screen the window's own neutral
   ground lies under the wash, since nothing of the desktop is behind it. `titled`: a window with a title and a toolbar
   of the system's: the title shown, the ground under the toolbar too, which keeps its height, nothing given back; its
   full-screen bar kept whole, cleared of the system's white (FullScreenBar). `hidesToolbar`: a window whose toolbar is
   SwiftUI's, its toolbar hidden in full screen and shown again out of it (FullScreenForm), so the window's buttons come
   down in the title bar's own short strip as the system draws and moves them, as Text's, Notes' and Proof's, whose
   window controllers make their own FullScreenForm to be told of the header's form. */
struct WindowGround: NSViewRepresentable {
  var titled = false
  var hidesToolbar = false
  var lowersButtons: CGFloat = 0   /* a SwiftUI window's buttons lowered this much (LowerButtons below): Papers' and Slides' library's 4, 2026-12-02 */
  func makeNSView(context: Context) -> NSVisualEffectView { Ground(titled: titled, hidesToolbar: hidesToolbar, lowersButtons: lowersButtons) }
  func updateNSView(_ v: NSVisualEffectView, context: Context) {}

  final class Ground: NSVisualEffectView {
    private var watching = false
    let titled: Bool, hidesToolbar: Bool, lowersButtons: CGFloat
    private var form: FullScreenForm?
    private var lower: LowerButtons?
    init(titled: Bool, hidesToolbar: Bool, lowersButtons: CGFloat) {
      self.titled = titled; self.hidesToolbar = hidesToolbar; self.lowersButtons = lowersButtons; super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      guard let w = window else { return }
      w.titleVisibility = titled ? .visible : .hidden; w.titlebarAppearsTransparent = true; w.titlebarSeparatorStyle = .none
      if titled { w.styleMask.insert(.fullSizeContentView) }
      state = .active
      ground(full: w.styleMask.contains(.fullScreen))
      guard !watching else { return }
      watching = true
      let center = NotificationCenter.default
      center.addObserver(forName: NSWindow.willEnterFullScreenNotification, object: w, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated { self?.ground(full: true) }
      }
      center.addObserver(forName: NSWindow.willExitFullScreenNotification, object: w, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated { self?.ground(full: false) }
      }
      for n in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
        center.addObserver(forName: n, object: w, queue: .main) { [weak self] _ in
          DispatchQueue.main.async { MainActor.assumeIsolated { self?.giveBack() } }
        }
      }
      if titled { FullScreenBar.watch(w) } else if hidesToolbar { form = FullScreenForm(w) }
      if lowersButtons > 0 { lower = LowerButtons(w, drop: lowersButtons) }
    }
    override func layout() { super.layout(); giveBack() }
    private func giveBack() { if !titled { WindowGround.giveBack(window) } }
    private func ground(full: Bool) {
      material = full ? .windowBackground : .fullScreenUI
      blendingMode = full ? .withinWindow : .behindWindow
    }
  }
  /// The title bar's area given back to the content, as the window's ground does at each layout: at once, for a change
  /// of toolbar that lays nothing out (back from full screen: given back a turn later, the header showed a frame low).
  @MainActor static func giveBack(_ w: NSWindow?) {
    guard let c = w?.contentView else { return }
    let top = -(c.safeAreaInsets.top - c.additionalSafeAreaInsets.top)
    if c.additionalSafeAreaInsets.top != top { c.additionalSafeAreaInsets = NSEdgeInsets(top: top, left: 0, bottom: 0, right: 0) }
  }
}

/* ---------- full screen without the empty toolbar ---------- The empty toolbar is only for the window's buttons'
   height in a window; in full screen it made the bar that comes down with the menu bar as tall as a toolbar, a black
   block round the buttons. With it hidden they come down in the title bar's own short strip, drawn as the system draws
   it, as Ghostty's. Measured in a test window, with the toolbar taken away then: changed once in (changed as the window
   started in, the buttons jumped up before the system's motion); changed back once out (as it started out, they stayed
   at the short strip's 16 by 16, not the toolbar's 26). The header's two forms change outside the system's motion,
   where they can be seen: macOS shows a picture of the window as it goes in and out, so a change made during it is
   never seen moving. In, `changed` told once the window is in; out, the window's buttons hidden while the window comes
   out, and once out `changed` told and the buttons shown after the header has slid out of their way, as the Slides
   deck's toolbar does (recorded frame by frame, the same day). */
@MainActor final class FullScreenForm {
  private weak var window: NSWindow?
  private var watching: [NSObjectProtocol] = []
  /// The header's form: true in full screen. Told inside the header's own animation, the frame's slide (0.32 s smooth).
  static let slide = Animation.smooth(duration: 0.32)
  var changed: (Bool) -> Void = { _ in }
  /// The window's toolbar hidden once in and shown once out, whoever made it: an AppKit window's or SwiftUI's. Taking
  /// an AppKit window's away and making it again once out did the same, measured on Proof's trial copies (the strip 32
  /// tall, the buttons back at 26, the header where it was), so one way.
  init(_ w: NSWindow) {
    window = w
    let center = NotificationCenter.default
    watching.append(center.addObserver(forName: NSWindow.didEnterFullScreenNotification, object: w, queue: .main) { [weak self] _ in
      MainActor.assumeIsolated { self?.entered() }
    })
    watching.append(center.addObserver(forName: NSWindow.willExitFullScreenNotification, object: w, queue: .main) { [weak self] _ in
      MainActor.assumeIsolated { self?.lights(0, seconds: 0) }
    })
    watching.append(center.addObserver(forName: NSWindow.didExitFullScreenNotification, object: w, queue: .main) { [weak self] _ in
      MainActor.assumeIsolated { self?.left() }
    })
  }
  deinit { watching.forEach(NotificationCenter.default.removeObserver) }
  private func entered() {
    window?.toolbar?.isVisible = false
    withAnimation(Self.slide) { changed(true) }
  }
  private func left() {
    guard let w = window else { return }
    w.toolbar?.isVisible = true
    WindowGround.giveBack(w)   // at once: a turn later, the header showed a frame low
    withAnimation(Self.slide) { changed(false) }
    /* the buttons shown once the header has slid out of their way: shown at once, the sidebar's button slid out from
       under them (recorded the same day) */
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.lights(1, seconds: 0.2) }
  }
  private func lights(_ alpha: CGFloat, seconds: Double) {
    guard let w = window else { return }
    let bs = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { w.standardWindowButton($0) }
    if seconds == 0 { bs.forEach { $0.alphaValue = alpha }; return }
    NSAnimationContext.runAnimationGroup { c in c.duration = seconds; bs.forEach { $0.animator().alphaValue = alpha } }
  }
}

/* ---------- the window's buttons moved off AppKit's place, and kept there ---------- In a window, `drop` lower than
   macOS puts them: Text's and Notes' 4, onto the card's header line (their middles 30 below the window's top: the
   card's 8 and the 44-tall header's 22; macOS puts them at 26, where a toolbar's items line up with them, and a header
   in the card on their line crowded the card's top); Papers' and Slides' library's the same 4 since 2026-12-02
   (WindowGround's lowersButtons). Proof's stay at macOS' 26 since 2026-11-28, its header a toolbar's line. Never in
   full screen, where they come down in the title bar's own short strip (FullScreenForm) and are left where macOS puts
   and moves them: moved by us there, the green one lagged the others at every frame of the bar's motion, AppKit laying
   them out at each frame and the green one last. AppKit gives no setting for it: the buttons are moved, and moved again
   each time AppKit lays them out and puts them back (a resize, the window's focus, full screen, the full-screen bar
   showing and hiding), heard as their frames change, as Electron's and Tauri's windows do; and once AppKit has laid out
   the view they stand in, by a view of ours in it, before anything is drawn. That view goes wherever the buttons go:
   into the full-screen bar too. */
@MainActor final class LowerButtons: NSObject {
  private weak var window: NSWindow?
  private let drop: CGFloat
  private var placed: [String: CGFloat] = [:]   /* by the button's kind and the state (in a window, in full screen), the place given it */
  private var busy = false
  private let kinds: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]

  init(_ window: NSWindow, drop: CGFloat = 4) {
    self.drop = drop
    super.init()
    self.window = window
    for k in kinds {
      guard let b = window.standardWindowButton(k) else { continue }
      b.postsFrameChangedNotifications = true
      NotificationCenter.default.addObserver(self, selector: #selector(moved), name: NSView.frameDidChangeNotification, object: b)
    }
    NotificationCenter.default.addObserver(self, selector: #selector(moved), name: NSWindow.didExitFullScreenNotification, object: window)
    NotificationCenter.default.addObserver(self, selector: #selector(moved), name: NSWindow.didEnterFullScreenNotification, object: window)
    NotificationCenter.default.addObserver(self, selector: #selector(placeNow), name: NSWindow.didResizeNotification, object: window)
    place()
  }
  /* a view as large as the one the buttons stand in, under them, drawing nothing and taking no click: its layout
     follows AppKit's of that view, the buttons already put back */
  private final class Watch: NSView {
    weak var owner: LowerButtons?
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() { super.layout(); owner?.place() }
  }
  /* the window the buttons stand in, heard as it resizes and moves, as the window's own: in full screen that is the
     bar's own window, which macOS resizes and moves as it comes and goes and FullScreenBar narrows */
  private var heard: [ObjectIdentifier] = []
  private func watch(_ up: NSView) {
    if let bw = up.window, !heard.contains(ObjectIdentifier(bw)) {
      heard.append(ObjectIdentifier(bw))
      for n in [NSWindow.didResizeNotification, NSWindow.didMoveNotification] {
        NotificationCenter.default.addObserver(self, selector: #selector(placeNow), name: n, object: bw)
      }
    }
    guard !up.subviews.contains(where: { ($0 as? Watch)?.owner === self }) else { return }
    let w = Watch(frame: up.bounds)
    w.autoresizingMask = [.width, .height]
    w.owner = self
    up.addSubview(w, positioned: .below, relativeTo: nil)
  }
  @objc private func placeNow() { place() }

  /* at once, and again a turn later: AppKit lays one button out while another is being moved, a change heard while busy */
  private var queued = false
  @objc private func moved(_ n: Notification) {
    say("heard \(n.name.rawValue) from \(type(of: n.object as AnyObject))")
    /* heard while placing (AppKit laying the others out as one is moved, the green one last): placed again before this
       placing ends, in the same pass, not a turn later */
    if busy { again = true; return }
    place()
    guard !queued else { return }
    queued = true
    DispatchQueue.main.async { [weak self] in self?.queued = false; self?.place() }
  }

  /* CAPSULE_BUTTONS_LOG=1: each placing told on standard error, what it found and what it did */
  private static let log = ProcessInfo.processInfo.environment["CAPSULE_BUTTONS_LOG"] != nil
  private func say(_ s: @autoclosure () -> String) { if Self.log { FileHandle.standardError.write(("buttons: " + s() + "\n").data(using: .utf8)!) } }
  private var again = false
  func place() {
    guard !busy, let w = window else { say(busy ? "busy" : "no window"); return }
    var rounds = 0
    repeat { again = false; placeOnce(w); rounds += 1 } while again && rounds < 4
    if rounds > 1 { say("placed again in the same pass, \(rounds) rounds") }
  }
  private func placeOnce(_ w: NSWindow) {
    let full = w.styleMask.contains(.fullScreen)
    guard !full else { say("left alone in full screen"); return }   /* full screen's short strip: left as macOS puts and moves them */
    let by = drop
    busy = true
    defer { busy = false }
    for k in kinds {
      guard let b = w.standardWindowButton(k), let up = b.superview else { say("no button \(k.rawValue)"); continue }
      watch(up)
      /* by state, not by the view: AppKit carries the same title bar view into the full-screen bar, the buttons at the
         same place in it, which kept by the view read as ours */
      let key = "\(k.rawValue) \(full)", y = b.frame.minY
      if let p = placed[key], abs(y - p) < 0.5 { continue }   /* where we put it */
      let moved = up.isFlipped ? y + by : y - by            /* AppKit's place, moved */
      if abs(moved - y) > 0.01 { b.setFrameOrigin(NSPoint(x: b.frame.minX, y: moved)) }
      placed[key] = moved
      say("\(k.rawValue) in \(type(of: up)) of \(b.window.map { String(describing: type(of: $0)) } ?? "none") (full \(full)): \(y) to \(moved), now \(b.frame.minY)")
    }
  }
}

/* ---------- a file's folder as a title says it ---------- iCloud Drive's own from its top, the home folder as ~, else
   the whole path */
enum FolderName {
  static func of(_ dir: URL) -> String {
    let d = dir.path, home = FileManager.default.homeDirectoryForCurrentUser.path
    let cloud = home + "/Library/Mobile Documents/com~apple~CloudDocs/"
    if d.hasPrefix(cloud) { return String(d.dropFirst(cloud.count)) }
    if d == home { return "~" }
    if d.hasPrefix(home + "/") { return "~/" + d.dropFirst(home.count + 1) }
    return d
  }
}

/* ---------- a file's title in a header, as a native window's title ---------- The name and its folder; under the
   pointer an arrow right after the name when a click opens something. A ⌘-click, a Control-click or a right-click shows
   the path menu, the system's own: AppKit's pop-up path control, the cell the window's title uses
   (NSThemeDocumentButton's pathCellClicked:), the file, its folders, the disk and the Mac, without the control's own
   Choose…. */
struct FileTitleLabel: View {
  let name: String, folder: String
  var arrow = false   // under the pointer, or while what it opened is open
  var body: some View {
    HStack(spacing: 6) {
      HStack(spacing: 4) {
        Text(name).font(.title3.weight(.semibold)).lineLimit(1).fixedSize()
        if arrow {
          Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            .transition(.opacity)
        }
      }
      .layoutPriority(1)   /* the name whole; the folder shortened from its start when the line is short of room */
      if !folder.isEmpty { Text(folder).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head) }
    }
    .contentShape(Rectangle())
  }
}

struct FileTitle: View {
  let name: String, folder: String, url: URL?
  var opens = false   // a plain click opens something (Text's: the system's popover): the arrow under the pointer
  var open = false   // what it opened still open: the arrow stays
  var click: (NSView) -> Void = { _ in }   // a plain click, with the view to hang a popover from
  @State private var over = false
  var body: some View {
    /* never wider than the line gives it: the folder gives way */
    FileTitleLabel(name: name, folder: folder, arrow: opens && (over || open))
      .fixedSize(horizontal: false, vertical: true)
      .overlay(TitleClicks(url: url, hover: { h in withAnimation(.easeOut(duration: 0.15)) { over = h } }, click: click))
  }
}

/* the title's presses, AppKit's: a plain click told, ⌘- or Control-click and right-click the path menu */
struct TitleClicks: NSViewRepresentable {
  let url: URL?
  let hover: (Bool) -> Void
  let click: (NSView) -> Void
  func makeNSView(context: Context) -> ClickView { ClickView() }
  func updateNSView(_ v: ClickView, context: Context) { v.url = url; v.hover = hover; v.click = click }

  final class ClickView: NSView, NSPathControlDelegate {
    var url: URL? { didSet { if url != oldValue { path.url = url } } }
    var hover: (Bool) -> Void = { _ in }
    var click: (NSView) -> Void = { _ in }
    private let path = NSPathControl()
    private var area: NSTrackingArea?
    override init(frame: NSRect) {
      super.init(frame: frame)
      path.pathStyle = .popUp
      path.alphaValue = 0   /* there only for its menu, at the title's place */
      path.delegate = self
      path.target = self; path.action = #selector(chosen)
      path.frame = bounds; path.autoresizingMask = [.width, .height]
      addSubview(path)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ p: NSPoint) -> NSView? { frame.contains(p) ? self : nil }
    override func updateTrackingAreas() {
      super.updateTrackingAreas()
      if let area { removeTrackingArea(area) }
      let a = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
      addTrackingArea(a); area = a
    }
    override func mouseEntered(with e: NSEvent) { hover(true) }
    override func mouseExited(with e: NSEvent) { hover(false) }
    override func mouseDown(with e: NSEvent) {
      if !e.modifierFlags.intersection([.command, .control]).isEmpty { menu() } else { click(self) }
    }
    override func rightMouseDown(with e: NSEvent) { menu() }
    private func menu() { if url != nil { path.performClick(nil) } }
    /* the control's own menu, as the window's title has it: no Choose… and the line after it */
    func pathControl(_ c: NSPathControl, willPopUp menu: NSMenu) {
      while let first = menu.items.first, first.isSeparatorItem || first.representedObject == nil && first.title.hasSuffix("…") { menu.removeItem(first) }
    }
    /* a part chosen: shown in Finder, the file selected, or a folder with what lies in it on the way to the file */
    @objc private func chosen() {
      guard let file = url, let picked = path.clickedPathItem?.url?.standardizedFileURL else { return }
      var child = file.standardizedFileURL
      while child.deletingLastPathComponent().path != picked.path, child.path != "/", child.path != picked.path { child = child.deletingLastPathComponent() }
      NSWorkspace.shared.activateFileViewerSelecting([child.path == picked.path ? picked : child])
      path.url = url   /* the control set to what was picked: back to the file */
    }
  }
}

/* the system's own popover for a document (Name, Tags, Where, the names it suggests), as a native window's title shows
   it, hung from a view of ours with the title hidden: AppKit's NSTitlebarPopoverViewController, unpublished, given the
   document as its data source, its remote view prepared and then shown in a popover under the name. Found by listing
   AppKit's classes on macOS 27; a macOS without it (or that refuses it) gets the app's own menu (Text's). A transient
   popover closes at the press outside it, before the click lands: a click on the title while it was open closed it and
   opened it again, so a click in the moment after it closed is taken as the click that closed it. */
@MainActor enum SystemTitle {
  static var available: Bool { NSClassFromString("NSTitlebarPopoverViewController") != nil }
  private static var shown: NSPopover?, closedAt: TimeInterval = 0
  static func show(_ doc: NSDocument, from view: NSView, closed: @escaping () -> Void = {}) -> Bool {
    if let p = shown, p.isShown { p.close(); return true }
    if ProcessInfo.processInfo.systemUptime - closedAt < 0.3 { return true }
    let initialise = NSSelectorFromString("initWithDataSource:"), prepare = NSSelectorFromString("prepareViewThenContinue:")
    guard let cls = NSClassFromString("NSTitlebarPopoverViewController") as? NSViewController.Type,
          let made = cls.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue() as? NSObject, made.responds(to: initialise),
          let vc = made.perform(initialise, with: doc)?.takeUnretainedValue() as? NSViewController, vc.responds(to: prepare) else { return false }
    let present: @convention(block) () -> Void = { [weak view] in
      DispatchQueue.main.async {
        guard let view, view.window != nil else { return }
        shown?.close()
        let p = NSPopover(); p.contentViewController = vc; p.behavior = .transient
        p.show(relativeTo: view.bounds, of: view, preferredEdge: view.isFlipped ? .maxY : .minY)   /* under the name */
        shown = p
        /* the moment it starts to close (the press outside it), not once its fading is done, which can come after the
           click on the title has landed */
        var closing: NSObjectProtocol?, watch: NSObjectProtocol?
        closing = NotificationCenter.default.addObserver(forName: NSPopover.willCloseNotification, object: p, queue: nil) { _ in
          if let closing { NotificationCenter.default.removeObserver(closing) }
          MainActor.assumeIsolated { closedAt = ProcessInfo.processInfo.systemUptime }
        }
        watch = NotificationCenter.default.addObserver(forName: NSPopover.didCloseNotification, object: p, queue: .main) { _ in
          if let watch { NotificationCenter.default.removeObserver(watch) }
          MainActor.assumeIsolated { if shown === p { shown = nil } }
          closed()
        }
      }
    }
    _ = vc.perform(prepare, with: present)
    return true
  }
}

/* ---------- a header's title going away as the page scrolls down, and back ---------- Scrolled down 10 points in one
   way, past the header's height, and it goes; up 40 in one way, or at the top, and it is back; only a scroll by hand
   counts (a trackpad's or a mouse's, the keys': not a jump). The pointer come onto the header's line brings it back too
   (each app's own watch). */
struct TitleLift {
  private var way: CGFloat = 0, run: CGFloat = 0
  /// What the title should do after a scroll of `dy` (down positive), `down` from the top: away (true), back (false),
  /// or nothing (nil).
  mutating func scrolled(_ dy: CGFloat, down: CGFloat, hand: Bool, header: CGFloat) -> Bool? {
    if down <= 0.5 { return false }
    guard hand, dy != 0 else { return nil }
    let k: CGFloat = dy > 0 ? 1 : -1
    if k != way { way = k; run = 0 }
    run += abs(dy)
    if k > 0, run >= 10, down > header { return true }
    if k < 0, run >= 40 { return false }
    return nil
  }
}

/* ---------- what lies under a card's header blurred, the same in every app ---------- One Core Image blur of what lies
   under the header and a line under it, over a scroll view's top, shown only while something lies under it. Laid over
   the content, from edge to edge. Lifted, it lies just above the scroll view's top edge, gone with a header's title.
   None of macOS's own scroll edge effect, which draws its blurs in one capture group the window's scroll views share. */
@MainActor enum HeaderFrost {
  private static let bandID = NSUserInterfaceItemIdentifier("capsule.frost.band"), ruleID = NSUserInterfaceItemIdentifier("capsule.frost.rule")
  private final class Rule: NSView { override func draw(_ r: NSRect) { NSColor.separatorColor.setFill(); bounds.fill() } }
  /// The band and its line, made once for `sv`, laid over its content.
  static func parts(_ sv: NSScrollView) -> (band: NSView, rule: NSView) {
    let b = sv.subviews.first { $0.identifier == bandID } ?? {
      let v = NSView(); v.identifier = bandID
      v.wantsLayer = true; v.layerUsesCoreImageFilters = true
      v.layer?.backgroundFilters = [CIFilter(name: "CIGaussianBlur", parameters: [kCIInputRadiusKey: 8])].compactMap { $0 }
      v.layer?.masksToBounds = true   /* the blur kept to the band, not spread onto what lies below it */
      v.alphaValue = 0
      sv.addSubview(v, positioned: .above, relativeTo: sv.contentView)
      return v
    }()
    let r = sv.subviews.first { $0.identifier == ruleID } ?? {
      let v = Rule(); v.identifier = ruleID; v.alphaValue = 0
      sv.addSubview(v, positioned: .above, relativeTo: b)
      return v
    }()
    return (b, r)
  }
  /// Where they lie: over the scroll view's top `height`; lifted, just above its top edge.
  static func frames(_ sv: NSScrollView, height: CGFloat, lifted: Bool) -> (NSRect, NSRect) {
    let lift: CGFloat = lifted ? height + 1 : 0, w = sv.bounds.width
    let y = sv.isFlipped ? -lift : sv.bounds.height - height + lift
    return (NSRect(x: 0, y: y, width: w, height: height), NSRect(x: 0, y: sv.isFlipped ? y + height - 1 : y, width: w, height: 1))
  }
  /// Something lies under the header: the content scrolled past its top (a few points' slack: a view may rest a margin
  /// short of its inset).
  static func covered(_ sv: NSScrollView, height: CGFloat) -> Bool { sv.contentView.bounds.minY > -height + 8 }
  /// Shown or not, placed; `slide` (seconds) moves a change of place; `keepPlace` leaves the place as it is (a slide
  /// under way).
  static func show(_ sv: NSScrollView, height: CGFloat, on: Bool, lifted: Bool = false, slide: TimeInterval = 0, keepPlace: Bool = false) {
    let (b, r) = parts(sv)
    /* the scroll bar over the blur, never under it: AppKit adds its scrollers after the band at times */
    if let s = sv.verticalScroller, let i = sv.subviews.firstIndex(of: s), let j = sv.subviews.firstIndex(of: b), i < j {
      sv.addSubview(b, positioned: .below, relativeTo: s); sv.addSubview(r, positioned: .above, relativeTo: b)
    }
    guard height > 0 else { b.alphaValue = 0; r.alphaValue = 0; return }
    let (f, l) = frames(sv, height: height, lifted: lifted)
    if !keepPlace, b.frame != f {
      if slide > 0 {
        sv.clipsToBounds = true
        NSAnimationContext.runAnimationGroup { c in
          c.duration = slide; c.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
          b.animator().frame = f; r.animator().frame = l
        }
      } else { b.frame = f; r.frame = l }
    }
    let a: CGFloat = on ? 1 : 0   /* at once, not faded */
    if b.alphaValue != a { b.alphaValue = a; r.alphaValue = a }
  }
}

/* ---------- the app's colour changed, for AppKit pieces that keep it drawn ---------- SwiftUI follows Settings' Colour
   by its @AppStorage; an AppKit view reads the colour when it draws and kept the old one until it happened to draw
   again. Its key watched alone (key-value observed, not every setting written), so the act runs only when the colour
   changes, from Settings or from outside the app; held for as long as the observation returned is kept */
extension UserDefaults {
  @objc dynamic var colour: String? { string(forKey: "colour") }
}
enum AppColourChanges {
  static func watch(_ act: @escaping @MainActor () -> Void) -> NSKeyValueObservation {
    UserDefaults.standard.observe(\.colour) { _, _ in DispatchQueue.main.async { MainActor.assumeIsolated { act() } } }
  }
}
