/* ========================================================= Settings' pieces the Capsule Mac apps share: the app's
   appearance, the system's, light or dark, the app's alone, given to the whole app; its row, the first in each app's
   Settings; and the Settings window, one, made when first asked for, holding the app's own pane.
   ========================================================= */
import AppKit
import SwiftUI

enum Appearance {
  /* "system", "light" or "dark", as Settings writes it, given to every window of the app (a panel too) */
  static func apply(_ v: String = UserDefaults.standard.string(forKey: "appearance") ?? "system") {
    NSApp.appearance = v == "light" ? NSAppearance(named: .aqua) : v == "dark" ? NSAppearance(named: .darkAqua) : nil
  }
}

/* Settings' Appearance row: System, Light, Dark, side by side */
struct AppearancePicker: View {
  @AppStorage("appearance") private var appearance = "system"
  var body: some View {
    Picker("Appearance", selection: $appearance) {
      Text("System").tag("system")
      Text("Light").tag("light")
      Text("Dark").tag("dark")
    }
    .pickerStyle(.segmented)
    .onChange(of: appearance) { _, v in Appearance.apply(v) }
  }
}

/* the app's language: the same preference System Settings writes for one app, AppleLanguages in the app's own defaults,
   so the two always agree; none, the Mac's own order. A bundle reads it as it opens, so a change asks for the app to
   open again */
enum AppLanguage {
  static let choices = ["en", "ja", "zh-Hans"]
  /* each language named in itself, as the system's menus name them */
  static func name(_ code: String) -> String { Locale(identifier: code).localizedString(forIdentifier: code) ?? code }
  /* the one chosen for this app, "" when it follows the Mac */
  static var chosen: String {
    get {
      let mine = Bundle.main.bundleIdentifier.flatMap { UserDefaults.standard.persistentDomain(forName: $0) }
      return (mine?["AppleLanguages"] as? [String])?.first ?? ""
    }
    set {
      if newValue.isEmpty { UserDefaults.standard.removeObject(forKey: "AppleLanguages") }
      else { UserDefaults.standard.set([newValue], forKey: "AppleLanguages") }
    }
  }
  /* the language the app is showing now */
  static let shown = Bundle.main.preferredLocalizations.first ?? "en"
  /* what the app would show if it opened with this choice: the language chosen, or the first of the Mac's it has. Given
     the choice rather than reading it back: what was just written is not read back at once */
  static func next(for c: String) -> String {
    if !c.isEmpty { return Bundle.preferredLocalizations(from: choices, forPreferences: [c]).first ?? "en" }
    let mac = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleLanguages"] as? [String]
    return Bundle.preferredLocalizations(from: choices, forPreferences: mac ?? ["en"]).first ?? "en"
  }
  /* words in a language the app is not showing yet: the one just chosen speaks for itself */
  static func said(_ r: LocalizedStringResource, in code: String) -> String {
    var r = r; r.locale = Locale(identifier: code); return String(localized: r)
  }
  /* quit, then open again once this process is gone */
  @MainActor static func relaunch() {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = ["-c", "while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$0\"",
                   Bundle.main.bundlePath]
    try? p.run()
    NSApp.terminate(nil)
  }
}

/* Settings' Language row, under Appearance: the Mac's own, or one of the app's languages. A change asks, in the
   language chosen, to open the app again now; Later leaves that line, in the same language, with its button */
struct LanguagePicker: View {
  @State private var chosen = AppLanguage.chosen
  @State private var asking = false
  private var app: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "" }
  var body: some View {
    let next = AppLanguage.next(for: chosen)
    Picker("Language", selection: $chosen) {
      Text("System Language").tag("")
      Divider()
      ForEach(AppLanguage.choices, id: \.self) { Text(verbatim: AppLanguage.name($0)).tag($0) }
    }
    .onChange(of: chosen) { _, v in
      AppLanguage.chosen = v
      asking = AppLanguage.next(for: v) != AppLanguage.shown
    }
    .alert(AppLanguage.said("Relaunch \(app) to switch to \(AppLanguage.name(next))?", in: next), isPresented: $asking) {
      Button(AppLanguage.said("Relaunch", in: next)) { AppLanguage.relaunch() }
      Button(AppLanguage.said("Later", in: next), role: .cancel) {}
    }
    if next != AppLanguage.shown {
      HStack {
        Text(AppLanguage.said("Shown when \(app) opens again", in: next)).foregroundStyle(.secondary)
        Spacer()
        Button(AppLanguage.said("Relaunch", in: next)) { AppLanguage.relaunch() }
      }
    }
  }
}

/* the Settings window: one, made when first asked for, holding the app's pane */
@MainActor enum SettingsWindow {
  private static var window: NSWindow?
  static func show<Pane: View>(_ pane: () -> Pane) {
    if window == nil {
      let w = NSWindow(contentViewController: NSHostingController(rootView: pane()))
      w.title = String(localized: "Settings")
      w.styleMask = [.titled, .closable]
      w.isReleasedWhenClosed = false
      w.center()
      window = w
    }
    window?.makeKeyAndOrderFront(nil)
  }
  /* the same window in the Mac's toolbar tabs, for an app whose settings are more than one subject: a pane each, the
     window fitted to the tab shown and titled by it */
  struct Tab {
    let title: LocalizedStringResource, symbol: String, pane: AnyView
    init<V: View>(_ title: LocalizedStringResource, symbol: String, _ pane: V) { self.title = title; self.symbol = symbol; self.pane = AnyView(pane) }
  }
  static func show(tabs: [Tab]) {
    if window == nil {
      let tc = NSTabViewController()
      tc.tabStyle = .toolbar
      for t in tabs {
        let h = NSHostingController(rootView: t.pane)
        h.sizingOptions = .preferredContentSize
        let item = NSTabViewItem(viewController: h)
        item.label = String(localized: t.title)
        item.image = NSImage(systemSymbolName: t.symbol, accessibilityDescription: nil)
        tc.addTabViewItem(item)
      }
      let w = NSWindow(contentViewController: tc)
      w.styleMask = [.titled, .closable]
      w.toolbarStyle = .preference
      w.isReleasedWhenClosed = false
      w.center()
      window = w
    }
    window?.makeKeyAndOrderFront(nil)
  }
}
