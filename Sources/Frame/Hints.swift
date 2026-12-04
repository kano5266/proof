/* =========================================================
   Labels to press with the keys. The palette runs a command and vim writes the text; what the keys could not do was reach a thing
   on the screen: a row, a tab, a chip, a button on a card, a task in a note. f where no text has the keys, ⌥F anywhere
   (f is vim's in a text), puts a label of a letter or two on each thing the window can press; typing a label presses it,
   as a click would; Backspace takes a letter back, Esc or ⌥F leaves, a click or the window losing the keys too; ⇧ held
   on the last letter takes a row's second action.

   The look: a capsule of the system's clear glass in the app's colour, the colour a chosen row wears, coloured glass
, its letters semibold;
   at its target's top-left corner (HintsView.place). Drawn inside the window, over its content: glass in a window of its
   own over it only blurs what is behind, where in the same window it bends what is under it, as Liquid Glass does.

   What can be pressed is found in the window's own accessibility tree, from inside, as the outside tools find it in any
   app:
     - SwiftUI makes its elements only for an assistive client; AXEnhancedUserInterface set on the app asks for them, at
       once (8 ms on a test window), and is put back after the walk, as JUMP puts it back on a browser.
     - SwiftUI's elements implement the accessibility methods without declaring the protocol, and an NSHostingView lists
       its own children only through the old interface: so each element is asked by its methods' names, and its
       children through both interfaces.
     - a target is a control by its role (JUMP's list: buttons, checkboxes, radio buttons and tabs, pop-ups, links,
       sliders, text fields), never the window's own buttons, a scroll bar's parts or what is disabled; a row only when
       nothing in it is a target (Vimac's rule), chosen as a click chooses it; what lies outside a scroll area's view
       or the window is passed over; one target a place (a segmented control lists its segments twice).
     - what the tree does not hold, an app gives itself (`sources`): Notes a note's task boxes.
   Pressing: an element's press (accessibilityPerformPress), a row selected, a field given the keys; with none of these,
   a click sent to the window at the place, the pointer never moved.
   ========================================================= */
import AppKit
import SwiftUI

@MainActor final class Hints: NSObject {
  static let shared = Hints()

  /// A thing a label presses: where it is on the screen (AppKit's coordinates) and what pressing it does.
  struct Target {
    enum Kind { case control, row, link, field }
    let frame: NSRect
    let kind: Kind
    var name = ""   /* what the tree calls it, for a trial's report */
    let press: (_ shifted: Bool) -> Void
  }

  /// What an app adds that the accessibility tree does not hold, asked of each view the walk meets (a note's text: its
  /// task boxes). Nil: nothing of its own; the view's tree is walked as usual.
  var sources: [(NSView) -> [Target]?] = []
  /// What an app adds once a window, as the labels open, from its own knowledge, not a view's (Proof: the PDF's links
  /// on the pages shown, which the tree does not hold); with these, all are put in reading order again.
  var windowSources: [(NSWindow) -> [Target]] = []
  /// A row's second action, ⇧ held on the label's last letter, in place of choosing it: given the list and the row's
  /// index.
  var shifted: ((NSTableView, Int) -> Void)?
  /// What a row stands for, asked as its label is drawn: given the list and the row's index then, where that thing is
  /// at the press. None: the row's index as it was.
  var follow: ((NSTableView, Int) -> () -> Int?)?
  /// The label's ground: the app's colour, its tone (AppColour.toneNS).
  var tone: () -> NSColor = { NSColor(srgbRed: 0x6f / 255.0, green: 0x86 / 255.0, blue: 0xdd / 255.0, alpha: 1) }
  /// The label's ground for a window, when an app's windows differ.
  var toneFor: ((NSWindow) -> NSColor)?

  /* Vimium's alphabet, the home row first */
  static let alphabet = Array("sadfjklewcmpgh")

  private var window: NSWindow?
  private var view: HintsView?
  private var targets: [(label: String, target: Target)] = []
  private var typed = ""
  private var keys: Any?, mice: Any?
  private var watching: [NSObjectProtocol] = []
  var isOpen: Bool { view != nil }

  /* ---------- the keys ---------- */

  /// Whether the labels are on, on unless turned off.
  static let setting = "keyboardLabels"
  static var enabled: Bool { UserDefaults.standard.object(forKey: setting) as? Bool ?? true }
  /// Whether bare f opens the labels (⌥F always does): an app with single-letter keys of its own may switch them off
  /// together (Proof's Vim keys).
  var bareKey: () -> Bool = { true }

