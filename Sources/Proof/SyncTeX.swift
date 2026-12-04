// SyncTeX: a source line's place in the PDF and a place's source line, read by TeX Live's own SyncTeX parser built into
// Proof, and the line shown in the editor. Proof's, used by its Reader (Reader.swift).
import AppKit

// the tools, by their full paths: an app opened from the Finder or the Dock has no shell's PATH
func tool(_ name: String) -> String {
    for dir in ["/opt/homebrew/bin", "/usr/local/bin", "/Library/TeX/texbin", "/usr/bin"] {
        let path = "\(dir)/\(name)"
        if FileManager.default.isExecutableFile(atPath: path) { return path }
    }
    return name
}

// ---------- SyncTeX ----------

/// The boxes a source line made, each in its page's own points with the origin at the page's top left: the parser's
/// visible box (its offset and magnification applied, so a DVI route's build too), from its top (v − height) down past
/// its baseline by its depth, as the parser's own documentation draws it and `synctex view`'s h, v, W and H gave it.
struct Box { let page: Int; let rect: CGRect }

func forwardSearch(pdf: String, tex: String, line: Int) -> [Box] {
    guard let scanner = synctex_scanner_new_with_output_file(pdf, nil, 1) else { return [] }
    defer { synctex_scanner_free(scanner) }
    var boxes: [Box] = []
    guard synctex_display_query(scanner, tex, Int32(line), 0, 0) > 0 else { return [] }
    while let node = synctex_scanner_next_result(scanner) {
        let page = Int(synctex_node_page(node))
        let h = Double(synctex_node_box_visible_h(node)), v = Double(synctex_node_box_visible_v(node))
        let w = Double(synctex_node_box_visible_width(node))
        let up = Double(synctex_node_box_visible_height(node)), down = Double(synctex_node_box_visible_depth(node))
        if page > 0 { boxes.append(Box(page: page, rect: CGRect(x: h, y: v - up, width: w, height: up + down))) }
    }
    return boxes
}

/// What a source line made, as the reader should see it: the page to go to and the boxes to mark there, the first in
/// reading order (left column before right, then down). TeX's report names more than the line's text: for a line during
/// which a page was finished, it names that page's furniture too (its text block, a page or a column tall; its empty
/// head; its foot; a figure on it) and none of the line's own text there, which comes on the next page. So a page with
/// a box of furniture's size is passed over while another has the line's boxes, and a box beyond a text block is never
/// taken (a line whose every page was finished still has its text there); then the earliest page is taken, and each box
/// on it is marked, not one rectangle round them all (a paragraph across the column break would have covered the page's
/// width). Found on a two-column paper built for it, after Skim's and Sioyek's code.
func pickBoxes(_ boxes: [Box], pageSize: (Int) -> CGSize?) -> (page: Int, rects: [CGRect])? {
    func furniture(_ b: Box) -> Bool { b.rect.height < 1 || b.rect.height > (pageSize(b.page)?.height ?? 792) / 4 }
    let finished = Set(boxes.filter(furniture).map(\.page))
    // a page's text block, where TeX names it: what lies wholly above or below it is the page's head or foot, not text
    var block: [Int: CGRect] = [:]
    for b in boxes where b.rect.height > (pageSize(b.page)?.height ?? 792) / 4 { block[b.page] = block[b.page, default: .null].union(b.rect) }
    func outside(_ b: Box) -> Bool { guard let t = block[b.page] else { return false }; return b.rect.minY >= t.maxY || b.rect.maxY <= t.minY }
    let lines = boxes.filter { !furniture($0) && !outside($0) }
    let clean = lines.filter { !finished.contains($0.page) }
    let use = clean.isEmpty ? lines : clean
    guard let page = use.map(\.page).min() else {
        // nothing of a line's size (a line that only finished a page): that page, at the top of its first box, unmarked
        return boxes.first.map { ($0.page, [CGRect(x: $0.rect.minX, y: $0.rect.minY, width: $0.rect.width, height: 0)]) }
    }
    let half = (pageSize(page)?.width ?? 612) / 2
    var rects: [CGRect] = []
    for b in use where b.page == page && !rects.contains(b.rect) { rects.append(b.rect) }
    rects.sort { ($0.minX >= half ? 1 : 0, $0.minY) < ($1.minX >= half ? 1 : 0, $1.minY) }
    return (page, rects)
}

