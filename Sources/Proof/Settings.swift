// Proof compiles nothing: the editor builds, Proof reads the PDF again
import SwiftUI

@MainActor enum ProofSettings {
    static func show() {
        var tabs: [SettingsWindow.Tab] = [
            .init("General", symbol: "gearshape", GeneralSettings()),
            .init("LaTeX", symbol: "function", LaTeXSettings()),
        ]
        tabs.append(.init("Chat", symbol: Frame.chatSymbol, ChatSettings()))
        SettingsWindow.show(tabs: tabs)
    }
}

private struct SettingsForm<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        Form { content }
            .formStyle(.grouped)
            .scrollDisabled(true).fixedSize(horizontal: false, vertical: true)
            .frame(width: 460)
    }
}

struct GeneralSettings: View {
    @AppStorage("colour") private var colour = AppColour.blue.rawValue
    @AppStorage("roundedPages") private var rounded = true   // Corners.swift
    @AppStorage("markMentions") private var markMentions = true   // Cite.swift, Marks.swift's Signs
    @AppStorage("vimKeys") private var vimKeys = true   // Reader.swift's VimKeys
    @AppStorage("checkForUpdates") private var checkForUpdates = true   // the public Proof's (Update.swift)
    @AppStorage("openIn") private var openIn = ""   // App.opensTabs (Proof.swift): a window each, or tabs of the window in front
    @AppStorage("searchButton") private var search = true   // ReaderPanel.asked
    @AppStorage("zoomButtons") private var zoom = true
    var body: some View {
        SettingsForm {
            Section {
                AppearancePicker()
                LanguagePicker()
                ColourPicker(title: "Colour", colour: $colour)
            }
            Section {
                Picker("Open new PDFs in", selection: $openIn) {
                    Text("Windows", comment: "Open new PDFs in: each in a window of its own").tag("")
                    Text("Tabs", comment: "Open new PDFs in: as tabs of the window in front").tag("tabs")
                }
                .pickerStyle(.segmented)
            }
            Section("Pages") {
                Toggle("Rounded corners", isOn: $rounded)
                Toggle("Mark links and references", isOn: $markMentions)
            }
            Section {
                Toggle("Show search", isOn: $search)
                Toggle("Show zoom controls", isOn: $zoom)
            }
            Section { Toggle("Vim keys", isOn: $vimKeys) } footer: {
                Text("j and k scroll, gg and G go to the first and last page, / searches, f clicks with the keyboard.").foregroundStyle(.secondary)
            }
            Section { Toggle("Check for updates automatically", isOn: $checkForUpdates) }   // Update.swift
        }
    }
}

struct ChatSettings: View {
    var body: some View { SettingsForm { ChatSwitchRows { Section { ChatTypeSettings() }; ChatAgentSettings() } } }
}

struct LaTeXSettings: View {
    @AppStorage("editor") private var command = ""
    @AppStorage("keepBuilds") private var keepBuilds = true   // Diff.swift's BuildStore
    @State private var other = false
    @State private var copied = false
    @State private var trashed = false
    private var chosen: String { EditorSetting.chosen(command, other: other) }
    var body: some View {
        SettingsForm {
            Section { EditorSetting(other: $other) } footer: {
                Text("Cmd-click on a page opens its source line in the editor.").foregroundStyle(.secondary)
            }
            Section {
                Text(verbatim: Self.setup(for: chosen))
                    .font(.subheadline.monospaced()).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack {
                    Spacer()
                    Button(copied ? "Copied" : "Copy") {
                        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(Self.setup(for: chosen), forType: .string)
                        copied = true
                    }
                }
            } header: { Text("Show in Proof") } footer: {
                Text("Add this to the editor's settings, so that it can show a line in Proof.").foregroundStyle(.secondary)
            }
            .onChange(of: chosen) { copied = false }
            Section {
                Toggle("Keep earlier builds for Diff", isOn: $keepBuilds)
                HStack {
                    Spacer()
                    Button(trashed ? "Moved to Trash" : "Move Kept Builds to Trash") { BuildStore.trashAll(); trashed = true }
                        .disabled(trashed)
                }
            } header: { Text("Builds") } footer: {
                Text("A paper's last eight builds, so that Diff can compare with them after Proof is closed.").foregroundStyle(.secondary)
            }
        }
    }