  /// The registry's command: ⌥F in View, beside the palette; greyed while the labels are off.
  static let command = AppCommands.Command(id: "view.hints", title: "Click with Keyboard", key: "f", mods: [.option], palette: false, menu: "View",
                                           when: { Hints.enabled }, run: { _ in Hints.shared.toggle() })

  /// Bare f where no text has the keys, and ⌥F anywhere: both taken before the window's views. A menu's key with no ⌘
  /// is matched only once the view with the keys has let it go, and a text never lets ⌥F go (it types ƒ, or vim takes
  /// it), so the menu's ⌥F alone never reached the labels from inside a note.
  func install() {
    _ = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
      guard let self, !self.isOpen, Self.enabled, e.charactersIgnoringModifiers?.lowercased() == "f",
            let w = e.window, w === NSApp.keyWindow, Self.canOpen(over: w) else { return e }
      let mods = e.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
      /* bare f not on a web page either, whose own keys it is */
      guard mods == [.option] || (mods.isEmpty && self.bareKey() && !(w.firstResponder is NSText) && !Self.onWebPage(w.firstResponder)) else { return e }
      self.open(over: w)
      return nil
    }
  }
  private static func onWebPage(_ r: NSResponder?) -> Bool {
    guard let web = NSClassFromString("WKWebView") else { return false }
    var v = r as? NSView
    while let x = v { if x.isKind(of: web) { return true }; v = x.superview }
    return false
  }
  private static func canOpen(over w: NSWindow) -> Bool {
    w.attachedSheet == nil && w.isVisible && w.styleMask.contains(.titled) && !(w is NSPanel)
  }

  func toggle() {
    if isOpen { close(); return }
    guard Self.enabled else { return }
    guard let w = NSApp.keyWindow ?? NSApp.mainWindow, Self.canOpen(over: w) else { NSSound.beep(); return }
    open(over: w)
  }

  /* ---------- open and close ---------- */

  func open(over w: NSWindow) {
    enhance()
    var found = Self.find(in: w, sources: sources)
    if !windowSources.isEmpty {
      for s in windowSources { found += s(w) }
      found.sort { a, b in
        let ya = (a.frame.maxY / 8).rounded(), yb = (b.frame.maxY / 8).rounded()
        return ya != yb ? ya > yb : a.frame.minX < b.frame.minX
      }
    }
    show(found, over: w)
  }

  private func show(_ found: [Target], over w: NSWindow) {
    guard !found.isEmpty else { unenhance(); NSSound.beep(); return }
    let labels = Self.labels(found.count)
    targets = Array(zip(labels, found)).map { ($0, $1) }
    typed = ""
    window = w

    /* laid over the window's content, in the window itself: glass in a window of its own over it only blurs what the
       system shows behind, where in the same window it bends the content under it as Liquid Glass does */
    /* over the window's whole frame, above its toolbar too: a system toolbar is drawn in a view over the content, which
       hid the labels of its buttons laid in the content */
    guard let content = w.contentView, let top = content.superview ?? Optional(content) else { return }
    let v = HintsView(frame: top.bounds)
    v.autoresizingMask = [.width, .height]
    top.addSubview(v, positioned: .above, relativeTo: nil)
    v.tone = toneFor?(w) ?? tone()
    v.places = targets.map { (label: $0.label, rect: v.convert(w.convertFromScreen($0.target.frame), from: nil), kind: $0.target.kind) }
    view = v

    keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in self?.key(e) ?? e }
    mice = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]) { [weak self] e in
      self?.close(); return e
    }
    let nc = NotificationCenter.default
    for name in [NSWindow.didResignKeyNotification, NSWindow.didResizeNotification, NSWindow.didMoveNotification, NSWindow.willCloseNotification] {
      watching.append(nc.addObserver(forName: name, object: w, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.close() } })
    }
  }

  func close() {
    if let keys { NSEvent.removeMonitor(keys) }
    if let mice { NSEvent.removeMonitor(mice) }
    keys = nil; mice = nil
    for o in watching { NotificationCenter.default.removeObserver(o) }
    watching = []
    view?.removeFromSuperview()
    view = nil; window = nil; targets = []; typed = ""
    DispatchQueue.main.async { [weak self] in self?.unenhance() }   /* after a press made as they close */
  }

  /// Whether a label's press is being made: what a key press chose, for an app that tells a choice made by a key from
  /// one made by a click, since the key's event is over by then.
  private(set) var pressing = false


  /* a key while the labels are up: every key is theirs */
  private func key(_ e: NSEvent) -> NSEvent? {
    let mods = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
    if mods.contains(.command) { close(); return e }   /* ⌘ keys stay the menus' */
    if e.keyCode == 53 || (mods.contains(.option) && e.charactersIgnoringModifiers == "f") { close(); return nil }   /* Esc, ⌥F */
    if e.keyCode == 51 { if !typed.isEmpty { typed.removeLast(); view?.typed = typed }; return nil }   /* Backspace */
    guard let c = e.charactersIgnoringModifiers?.lowercased().first else { return nil }
    type(c, shift: mods.contains(.shift))
    return nil
  }
  /// A letter typed at the labels: the label it ends pressed, else the labels it begins kept.
  func type(_ c: Character, shift: Bool = false) {
    guard Self.alphabet.contains(c) else { return }
    let t = typed + String(c)
    guard targets.contains(where: { $0.label.hasPrefix(t) }) else { return }   /* a letter no label begins with: ignored, as Vimium does */
    if let hit = targets.first(where: { $0.label == t }) {
      close()
      /* pressed once the letter's key event is over: a list chosen while it is current reads it */
      DispatchQueue.main.async { [weak self] in
        self?.pressing = true
        hit.target.press(shift)
        self?.pressing = false
      }
    } else {
      typed = t; view?.typed = t
    }
  }

  /* ---------- the labels: Vimium's ---------- As few letters as the count allows, none the start of another: the
     strings grown breadth first until there are enough, sorted and each turned round, so that their first letters
     spread over the screen (link_hints.js, hintStrings) */
  static func labels(_ n: Int) -> [String] {
    guard n > 0 else { return [] }
    var hints = [""], offset = 0
    while hints.count - offset < n || hints.count == 1 {
      let h = hints[offset]; offset += 1
      for c in alphabet { hints.append(String(c) + h) }
    }
    return hints[offset..<(offset + n)].sorted().map { String($0.reversed()) }
  }

  /* ---------- the walk ---------- */

  static let controls: Set<String> = ["AXButton", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXDisclosureTriangle",
                                      "AXLink", "AXComboBox", "AXSlider", "AXIncrementor", "AXColorWell"]
  static let fields: Set<String> = ["AXTextField", "AXSearchField"]
  /* the window's own buttons, and a scroll bar's parts: the system's keys reach them (⌘W, ⌘M, the arrows) */
  static let passedOver: Set<String> = ["AXCloseButton", "AXMinimizeButton", "AXZoomButton", "AXFullScreenButton",
                                        "AXIncrementPage", "AXDecrementPage", "AXIncrementArrow", "AXDecrementArrow"]
  static let notEntered: Set<String> = ["AXScrollBar", "AXMenuBar", "AXMenu", "AXTextArea", "AXStaticText", "AXImage", "AXValueIndicator"]

  /* SwiftUI's elements, made for an assistive client: asked for while the labels are up, put back as they were after
     the press (an element pressed after they are let go of may no longer answer) */
  private static let enhanced = NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface")
  private var enhancedBefore: Bool?
  private func enhance() {
    guard enhancedBefore == nil else { return }
    let before = NSApp.accessibilityAttributeValue(Self.enhanced) as? Bool ?? false
    enhancedBefore = before
    if !before { NSApp.accessibilitySetValue(true, forAttribute: Self.enhanced) }
  }
  private func unenhance() {
    guard let before = enhancedBefore else { return }
    enhancedBefore = nil
    if !before { NSApp.accessibilitySetValue(false, forAttribute: Self.enhanced) }
  }

  static func find(in w: NSWindow, sources: [(NSView) -> [Target]?]) -> [Target] {

    var out: [Target] = []
    var seen = Set<String>()
    func add(_ t: Target) {
      let k = "\(Int(t.frame.minX.rounded())),\(Int(t.frame.minY.rounded())),\(Int(t.frame.width.rounded())),\(Int(t.frame.height.rounded()))"
      if seen.insert(k).inserted { out.append(t) }
    }
    let clip = w.contentLayoutRect.isEmpty ? w.frame : w.convertToScreen(w.contentView?.bounds ?? .zero)

    /* returns whether anything under `e` was a target, for the row rule */
    @discardableResult func walk(_ e: NSObject, _ clip: NSRect, _ depth: Int, inRow: Bool = false) -> Bool {
      guard depth < 60, out.count < 400 else { return false }
      if Self.bool(e, "isAccessibilityHidden") == true { return false }
      var own = false   /* what the app found in this view itself (a note's task boxes) */
      if let v = e as? NSView {
        if v.isHidden || v.alphaValue < 0.01 { return false }
        for s in sources { if let mine = s(v) { mine.filter { clip.intersects($0.frame) }.forEach(add); own = !mine.isEmpty; break } }
      }
      let role = Self.string(e, "accessibilityRole") ?? "", sub = Self.string(e, "accessibilitySubrole") ?? ""
      let f = Self.frame(e)
      if passedOver.contains(sub) { return false }
      let enabled = Self.bool(e, "isAccessibilityEnabled") ?? true
      let visible = f.width >= 2 && f.height >= 2 && clip.contains(NSPoint(x: f.midX, y: f.midY))

      /* a row's disclosure triangle is no target: the row is, and → opens it once chosen */
      if inRow, role == "AXDisclosureTriangle" { return false }
      if controls.contains(role) || fields.contains(role) {
        guard visible, enabled else { return false }
        let kind: Target.Kind = fields.contains(role) ? .field : role == "AXLink" ? .link : .control
        let drawn = Self.toolbarItem(e) ?? f
        add(Target(frame: drawn, kind: kind, name: name(e)) { _ in Self.press(e, kind: kind, at: drawn, in: w) })
        return true
      }
      if notEntered.contains(role) {
        /* what is laid over a text is its subview, which its tree, the text's, does not list */
        guard role == "AXTextArea", let v = e as? NSView else { return own }
        var any = own
        for k in v.subviews where walk(k, clip, depth + 1, inRow: inRow) { any = true }
        return any
      }
      var inner = clip
      if role == "AXScrollArea" { inner = clip.intersection(f); if inner.isEmpty { return false } }
      var any = own
      for k in children(e) { if walk(k, inner, depth + 1, inRow: inRow || role == "AXRow") { any = true } }
      if role == "AXRow", !any, visible, enabled {
        /* the row's index read from its list now, as its label is drawn, and what it stands for followed to the press:
           the list may move in between, and the row seen is the one meant */
        if let (table, i) = Self.row(of: e, at: f, in: w) {
          let now = Hints.shared.follow?(table, i) ?? { i }
          add(Target(frame: f, kind: .row, name: "row \(i)") { shift in
            guard let at = now() else { return }   /* gone from the list since */
            Self.choose(table, at, in: w, shifted: shift ? Hints.shared.shifted : nil)
          })
        } else {
          add(Target(frame: f, kind: .row, name: "row") { _ in Self.click(w, at: NSPoint(x: f.minX + min(24, f.width / 2), y: f.midY)) })
        }
        return true
      }
      return any
    }
    walk(w, clip, 0)
    /* in reading order: down the window, then across */
    return out.sorted { a, b in
      let ya = (a.frame.maxY / 8).rounded(), yb = (b.frame.maxY / 8).rounded()
      return ya != yb ? ya > yb : a.frame.minX < b.frame.minX
    }
  }

  /* a toolbar's item answers for the whole toolbar's height, the button drawn in it a view of its own inside (its
     first): the label at that view's corner */
  static func toolbarItem(_ e: NSObject) -> NSRect? {
    guard let v = e as? NSView, String(describing: Swift.type(of: v)).contains("ToolbarItemViewer"),
          let inner = v.subviews.first(where: { !$0.isHidden && $0.frame.height > 4 }), let w = v.window else { return nil }
    return w.convertToScreen(inner.convert(inner.bounds, to: nil))
  }

  /* an element's facts by its methods' names (SwiftUI's elements answer them without declaring the protocol), else
     through the old interface (AppKit's rows of a list answer that alone); its children through both (an NSHostingView
     lists its own through the old one alone) */
  private static let old: [String: NSAccessibility.Attribute] = [
    "accessibilityRole": .role, "accessibilitySubrole": .subrole, "accessibilityLabel": .description, "accessibilityTitle": .title,
    "isAccessibilityEnabled": .enabled, "isAccessibilityHidden": .hidden]
  private static func value(_ e: NSObject, _ k: String) -> Any? {
    if e.responds(to: NSSelectorFromString(k)), let v = e.value(forKey: k) { return v }
    return old[k].flatMap { e.accessibilityAttributeValue($0) }
  }
  static func string(_ e: NSObject, _ k: String) -> String? { (value(e, k) as? String).flatMap { $0.isEmpty ? nil : $0 } }
  static func bool(_ e: NSObject, _ k: String) -> Bool? { (value(e, k) as? NSNumber)?.boolValue }
  static func name(_ e: NSObject) -> String { string(e, "accessibilityLabel") ?? string(e, "accessibilityTitle") ?? "" }
  static func frame(_ e: NSObject) -> NSRect {
    if let f = (value(e, "accessibilityFrame") as? NSValue)?.rectValue, f.width > 0 || f.height > 0 { return f }
    guard let p = (e.accessibilityAttributeValue(.position) as? NSValue)?.pointValue,
          let z = (e.accessibilityAttributeValue(.size) as? NSValue)?.sizeValue else { return .zero }
    /* asked from inside, the old interface's place is AppKit's too (its origin, the screen's at the bottom); an outside
       client is given it flipped by the system */
    return NSRect(origin: p, size: z)
  }
  static func children(_ e: NSObject) -> [NSObject] {
    var out = (value(e, "accessibilityChildren") as? [NSObject]) ?? []
    for k in (e.accessibilityAttributeValue(.children) as? [NSObject]) ?? [] where !out.contains(where: { $0 === k }) { out.append(k) }
    return out
  }

  /* ---------- pressing ---------- */

  static func press(_ e: NSObject, kind: Target.Kind, at f: NSRect, in w: NSWindow) {
    switch kind {
    case .field:
      if e.accessibilityIsAttributeSettable(.focused) { e.accessibilitySetValue(true, forAttribute: .focused) } else { click(w, at: NSPoint(x: f.midX, y: f.midY)) }
    case .link:
      click(w, at: NSPoint(x: f.minX + min(5, f.width / 2), y: f.minY + min(5, f.height / 2)))
    default:
      if !performPress(e) { click(w, at: NSPoint(x: f.midX, y: f.midY)) }
    }
  }
  /* accessibilityPerformPress by its name, its answer read: whether the element did press */
  private static func performPress(_ e: NSObject) -> Bool {
    let sel = NSSelectorFromString("accessibilityPerformPress")
    guard e.responds(to: sel), let m = class_getInstanceMethod(object_getClass(e), sel) else { return false }
    typealias Press = @convention(c) (AnyObject, Selector) -> Bool
    return unsafeBitCast(method_getImplementation(m), to: Press.self)(e, sel)
  }
  /* a row's list and its index there, read at the row's middle (its element is a mock one, reused, which may stand for
     another row by the time it is pressed) */
  static func row(of e: NSObject, at f: NSRect, in w: NSWindow) -> (NSTableView, Int)? {
    var p: NSObject? = e
    while let x = p, !(x is NSTableView) { p = x.accessibilityAttributeValue(.parent) as? NSObject }
    guard let table = p as? NSTableView else { return nil }
    let i = table.row(at: table.convert(w.convertPoint(fromScreen: NSPoint(x: f.midX, y: f.midY)), from: nil))
    return i >= 0 ? (table, i) : nil
  }
  /* a row chosen by its list, as a key in it chooses one; ⇧, the app's second action in its place */
  static func choose(_ table: NSTableView, _ i: Int, in w: NSWindow, shifted: ((NSTableView, Int) -> Void)? = nil) {
    guard i < table.numberOfRows else { return }
    if let shifted { shifted(table, i); return }
    /* the keys given to the list first, as a row chosen by a key leaves them there; else they stayed with what the
       row's choice replaced */
    w.makeFirstResponder(table)
    table.selectRowIndexes([i], byExtendingSelection: false)
    table.scrollRowToVisible(i)
  }
  /// A click sent to the window at a point on the screen; the pointer never moves.
  static func click(_ w: NSWindow, at screen: NSPoint) {
    let p = w.convertPoint(fromScreen: screen)
    for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
      guard let e = NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                                       pressure: t == .leftMouseDown ? 1 : 0) else { continue }
      w.sendEvent(e)
    }
  }
}

