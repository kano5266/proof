<p align="center"><img src="docs/images/icon.png" width="128" alt=""></p>

<h1 align="center">Proof</h1>

<p align="center"><b>Vim のために。LaTeX のために。Mac のために。</b><br>論文のための、ネイティブな PDF リーダー。</p>

<p align="center"><a href="../../releases/latest"><b>ダウンロード</b></a> · <a href="docs/keys.md">キー一覧</a> · <a href="docs/editors.md">エディタの設定</a></p>

<p align="center"><a href="README.md">English</a> · 日本語 · <a href="README.zh-Hans.md">简体中文</a></p>

<p align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/motion-dark.gif">
  <img src="docs/images/motion-light.gif" width="800" alt="Proof in motion: a card grows out of a link and goes, the sidebar slides in, the tool rail's glass opens and the Shape tool's settings appear beside it, then all are put away.">
</picture>
</p>

Proof は、論文を書き、論文を読む人のための PDF リーダーです。LaTeX のビルドができた瞬間に表示し、ページとソースを双方向に結び、本文が指す図・数式・参考文献をその文のすぐ横に表示します。

- Swift と Apple の PDFKit で書かれ、Electron もウェブビューも使っていません。アプリ全体で 6 MB 未満です。
- Liquid Glass による、静かで丁寧なデザイン。ページとの間にツールバーはありません。
- Vim のキー操作、コマンドパレット、そして `f` でどのリンクも文字入力でクリック。
- 双方向の SyncTeX、ビルドごとの再読み込み、そしてビルドごとの差分表示。
- 図・数式・参考文献のプレビューと、PDF そのものに保存されるマーク。

## エディタの隣で

<p align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/sync-dark.gif">
  <img src="docs/images/sync-light.gif" width="800" alt="Lines shown from the editor: Proof jumps to each and marks it, on this page and on the next.">
</picture>
</p>

Proof は LaTeX が PDF を書き換えるたびに読み込み直し、読んでいた位置を保ちます。SyncTeX は双方向です。順方向検索（エディタの「PDF で表示」）でその行へ移動して印を付け、逆方向検索（ページを Cmd+クリック）でエディタがソースへ戻ります。Neovim と vimtex なら設定は 3 行です。VS Code と LaTeX Workshop、Cursor、Zed、MacVim、Emacs、Sublime Text も数行で使えます。どれも [docs/editors.md](docs/editors.md)（英語）と 設定 › LaTeX にあり、そのままコピーできます。

## ビルドごとの変更

<p align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/diff-dark.gif">
  <img src="docs/images/diff-light.gif" width="800" alt="A build rewrites the PDF and Proof reads it in place; Cmd+D shows the previous build above the new one, removed words in pink and new ones in green, and ]c steps through the changes.">
</picture>
</p>

ビルドのあと Cmd+D を押すと、前回のビルドを今回のビルドの上に並べ、削除された語をピンクで、追加された語を緑で示します。移動しただけのものは変更とみなしません。`]c` と `[c` で変更箇所を移動できます。過去のビルドも残るので、どのビルドとも比べられます。

## 参照先をその場で見る

<p align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/refs-dark.gif">
  <img src="docs/images/refs-light.gif" width="800" alt="The pointer rests on a reference and a card shows what it points to, cut from its page; a theorem shows its statement; a click goes there, and Ctrl-o comes back to the sentence.">
</picture>
</p>

リンクにポインタを置くと、参照先がカードに収まって表示されます。図や表はキャプションとともに、定理は主張を、数式は番号を、節は冒頭を、脚注や参考文献の項目もそのまま。クリックすればそこへ移動し、Ctrl-o で元の文に戻れます。

リンクのない論文でも使えます。AAAI の著者・年形式の引用のように、リンクのない論文は少なくありません。Proof は本文から「Figure 3」「Eq. (5)」「Lemma 2」「(Knuth 1984)」を見つけ、同じカードを表示します。カードが開くものには、PDF 自体のリンクにもこうした言及にも淡い色が付くので、どこがクリックできるかひと目でわかります。

## ハイライト、メモ、シェイプ

<p align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/marks-dark.gif">
  <img src="docs/images/marks-light.gif" width="800" alt="Text selected and highlighted from the bar over it, a note added, and a shape drawn from the tool rail.">
</picture>
</p>

テキストを選択すると小さなバーが現れます。色を選んでハイライトや下線を引き、必要ならメモを添えられます。ツールのレールには付箋、テキスト、ペン、シェイプがあり、それぞれ色と太さを選べます。マークは標準の注釈として PDF に保存されるので、プレビューなどほかのアプリでも表示され、サイドバーには読む順に一覧されます。

