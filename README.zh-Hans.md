<p align="center"><img src="docs/images/icon.png" width="128" alt=""></p>

<h1 align="center">Proof</h1>

<p align="center"><b>为 Vim 而生。为 LaTeX 而生。为 Mac 而生。</b><br>为论文打造的原生 PDF 阅读器。</p>

<p align="center"><a href="../../releases/latest"><b>下载</b></a> · <a href="docs/keys.md">快捷键</a> · <a href="docs/editors.md">编辑器设置</a></p>

<p align="center"><a href="README.md">English</a> · <a href="README.ja.md">日本語</a> · 简体中文</p>

<p align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/motion-dark.gif">
  <img src="docs/images/motion-light.gif" width="800" alt="Proof in motion: a card grows out of a link and goes, the sidebar slides in, the tool rail's glass opens and the Shape tool's settings appear beside it, then all are put away.">
</picture>
</p>

Proof 是为写论文、读论文的人打造的 PDF 阅读器。LaTeX 一编译完成就立即显示，页面与源码双向关联，正文提到的图、公式或参考文献，就显示在那句话旁边。

- 基于 Swift 和 Apple 的 PDFKit 编写，不用 Electron，也不用网页视图，整个应用不到 6 MB。
- 安静、细致的 Liquid Glass 设计，页面与你之间没有工具栏。
- Vim 按键、命令面板，按 `f` 即可用键盘点按任何链接。
- 双向 SyncTeX、每次编译自动重载，并显示每次编译改了什么。
- 图、公式和参考文献的预览，批注直接保存在 PDF 里。

## 就在编辑器旁边

<p align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/sync-dark.gif">
  <img src="docs/images/sync-light.gif" width="800" alt="Lines shown from the editor: Proof jumps to each and marks it, on this page and on the next.">
</picture>
</p>

LaTeX 每次重写 PDF，Proof 都会重新载入并保持你的阅读位置。SyncTeX 双向可用：正向搜索（编辑器的“在 PDF 中显示”）会跳到对应的行并标出它；反向搜索（在页面上 Cmd+点按）让编辑器回到源码。使用 Neovim 和 vimtex 只需三行设置；VS Code 配合 LaTeX Workshop、Cursor、Zed、MacVim、Emacs 和 Sublime Text 也只需几行。全部写在 [docs/editors.md](docs/editors.md)（英文）和设置 › LaTeX 中，可直接复制。

## 每次编译改了什么

<p align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/diff-dark.gif">
  <img src="docs/images/diff-light.gif" width="800" alt="A build rewrites the PDF and Proof reads it in place; Cmd+D shows the previous build above the new one, removed words in pink and new ones in green, and ]c steps through the changes.">
</picture>
</p>

编译后按 Cmd+D，Proof 会把上一次编译放在这次的上方，删除的文字标为粉色，新增的标为绿色。只是移动了位置的内容不算改动。用 `]c` 和 `[c` 在改动之间跳转。之前的编译都会保留，可以和其中任何一次比较。

## 就地查看引用的内容

<p align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/refs-dark.gif">
  <img src="docs/images/refs-light.gif" width="800" alt="The pointer rests on a reference and a card shows what it points to, cut from its page; a theorem shows its statement; a click goes there, and Ctrl-o comes back to the sentence.">
</picture>
</p>

把指针停在链接上，卡片就会显示它指向的内容，并裁剪得恰到好处：图和表连同标题，定理连同陈述，公式连同编号，章节的开头，脚注，或参考文献条目。点按即可跳转，按 Ctrl-o 回到刚才那句话。

没有链接的论文也同样适用。很多论文没有链接，比如 AAAI 的作者-年份引用。Proof 会在正文中找到“Figure 3”“Eq. (5)”“Lemma 2”或“(Knuth 1984)”，并显示同样的卡片。凡是能打开卡片的地方，不论是 PDF 自带的链接还是这些引用，都会有淡淡的底色，一眼就能看出哪里可以点按。

## 高亮、笔记和形状

<p align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/marks-dark.gif">
  <img src="docs/images/marks-light.gif" width="800" alt="Text selected and highlighted from the bar over it, a note added, and a shape drawn from the tool rail.">
</picture>
</p>

选中文字会出现一个小工具条：选一种颜色即可高亮或加下划线，也可以附上笔记。右侧的批注工具里有便笺、文本、画笔和形状，每种都有自己的颜色和粗细。批注以标准注释保存在 PDF 里，“预览”等其他应用也能显示，边栏会按阅读顺序列出所有批注。

