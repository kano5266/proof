/* ========================================================= The Mac apps' commands, in one registry an app, as the
   desk's (core/desk/commands.js) and as every app with a palette has one (VS Code's commands, Obsidian's addCommand,
   Zed's actions, JetBrains' actions): each command once, by its id, with its title, its key, when it applies and what
   it does. The menu bar is made from it, the palette (Palette.swift) reads it, and what the palette shows beside a
   command is its key, read from here, so the menu, the key and the palette cannot disagree. let c = AppCommands.shared
   NSApp.mainMenu = c.menuBar([("File", [.command(.init(id: "note.new", title: "New Note", action: "newNote:", key:
   "n")),.separator, …]), …]) c.add(.init(id: "note.tag", title: "Add Tag …", stem: "add tag ", parse: { … }, run: { tag
   in … }))   // the palette's alone c.documents = { … }; c.settings = { … } // what no menu holds A command either sends
   an action through the responder chain, as a menu item does (so the window, the note's view or the document answers
   it, and says by validateMenuItem whether it applies and under which title: Hide Sidebar or Show Sidebar), or runs a
   closure, with `when` saying whether it applies. One with `parse` takes an argument typed after its words ("add tag
   DRL paper"); `stem` is what is typed before it. `palette: false` keeps it out of the palette (⌘1 to ⌘9's tabs); the
   system's own items (Undo, Copy, the Window menu's) are registered too, as actions, so the palette offers them. What
   the system adds to a menu by itself (AutoFill, Dictation, Emoji, the window tiling) is not the app's and is not here.
   The documents and the settings are offers, made when the palette opens. Checked: an id registered twice, two commands
   on one key, a command that does nothing, are problems; the app run with --commands prints its registry and its
   problems and exits, 1 when there are any (tools/commands.sh).
   ========================================================= */
import AppKit
import SwiftUI

@MainActor final class AppCommands: NSObject, NSMenuItemValidation {
  static let shared = AppCommands()

  struct Command {
    let id: String
    var title: String
    var action: Selector? = nil
    var key = ""
    var mods: NSEvent.ModifierFlags = .command
    var tag = 0
    var palette = true
    var also: [String] = []
    var stem = ""
    var parse: ((String) -> String?)? = nil
    var when: (() -> Bool)? = nil
    var run: ((String?) -> Void)? = nil
    var label: (() -> String)? = nil     /* its title as it is now, when that changes (Star or Unstar) */
    var checked: (() -> Bool)? = nil     /* a choice ticked in its menu (Reading Status' To Read), drawn as a toggle */
    var menu = ""   /* the menu it is in ("View", "Window › Tabs"): set as an AppKit menu bar is made, given for SwiftUI's; "" for the palette's alone */

    init(id: String, title: LocalizedStringResource, action: String? = nil, key: String = "", mods: NSEvent.ModifierFlags = .command, tag: Int = 0,
         palette: Bool = true, also: [String] = [], stem: String = "", parse: ((String) -> String?)? = nil, menu: LocalizedStringResource? = nil,
         label: (() -> String)? = nil, checked: (() -> Bool)? = nil, when: (() -> Bool)? = nil, run: ((String?) -> Void)? = nil) {
      self.id = id; self.title = String(localized: title); self.action = action.map(NSSelectorFromString); self.key = key; self.mods = mods; self.tag = tag
      self.palette = palette; self.also = also + Self.english(title, self.title); self.stem = stem; self.parse = parse; self.menu = menu.map { String(localized: $0) } ?? ""
      self.label = label; self.checked = checked; self.when = when; self.run = run
    }
    var titleNow: String { label?() ?? title }
    /* a title in another language than English: the English too, for the palette to match (mac/strings.sh) */
    static func english(_ r: LocalizedStringResource, _ shown: String) -> [String] {
      var e = r; e.locale = Locale(identifier: "en")
      let s = String(localized: e)
      return s == shown ? [] : [s]
    }
    /* the key as a menu shows it: ⌃⌥⇧⌘ then the key */
    var keyShown: String {
      guard !key.isEmpty else { return "" }
      var s = ""
      if mods.contains(.function) { s += "fn " }
      if mods.contains(.control) { s += "⌃" }
      if mods.contains(.option) { s += "⌥" }
      if mods.contains(.shift) { s += "⇧" }
      if mods.contains(.command) { s += "⌘" }
      let names: [String: String] = ["\r": "↩", " ": "Space", "\u{1b}": "⎋", "\u{8}": "⌫", "\u{7f}": "⌫", "\t": "⇥"]
      return s + (names[key] ?? key.uppercased())
    }
  }