## すべて Vim のキーで

<p align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/keys-dark.gif">
  <img src="docs/images/keys-light.gif" width="800" alt="Proof used from the keyboard, each key shown as it is pressed: j and d scroll, f puts a label on every link and typing one follows it, Ctrl-O comes back, and Cmd+P finds Dark Page by its name.">
</picture>
</p>

どのコマンドにもキーがあり、コマンドパレットなら名前でどれでも見つかります。`f` でどのリンクやボタンにもラベルが付き、文字を入力してクリックできます。標準で有効になっている Vim のキー操作は次のとおりです。

| | |
|---|---|
| `j` `k`、`d` `u`、Space | 1 行、半画面、1 画面スクロール |
| `gg` `G`、`12G` | 最初、最後、12 ページへ |
| `/` のあと `n` `N` | 検索、次と前の一致へ |
| `Ctrl-o` `Ctrl-i` | ジャンプ元へ戻る、また進む |
| `f` | すべてのリンクとボタンにラベルを表示し、入力してクリック |
| `t`、`T` | 目次、ページ一覧 |
| `+` `-` `0`、`z` | 拡大、縮小、幅に合わせる、ページ全体 |
| `i` | ページを暗く |
| `]c` `[c` | 差分で次と前の変更へ |
| Cmd+P | コマンドパレット：すべてのコマンドを名前で |
| Cmd+D | 差分 |
| Cmd+クリック | エディタでソースの行へ |

設定 › 一般 で Vim のキー操作をオフにすると、Mac の通常のキー操作になります。どのコマンドもメニューにもあります。すべてのキーは [docs/keys.md](docs/keys.md)（英語）にあります。

## 静かに、Liquid Glass で

<p align="center"><img src="docs/images/design.png" width="800" alt="Proof's window in lavender, split diagonally: by day on the left, with the sidebar's contents, and at night on the right, with a dark page and the glass tool rail."></p>

ページとの間にツールバーはありません。ガラスのボタンがいくつか端に浮かぶだけで、どれも隠せます。macOS 自身の素材なので、Apple のアプリと並べても自然になじみます。動きは静かです。指したリンクからカードが現れ、ツールのレールが一枚のガラスとして開き、サイドバーがページの横に滑り込みます。

設定で 7 つのパステルカラーから選ぶと、ウインドウ、ガラス、選択中の行がその色になります。このページの動画もそれぞれ違う色です。ページの角を丸くすることもでき、`i` で夜の読書向けにページを暗くできます。

## インストール

[最新のリリース](../../releases/latest)から `Proof.zip` をダウンロードして展開し、Proof を「アプリケーション」へドラッグします。macOS 26 以降を搭載した Apple シリコンの Mac が必要です。表示は英語、日本語、簡体字中国語に対応しています。

[Homebrew](https://brew.sh) でもインストールできます：

```sh
brew install --cask kano5266/proof/proof
```

Proof は 1 日に 1 回 GitHub で新しいリリースを確認し、あればサイドバーでお知らせします。それ以外には何も送信しません。設定 › 一般 でオフにできます。

手元に論文がなくても、デモをビルドして試せます：`cd demo && pdflatex -synctex=1 demo.tex`

## LaTeX と使う

SyncTeX はどの TeX ディストリビューション（MacTeX、Homebrew の `texlive`、TinyTeX、Tectonic）でも使えます。PDF は `-synctex=1` でビルドしてください。vimtex の latexmk、LaTeX Workshop、texlab なら自動で付きます。

ターミナルで作業していますか？ [proof-term](https://github.com/kano5266/proof-term) は Proof の姉妹アプリです。双方向の SyncTeX、同じ位置での再読み込み、Vim のキー操作をそのままに、Ghostty や kitty で、tmux の中でも SSH 越しでも、macOS と Linux で使えます。

## ソースからビルドする

Proof は Apple の Command Line Tools（`xcode-select --install`）の `swiftc` と `clang` でビルドでき、Xcode プロジェクトは要りません。`clang` は `Sources/SyncTeX` にある TeX Live の SyncTeX パーサをコンパイルします。日本語と中国語の表示には Xcode 本体の `xcstringstool` が必要で、ない場合は英語のみでビルドされます。

```sh
./build.sh            # .build/Proof.app
./build.sh install    # 同じものを /Applications にコピー
```

## ライセンス

コードは MIT ライセンスです（[LICENSE](LICENSE) を参照）。「Proof」という名前とアイコンはこのライセンスの対象外です。
