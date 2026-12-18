import AppKit

/// A window whose tabs are files, which WindowTabs moves between windows.
package protocol TabbedWindow: AnyObject {
  associatedtype TabID: Hashable
  associatedtype Tab
  var tabWindow: NSWindow { get }
  var tabIDs: [TabID] { get }
  var shownTab: TabID? { get }
  func showTab(_ id: TabID)
  /// closed as by its ×: the last closes the window
  func closeTab(_ id: TabID)
  /// out of this window with nothing closed, to be put in another; the last too, the window left empty (closeEmptied)
  func takeTab(_ id: TabID) -> Tab?
  func putTab(_ tab: Tab, before: TabID?, show: Bool)
  /// every tab taken into other windows: the window closes with nothing closed
  func closeEmptied()
}

/// An app's windows of tabs: where a file opened goes (Settings, Open new PDFs in, or Open new documents in), the
/// Window menu's tab items, and the moves between windows: a tab taken out, dragged out or onto another window, every
/// window merged.
package final class WindowTabs<W: TabbedWindow> {
  package let windows: () -> [W]
  /// a new window holding a tab taken from another, at that frame, put in front
  package let open: (W.Tab, NSRect) -> W
  package init(windows: @escaping () -> [W], open: @escaping (W.Tab, NSRect) -> W) { self.windows = windows; self.open = open }

  /// Settings' choice: a window each (the default), or tabs of the window last in front
  package static var chosen: Bool { UserDefaults.standard.string(forKey: "openIn") == "tabs" }
  package var front: W? { let k = NSApp.keyWindow ?? NSApp.mainWindow; return windows().first { $0.tabWindow === k } }
  package var last: W? { NSApp.orderedWindows.lazy.compactMap { w in self.windows().first { $0.tabWindow === w } }.first }
  /// the window a file opened joins as a tab; nil for a window of its own
  package var joining: W? { Self.chosen ? last : nil }
  package func holder(of id: W.TabID) -> W? { windows().first { $0.tabIDs.contains(id) } }

  package func step(_ by: Int) {
    guard let w = front ?? last, w.tabIDs.count > 1, let s = w.shownTab, let i = w.tabIDs.firstIndex(of: s) else { return }
    w.showTab(w.tabIDs[(i + by + w.tabIDs.count) % w.tabIDs.count])
  }
  /// Close (⌘W): the tab shown, the window with its last; any other window closed as it would be
  package func closeShown() {
    if let w = front, w.tabIDs.count > 1, let s = w.shownTab { w.closeTab(s) } else { NSApp.keyWindow?.performClose(nil) }
  }
  /// the tab shown taken out into a window of its own, beside the one it left
  @discardableResult package func moveOut(from w: W? = nil) -> W? {
    guard let w = w ?? front ?? last, w.tabIDs.count > 1, let s = w.shownTab, let t = w.takeTab(s) else { return nil }
    return open(t, w.tabWindow.frame.offsetBy(dx: 28, dy: -28))
  }
  /// tabs dragged out of w and let go where nothing took them: a window of their own, its title bar under the point
  package func tearOff(_ ids: [W.TabID], from w: W, at: NSPoint) {
    let ids = ids.filter { w.tabIDs.contains($0) }
    guard !ids.isEmpty, ids.count < w.tabIDs.count else { return }
    var f = w.tabWindow.frame
    f.origin = NSPoint(x: at.x - f.width / 2, y: at.y - f.height + 20)
    let tabs = ids.compactMap { w.takeTab($0) }
    guard let first = tabs.first else { return }
    let n = open(first, f)
    for t in tabs.dropFirst() { n.putTab(t, before: nil, show: false) }
  }
  /// tabs dropped on w's tabs or title from another window (from w itself, its strip's own reorder): moved, the window
  /// they left closed with its last
  package func take(_ ids: [W.TabID], into w: W, before: W.TabID?) {
    var came: W.TabID?
    for id in ids {
      guard let from = holder(of: id), from !== w else { continue }
      let t = from.takeTab(id)
      if from.tabIDs.isEmpty { from.closeEmptied() }
      guard let t else { continue }
      w.putTab(t, before: before, show: false); came = id
    }
    guard let came else { return }
    w.showTab(came)
    w.tabWindow.makeKeyAndOrderFront(nil)
  }
  /// every window's tabs gathered into the one in front, in the order the windows stood
  package func merge(into w: W? = nil) {
    guard let into = w ?? front ?? last else { return }
    let shown = into.shownTab
    var others: [W] = []
    for o in NSApp.orderedWindows.compactMap({ x in windows().first { $0.tabWindow === x } }) + windows()   // front to back; a window it leaves out goes after them
      where o !== into && !others.contains(where: { $0 === o }) { others.append(o) }
    for o in others {
      let tabs = o.tabIDs.compactMap { o.takeTab($0) }
      o.closeEmptied()
      for t in tabs { into.putTab(t, before: nil, show: false) }
    }
    if let shown { into.showTab(shown) }
    into.tabWindow.makeKeyAndOrderFront(nil)
  }

  /* ---------- the Window menu's items; each app's delegate answers their actions (closeTab:, showNextTab:, …) ---------- */

  /// as macOS names them in a window with tabs (Safari's)
  package static var menu: [AppCommands.Entry] {
    [.command(.init(id: "window.previousTab", title: "Show Previous Tab", action: "showPreviousTab:", key: "\t", mods: [.control, .shift])),
     .command(.init(id: "window.nextTab", title: "Show Next Tab", action: "showNextTab:", key: "\t", mods: [.control])),
     .command(.init(id: "window.moveTab", title: "Move Tab to New Window", action: "moveTabOut:")),
     .command(.init(id: "window.merge", title: "Merge All Windows", action: "gatherWindows:"))]
  }
  package static var close: AppCommands.Entry { .command(.init(id: "file.close", title: "Close", action: "closeTab:", key: "w")) }
  /// whether a tab item can be chosen; nil for any other item
  package func validate(_ item: NSMenuItem) -> Bool? {
    switch item.action.map(NSStringFromSelector) {
    case "showNextTab:", "showPreviousTab:", "moveTabOut:": return (front?.tabIDs.count ?? 0) > 1
    case "gatherWindows:": return windows().count > 1
    case "closeTab:": return NSApp.keyWindow != nil
    default: return nil
    }
  }
}