  /* a menu's entries */
  enum Entry {
    case command(Command)
    case separator
    case item(NSMenuItem)              /* an item the system fills (Open Recent): the app's, not a command */
    case submenu(LocalizedStringResource, [Entry])
  }

  /* what the palette offers that is no command: a document opened by name, a setting */
  struct Offer {   /* its title and detail as shown: a setting's already in the app's language */
    enum Kind { case command, document, setting }
    let id: String, title: String, detail: String, kind: Kind
    let run: () -> Void
  }

  private(set) var all: [Command] = []
  private(set) var problems: [String] = []
  var documents: () -> [Offer] = { [] }
  var settings: () -> [Offer] = { [] }
  var extra: () -> [Offer] = { [] }   /* commands made as the palette opens, from what the app holds */
  /* a key shown beside a command in the palette that is no menu's key: a page's own, which a menu would take from the
     text being typed */
  var keyHints: [String: String] = [:]

  func add(_ c: Command) {
    if all.contains(where: { $0.id == c.id }) { problems.append("\(c.id): registered twice") }
    all.removeAll { $0.id == c.id }
    all.append(c)
    if c.action == nil && c.run == nil { problems.append("\(c.id): does nothing (no action, no run)") }
  }

  /* a command's argument read by a pattern with one group: AppCommands.capture("^(?:add )?tag (.+)$") */
  static func capture(_ pattern: String) -> (String) -> String? {
    let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive)
    return { s in
      guard let re, let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let r = Range(m.range(at: 1), in: s) else { return nil }
      let v = s[r].trimmingCharacters(in: .whitespaces)
      return v.isEmpty ? nil : v
    }
  }

  /* what every app's menus hold alike: the app's menu, Edit's and the Window menu's own; the palette leaves out the
     system's housekeeping (Hide Others, Show All, Bring All to Front), as the prototype did */
  static func appMenu(_ name: String) -> [Entry] {
    [.command(.init(id: "app.about", title: "About \(name)", action: "orderFrontStandardAboutPanel:")), .separator,
     .command(.init(id: "app.settings", title: "Settings…", action: "showSettings:", key: ",")), .separator,
     .command(.init(id: "app.hide", title: "Hide \(name)", action: "hide:", key: "h")),
     .command(.init(id: "app.hideOthers", title: "Hide Others", action: "hideOtherApplications:", key: "h", mods: [.command, .option], palette: false)),
     .command(.init(id: "app.showAll", title: "Show All", action: "unhideAllApplications:", palette: false)), .separator,
     .command(.init(id: "app.quit", title: "Quit \(name)", action: "terminate:", key: "q"))]
  }
  static let editMenu: [Entry] = [
    .command(.init(id: "edit.undo", title: "Undo", action: "undo:", key: "z")),
    .command(.init(id: "edit.redo", title: "Redo", action: "redo:", key: "z", mods: [.command, .shift])), .separator,
    .command(.init(id: "edit.cut", title: "Cut", action: "cut:", key: "x")),
    .command(.init(id: "edit.copy", title: "Copy", action: "copy:", key: "c")),
    .command(.init(id: "edit.paste", title: "Paste", action: "paste:", key: "v")),
    .command(.init(id: "edit.selectAll", title: "Select All", action: "selectAll:", key: "a")),
  ]
  static let windowStart: [Entry] = [
    .command(.init(id: "window.minimize", title: "Minimize", action: "performMiniaturize:", key: "m")),
    .command(.init(id: "window.zoom", title: "Zoom", action: "performZoom:")),
  ]
  static let bringAllToFront: Entry = .command(.init(id: "window.front", title: "Bring All to Front", action: "arrangeInFront:", palette: false))
  /* the palette's own item, first in View */
  static let paletteCommand = Command(id: "view.palette", title: "Command Palette…", key: "p", palette: false, menu: "View", run: { _ in Palette.shared.toggle(nil) })
  static let paletteItem: Entry = .command(paletteCommand)

  /* for an app whose menus SwiftUI makes: the commands the system's menus hold registered, so the palette offers them
     (the app's menu, Edit, the Window menu), each placed by SwiftUI and not by the registry */
  func addStandard(_ name: String) {
    func walk(_ es: [Entry], _ menu: String) {
      for e in es { if case .command(var c) = e { c.menu = menu; add(c) } }
    }
    var app = Self.appMenu(name)
    /* SwiftUI's Settings… is its own action, not showSettings: */
    app = app.map { e in
      if case .command(let c) = e, c.id == "app.settings" {
        var s = c; s.action = nil; s.run = { _ in NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil) }
        return .command(s)
      }
      return e
    }
    walk(app, name); walk(Self.editMenu, String(localized: "Edit")); walk(Self.windowStart, String(localized: "Window"))
    add(Self.paletteCommand)
  }

  /* ---------- the menu bar ---------- */

  /* the menu bar made from the registry, each command registered as its item is made; returns the bar and each top menu
     by its English title (the Window menu, for NSApp.windowsMenu), whatever language it is shown in */
  func menuBar(_ menus: [(LocalizedStringResource, [Entry])]) -> (bar: NSMenu, menus: [String: NSMenu]) {
    let bar = NSMenu()
    var tops: [String: NSMenu] = [:]
    for (r, entries) in menus {
      let title = String(localized: r)
      let top = NSMenuItem(title: title, action: nil, keyEquivalent: "")
      let m = make(title, path: title, entries)
      top.submenu = m; bar.addItem(top); tops[r.key] = m
    }
    checkKeys()
    return (bar, tops)
  }
  private func make(_ title: String, path: String, _ entries: [Entry]) -> NSMenu {
    let m = NSMenu(title: title)
    for e in entries {
      switch e {
      case .separator: m.addItem(.separator())
      case .item(let i): m.addItem(i)
      case .submenu(let r, let es):
        let t = String(localized: r)
        let i = NSMenuItem(title: t, action: nil, keyEquivalent: "")
        i.submenu = make(t, path: path + " › " + t, es); m.addItem(i)
      case .command(var c):
        c.menu = path; add(c); m.addItem(item(c))
      }
    }
    return m
  }
  /* a command's menu item: its action sent through the responder chain, or its closure run by the registry */
  func item(_ c: Command) -> NSMenuItem {
    let i = NSMenuItem(title: c.titleNow, action: c.action ?? #selector(runCommand(_:)), keyEquivalent: c.key)
    i.keyEquivalentModifierMask = c.mods
    i.tag = c.tag
    if c.action == nil { i.target = self; i.representedObject = c.id }
    return i
  }
  @objc private func runCommand(_ sender: NSMenuItem) {
    guard let id = sender.representedObject as? String, let c = all.first(where: { $0.id == id }) else { return }
    c.run?(nil)
  }
  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    guard let id = item.representedObject as? String, let c = all.first(where: { $0.id == id }) else { return true }
    return c.when?() ?? true
  }
  private func checkKeys() {
    var seen: [String: String] = [:]
    for c in all where !c.key.isEmpty {
      let k = c.keyShown.lowercased()
      if let other = seen[k] { problems.append("\(c.keyShown): both \(other) and \(c.id)") } else { seen[k] = c.id }
    }
  }

  /* ---------- the palette's rows ---------- */

  /* a row as the palette shows it: a command that applies now under the title it has now, a document, a setting */
  struct Row: Identifiable {
    enum Kind { case command, argument, document, setting }
    let id: String, title: String, detail: String, key: String, kind: Kind
    var stem = ""
    var parse: ((String) -> String?)? = nil
    var also: [String] = []
    let run: (String?) -> Void
  }

  /* every row the palette may offer, made as it opens and before its field takes the keys, so that each command is
     asked whether it applies by what had the keys (the note's view, the window, the document), as its menu item would
     be */
  func rows(over window: NSWindow) -> [Row] {
    var out: [Row] = []
    for c in all where c.palette {
      if let sel = c.action {
        let probe = item(c)
        guard let target = Self.target(sel, over: window) else { continue }
        var ok = true
        if let v = target as? NSMenuItemValidation { ok = v.validateMenuItem(probe) }
        else if let v = target as? NSUserInterfaceValidations { ok = v.validateUserInterfaceItem(probe) }
        guard ok else { continue }
        let title = probe.title
        out.append(Row(id: c.id, title: title, detail: c.menu, key: c.keyShown, kind: .command, also: c.also) { _ in
          NSApp.sendAction(sel, to: target, from: probe)
        })
      } else if let run = c.run, c.when?() ?? true {
        out.append(Row(id: c.id, title: c.titleNow, detail: c.menu, key: c.key.isEmpty ? keyHints[c.id] ?? "" : c.keyShown, kind: c.parse == nil ? .command : .argument,
                       stem: c.stem, parse: c.parse, also: c.also, run: run))
      }
    }
    for o in extra() { out.append(Row(id: o.id, title: o.title, detail: o.detail, key: "", kind: .command) { _ in o.run() }) }
    for o in documents() { out.append(Row(id: o.id, title: o.title, detail: o.detail, key: "", kind: .document) { _ in o.run() }) }
    for o in settings() { out.append(Row(id: o.id, title: o.title, detail: o.detail, key: "", kind: .setting) { _ in o.run() }) }
    return out
  }

  /* what answers an action for this window, in the order a menu item's would be found: its first responder and the
     responders after it (the note's view, the window, its controller), the window's delegate and document, the app and
     its delegate, the document controller. Asked of the window itself, not of whichever window is key, so that it holds
     while the palette's own panel opens, and for an app not in front */
  static func target(_ sel: Selector, over window: NSWindow) -> AnyObject? {
    var r: NSResponder? = window.firstResponder
    while let x = r { if x.responds(to: sel) { return x }; r = x.nextResponder }
    let rest: [AnyObject?] = [window.delegate, window.windowController?.document as AnyObject?, NSApp, NSApp.delegate, NSDocumentController.shared]
    for case let o? in rest where (o as? NSObject)?.responds(to: sel) == true { return o }
    return nil
  }

  /* the rows run last, by id (a command renamed keeps its place), the newest first */
  private let recentKey = "paletteRecent"
  var store: UserDefaults = .standard   /* an app's trial keeps its own */
  var recent: [String] { store.stringArray(forKey: recentKey) ?? [] }
  func ran(_ id: String) {
    var r = recent.filter { $0 != id }
    r.insert(id, at: 0)
    store.set(Array(r.prefix(20)), forKey: recentKey)
  }

  /* ---------- the check ---------- */

  /* run with --commands: the registry as a table and its problems, then exit, 1 when there are any */
  func answerCheck() {
    guard CommandLine.arguments.contains("--commands") else { return }
    for c in all {
      let how = c.action.map { NSStringFromSelector($0) } ?? (c.parse != nil ? "run(argument)" : "run")
      print([c.id, c.menu.isEmpty ? "(palette)" : c.menu, c.title, c.keyShown, how, c.palette ? "" : "not in the palette"].joined(separator: "\t"))
    }
    for p in problems { FileHandle.standardError.write(("problem: " + p + "\n").data(using: .utf8)!) }
    exit(problems.isEmpty ? 0 : 1)
  }
}

