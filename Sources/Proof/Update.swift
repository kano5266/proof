import AppKit
import SwiftUI

/// The public Proof's update check: GitHub's latest release, asked a few seconds after launch and then at most once a
/// day while Settings' "Check for updates automatically" is on. A newer one is a small capsule in the open sidebar's
/// top row, never a window: an editor brings Proof forward in the middle of a build.
@MainActor final class Updates: ObservableObject {
    static let shared = Updates()
    struct Release: Equatable { let version: String; let notes: [String]; let page: URL }
    /// a newer release, not skipped: the capsule shows while it is set
    @Published var available: Release?
    @Published var cardShown = false
    /// the capsule's place in the sidebar's row, in the frame's space ("proofFrame"), where UpdateDrop draws it
    @Published var badgeFrame: CGRect = .zero

    private var feed: URL {
        return URL(string: "https://api.github.com/repos/kano5266/proof/releases/latest")!
    }
    var mine: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }
    private var timer: Timer?
    private let d = UserDefaults.standard

    /// The last check's find shown at once, since a relaunch within the day does not ask again.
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

    /// By hand (the menu), every outcome is said, a skipped release too; on its own, only a newer release not skipped,
    /// and no error.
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

    fileprivate func set(_ r: Release?) {
        guard r != available else { return }
        withTransaction(Transaction(animation: MarkBar.motion(r != nil))) { available = r }
    }

    /// The card hangs from the capsule in the sidebar's top row, so the sidebar opens first; with no window, an alert.
    private func show() {
        guard let r = available else { return }
        let app = NSApp.delegate as? App
        if let w = app?.front ?? app?.readers.values.first {   // the key window's, else any
            let opening = !w.sidebarShown
            if opening { w.toggleContents() }
            DispatchQueue.main.asyncAfter(deadline: .now() + (opening ? 0.45 : 0)) { Updates.shared.setCard(true) }
        } else {
            let a = NSAlert()
            a.messageText = String(localized: "Proof \(r.version) is available")
            a.informativeText = String(localized: "You have \(mine).")
            a.addButton(withTitle: String(localized: "Download")); a.addButton(withTitle: String(localized: "Skip This Version"))
            a.addButton(withTitle: String(localized: "Not Now"))
            switch a.runModal() { case .alertFirstButtonReturn: download(); case .alertSecondButtonReturn: skip(); default: break }
        }
    }

    func setCard(_ on: Bool) { withAnimation(GlassDrop.morph) { cardShown = on } }
    func download() { if let r = available { NSWorkspace.shared.open(r.page) }; setCard(false) }
    /// the capsule removed while the card morphs back into it goes at once, with no dissolve, so it waits for the morph
    func skip() {
        if let r = available { d.set(r.version, forKey: "skippedVersion") }
        setCard(false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { Updates.shared.set(nil) }
    }

    private func alert(_ title: String, _ text: String) {
        let a = NSAlert(); a.messageText = title; a.informativeText = text; a.runModal()
    }

    /// No release published yet (GitHub's 404) is no newer one.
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

    /// 0.10 is newer than 0.9; a missing number is 0
    static func newer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }
}

/// The capsule's place in the open sidebar's top row (ProofFrame.swift's ColumnCard), level with the window's buttons,
/// not with the sidebar button, which sits lower: kept empty and measured, the capsule itself drawn by UpdateDrop over
/// both cards, since the sidebar's card clips what it holds and the card the capsule grows into is wider than it.
struct UpdateBadge: View {
    let dy: CGFloat
    @ObservedObject private var updates = Updates.shared
    @State private var place: CGRect = .zero
    var body: some View {
        if updates.available != nil {
            // the full words where the row has the room, "Update" where it is narrower, none if even that would not fit
            ViewThatFits(in: .horizontal) { UpdateCapsule(short: false) {}; UpdateCapsule(short: true) {}; Color.clear.frame(width: 0, height: 0) }
                .hidden()
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("proofFrame")) } action: { place = $0; report() }
                .onChange(of: dy) { report() }
        }
    }
    private func report() { updates.badgeFrame = place.offsetBy(dx: 0, dy: dy) }
}

/// The app colour at 70 %: between the chosen glass's 40 % and Proof's "on".
struct UpdateCapsule: View {
    static let strength = 0.7
    let short: Bool
    var drop: Namespace.ID? = nil
    let action: () -> Void
    @AppStorage("colour") private var colour = AppColour.blue.rawValue
    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: "arrow.down.circle.fill")
                Text(short ? String(localized: "Update", comment: "the sidebar's capsule when a newer Proof is out, short for Update Available") : String(localized: "Update Available"))
            }
            .font(.caption.weight(.semibold)).lineLimit(1)
            .padding(.horizontal, 6).frame(height: 18)
            .rimmedGlass(FrameGlass.regular.tint((AppColour(rawValue: colour) ?? .blue).tone.opacity(Self.strength)).interactive(), in: Capsule())
            .glassID(drop)
        }
        .buttonStyle(.plain).fixedSize()
    }
}

/// The capsule over both cards at its place in the sidebar's row, growing into the update card and back
/// (GlassDrop.swift, GlassDrop); a click elsewhere or Esc closes it.
struct UpdateDrop: View {
    let shown: Bool
    @ObservedObject private var updates = Updates.shared
    @Namespace private var drop
    var body: some View {
        ZStack(alignment: .topLeading) {
            GlassDropBackdrop(open: $updates.cardShown)
            if shown, let r = updates.available {
                let f = updates.badgeFrame
                GlassDropContainer(open: updates.cardShown, spacing: 0) {
                    ZStack(alignment: .topLeading) {
                        if updates.cardShown {
                            UpdateCard(release: r).floatingGlass(.plain)
                                .glassID("update", in: drop)
                                .glassDropCard(updates.cardShown)
                                .blurDropGrows(from: .topLeading)
                        } else {
                            ViewThatFits(in: .horizontal) {
                                UpdateCapsule(short: false, drop: drop) { GlassDrop.set($updates.cardShown, true) }
                                UpdateCapsule(short: true, drop: drop) { GlassDrop.set($updates.cardShown, true) }
                            }
                            .frame(width: f.width, height: f.height)
                            .glassTransition(.materialize)
                            .help(String(localized: "Proof \(r.version) is available"))
                        }
                    }
                    .fixedSize()
                }
                .offset(x: f.minX, y: f.minY)
            }
        }
    }
}
private extension View {
    @ViewBuilder func glassID(_ space: Namespace.ID?) -> some View {
        if let space { glassID("update", in: space) } else { self }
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

/// A plain floating card: its words 18 in, its buttons 8 from the edges in a card's white (FloatingCard.swift)
struct UpdateCard: View {
    let release: Updates.Release
    var body: some View {
      VStack(alignment: .leading, spacing: 0) {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 11) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Proof \(release.version)").font(.title3.weight(.semibold))
                    Text("You have \(Updates.shared.mine).").font(.callout).foregroundStyle(.secondary)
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
                .font(.body)
            }
        }
        HStack(spacing: Frame.buttonGap) {
            Spacer()
            CardButton(title: "Skip This Version", help: "Skip This Version") { Updates.shared.skip() }
            CardButton(title: "Download", help: "Download", lit: true) { Updates.shared.download() }
        }
        .floatingButtons()
      }
      .frame(width: 300 - 2 * Frame.floatingTextInset)
      .onCardGlass()
    }
}