## 一切都能用 Vim 按键完成

<p align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/keys-dark.gif">
  <img src="docs/images/keys-light.gif" width="800" alt="Proof used from the keyboard, each key shown as it is pressed: j and d scroll, f puts a label on every link and typing one follows it, Ctrl-O comes back, and Cmd+P finds Dark Page by its name.">
</picture>
</p>

每个命令都有按键，命令面板可以按名称找到任何命令。按 `f` 会给每个链接和按钮加上标签，输入标签即可点按。以下是默认开启的 Vim 按键：

| | |
|---|---|
| `j` `k`、`d` `u`、空格 | 滚动一行、半屏、一屏 |
| `gg` `G`、`12G` | 到开头、结尾、第 12 页 |
| `/`，然后 `n` `N` | 搜索，然后下一个、上一个匹配 |
| `Ctrl-o` `Ctrl-i` | 回到跳转前的位置，再前进 |
| `f` | 给每个链接和按钮加上标签，输入标签即可点按 |
| `t`、`T` | 目录、页面缩略图 |
| `+` `-` `0`、`z` | 放大、缩小、适合宽度；整页 |
| `i` | 页面变暗 |
| `]c` `[c` | 编译差异中的下一个、上一个改动 |
| Cmd+P | 命令面板：按名称找到每个命令 |
| Cmd+D | 编译差异 |
| Cmd+点按 | 在编辑器中跳到源码的那一行 |

在设置 › 通用中关闭 Vim 按键，Proof 就使用 Mac 的常规按键。每个命令也都在菜单里。完整列表见 [docs/keys.md](docs/keys.md)（英文）。

## 安静的 Liquid Glass

<p align="center"><img src="docs/images/design.png" width="800" alt="Proof's window in lavender, split diagonally: by day on the left, with the sidebar's contents, and at night on the right, with a dark page and the glass tool rail."></p>

页面与你之间没有工具栏。只有几个玻璃按钮悬浮在边缘，每一个都可以隐藏；它们采用 macOS 自带的材质，与 Apple 的应用放在一起毫不违和。动效安静：卡片从你指向的链接中浮现，工具栏作为一整块玻璃展开，边栏从页面旁滑入。

在设置中从 7 种柔和的马卡龙色中选一种，窗口、玻璃和选中的行都会随之变色；本页的每段动画都是不同的颜色。页面可以设为圆角，按 `i` 可将页面变暗，适合夜间阅读。

## 安装

从[最新版本](../../releases/latest)下载 `Proof.zip`，解压后把 Proof 拖到“应用程序”文件夹。需要运行 macOS 26 或更高版本的 Apple 芯片 Mac。界面支持英文、日文和简体中文。

也可以用 [Homebrew](https://brew.sh) 安装：

```sh
brew install --cask kano5266/proof/proof
```

Proof 每天在 GitHub 上检查一次新版本，如有更新，会在边栏提示。除此之外不发送任何内容。可以在设置 › 通用中关闭。

手头没有论文也能试用，编译附带的示例即可：`cd demo && pdflatex -synctex=1 demo.tex`

## 搭配 LaTeX

SyncTeX 适用于任何 TeX 发行版（MacTeX、Homebrew 的 `texlive`、TinyTeX、Tectonic）。请用 `-synctex=1` 编译 PDF；vimtex 的 latexmk、LaTeX Workshop 和 texlab 会自动加上。

习惯在终端里工作？[proof-term](https://github.com/kano5266/proof-term) 是 Proof 的姊妹应用：同样的双向 SyncTeX、原位重新载入和 Vim 按键，可在 Ghostty 或 kitty 中使用，tmux 内和 SSH 上都可以，支持 macOS 和 Linux。

## 从源码构建

Proof 只需 Apple 命令行工具（`xcode-select --install`）中的 `swiftc` 和 `clang` 即可构建，无需 Xcode 项目；`clang` 用于编译 `Sources/SyncTeX` 中 TeX Live 的 SyncTeX 解析器。日文和中文界面需要完整 Xcode 中的 `xcstringstool`；没有它，则只构建英文版。

```sh
./build.sh            # .build/Proof.app
./build.sh install    # 同上，并复制到 /Applications
```

## 许可

代码以 MIT 许可发布（见 [LICENSE](LICENSE)）。“Proof”这一名称及其图标不在此许可范围内。