/// Where a point on a page came from: the source file and its line, the parser's first answer, as `synctex edit` gave
/// it (top-left page points).
func backwardSearch(pdf: String, page: Int, x: Double, y: Double) -> (file: String, line: Int)? {
    guard let scanner = synctex_scanner_new_with_output_file(pdf, nil, 1) else { return nil }
    defer { synctex_scanner_free(scanner) }
    guard synctex_edit_query(scanner, Int32(page), Float(x), Float(y)) > 0, let node = synctex_scanner_next_result(scanner),
          let cname = synctex_scanner_get_name(scanner, synctex_node_tag(node)) else { return nil }
    let line = Int(synctex_node_line(node))
    // TeX records an absolute path (with a /./ tidied away here); a relative one is the PDF's folder's
    let name = String(cString: cname)
    let file = name.hasPrefix("/") ? (name as NSString).standardizingPath
        : URL(fileURLWithPath: pdf).deletingLastPathComponent().appendingPathComponent(name).standardizedFileURL.path
    return line > 0 ? (file, line) : nil
}

/// The app the editor runs in (a terminal, for Neovim), found as the last request to show a line came in: Proof does
/// not come forward for one, so the app in front then is the one that asked. Given the keys back after a jump to the
/// source, so that Cmd+click leaves the hand in the text as \lv does. Unknown until an editor has asked for a line: the
/// keys then stay here.
nonisolated(unsafe) var editorApp: NSRunningApplication?

func noteEditor() {
    guard let front = NSWorkspace.shared.frontmostApplication,
          front.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
    editorApp = front
}

/// The editors Cmd+click can open a line in (Settings › LaTeX), after Skim's presets (SKSyncPreferences: each one's app
/// and command), kept to the Vim family Proof is made for and the editors most of the rest use: a name; its app, found
/// by its id wherever it is installed, else by its name in /Applications or ~/Applications; for an editor run in a
/// terminal, its program instead; and the command, `%app` the app's path, `%file` (quoted for the shell) and `%line`
/// filled in. Neovim with vimtex is the default, an empty command.
struct Editor {
    let name: String, apps: [String], ids: [String], program: String?, command: String
    init(name: String, app: String?, also: [String] = [], ids: [String], program: String?, command: String) {
        self.name = name; self.apps = (app.map { [$0] } ?? []) + also; self.ids = ids; self.program = program; self.command = command
    }
    var app: String? { apps.first }
    static let all: [Editor] = [
        Editor(name: "Neovim (vimtex)", app: nil, ids: [], program: "nvim", command: ""),
        // vimtex's own for Vim (its documentation: a Vim with +clientserver, the server vimtex started)
        Editor(name: "Vim (vimtex)", app: nil, ids: [], program: "vim", command: "vim -v --not-a-term -T dumb -c \"VimtexInverseSearch %line %file\""),
        Editor(name: "MacVim", app: "MacVim", ids: ["org.vim.MacVim"], program: nil,
               command: "\"%app/Contents/bin/mvim\" --remote-silent +%line %file"),
        Editor(name: "VS Code", app: "Visual Studio Code", ids: ["com.microsoft.VSCode"], program: nil,
               command: "\"%app/Contents/Resources/app/bin/code\" --goto %file:%line"),
        // Cursor's and Zed's command once installed (their own menu's "Install … command"), else the one inside the app
        Editor(name: "Cursor", app: "Cursor", ids: ["com.todesktop.230313mzl4w4u92"], program: nil,
               command: "{ command -v cursor >/dev/null && cursor --goto %file:%line; } || \"%app/Contents/Resources/app/bin/cursor\" --goto %file:%line"),
        Editor(name: "Zed", app: "Zed", ids: ["dev.zed.Zed"], program: nil,
               command: "{ command -v zed >/dev/null && zed %file:%line; } || \"%app/Contents/MacOS/cli\" %file:%line"),
    ]
    /// The editor a command is, nil for one's own.
    static func preset(for command: String) -> Editor? { all.first { $0.command == command } }
    /// Where its app is installed, nil when it is not (or it has none).
    var appURL: URL? {
        for id in ids { if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { return u } }
        for app in apps {
            for dir in ["/Applications", NSHomeDirectory() + "/Applications", "/Applications/Setapp"] {
                let u = URL(fileURLWithPath: dir).appendingPathComponent(app + ".app")
                if FileManager.default.fileExists(atPath: u.path) { return u }
            }
        }
        return nil
    }
    /// Whether it is here: its app, or its program on the paths Proof's commands are given.
    var installed: Bool { app != nil ? appURL != nil : program.map { tool($0).hasPrefix("/") } ?? true }
    /// Whether it finds the file through vimtex, which knows the Vim that has it open.
    var throughVimtex: Bool { name.contains("vimtex") }
    /// What it runs, as shown in Settings: its own app's path in place of %app.
    var shown: String {
        if command.isEmpty { return "nvim --headless -c \"VimtexInverseSearch %line %file\"" }
        return appURL.map { command.replacingOccurrences(of: "%app", with: $0.path) } ?? command
    }
}

