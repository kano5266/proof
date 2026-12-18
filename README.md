<p align="center"><img src="docs/images/icon.png" width="128" alt=""></p>

<h1 align="center">Proof</h1>

<p align="center"><b>Made for Vim. Made for LaTeX. Made for the Mac.</b><br>A native PDF reader for papers.</p>

<p align="center"><a href="../../releases/latest"><b>Download</b></a> · <a href="docs/keys.md">Keys</a> · <a href="docs/editors.md">Editor setup</a></p>

<p align="center">English · <a href="README.ja.md">日本語</a> · <a href="README.zh-Hans.md">简体中文</a></p>

<p align="center"><img src="docs/images/motion-light.gif" width="800" alt="Proof in motion: a card grows out of a link and goes, the sidebar slides in, the tool rail's glass opens and the Shape tool's settings appear beside it, then all are put away."></p>

Proof is a PDF reader for the people who write papers and read them. It shows each LaTeX build the moment it lands, links the page to your source in both directions, and shows the figure, equation or reference a sentence points to, right beside the sentence.

- Written in Swift on Apple's PDFKit, with no Electron and no web view. The whole app is under 6 MB.
- A quiet, careful design in Liquid Glass, with no toolbar between you and the page.
- Vim keys, a command palette, and `f` to click any link by typing.
- SyncTeX both ways, a reload on every build, and a diff of what each build changed.
- Previews of figures, equations and references, and marks saved in the PDF itself.
- Chat about the PDF with the coding agent you already use, such as Claude Code or Codex.

## Next to your editor

<p align="center"><img src="docs/images/sync-light.gif" width="800" alt="Lines shown from the editor: Proof jumps to each and marks it, on this page and on the next."></p>

Proof reloads the PDF whenever LaTeX rewrites it, and keeps your place. SyncTeX works both ways: forward search ("show in PDF" in your editor) jumps to the line and marks it, and inverse search (Cmd+click on the page) takes your editor back to the source. With Neovim and vimtex it takes three lines of settings; VS Code with LaTeX Workshop, Cursor, Zed, MacVim, Emacs and Sublime Text take a few. All are in [docs/editors.md](docs/editors.md) and in Settings › LaTeX, ready to copy.

## What each build changed

<p align="center"><img src="docs/images/diff-light.gif" width="800" alt="A build rewrites the PDF and Proof reads it in place; Cmd+D shows the previous build above the new one, removed words in pink and new ones in green, and ]c steps through the changes."></p>

Press Cmd+D after a build and Proof shows the previous build above this one, removed words in pink and new ones in green. Text that only moved doesn't count as a change. Jump between changes with `]c` and `[c`. Older builds are kept, so you can compare against any of them.

## See what a reference points to

<p align="center"><img src="docs/images/refs-light.gif" width="800" alt="The pointer rests on a reference and a card shows what it points to, cut from its page; a theorem shows its statement; a click goes there, and Ctrl-o comes back to the sentence."></p>

Rest the pointer on a link and a card shows its target, cut to fit: a figure or a table with its caption, a theorem with its statement, an equation with its number, the opening of a section, a footnote, or the entry in the bibliography. Click to go there, and Ctrl-o brings you back to the sentence you left.

Papers without links work too. Many have none: AAAI papers, for example, use author-year citations without links. Proof finds "Figure 3", "Eq. (5)", "Lemma 2" or "(Knuth 1984)" in the text and shows the same card. A faint tint marks everything that opens a card, the PDF's own links and these mentions alike, so you can see what is clickable.

## Highlights, notes and shapes

<p align="center"><img src="docs/images/marks-light.gif" width="800" alt="Text selected and highlighted from the bar over it, a note added, and a shape drawn from the tool rail."></p>

Select text and a small bar appears: pick a colour to highlight or underline it, and add a note if you like. The tool rail has sticky notes, text, a pen and shapes, each in its own colour and width. Marks are saved in the PDF as standard annotations, so Preview and other apps show them too, and the sidebar lists them in reading order.

## Ask about a PDF

