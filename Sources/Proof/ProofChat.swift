// A PDF's Chat in Proof, the column's fourth pane after Contents, Pages and Marks. Its context is a folder of Proof's
// own holding the PDF alone, read-only, so the agent reads the one file once rather than with every question. A hard
// link, not a symbolic one (Claude Code's search does not follow those); a copy where a link cannot be made. A paper of
// Papers' library has its conversation in Proof, not in Papers: no app shares another's conversations. No Chat on a
// LaTeX build (SyncTeX beside it): papers are written with an agent in the project already.
import AppKit
import Combine
import PDFKit
import SwiftUI
import ProofCore

@MainActor enum ProofChat {
    private static var chats: [URL: Chat] = [:]

    /// A picture kept beside the PDF's copy for its Chat (its pictures/ folder), its path; nil when it cannot be written.
    static func keep(_ png: Data, for pdf: URL) -> String? {
        let folder = chat(for: pdf).folder.appendingPathComponent("pictures", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(UUID().uuidString + ".png")
        return (try? png.write(to: file)) != nil ? file.path : nil
    }

    /// Proof's own folders for loose PDFs: Application Support/Proof/Chats/<hash of the PDF's path>.
    static var home: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Proof/Chats")
    }

    static func chat(for pdf: URL) -> Chat {
        // a directory's URL from the start: appendingPathComponent adds the trailing slash only once the folder exists,
        // so the key would change after the first call and a second Chat be made
        let folder = home.appendingPathComponent(folderName(pdf), isDirectory: true)
        if let c = chats[folder] { return c }
        let fm = FileManager.default, file = folder.appendingPathComponent(pdf.lastPathComponent)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        if !fm.fileExists(atPath: file.path), (try? fm.linkItem(at: pdf, to: file)) == nil {
            try? fm.copyItem(at: pdf, to: file)   // another volume: a copy, marked so the clean-up does not take it for a PDF gone
            fm.createFile(atPath: folder.appendingPathComponent(".copy").path, contents: nil)
        }
        try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: folder.path)   // used now: kept another 30 days
        let c = Chat(doc: "pdf:" + folder.lastPathComponent, folder: folder)
        c.tools = "Read,Grep,Glob"   // read-only: nothing of the person's beside it to change
        c.standing = Chat.standing(pdf: pdf.lastPathComponent)
        tools(c, pdf)
        chats[folder] = c; return c
    }

    /// each turn told to ProofTools, for the marks it adds
    private static func tools(_ c: Chat, _ pdf: URL) {
        c.servers["proof"] = ProofTools.address(chat: c.doc, pdf: pdf)
        c.standing = (c.standing ?? "") + Chat.checking
        c.willAsk = { ProofTools.turn[c.doc] = $0 }
    }
    /// A PDF open in a window, counted for the Dock's badge.
    static func opened(_ pdf: URL) {
        open[doc(for: pdf), default: 0] += 1; badge()
    }
    static func closed(_ pdf: URL) {
        let d = doc(for: pdf)
        if let n = open[d] { open[d] = n > 1 ? n - 1 : nil }
        badge()
    }

    static func doc(for pdf: URL) -> String { "pdf:" + folderName(pdf) }

    /// the hash of its path, or, once renamed or moved while open, the folder it had: Claude Code keeps a conversation
    /// by its folder
    private static let movesKey = "chatMoves"
    private static func folderName(_ pdf: URL) -> String {
        let h = hash(pdf.standardizedFileURL.path)
        return (UserDefaults.standard.dictionary(forKey: movesKey)?[h] as? String) ?? h
    }
    /// the folder's own link to the PDF needs nothing: a hard link, it is the same file still
    static func moved(from old: URL, to new: URL) {
        closed(old)
        let was = folderName(old)
        var moves = UserDefaults.standard.dictionary(forKey: movesKey) ?? [:]
        moves[hash(new.standardizedFileURL.path)] = was
        if moves.count > 300 { moves.removeValue(forKey: moves.keys.first!) }
        UserDefaults.standard.set(moves, forKey: movesKey)
        if let c = chats[home.appendingPathComponent(was, isDirectory: true)] { _ = ProofTools.address(chat: c.doc, pdf: new) }
        opened(new)
    }
    /// the open PDFs by document, a PDF open twice counted once: the Dock counts those with a reply not yet seen
    private static var open: [String: Int] = [:]
    static var opens: Int { open.values.reduce(0, +) }   // tools/proof-tabs.sh: one a PDF open, however it moved
    private static var watch: AnyCancellable?
    private static func badge() {
        if watch == nil { watch = ChatUnread.shared.$docs.sink { docs in MainActor.assumeIsolated { ChatUnread.badge(open.keys.filter(docs.contains).count) } } }
        ChatUnread.badge(open.keys.filter(ChatUnread.shared.docs.contains).count)
    }

    /// a folder goes when its PDF is gone (its own link the file's last, nlink 1) or unused for 30 days, as long as
    /// Claude Code keeps a conversation (its cleanupPeriodDays)
    static func clean() {
        let fm = FileManager.default
        guard let folders = try? fm.contentsOfDirectory(at: home, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let old = Date().addingTimeInterval(-30 * 24 * 3600)
        for f in folders {
            let used = (try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let files = (try? fm.contentsOfDirectory(atPath: f.path)) ?? []
            let orphan = !files.contains(".copy") && files.allSatisfy { name in
                ((try? fm.attributesOfItem(atPath: f.appendingPathComponent(name).path)[.referenceCount]) as? Int ?? 1) <= 1
            }
            if used < old || orphan { try? fm.trashItem(at: f, resultingItemURL: nil) }
        }
    }

    private static func hash(_ s: String) -> String {
        var h: UInt64 = 1469598103934665603   // FNV-1a, 64 bits: a short, stable name
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return String(h, radix: 16)
    }
}

// The chat's citations in Proof (Quotes.swift): a click lights the words as \lv lights a line, the move to them a jump,
// so Ctrl-o comes back from it. Another paper's (<key>:N) opens in its own window, found beside this one in Papers'
// library.
extension Reader {
    /// Where a step of the chat goes in Proof: a quote found or marked, lit where it is (another paper's in its window).
    var chatPlace: (ChatStep) -> (() -> Void)? {
        { [weak self] s in
            let tool = s.tool.components(separatedBy: "__").last ?? s.tool
            guard ["find_text", "add_mark"].contains(tool), !s.detail.isEmpty, !s.failed else { return nil }
            return { self?.openCite(ChatCite(words: s.detail, quoted: true, paper: s.paper, page: 1)) }
        }
    }
    var chatCites: ChatCites {
        ChatCites(found: { [weak self] c in self?.citeFound(c) ?? false }, open: { [weak self] c in self?.openCite(c) })
    }
    /// The PDF a citation names: this one, or another paper's of the library (its folder beside this paper's).
    func citedPDF(_ c: ChatCite) -> URL? {
        guard let key = c.paper else { return url }
        let folder = url.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(key)
        let main = folder.appendingPathComponent(key + ".pdf")
        return FileManager.default.fileExists(atPath: main.path) ? main : nil
    }
    func citeFound(_ c: ChatCite) -> Bool? {
        guard let u = citedPDF(c) else { return false }
        return CiteChecks.shared.found(c, in: u)
    }
    func openCite(_ c: ChatCite) {
        guard let u = citedPDF(c) else { NSSound.beep(); return }
        if u == url { _ = showCite(c); return }
        guard let app = NSApp.delegate as? App, let r = app.reader(for: u.path) else { NSSound.beep(); return }
        DispatchQueue.main.async { _ = r.reader.showCite(c) }
    }
}

/// A turn's foot when it marked the PDF: Undo takes the turn's marks away together.
struct AddedMarks: View {
    let turn: UUID
    let undo: ([(PDFAnnotation, PDFPage)]) -> Void
    @State private var undone = false
    var body: some View {
        let made = ProofTools.added[turn] ?? []
        let count = Set(made.compactMap { $0.0.value(forAnnotationKey: .name) as? String }).count
        if count > 0 {
            ChatTurnFoot(note: undone ? Text("Undone", comment: "A chat turn's marks taken away") : count == 1 ? Text("Added 1 mark", comment: "Under a chat turn: the agent marked the PDF") : Text("Added \(count) marks", comment: "Under a chat turn: the agent marked the PDF")) {
                if !undone {
                    Button("Undo") { undo(made.filter { $0.1.annotations.contains($0.0) }); undone = true }
                }
            }
        }
    }
}