/// The source line, shown in the editor: the editor chosen in Settings (Editor; Neovim with vimtex by default, as
/// Skim's jump back finds the Neovim that has the file open), or a command of one's own, %file and %line filled in. The
/// editor's app, once one has asked for a line, is given the keys first. `done` hears, on the main thread, nil when the
/// editor was asked, else why not.
func showInEditor(file: String, line: Int, done: @escaping (String?) -> Void = { _ in }) {
    if let app = editorApp, !app.isTerminated { NSApp.yieldActivation(to: app); app.activate() }
    let cmd = (UserDefaults.standard.string(forKey: "editor") ?? "").trimmingCharacters(in: .whitespaces)
    func failed(_ why: String) { DispatchQueue.main.async { done(why) } }
    // the program and its arguments: Neovim's run as it is, any other through the shell
    var exe = "/bin/sh", args: [String], editor = Editor.preset(for: cmd)
    if cmd.isEmpty {
        editor = Editor.all[0]
        guard editor!.installed else { failed(String(localized: "\(editor!.name) is not installed", comment: "Cmd+click: the editor chosen in Settings")); return }
        exe = tool("nvim"); args = ["--headless", "-c", "VimtexInverseSearch \(line) '\(file.replacingOccurrences(of: "'", with: "''"))'"]
    } else {
        if let e = editor, !e.installed { failed(String(localized: "\(e.name) is not installed", comment: "Cmd+click: the editor chosen in Settings")); return }
        let quoted = "'" + file.replacingOccurrences(of: "'", with: "'\\''") + "'"
        args = ["-c", cmd.replacingOccurrences(of: "%app", with: editor?.appURL?.path ?? "")
            .replacingOccurrences(of: "%file", with: quoted).replacingOccurrences(of: "%line", with: String(line))]
    }
    let name = editor?.name ?? String(localized: "The editor", comment: "Cmd+click: one's own command, in a sentence")
    DispatchQueue.global().async {
        let p = Process(), err = Pipe()
        p.executableURL = URL(fileURLWithPath: exe); p.arguments = args
        var env = ProcessInfo.processInfo.environment   // an app from the Dock has no shell's PATH: the usual places added
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/Library/TeX/texbin:" + (env["PATH"] ?? "/usr/bin:/bin")
        p.environment = env
        p.standardOutput = FileHandle.nullDevice; p.standardError = err
        do { try p.run() } catch { failed(String(localized: "\(name) could not be opened", comment: "Cmd+click: the command did not run")); return }
        p.waitUntilExit()
        if p.terminationStatus != 0 {
            let said = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                .split(separator: "\n").first.map(String.init) ?? ""
            failed(String(localized: "\(name) could not be opened", comment: "Cmd+click: the command did not run") + (said.isEmpty ? "" : ": " + said.prefix(80)))
        } else { DispatchQueue.main.async { done(nil) } }
    }
}