/* ---------- the labels drawn ---------- */

final class HintsView: NSView {
  var places: [(label: String, rect: NSRect, kind: Hints.Target.Kind)] = [] { didSet { refresh() } }
  var typed = "" { didSet { refresh() } }
  var tone: NSColor = .systemBlue { didSet { model.tone = Color(nsColor: glassTone); model.ink = Color(nsColor: ink) } }
  override var isFlipped: Bool { false }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }   /* every click goes to what is under the labels */
  private let model = GlassLabelsModel()
  private var host: NSHostingView<GlassLabels>?

  private func refresh() {
    if host == nil {
      let h = NSHostingView(rootView: GlassLabels(model: model))
      h.frame = bounds; h.autoresizingMask = [.width, .height]
      /* no room kept for the toolbar: SwiftUI lays a window's content below its toolbar, which put every label a
         toolbar's height under its place */
      h.safeAreaRegions = []
      addSubview(h); host = h
    }
    let font = NSFont.systemFont(ofSize: 12, weight: .semibold)
    model.labels = places.filter { $0.label.hasPrefix(typed) }.map { p in
      let upper = p.label.uppercased(), w = (upper as NSString).size(withAttributes: [.font: font]).width
      let r = place(NSSize(width: max(w + 14, 22), height: 20), for: p.rect, kind: p.kind)
      return GlassLabel(id: p.label, typed: String(upper.prefix(typed.count)), rest: String(upper.dropFirst(typed.count)),
                        frame: CGRect(x: r.minX, y: bounds.height - r.maxY, width: r.width, height: r.height))
    }
  }

  /* the glass's colour: the app's, as light as butter at least, a deeper one taken toward white until it is, so butter
     stays itself and the blue becomes a light blue */
  private static func lightness(_ c: NSColor) -> CGFloat { 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent }
  private var glassTone: NSColor {
    let c = tone.usingColorSpace(.sRGB) ?? tone, l = Self.lightness(c), least: CGFloat = 0.72
    guard l < least else { return c }
    return c.blended(withFraction: (least - l) / (1 - l), of: .white) ?? c
  }
  /* the letters dark on the light glass, white were it deep */
  private var ink: NSColor {
    Self.lightness(glassTone.usingColorSpace(.sRGB) ?? glassTone) > 0.5 ? NSColor(srgbRed: 0.17, green: 0.11, blue: 0, alpha: 1) : .white
  }

  /* where a label stands: at its target's top-left corner, over it as a badge stands on an icon: one rule for all, the
     words or icon under it left to be seen; a row's out to the left as the rest but inside its top, since rows touch
     above and below and one over the line between two would belong to either; kept inside the window */
  private func place(_ s: NSSize, for t: NSRect, kind: Hints.Target.Kind) -> NSRect {
    var o: NSPoint
    switch kind {
    case .row: o = NSPoint(x: t.minX - 6, y: t.maxY - 3 - s.height)
    default: o = NSPoint(x: t.minX - 6, y: t.maxY + 7 - s.height)
    }
    o.x = min(max(o.x, 2), bounds.width - s.width - 2)
    o.y = min(max(o.y, 2), bounds.height - s.height - 2)
    return NSRect(origin: o, size: s)
  }
}