/* ---------- SwiftUI's menus ---------- An app whose menus SwiftUI makes places each command by its id, as VS Code's
   menus name their commands: the title, the key, whether it applies and whether it is ticked all read from the
   registry, so the menu and the palette agree. CommandMenu("Paper") { AppCommands.shared.button("paper.open"); … } */
extension AppCommands {
  @ViewBuilder func button(_ id: String, enabled: Bool = true) -> some View {
    if let c = all.first(where: { $0.id == id }) {
      let on = enabled && (c.when?() ?? true)
      Group {
        if let checked = c.checked {
          Toggle(c.titleNow, isOn: Binding(get: checked, set: { _ in c.run?(nil) }))
        } else {
          Button(c.titleNow) { c.run?(nil) }
        }
      }
      .modifier(Shortcut(key: c.key, mods: c.mods))
      .disabled(!on)
    } else {
      Button(id + " is not registered") {}.disabled(true)   /* a mistake, said in English */
    }
  }
}
private struct Shortcut: ViewModifier {
  let key: String, mods: NSEvent.ModifierFlags
  func body(content: Content) -> some View {
    if let k = Self.key(key) { content.keyboardShortcut(k, modifiers: Self.modifiers(mods)) } else { content }
  }
  static func key(_ s: String) -> KeyEquivalent? {
    switch s {
    case "": return nil
    case "\u{8}", "\u{7f}": return .delete
    case "\r": return .return
    case "\u{1b}": return .escape
    default: return s.first.map { KeyEquivalent($0) }
    }
  }
  static func modifiers(_ m: NSEvent.ModifierFlags) -> EventModifiers {
    var e: EventModifiers = []
    if m.contains(.command) { e.insert(.command) }
    if m.contains(.shift) { e.insert(.shift) }
    if m.contains(.option) { e.insert(.option) }
    if m.contains(.control) { e.insert(.control) }
    return e
  }
}
