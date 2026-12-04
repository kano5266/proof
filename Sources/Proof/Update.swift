import AppKit
import SwiftUI

/// The public Proof's update check. GitHub's latest release is asked a few seconds after launch and then at most once a
/// day, while Settings' "Check for updates automatically" is on (on, with no first-launch question). A newer one is a
/// small tinted capsule in the open sidebar's top row (ColumnCard), never a window: Proof is often brought forward by
/// an editor in the middle of a build, and an update is neither important nor urgent. Its card says the version and
/// what changed; Download opens the release's page, Skip This Version hides that version until a newer one. Check for
/// Updates… in the Proof menu asks at once and always answers.
@MainActor final class Updates: ObservableObject {
    static let shared = Updates()
    struct Release: Equatable { let version: String; let notes: [String]; let page: URL }
    /// a newer release, not skipped: the capsule shows while it is set
    @Published var available: Release?
    @Published var cardShown = false

    /// GitHub's latest release of Proof.
    private var feed: URL {
        return URL(string: "https://api.github.com/repos/kano5266/proof/releases/latest")!
    }
    var mine: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }
    private var timer: Timer?
    private let d = UserDefaults.standard

    /// At launch: what the last check found (a relaunch within the day keeps showing it), the first check 5 seconds on,
    /// then a look every hour that asks only once a day has passed.
    func start() {
        d.register(defaults: ["checkForUpdates": true])
        if let f = d.dictionary(forKey: "updateFound"), let v = f["version"] as? String, let p = (f["page"] as? String).flatMap(URL.init(string:)),
           Self.newer(v, than: mine), v != d.string(forKey: "skippedVersion") {
            available = Release(version: v, notes: f["notes"] as? [String] ?? [], page: p)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { Updates.shared.checkIfDue() }
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in Task { @MainActor in Updates.shared.checkIfDue() } }
    }

    func checkIfDue() {
        guard d.bool(forKey: "checkForUpdates") else { return }
        if let last = d.object(forKey: "lastUpdateCheck") as? Date, Date().timeIntervalSince(last) < 86400 { return }
        Task { await check(byHand: false) }
    }

    /// Asks GitHub. By hand (the menu), every outcome is said: the card for a newer release (a skipped one too), else
    /// an alert. On its own, only a newer release not skipped is shown, and nothing is said of an error.
    func check(byHand: Bool) async {
        let release: Release?
        do { release = try await fetch() } catch {
            if byHand { alert(String(localized: "Couldn’t check for updates"), String(localized: "Check your connection and try again.")) }
            return
        }
        d.set(Date(), forKey: "lastUpdateCheck")
        guard let r = release, Self.newer(r.version, than: mine) else {
            set(nil); d.removeObject(forKey: "updateFound")
            if byHand { alert(String(localized: "Proof is up to date"), String(localized: "\(mine) is the newest version.")) }
            return
        }
        d.set(["version": r.version, "notes": r.notes, "page": r.page.absoluteString], forKey: "updateFound")
        if byHand { set(r); show() }
        else if r.version != d.string(forKey: "skippedVersion") { set(r) }
    }

    /// The capsule formed or taken away as Proof's own glass comes and goes (the back pill's, MarkBar.motion: formed
    /// fast then settling, taken away eased out)
    fileprivate func set(_ r: Release?) {
        guard r != available else { return }
        withTransaction(Transaction(animation: MarkBar.motion(r != nil))) { available = r }
    }

    /// The card, from the menu: the front window's sidebar opened first; with no window, an alert says the same.
    private func show() {
        guard let r = available else { return }
        let app = NSApp.delegate as? App
        if let w = app?.front ?? app?.readers.values.first {   // the key window's, else any
            let opening = !w.sidebarShown
            if opening { w.toggleContents() }
            DispatchQueue.main.asyncAfter(deadline: .now() + (opening ? 0.45 : 0)) { Updates.shared.cardShown = true }
        } else {
            let a = NSAlert()
            a.messageText = String(localized: "Proof \(r.version) is available")
            a.informativeText = String(localized: "You have \(mine).")
            a.addButton(withTitle: String(localized: "Download")); a.addButton(withTitle: String(localized: "Skip This Version"))
            a.addButton(withTitle: String(localized: "Not Now"))
            switch a.runModal() { case .alertFirstButtonReturn: download(); case .alertSecondButtonReturn: skip(); default: break }
        }
    }

    func download() { if let r = available { NSWorkspace.shared.open(r.page) }; cardShown = false }
    /// Skipped: the card closed first, then the capsule taken away once the popover has gone
    func skip() {
        if let r = available { d.set(r.version, forKey: "skippedVersion") }
        cardShown = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { Updates.shared.set(nil) }
    }

    private func alert(_ title: String, _ text: String) {
        let a = NSAlert(); a.messageText = title; a.informativeText = text; a.runModal()
    }

    /// The latest release: its tag as the version (a leading v dropped), what changed (the body's list items, five at
    /// most, else its first paragraph) and its page. No release published yet is no newer one.
    private func fetch() async throws -> Release? {
        var q = URLRequest(url: feed, timeoutInterval: 20)
        q.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        q.setValue("Proof/\(mine)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: q)
        if let h = response as? HTTPURLResponse {
            if h.statusCode == 404 { return nil }
            guard h.statusCode == 200 else { throw URLError(.badServerResponse) }
        }
        guard let j = try JSONSerialization.jsonObject(with: data) as? [String: Any], let tag = j["tag_name"] as? String,
              let page = (j["html_url"] as? String).flatMap(URL.init(string:)) else { throw URLError(.cannotParseResponse) }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        return Release(version: version, notes: Self.notes(j["body"] as? String ?? ""), page: page)
    }

    static func notes(_ body: String) -> [String] {
        let lines = body.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        let items = lines.filter { $0.hasPrefix("- ") || $0.hasPrefix("* ") }.map { String($0.dropFirst(2)) }
        if !items.isEmpty { return Array(items.prefix(5)) }
        let first = lines.drop { $0.isEmpty || $0.hasPrefix("#") }.prefix { !$0.isEmpty }.joined(separator: " ")
        return first.isEmpty ? [] : [first.count > 240 ? String(first.prefix(240)) + "…" : first]
    }

    /// Whether version a is newer than b, by their numbers in turn (0.10 after 0.9; a missing one is 0)
    static func newer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }
}