/* ---------- the labels in coloured glass ---------- */

struct GlassLabel: Identifiable {
  let id: String, typed: String, rest: String
  let frame: CGRect   /* in the labels' view, its origin at the top */
}
@MainActor final class GlassLabelsModel: ObservableObject {
  @Published var labels: [GlassLabel] = []
  var tone: Color = .blue, ink: Color = .white
}
/* each label the system's clear glass in the app's colour at 85 %, coloured glass, its letters semibold in the ink, the
   letters typed faint; no line round it and no shadow of our own. Drawn by the compositor, a few dozen still capsules
   while the labels are up: 0 to 3 ms of the time to open them, nothing once they close */
struct GlassLabels: View {
  @ObservedObject var model: GlassLabelsModel
  var body: some View {
    ZStack(alignment: .topLeading) {
      ForEach(model.labels) { l in
        letters(l)
          .font(.system(size: 12, weight: .semibold))
          .frame(width: l.frame.width, height: l.frame.height)
          .glassEffect(Glass.clear.tint(model.tone.opacity(0.85)), in: Capsule())
          .offset(x: l.frame.minX, y: l.frame.minY)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .ignoresSafeArea()
  }
  private func letters(_ l: GlassLabel) -> Text {
    var a = AttributedString(l.typed); a.foregroundColor = model.ink.opacity(0.35)
    var b = AttributedString(l.rest); b.foregroundColor = model.ink
    return Text(a + b)
  }
}