Select words and press Ask by the bar over them, or open Chat with Option+Cmd+5, and ask the coding agent you already use and pay for, such as Claude Code or Codex, signed in with its own account. The words you selected go with your question, and Option with a drag marks an area of the page to ask about. Replies cite pages, sections and equations, and a click on one takes you there. What you ask, and the PDF, go to that agent's provider. Chat is off until you turn it on in Settings › Chat.

## Everything with Vim keys

<p align="center"><img src="docs/images/keys-light.gif" width="800" alt="Proof used from the keyboard, each key shown as it is pressed: j and d scroll, f puts a label on every link and typing one follows it, Ctrl-O comes back, and Cmd+P finds Dark Page by its name."></p>

Every command has a key, and the command palette finds any of them by name. `f` puts a label on every link and button, so you can click it by typing. These are the Vim keys, on by default:

| | |
|---|---|
| `j` `k`, `d` `u`, Space | scroll a line, half a screen, a screen |
| `gg` `G`, `12G` | the start, the end, page 12 |
| `/`, then `n` `N` | search, then the next and previous match |
| `Ctrl-o` `Ctrl-i` | back to where you jumped from, and forward again |
| `f` | label every link and button, then type a label to click it |
| `t`, `T` | the contents, the pages |
| `+` `-` `0`, `z` | zoom in, out, to the page's width; the whole page |
| `i` | the page dark |
| `]c` `[c` | the next and previous change in the diff |
| Cmd+P | the command palette, every command by name |
| Cmd+D | the diff |
| Cmd+click | the source line in your editor |

Turn Vim keys off in Settings › General and Proof takes the usual Mac keys instead. Every command is also in the menus. The full list is in [docs/keys.md](docs/keys.md).

## Quiet, in Liquid Glass

<p align="center"><img src="docs/images/design.png" width="800" alt="Proof's window in lavender, split diagonally: by day on the left, with the sidebar's contents, and at night on the right, with a dark page and the glass tool rail."></p>

No toolbar stands between you and the page. A handful of glass buttons, in macOS's own material, float at its edges, and you can hide each one. Proof looks at home beside Apple's apps. Its motion is quiet: a card grows out of the link you point at, the tool rail opens as one piece of glass, and the sidebar slides in beside the page.

Pick one of seven pastel colours in Settings, and the window, the glass and the chosen rows follow; each film on this page is in a different one. Pages can have rounded corners, and `i` turns them dark for reading at night.

## Install

Download `Proof.dmg` from the [latest release](../../releases/latest), open it, and drag Proof to Applications. Proof needs macOS 15 or later on an Apple silicon Mac, and speaks English, Japanese and Simplified Chinese.

Or install it with [Homebrew](https://brew.sh):

```sh
brew install --cask kano5266/tap/proof
```

Once a day, Proof checks GitHub for a new release and, if there is one, says so in the sidebar. It sends nothing else. You can turn this off in Settings › General.

To try Proof without a paper of your own, build the demo: `cd demo && pdflatex -synctex=1 demo.tex`.

## With LaTeX

SyncTeX works with any TeX distribution (MacTeX, Homebrew's `texlive`, TinyTeX, Tectonic). Build your PDFs with `-synctex=1`; latexmk with vimtex, LaTeX Workshop and texlab do that for you.

Working in the terminal? [proof-term](https://github.com/kano5266/proof-term) is Proof's sister app: the same SyncTeX both ways, reloading in place and Vim keys, in Ghostty or kitty, inside tmux and over SSH, on macOS and Linux.

## Building from source

Proof builds with `swiftc` and `clang` from Apple's Command Line Tools (`xcode-select --install`), with no Xcode project; `clang` compiles TeX Live's SyncTeX parser, in `Sources/ProofCore`. That folder is Proof's core, a Swift package: what Proof reads from a PDF, with no window. `swift test` there runs its tests, which need `pdflatex`. The Japanese and Chinese translations need `xcstringstool` from the full Xcode; without it, you get an English-only build.

```sh
./build.sh            # .build/Proof.app
./build.sh install    # the same, copied into /Applications
```

## Licence

Proof is licensed under the GNU General Public License, version 3 or later ([LICENSE](LICENSE)). Its frame, its core and the service Chat talks to are MIT-licensed, as [NOTICE](NOTICE) lists. The name "Proof" and its icon are not covered by either licence. Versions 0.1 and 0.2 were released under the MIT License.