    /// Each editor's LaTeX plugin setting for an outside viewer, as the README and the plugin's documentation give it.
    static func setup(for editor: String) -> String {
        let proof = Bundle.main.executablePath ?? "/Applications/Proof.app/Contents/MacOS/Proof"
        switch editor {
        case "Neovim (vimtex)":
            return """
            vim.g.vimtex_view_method = "general"
            vim.g.vimtex_view_general_viewer = "\(proof)"
            vim.g.vimtex_view_general_options = "sync @pdf @line @tex"
            """
        case "MacVim", "Vim (vimtex)":
            return """
            let g:vimtex_view_method = 'general'
            let g:vimtex_view_general_viewer = '\(proof)'
            let g:vimtex_view_general_options = 'sync @pdf @line @tex'
            """
        case "VS Code", "Cursor":
            return """
            "latex-workshop.view.pdf.viewer": "external",
            "latex-workshop.view.pdf.external.viewer.command": "\(proof)",
            "latex-workshop.view.pdf.external.viewer.args": ["open", "%PDF%"],
            "latex-workshop.view.pdf.external.synctex.command": "\(proof)",
            "latex-workshop.view.pdf.external.synctex.args": ["sync", "%PDF%", "%LINE%", "%TEX%"]
            """
        case "Zed":
            return """
            "lsp": { "texlab": { "settings": { "texlab": {
              "build": { "onSave": true, "forwardSearchAfter": true },
              "forwardSearch": {
                "executable": "\(proof)",
                "args": ["sync", "%p", "%l", "%f"]
              }
            } } } }
            """
        default:
            return "\"\(proof)\" sync <pdf> <line> <tex>"
        }
    }
}

/// The editor Cmd+click opens a line in (SyncTeX.swift's TeXEditor and showInEditor), as Skim's Sync preferences offer
/// it; no icons, which tell nothing in a list of what is here.
struct EditorSetting: View {
    @AppStorage("editor") private var command = ""
    @Binding var other: Bool
    @State private var tried: String?
    /// The preset a command is, by name; "" for one's own.
    static func chosen(_ command: String, other: Bool) -> String { other ? "" : TeXEditor.preset(for: command)?.name ?? "" }
    /// The editors on this Mac, and the one chosen if it is no longer here, marked so rather than silently gone.
    private func listed(_ chosen: String) -> [TeXEditor] { TeXEditor.all.filter { $0.installed || $0.name == chosen } }
    var body: some View {
        let chosen = Self.chosen(command, other: other), editor = TeXEditor.all.first { $0.name == chosen }
        Picker("Editor", selection: Binding(get: { chosen }, set: { name in
            tried = nil
            if let e = TeXEditor.all.first(where: { $0.name == name }) { other = false; command = e.command } else { other = true }
        })) {
            ForEach(listed(chosen), id: \.name) { e in Text(verbatim: e.name).tag(e.name) }
            Divider()
            Text("Other").tag("")
        }
        if let editor {
            LabeledContent("Command") {
                Text(verbatim: editor.installed ? editor.shown : String(localized: "\(editor.name) is not installed", comment: "Cmd+click: the editor chosen in Settings"))
                    .font(.subheadline.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                    .multilineTextAlignment(.trailing)
            }
        } else {
            TextField("Command", text: $command, prompt: Text(verbatim: "myeditor --line %line %file"))
                .font(.system(.body, design: .monospaced))
            Text("%file and %line are filled in.").font(.caption).foregroundStyle(.secondary)
        }
        if editor?.throughVimtex == true {
            Text("\(editor!.name) finds the file through vimtex: keep it open there.").font(.caption).foregroundStyle(.secondary)
        } else {
            HStack {
                if let tried { Text(verbatim: tried).font(.caption).foregroundStyle(.secondary) }
                Spacer()
                Button("Try") { Self.tryIt { tried = $0 } }.disabled(command.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }
    static func tryIt(_ said: @escaping (String) -> Void) {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("Proof sample.tex")
        let lines = (1...9).map { $0 == 5 ? "% Proof opened this file at line 5." : "% line \($0)" }
        try? lines.joined(separator: "\n").write(to: f, atomically: true, encoding: .utf8)
        showInEditor(file: f.path, line: 5) { why in said(why ?? String(localized: "Opened a sample file at line 5.")) }
    }
}