/// The capsule in the open sidebar's top row, by the window's buttons and on their line: 18 high, an arrow and its
/// words at 10 in the text's colour, on the app colour at 70 %. Opens the card.
struct UpdateBadge: View {
    static let strength = 0.7
    @ObservedObject private var updates = Updates.shared
    @AppStorage("colour") private var colour = AppColour.blue.rawValue
    var body: some View {
        GlassEffectContainer(spacing: 0) {
            if let r = updates.available {
                // the full words where the row has the room, "Update" where it is narrower, none if even that would not fit
                ViewThatFits(in: .horizontal) { capsule(short: false); capsule(short: true); Color.clear.frame(width: 0, height: 0) }
                    .glassEffectTransition(.materialize)
                    .help(String(localized: "Proof \(r.version) is available"))
                    .popover(isPresented: $updates.cardShown, arrowEdge: .bottom) { UpdateCard(release: r) }
            }
        }
    }
    private func capsule(short: Bool) -> some View {
        Button { updates.cardShown.toggle() } label: {
            HStack(spacing: 3) {
                Image(systemName: "arrow.down.circle.fill")
                Text(short ? String(localized: "Update", comment: "the sidebar's capsule when a newer Proof is out, short for Update Available") : String(localized: "Update Available"))
            }
            .font(.system(size: 10, weight: .semibold)).lineLimit(1)
            .padding(.horizontal, 6).frame(height: 18)
            .glassEffect(Glass.regular.tint((AppColour(rawValue: colour) ?? .blue).tone.opacity(Self.strength)).interactive(), in: Capsule())
        }
        .buttonStyle(.plain).fixedSize()
    }
}

/// The window's buttons' line in a row: how far their middle lies above (−) or below (+) the middle of the view it is
/// set behind, in points, from the close button itself (AppKit's place, lowered by the frame's LowerButtons, so no
/// constant of ours says it). None in full screen, where they stand in the bar's own window.
struct LightsLine: NSViewRepresentable {
    @Binding var dy: CGFloat
    func makeNSView(context: Context) -> Probe {
        let v = Probe()
        v.report = { d in DispatchQueue.main.async { if abs(d - dy) > 0.25 { dy = d } } }
        return v
    }
    func updateNSView(_ v: Probe, context: Context) { v.measure() }
    final class Probe: NSView {
        var report: (CGFloat) -> Void = { _ in }
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        override func layout() { super.layout(); measure() }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); DispatchQueue.main.async { self.measure() } }
        func measure() {
            guard let w = window, let b = w.standardWindowButton(.closeButton), b.window === w, let up = b.superview else { return }
            let lights = up.convert(b.frame, to: nil), mine = convert(bounds, to: nil)   // the window's own, y up
            report(mine.midY - lights.midY)
        }
    }
}

/// The card: Proof's icon, the version and yours, what changed, Skip This Version and Download.
struct UpdateCard: View {
    let release: Updates.Release
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 11) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Proof \(release.version)").font(.system(size: 15, weight: .bold))
                    Text("You have \(Updates.shared.mine).").font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            if !release.notes.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(release.notes, id: \.self) { n in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(verbatim: "•")
                            Text((try? AttributedString(markdown: n, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(n))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .font(.system(size: 12.5))
            }
            HStack(spacing: 8) {
                Spacer()
                CardButton(title: "Skip This Version", help: "Skip This Version") { Updates.shared.skip() }
                CardButton(title: "Download", help: "Download", lit: true) { Updates.shared.download() }
            }
        }
        .padding(16).frame(width: 300)
        .modifier(ProofGlassRoot())
    }
}
