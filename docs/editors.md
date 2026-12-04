# Your editor

Two directions. Your editor shows a line in Proof by running Proof (forward search), and Cmd+click in Proof opens the
line in your editor (inverse search). Proof runs as

```sh
/Applications/Proof.app/Contents/MacOS/Proof sync <pdf> <line> <tex>    # show <line> of <tex> in <pdf>
/Applications/Proof.app/Contents/MacOS/Proof open <pdf>
```

(a path may be relative to the folder the editor runs it in). The PDF must be built with SyncTeX (`-synctex=1`;
latexmk with vimtex, LaTeX Workshop and texlab's builds add it).

**Cmd+click** opens the editor chosen in Settings › LaTeX: Neovim with vimtex unless another is chosen (Vim with vimtex,
MacVim, VS Code, Cursor, Zed: the Vim family Proof is made for, and the editors most others use; the menu lists those on
this Mac), or a command of your own under Other, `%file` (quoted for the shell) and `%line` filled in: Emacs
`emacsclient --no-wait +%line %file`, Sublime Text
`"/Applications/Sublime Text.app/Contents/SharedSupport/bin/subl" %file:%line`, TeXstudio
`"/Applications/texstudio.app/Contents/MacOS/texstudio" %file -line %line`. An editor's app
is found wherever it is installed. The tab shows the command a preset runs, and Try opens a sample file at a line in it;
if Cmd+click cannot reach the editor (not installed, the command failed), the page's badge says so. The same tab shows,
for the editor chosen, the setting below with Proof's own path, ready to copy, and whether earlier builds are kept for
Diff. Each preset calls
the editor's own command-line tool, inside its app where it has one, so nothing need be installed on your PATH.

**Showing a line in Proof** is set in each editor, below. Each is the editor's or its LaTeX plugin's documented way of
calling an outside viewer, checked against its documentation or source on 2026-12-01; Neovim with vimtex is the one used
every day, the others are not yet tried with Proof, and corrections are welcome.

**Neovim or Vim with vimtex** (Cmd+click: Neovim with vimtex, nothing to set):

```lua
vim.g.vimtex_view_method = "general"
vim.g.vimtex_view_general_viewer = "/Applications/Proof.app/Contents/MacOS/Proof"
vim.g.vimtex_view_general_options = "sync @pdf @line @tex"
```

**VS Code with LaTeX Workshop** (Cmd+click: VS Code). In settings.json:

```json
"latex-workshop.view.pdf.viewer": "external",
"latex-workshop.view.pdf.external.viewer.command": "/Applications/Proof.app/Contents/MacOS/Proof",
"latex-workshop.view.pdf.external.viewer.args": ["open", "%PDF%"],
"latex-workshop.view.pdf.external.synctex.command": "/Applications/Proof.app/Contents/MacOS/Proof",
"latex-workshop.view.pdf.external.synctex.args": ["sync", "%PDF%", "%LINE%", "%TEX%"]
```

then LaTeX Workshop's SyncTeX from cursor (Cmd+Opt+J). Its wiki calls outside viewers "not officially supported", though
the code for them is in the current release. **Cursor** takes the same settings (Cmd+click: Cursor).

**Emacs with AUCTeX** (Cmd+click: Emacs; Emacs must run a server, which AUCTeX's `TeX-source-correlate-start-server`
starts):

```elisp
(add-to-list 'TeX-view-program-list
             '("Proof" "/Applications/Proof.app/Contents/MacOS/Proof sync %o %n %a"))
(setq TeX-view-program-selection '((output-pdf "Proof")))
(TeX-source-correlate-mode 1)
```

(`%o` the PDF's name, `%n` the line, `%a` the source file's full path.)

**Sublime Text with LaTeXTools** (Cmd+click: Sublime Text). In LaTeXTools' settings:

```json
"viewer": "command",
"viewer_settings": {
  "osx": {
    "view_command": "/Applications/Proof.app/Contents/MacOS/Proof open $pdf_file",
    "forward_sync_command": "/Applications/Proof.app/Contents/MacOS/Proof sync $pdf_file $line $src_file"
  }
}
```

**Zed with the LaTeX extension** (texlab; Cmd+click: Zed). In `~/.config/zed/settings.json`:

```json
"lsp": { "texlab": { "settings": { "texlab": {
  "build": { "onSave": true, "forwardSearchAfter": true },
  "forwardSearch": {
    "executable": "/Applications/Proof.app/Contents/MacOS/Proof",
    "args": ["sync", "%p", "%l", "%f"]
  }
} } } }
```

Zed cannot yet ask texlab for a forward search by hand (the extension's issue 19), so the line is shown after each build
on save; for a jump on demand, a Zed task running
`/Applications/Proof.app/Contents/MacOS/Proof sync "$ZED_DIRNAME/$ZED_STEM.pdf" $ZED_ROW "$ZED_FILE"` does it.

**TeXstudio** (Cmd+click: TeXstudio). Options › Configure › Commands, the external viewer:
`/Applications/Proof.app/Contents/MacOS/Proof sync ?am.pdf @ ?c:ame`.

**Vim or MacVim with vimtex**: as Neovim's above, in Vim script (`let g:vimtex_view_method = 'general'` …; the LaTeX tab
shows it). Cmd+click: Vim (vimtex's `VimtexInverseSearch`, which needs a Vim with `+clientserver`), or MacVim.
