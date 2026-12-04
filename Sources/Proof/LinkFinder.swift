// LinkFinder: what a link that is not a citation points at. The card under a citation (Cite.swift) shows the same for
// any link inside the PDF: the target cut from the page by its kind, read from the page's own lines (CiteFinder's), or
// the target's column when it is none of the kinds. PDFKit only, as CiteFinder: tools/links.sh runs this same file on a
// small paper with every kind. The kind, from the link's label (its number: "3", "2.1", "A", "IV"; a "Figure" or
// "Lemma" before it dropped). First what the line at the target says (or a line a few below, when the anchor stands
// over what it names), in this order:
// - a footnote: on the link's own page, in its lower third, set smaller than the text, opening with the label: to a gap;
// - a bibliography's entry ("[12] …", "12. Name, …"): handed to CiteFinder by the card, the window when none is found;
// - a statement: "Theorem", "Lemma", "Definition"… and the label: to "Proof", a gap, a new paragraph, or 16 lines;
// - a section: the label and a word, in type no smaller than the text: the heading and its first paragraph;
// then what stands near the target:
// - an equation: a line near the target ending in "(label)": the display, every line of it;
// - a float: a caption ("Figure", "Fig.", "Table", "Algorithm", "Listing" and the label) at the target or under it, its
// body found as PDFFigures 2.0 finds it (Clark and Divvala, 2016), from the caption, with an ink map of the page's
// drawing (InkMap: the page rendered, its text painted out): a figure grown up (down when nothing is drawn above)
// through drawing and labels until running text, another caption, or a wide empty band; a table or an algorithm
// from its caption to its last rule, or, with no rule, to running text. Across the page when the caption or the
// drawing crosses the gutter. The running head, found as the page's top block, is no float's;
// - anything else: the window, the target's column from a line above it down 150 points, the target dotted, kept
// inside the column's text (Skim's clamp: moved down from the top margin, up from the column's foot).
// A link to a whole page (a contents' row, /Fit: no point) is cut from the top of that page's text. A mention with no
// link is found under the pointer (mention), its target read from the text (resolve: the caption, the heading, the line
// ending in "(5)", the statement, the last "[12]" opening a line), and cut as a link to it is. An author-year citation
// finds its entry in the bibliography's text, surname first, initials first or under a label (reference). Tuned on the
// Papers library, each rule a case that broke the one before; the first cuts' rules are the prototype's.
import PDFKit

enum LinkFinder {
    enum Kind: String { case equation, float, footnote, statement, section, reference, window }

    /// A link's target inside the document: its page, and its point, nil for a link to a whole page (a contents' row,
    /// "see page 5": no point to go to, which Skim fills in from the page's corner; here the top of the page's text).
    static func target(of a: PDFAnnotation) -> (page: PDFPage, point: CGPoint?)? {
        if let d = CiteFinder.destination(a), let p = d.page { return (p, d.point) }
        guard let d = a.destination ?? (a.action as? PDFActionGoTo)?.destination, let p = d.page else { return nil }
        return (p, nil)
    }

    /// What a link that is not a citation points at: its kind and the region to show (one piece, the window's target
    /// dotted). Nil for a link with nowhere to go.
    static func cut(for a: PDFAnnotation, on linkPage: PDFPage, text: (PDFPage) -> CiteFinder.PageText,
                    ink: ((PDFPage, CiteFinder.PageText) -> InkMap)? = nil) -> (kind: Kind, entry: CiteFinder.Entry)? {
        guard let target = Self.target(of: a) else { return nil }
        let label = Self.label(of: linkPage.selection(for: a.bounds)?.string ?? "")
        return cut(to: target.page, at: target.point, label: label, onLinkPage: target.page == linkPage,
                   body: fontSize(linkPage, a.bounds.insetBy(dx: -60, dy: 0)), text: text, ink: ink)
    }

    /// What stands at a point of a page, for a link or a mention with this label: `onLinkPage` when the link stands on
    /// the same page (a footnote's), `body` the type size around the link (0: unknown), `point` nil for the page's top.
    static func cut(to page: PDFPage, at given: CGPoint?, label: String, onLinkPage: Bool, body: CGFloat,
                    text: (PDFPage) -> CiteFinder.PageText, ink: ((PDFPage, CiteFinder.PageText) -> InkMap)? = nil) -> (kind: Kind, entry: CiteFinder.Entry)? {
        let t = text(page)
        guard !t.chars.isEmpty else { return nil }
        let box = page.bounds(for: .mediaBox)
        // a whole page's link: its text's top under any running head, at the text's left
        let textTop = t.chars.map(\.rect.maxY).filter { $0 < box.maxY - box.height * 0.08 }.max() ?? box.maxY - box.height * 0.08
        let d = (point: given ?? CGPoint(x: t.chars.map(\.rect.minX).min() ?? box.minX, y: textTop + 2), page: page)
        let y = d.point.y
        let cols = Columns(t, box)
        let (colX, colR) = cols.column(at: d.point.x)
        let col = Self.lines(t, box, colX, colR)
        guard !col.isEmpty else { return nil }
        // the column's line pitch, never under a body line's (1.15 the page's median character height): on a page of
        // figures or of a small table the column's "lines" are tick labels and table cells a few points apart, and
        // every limit counted in lines shrank to them
        let pitch = max(Self.pitch(col), t.height * 1.15)
        // the column's own left edge: where its full lines begin (the page's leftmost text may stand further out: a
        // margin's note, an arXiv stamp)
        let fullStarts = col.filter { $0.rect.width > (colR - colX) * 0.6 }.map(\.rect.minX).sorted()
        let edge = fullStarts.isEmpty ? colX : fullStarts[fullStarts.count / 2]
        let overlap = max(0, (col.map(\.rect.height).sorted()[col.count / 2]) - pitch)
        func entry(_ kind: Kind, _ r: CGRect, mark: CGPoint? = nil) -> (kind: Kind, entry: CiteFinder.Entry) {
            let padded = (kind == .window ? r.insetBy(dx: -6, dy: -4) : r.insetBy(dx: -6, dy: overlap / 2 - 2)).intersection(box)
            let words = (page.selection(for: padded)?.string ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return (kind, CiteFinder.Entry(pieces: [(page: page, rect: padded)], text: words, mark: mark))
        }
        // the window kept inside the column's text, as Skim keeps its preview: a target in the top margin (an anchor
        // set over the first line, a whole page's link) shows the text from its first line, not white margin; moved up,
        // not cut, at the column's foot, so it keeps its lines
        let body0 = col.filter { $0.rect.minY < box.maxY - box.height * 0.08 }
        let colTop = body0.map(\.rect.maxY).max() ?? y + pitch, colBottom = col.map(\.rect.minY).min() ?? y - 150
        let tall = 150 + pitch
        var wTop = min(y + pitch, colTop + 2), wBottom = wTop - tall
        if wBottom < colBottom - 2 { wBottom = colBottom - 2; wTop = min(colTop + 2, wBottom + tall) }
        let window = entry(.window, CGRect(x: colX, y: wBottom, width: colR - colX, height: max(pitch, wTop - wBottom)), mark: given)
        func atLine(_ i: Int) -> (kind: Kind, entry: CiteFinder.Entry)? {
            let first = squeezed(col[i].text), small = body > 0 && fontSize(page, col[i].rect) < body * 0.92

            // a footnote: at the foot of the link's own page, set smaller than the text, opening with its mark
            if onLinkPage, y < box.minY + box.height * 0.35, small, first.hasPrefix(squeezed(label)) {
                var r = col[i].rect
                for j in (i + 1)..<min(col.count, i + 16) {
                    if col[j - 1].rect.midY - col[j].rect.midY > pitch * 1.35 { break }
                    r = r.union(col[j].rect)
                }
                return entry(.footnote, CGRect(x: colX, y: r.minY, width: colR - colX, height: r.height))
            }

            // a statement: a theorem's, a lemma's, a definition's… to its proof, a wide gap, or 16 lines
            if statements.contains(where: { opens(first, $0, label) }) {
                // it ends at "Proof", at a gap wider than a line's between lines of text (2.6 next to a display, whose
                // space and raised marks are the statement's own), or where a paragraph begins: a line ending short and
                // the next set in by a paragraph's indent
                let w = colR - colX
                // a display: set in further than a paragraph's indent, or set in and short (a heading at the column's
                // edge is neither)
                func display(_ l: CiteFinder.Line) -> Bool { l.rect.minX > edge + w * 0.09 || (l.rect.minX > edge + w * 0.03 && l.rect.width < w * 0.8) }
                var r = col[i].rect
                for j in (i + 1)..<min(col.count, i + 16) {
                    let before = col[j - 1], l = col[j], g = before.rect.midY - l.rect.midY
                    let limit = display(before) || display(l) ? pitch * 2.6 : pitch * 1.35
                    let paragraph = !display(before) && !display(l) && before.rect.maxX < colR - w * 0.1
                        && l.rect.minX > edge + 4 && l.rect.minX < edge + w * 0.08
                    if squeezed(l.text).hasPrefix("Proof") || g > limit || paragraph { break }
                    r = r.union(l.rect)
                }
                return entry(.statement, CGRect(x: colX, y: r.minY, width: colR - colX, height: r.height))
            }

            // a bibliography's entry ("[12] Name…"; Nature's "12. Name, I., …", a whole number, the text's size, a
            // comma soon after, which a heading "2. Related Work" has not): a citation the citation test did not know
            // (a bare number, a link from a table), for which the card asks CiteFinder, the window when none is found
            if label.allSatisfy(\.isNumber) {
                let dotted = first.hasPrefix(label + ".") && first.dropFirst(label.count + 1).first?.isLetter == true
                    && !(body > 0 && fontSize(page, col[i].rect) > body * 1.02) && col[i].text.prefix(40).contains(",")
                if first.hasPrefix("[\(label)]") || dotted { return (.reference, window.entry) }
            }

            // a section: its heading (the label and a word) and its first paragraph, the heading's own gap after it allowed
            if !small, isHeading(col[i].text, label) {
                var r = col[i].rect
                for j in (i + 1)..<min(col.count, i + 7) {
                    if j > i + 1, col[j - 1].rect.midY - col[j].rect.midY > pitch * 1.3 { break }
                    r = r.union(col[j].rect)
                }
                return entry(.section, CGRect(x: colX, y: r.minY, width: colR - colX, height: r.height))
            }

            return nil
        }

        guard !label.isEmpty else { return window }
        // what the line at the target says first (a statement, a heading, a footnote), then what stands near it (an
        // equation's number, a float's caption): a heading's number is never taken for a figure's further down
        if let i = col.firstIndex(where: { $0.rect.maxY <= y + 4 }) {
            if let found = atLine(i) { return found }
            // the anchor a few lines above what it names: what it names carries the link's label, so a later line is
            // safe; never past a line ending in the label's number, the equation it names (ma2025c2explainer's (3),
            // over section 3); never from a caption naming the label, a float's
            var k = i + 1
            let caption = captions.contains { opens(squeezed(col[i].text), $0, label) }
            while !caption, k < col.count, k <= i + 4, y - col[k].rect.maxY < pitch * 5, !squeezed(col[k - 1].text).hasSuffix("(\(label))") {
                if let found = atLine(k) { return found }
                k += 1
            }
        }

        // an equation: the line ending in its number, near the target; its display upward while indented and close
        if let k = col.firstIndex(where: { squeezed($0.text).hasSuffix("(\(label))") && abs($0.rect.midY - y) < 60 }) {
            var top = k, bottom = k
            while top > 0, col[top - 1].rect.midY - col[top].rect.midY < pitch * 1.6, col[top - 1].rect.minX > edge + 15 { top -= 1 }
            // a number set by the display's first line: the display's lines under it
            while bottom + 1 < col.count, col[bottom].rect.midY - col[bottom + 1].rect.midY < pitch * 1.6, col[bottom + 1].rect.minX > edge + 15,
                  !squeezed(col[bottom + 1].text).hasSuffix(")") || squeezed(col[bottom + 1].text).hasSuffix("(\(label))") { bottom += 1 }
            let r = col[top...bottom].reduce(CGRect.null) { $0.union($1.rect) }
            return entry(.equation, CGRect(x: colX, y: r.minY, width: colR - colX, height: r.height))
        }

        // a float: its caption at the target or under it, in the target's column or across the page
        let map = ink?(page, t) ?? InkMap(page, text: t)
        if let f = float(label, y: y, page, t, map, box, cols, colX, colR, col, pitch) { return entry(.float, f) }
        return window
    }

    /// A float's region: its caption and its body, grown from the caption as PDFFigures 2.0 grows its proposals: a
    /// figure up or down through graphics and the labels among them until running text or a wide empty band, the side
    /// holding graphics chosen; a table or an algorithm from its caption to its last rule. Across the page when the
    /// caption or the graphics cross the gutter. Nil when no caption with the label stands at the target or under it.
    private static func float(_ label: String, y: CGFloat, _ page: PDFPage, _ t: CiteFinder.PageText, _ ink: InkMap, _ box: CGRect, _ cols: Columns,
                              _ colX: CGFloat, _ colR: CGFloat, _ col: [CiteFinder.Line], _ pitch: CGFloat) -> CGRect? {
        let highest: CGFloat = y + 3 * pitch, lowest: CGFloat = y - box.height * 0.8
        func caption(in ls: [CiteFinder.Line]) -> Int? {
            var best: Int?, distance = CGFloat.infinity
            for k in ls.indices {
                let rect = ls[k].rect
                guard rect.maxY <= highest, rect.midY >= lowest else { continue }
                let line = squeezed(ls[k].text)
                guard captions.contains(where: { opens(line, $0, label) }) else { continue }
                let off = abs(rect.maxY - y)
                if off < distance { distance = off; best = k }
            }
            return best
        }
        // in the target's column; a caption across the gutter (a float over both columns) read across the page
        var found = caption(in: col), spans = false
        if let k = found, cols.two {
            // across the gutter with no more than a word's space: the caption runs over both columns (a column's line
            // and the next column's stand a gutter apart)
            let band = col[k].rect
            let row = t.chars.filter { $0.rect.midY <= band.maxY && $0.rect.midY >= band.minY }.sorted { $0.rect.minX < $1.rect.minX }
            if row.contains(where: { $0.rect.minX < cols.mid && $0.rect.maxX > cols.mid }) { spans = true }
            else if let l = row.last(where: { $0.rect.maxX <= cols.mid }), let n = row.first(where: { $0.rect.minX >= cols.mid }) {
                spans = n.rect.minX - l.rect.maxX < t.height * 0.8
            }
        } else if found == nil, cols.two, caption(in: lines(t, box, cols.left, cols.right)) != nil { spans = true }
        guard found != nil || spans else { return nil }
        // the running head (and the bar it may be set on) stands outside every float: the page's top block of text and
        // drawing, no taller than three lines, within the page's top sixth, with an empty band of a line and a half
        // under it; else the top 5%
        var head = box.maxY - box.height * 0.05
        do {
            var spans: [(top: CGFloat, bottom: CGFloat)] = t.chars.filter { $0.rect.minY > box.maxY - box.height / 4 }.map { ($0.rect.maxY, $0.rect.minY) }
            spans += ink.graphicsRows(box.minX, box.maxX, from: box.maxY - box.height / 4, to: box.maxY).map { ($0 + 0.5, $0 - 0.5) }
            spans.sort { $0.top > $1.top }
            if let first = spans.first {
                var bottom = first.bottom, gapUnder: CGFloat = 0
                for sp in spans.dropFirst() {
                    if bottom - sp.top > pitch * 1.5 { gapUnder = bottom - sp.top; break }
                    bottom = min(bottom, sp.bottom)
                }
                if gapUnder > 0, first.top - bottom <= pitch * 3, bottom > box.maxY - box.height / 6 { head = bottom - 1 }
            }
            // or the page's top line, in the top tenth and set smaller than the text (ACM's "CHI '21, …", at 8.7%, with
            // a figure close under it)
            let all = lines(t, box, cols.left, cols.right)
            if let top = all.first, all.count > 4, top.rect.minY > box.maxY - box.height * 0.1, top.rect.minY < head,
               fontSize(page, top.rect) < fontSize(page, all[all.count / 2].rect) * 0.92 { head = top.rect.minY - 1 }
        }
        let foot = box.minY + box.height * 0.04

        func region(_ x: CGFloat, _ r: CGFloat) -> CGRect? {
            let ls = lines(t, box, x, r).filter { $0.rect.minY < head && $0.rect.maxY > foot }
            guard let c = caption(in: ls) else { return nil }
            let cap = ls[c], word = captions.first { opens(squeezed(cap.text), $0, label) } ?? ""
            func gap(_ j: Int) -> CGFloat { ls[j - 1].rect.midY - ls[j].rect.midY }
            /// a line of running text: full, and mostly letters (a plot's row of ticks, "0.0 0.2 0.4", is full but numbers)
            func prose(_ j: Int) -> Bool {
                guard ls.indices.contains(j) else { return false }
                let cs = ls[j].text.filter { !$0.isWhitespace }
                guard ls[j].rect.width >= (r - x) * 0.75, Double(cs.filter(\.isLetter).count) >= 0.6 * Double(max(cs.count, 1)) else { return false }
                // a table's row has its columns' gaps, far wider than a word's space (Nature's tables of words)
                let l = ls[j].rect
                let row = t.chars.filter { l.contains(CGPoint(x: $0.rect.midX, y: $0.rect.midY)) }.map(\.rect).sorted { $0.minX < $1.minX }
                // (the gutter itself, read across both columns, is no column's gap)
                return !zip(row, row.dropFirst()).contains { a, b in
                    b.minX - a.maxX > t.height * 0.85 && !(cols.two && a.maxX < cols.mid + 3 && b.minX > cols.mid - 3)
                }
            }
            /// running text's edge: a line of it with another a line away beside it, and no drawing in its rows (text
            /// over or inside a graphic is the figure's: PDFFigures' GraphicOverlaps) a line holding subfigures' marks,
            /// "(a)" … "(h)": their captions, the figure's
            func marked(_ j: Int) -> Bool { ls.indices.contains(j) && squeezed(ls[j].text).range(of: "\\([a-h]\\)", options: .regularExpression) != nil }
            func barrier(_ j: Int) -> Bool {
                // a subcaption, or a line of a subcaption's block (under a marked line, a line away): the figure's
                if marked(j) || (marked(j - 1) && gap(j) <= pitch * 1.3) { return false }
                // another float's caption ("Figure 7.", "Table 2:"), a figure stacked over this one
                let sq = squeezed(ls[j].text).uppercased()
                if j != c, captions.contains(where: { w in sq.hasPrefix(w.uppercased()) && sq.dropFirst(w.count).first?.isNumber == true }) { return true }
                return prose(j) && ((prose(j - 1) && !marked(j - 1) && gap(j) <= pitch * 1.3) || (prose(j + 1) && !marked(j + 1) && gap(j + 1) <= pitch * 1.3))
                    && ink.graphicsRows(x, r, from: ls[j].rect.minY, to: ls[j].rect.maxY).isEmpty
            }
            // the caption's last line: its lines close under its first in the caption's own type size: a caption set
            // smaller than the text ends where the text's size comes back
            let capSize = fontSize(page, cap.rect)
            var capEnd = c
            while capEnd + 1 < ls.count, gap(capEnd + 1) <= pitch * 1.5,
                  capSize == 0 || abs(fontSize(page, ls[capEnd + 1].rect) - capSize) <= capSize * 0.1 { capEnd += 1 }
            let capTop = cap.rect.maxY, capBottom = ls[capEnd].rect.minY

            if word == "Table" || word == "Tab." || word == "Algorithm" || word == "Listing" {
                // from the caption to the last rule: down when a rule stands just under the caption (a caption over its
                // table, algorithm2e's and the algorithm package's rule under the caption), up when one stands just
                // over it and none under (a caption under its table); down when there is none
                let under = ink.rules(x, r, from: capBottom - pitch * 3, to: capBottom)
                let over = ink.rules(x, r, from: capTop, to: capTop + pitch * 3)
                // an algorithm's caption is on top; a table's caption sits nearer its own table than a float beside it
                let below = (ls.filter { $0.rect.maxY < capBottom }.map { capBottom - $0.rect.maxY } + under.map { capBottom - $0 }).min() ?? .infinity
                let above = (ls.filter { $0.rect.minY > capTop }.map { $0.rect.minY - capTop } + over.map { $0 - capTop }).min() ?? .infinity
                let down = word == "Algorithm" || word == "Listing" || (under.isEmpty && over.isEmpty) || below <= above
                var items: [(near: CGFloat, far: CGFloat, rule: Bool, line: Int?)] = []
                for (j, l) in ls.enumerated() where down ? l.rect.maxY < capBottom : l.rect.minY > capTop {
                    items.append(down ? (l.rect.maxY, l.rect.minY, false, j) : (l.rect.minY, l.rect.maxY, false, j))
                }
                let ruled = ink.rules(x, r, from: down ? max(foot, capBottom - box.height * 0.8) : capTop, to: down ? capBottom : min(head, capTop + box.height * 0.8))
                for g in ruled { items.append((g, g, true, nil)) }
                // drawing between them: a table whose words were set as outlines has no text (IEEE's), only drawing
                let lo = down ? max(foot, capBottom - box.height * 0.8) : capTop, hi = down ? capBottom : min(head, capTop + box.height * 0.8)
                for g in ink.graphicsRows(x, r, from: lo, to: hi) where !ruled.contains(where: { abs($0 - g) < 1.5 }) { items.append((g, g, false, nil)) }
                items.sort { down ? $0.near > $1.near : $0.near < $1.near }
                var edge = down ? capBottom : capTop, last = edge, lastRule: CGFloat?, proseRun = 0
                // the rows after the last rule found, up to the first line of prose: a bottom rule the map missed
                // leaves the last row outside
                var content: CGFloat?, frozen = false
                for (n, it) in items.enumerated() {
                    // the space a float keeps from the text; the caption's own space before its body is wider
                    if abs(it.near - edge) > pitch * (n == 0 ? 3 : 1.6) { break }
                    if it.rule { lastRule = it.far; proseRun = 0 }
                    else if let j = it.line, lastRule == nil, n > 0, j + 1 < ls.count, prose(j), prose(j + 1), gap(j + 1) <= pitch * 1.3,
                            ink.graphicsRows(x, r, from: ls[j].rect.minY, to: ls[j].rect.maxY).isEmpty {
                        break   // a table with no rules ends at running text
                    }
                    else if let j = it.line {
                        proseRun = prose(j) ? proseRun + 1 : 0
                        // past its closing rule, running text again: three lines of prose with no rule after them in
                        // the same block (a table's rows of words always end in a rule)
                        if lastRule != nil, proseRun >= 3 {
                            var more = false, at = it.far, seen = 0
                            for ahead in items[(n + 1)...] {
                                if abs(ahead.near - at) > pitch * 1.6 || seen >= 25 { break }
                                if ahead.rule { more = true; break }
                                if ahead.line != nil { seen += 1 }
                                at = ahead.far
                            }
                            if !more { break }
                        }
                    }
                    edge = down ? min(edge, it.far) : max(edge, it.far); last = edge
                    // running text after the last rule: two lines of prose together (one may be a wordy row)
                    if let j = it.line, lastRule != nil, prose(j), prose(j + 1), gap(j + 1) <= pitch * 1.3 { frozen = true }
                    if !frozen, !it.rule, it.line.map({ !prose($0) }) ?? true { content = it.far }
                }
                var end = lastRule ?? last
                if let lr = lastRule, let cn = content { end = down ? min(lr, cn) : max(lr, cn) }
                // the rule set just over the caption (algorithm2e's, the algorithm package's top rule) belongs to it
                let top = down ? (ink.rules(x, r, from: capTop, to: capTop + pitch).max().map { $0 + 1 } ?? capTop) : end + 1
                let bottom = down ? end - 1 : capBottom
                return CGRect(x: x, y: bottom, width: r - x, height: max(0, top - bottom))
            }

            // a figure: grown up from the caption's top and down from its foot, through graphics and the lines among
            // them (labels, a legend, panel titles), until running text, another caption, or an empty band wider than
            // 4.5 lines
            func grow(up: Bool) -> (edge: CGFloat, graphics: Int) {
                var items: [(near: CGFloat, far: CGFloat, stop: Bool)] = []
                for j in ls.indices where up ? (j < c && ls[j].rect.minY > capTop - 1) : (j > capEnd && ls[j].rect.maxY < capBottom + 1) {
                    let l = ls[j].rect
                    items.append(up ? (l.minY, l.maxY, barrier(j)) : (l.maxY, l.minY, barrier(j)))
                }
                let rows = ink.graphicsRows(x, r, from: up ? capTop : foot, to: up ? head : capBottom)
                // in a column, drawing that runs over the gutter is the page's (a bar, a rule across it), not the figure's
                let column = cols.two && r < cols.right - 1
                for g in rows { items.append((g, g, column && ink.at(cols.mid, g))) }
                items.sort { up ? $0.near < $1.near : $0.near > $1.near }
                var edge = up ? capTop : capBottom, graphics = 0, steps: [(gap: CGFloat, before: CGFloat)] = []
                for it in items {
                    if it.stop {
                        // stopped at a table's or an algorithm's caption, set over its body: that body lies between, so
                        // the figure begins under the widest empty band in between, the space between two floats
                        if let j = ls.firstIndex(where: { abs($0.rect.minY - it.near) < 0.5 || abs($0.rect.maxY - it.near) < 0.5 }) {
                            // the line met may be a caption's last: its block's lines above, a line apart, are read too
                            var k = j, opening = squeezed(ls[j].text).uppercased()
                            while k > 0, gap(k) <= pitch * 1.5, !["TABLE", "TAB.", "ALGORITHM", "LISTING", "FIGURE", "FIG."].contains(where: { opening.hasPrefix($0) }) {
                                k -= 1; opening = squeezed(ls[k].text).uppercased()
                            }
                            if ["TABLE", "TAB.", "ALGORITHM", "LISTING"].contains(where: { opening.hasPrefix($0) }), let widest = steps.max(by: { $0.gap < $1.gap }) {
                                edge = widest.before
                            }
                        }
                        break
                    }
                    if abs(it.near - edge) > pitch * 4.5 { break }
                    if it.near == it.far { graphics += 1 }
                    steps.append((abs(it.near - edge), edge))
                    edge = up ? max(edge, it.far) : min(edge, it.far)
                }
                return (edge, graphics)
            }
            let up = grow(up: true), down = grow(up: false)
            // above the caption, as figures are set, unless nothing is drawn there and something is below (a caption
            // set over its figure); another float's drawing below never draws it down
            if up.graphics < 3, down.graphics >= 3 { return CGRect(x: x, y: down.edge - 1, width: r - x, height: max(0, capTop + 1 - down.edge)) }
            return CGRect(x: x, y: capBottom - 1, width: r - x, height: max(0, up.edge + 1 - capBottom))
        }

        if spans { return region(cols.left, cols.right) }
        guard var f = region(colX, colR) else { return nil }
        // the float spans the page when drawing crosses the gutter beside it, or stands at its height in the other
        // column with no running text there (two panels side by side, a short caption at the left)
        if cols.two {
            let other = colX < cols.mid ? (cols.mid + 2, cols.right) : (cols.left, cols.mid - 2)
            let beside = lines(t, box, other.0, other.1).filter { $0.rect.midY > f.minY && $0.rect.midY < f.maxY + pitch * 3 }
            let text = beside.filter { l in
                let cs = l.text.filter { !$0.isWhitespace }
                return l.rect.width >= (other.1 - other.0) * 0.75 && Double(cs.filter(\.isLetter).count) >= 0.6 * Double(max(cs.count, 1))
            }.count
            let drawn = ink.graphicsRows(other.0, other.1, from: f.minY, to: f.maxY).count
            // another float beside it a caption in the band, or a figure's caption under it (a figure's body stands
            // over its caption; a table's or an algorithm's caption stands on top, so one lower down is a float further
            // down, not beside)
            let floatBeside = lines(t, box, other.0, other.1).filter { $0.rect.midY > f.minY - box.height * 0.25 && $0.rect.midY < f.maxY + pitch * 3 }.contains { l in
                let sq = squeezed(l.text).uppercased()
                guard let w = captions.first(where: { w in sq.hasPrefix(w.uppercased()) && sq.dropFirst(w.count).first?.isNumber == true }) else { return false }
                return l.rect.midY > f.minY || w == "Figure" || w == "Fig."
            }
            let across = (!floatBeside && ink.crosses(cols.mid, from: f.minY + 2, to: f.maxY - 2, share: 0.3))
                || (text < 2 && !floatBeside && CGFloat(drawn) >= (f.height * ink.scale) * 0.5)
            if across, let wide = region(cols.left, cols.right) { f = wide }
        }
        return f
    }

    /// The page's ink that is not text: the page drawn in grey at 1.5 pixels a point (ink anything darker than 235 of
    /// 255), every character's box and every link's box painted out, so what is left is drawing (pictures, plots,
    /// boxes, rules). Rows run down from the page's top. Made once a page by the caller (the card caches it with the
    /// page's text).
    final class InkMap {
        let box: CGRect, scale: CGFloat = 1.5, w: Int, h: Int
        private let px: [UInt8]
        init(_ page: PDFPage, text: CiteFinder.PageText) {
            box = page.bounds(for: .mediaBox)
            w = max(1, Int((box.width * scale).rounded(.up))); h = max(1, Int((box.height * scale).rounded(.up)))
            var data = [UInt8](repeating: 255, count: w * h)
            let (bw, bh, s, b) = (w, h, scale, box)
            data.withUnsafeMutableBytes { buf in
                guard let ctx = CGContext(data: buf.baseAddress, width: bw, height: bh, bitsPerComponent: 8, bytesPerRow: bw,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
                ctx.setFillColor(gray: 1, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: bw, height: bh))
                ctx.scaleBy(x: s, y: s); ctx.translateBy(x: -b.minX, y: -b.minY)
                page.draw(with: .mediaBox, to: ctx)
                ctx.setFillColor(gray: 1, alpha: 1)
                for c in text.chars { ctx.fill(c.rect.insetBy(dx: -0.7, dy: -0.7)) }
                // a link's box at its own size: widened, it broke a table's bottom rule passing under a citation [50]
                for a in page.annotations where a.type == "Link" { ctx.fill(a.bounds.insetBy(dx: -0.5, dy: -0.5)) }
            }
            // 2: dark ink (under 215); 1: pale ink (215 to 235), a pale plot line or a box's tinted ground
            px = data.map { $0 < 215 ? 2 : ($0 < 235 ? 1 : 0) }
        }
        private func row(_ y: CGFloat) -> Int { min(h - 1, max(0, Int(((box.maxY - y) * scale).rounded(.down)))) }
        private func colm(_ x: CGFloat) -> Int { min(w - 1, max(0, Int(((x - box.minX) * scale).rounded(.down)))) }
        private func ys(_ r: Int) -> CGFloat { box.maxY - (CGFloat(r) + 0.5) / scale }
        /// The rows between two heights, from x to r, holding drawing, as heights on the page: 2 pixels or more of dark
        /// ink, or of pale ink covering under 60% of the row (a pale line; a tinted ground, Nature's boxes, covers its
        /// rows and is no drawing).
        func graphicsRows(_ x: CGFloat, _ r: CGFloat, from lo: CGFloat, to hi: CGFloat) -> [CGFloat] {
            guard hi > lo else { return [] }
            let c0 = colm(x), c1 = colm(r), width = c1 - c0 + 1
            var out: [CGFloat] = []
            for rw in row(hi)...row(lo) {
                var dark = 0, pale = 0, i = rw * w + c0
                while i <= rw * w + c1 { if px[i] == 2 { dark += 1 } else if px[i] == 1 { pale += 1 }; i += 1 }
                if dark >= 2 || (pale >= 2 && Double(pale) < 0.6 * Double(width)) { out.append(ys(rw)) }
            }
            return out
        }
        /// Whether drawing stands on a vertical line at a height (ink within a pixel of it): a bar or a rule across the page.
        func at(_ x: CGFloat, _ y: CGFloat) -> Bool {
            let c = colm(x), rw = row(y)
            return px[rw * w + max(0, c - 1)] == 2 || px[rw * w + c] == 2 || px[rw * w + min(w - 1, c + 1)] == 2
        }
        /// Rules between two heights, from x to r: thin rows (3 pixels at most) holding a run of ink 40% of the width
        /// or more, with no such run just above or below; their heights on the page.
        func rules(_ x: CGFloat, _ r: CGFloat, from lo: CGFloat, to hi: CGFloat) -> [CGFloat] {
            guard hi > lo else { return [] }
            let c0 = colm(x), c1 = colm(r), need = Int(Double(c1 - c0) * 0.4)
            func long(_ rw: Int) -> Bool {
                guard rw >= 0, rw < h else { return false }
                // a run of ink, breaks of up to 3 pixels bridged (a rule crossed by a painted-out box, a dashed rule)
                var run = 0, best = 0, blank = 0, i = rw * w + c0
                while i <= rw * w + c1 {
                    if px[i] != 0 { run += blank + 1; blank = 0; best = max(best, run) }
                    else if run > 0, blank < 3 { blank += 1 } else { run = 0; blank = 0 }
                    i += 1
                }
                return best >= need
            }
            var out: [CGFloat] = [], rw = row(hi)
            let last = row(lo)
            while rw <= last {
                if long(rw) {
                    var end = rw
                    while end + 1 <= last, long(end + 1) { end += 1 }
                    if end - rw <= 2, !long(rw - 2), !long(end + 2) { out.append(ys((rw + end) / 2)) }
                    rw = end + 1
                } else { rw += 1 }
            }
            return out
        }
        /// Whether drawing crosses a vertical line between two heights: ink within a pixel of it on that share of the
        /// rows at least (a figure over the gutter; a stray mark or a box's corner near it is not).
        func crosses(_ x: CGFloat, from lo: CGFloat, to hi: CGFloat, share: Double) -> Bool {
            guard hi > lo else { return false }
            let c = colm(x), r0 = row(hi), r1 = row(lo)
            var n = 0
            for rw in r0...r1 where px[rw * w + max(0, c - 1)] == 2 || px[rw * w + c] == 2 || px[rw * w + min(w - 1, c + 1)] == 2 { n += 1 }
            return Double(n) >= share * Double(r1 - r0 + 1) && n >= 3
        }
    }

   // ---------- mentions: "Figure 3", "Table 2", "[12]" in a PDF's text with no link (Zotero's object and citation
    // references, Sioyek's smart jump; read 2026-12-01): the same card for a mention the pointer rests on ----------

    /// A mention under the pointer: what it names, its label, and where it stands on its page.
    struct Mention: Equatable {
        /// `cited`: an author-year citation ("(Ustun, Spangher, and Liu 2019)", "Pearl (2009)"): the first author's
        /// surname, the last's when there are more, how many it names (0 for "et al."), and the year with its letter
        /// ("2020a").
        enum Kind: Equatable { case figure, table, algorithm, section, equation, statement(String), citation, cited(String, String?, Int, String) }
        let kind: Kind, label: String, rect: CGRect
        /// Its box on each line it stands on (a mention broken across two lines has a box on each: "Moore, Ham-"
        /// "merla, and Watkins 2019"), what a mark under it follows; `rect` holds them all.
        var lines: [CGRect] = []
        /// Where it starts in its page's text (-1 when not known).
        var place = -1
        var isCited: Bool { if case .cited = kind { return true } else { return false } }
    }
    // the word in any case ("see figure 3"), the label a number or a capital, standing alone ("algorithms that" names
    // nothing); a citation's numbers from 1 ("[0, 1]" is an interval)
    private static let mentionPattern = try! NSRegularExpression(pattern:
        "\\b((?i:Figures?|Figs?\\.?|Tables?|Tabs?\\.|Algorithms?|Algs?\\.|Sections?|Secs?\\.|Appendix|Equations?|Eqs?\\.|Lemmas?|Theorems?|" +
        "Propositions?|Corollar(?:y|ies)|Definitions?|Assumptions?|Remarks?|Examples?))[\\s~]*\\(?([A-Z]?\\.?\\d+(?:\\.\\d+)*[a-z]?|[A-Z](?:\\.\\d+)*)(?![\\p{L}\\d])\\)?" +
        "|§\\s*(\\d+(?:\\.\\d+)*)|\\[([1-9]\\d*(?:\\s*[,–-]\\s*[1-9]\\d*)*)\\]")

    /// The mention the point stands on, in the page's own text: a word naming a figure, a table, an algorithm, a
    /// section, an equation or a statement with its number, or a citation in brackets ("[3, 12]": the number under the
    /// point).
    static func mention(at point: CGPoint, on page: PDFPage) -> Mention? {
        // first a cheap look near the point, 0.16 ms against the word's 0.5 (the character index lands a line or more
        // off down a page, PDFKit's drift, so wide): most of a page names nothing, and this runs at every move over
        // text
        guard let all = page.string as NSString? else { return nil }
        let near = page.characterIndex(at: point)
        guard near >= 0, near < all.length else { return nil }
        let around = NSRange(location: max(0, near - 320), length: min(all.length, near + 320) - max(0, near - 320))
        guard mentionPattern.firstMatch(in: all as String, range: around) != nil || yearPattern.firstMatch(in: all as String, range: around) != nil else { return nil }
        guard let word = page.selectionForWord(at: point), word.numberOfTextRanges(on: page) > 0,
              word.bounds(for: page).insetBy(dx: -1, dy: -1).contains(point) else { return nil }
        let at = word.range(at: 0, on: page), from = max(0, at.location - 120), len = min(all.length - from, at.location - from + at.length + 120)
        guard len > 0 else { return nil }
        return mentions(on: page, in: NSRange(location: from, length: len), at: (at, point)).first
    }

    /// The PDF's own link a mention stands on ("Figure 1" with its "1" linked, "Ustun et al. (2019)" linked in two
    /// pieces): the mention is that link, its whole text the link's. Nil when it stands on none, or on links going to
    /// different places ("[3, 12]", a link a number): each of those stays its own.
    static func link(for m: Mention, on page: PDFPage) -> PDFAnnotation? {
        let rects = m.lines.isEmpty ? [m.rect] : m.lines
        let on = page.annotations.filter { a in a.type == "Link" && rects.contains { $0.intersects(a.bounds) } }
        guard let first = on.first, let to = target(of: first) else { return nil }
        for a in on.dropFirst() {
            guard let t = target(of: a), t.page == to.page, t.point.map({ p in to.point.map { hypot($0.x - p.x, $0.y - p.y) < 1 } ?? false }) ?? (to.point == nil) else { return nil }
        }
        return first
    }
    /// What a mention on links covers, a box a line: each of its lines stretched across to the links on it (the link
    /// may start before the words the mention reads: "De Toni et al., 2023", its "De" not taken as part of the name).
    static func span(of m: Mention, on page: PDFPage) -> [CGRect] {
        let lines = m.lines.isEmpty ? [m.rect] : m.lines
        let links = page.annotations.filter { a in a.type == "Link" && lines.contains { $0.intersects(a.bounds) } }.map(\.bounds)
        return lines.map { l in
            let on = links.filter { $0.intersects(l) }
            let lo = on.map(\.minX).min().map { min($0, l.minX) } ?? l.minX, hi = on.map(\.maxX).max().map { max($0, l.maxX) } ?? l.maxX
            return CGRect(x: lo, y: l.minY, width: hi - lo, height: l.height)
        }
    }
    /// The mention a link of the PDF's own stands in, when it is that mention's link, with the link the mention takes
    /// (the first of its pieces, whichever the pointer is on): what its tint covers ("Figure 1" for a linked "1").
    static func mention(around a: PDFAnnotation, on page: PDFPage) -> (mention: Mention, link: PDFAnnotation)? {
        guard let m = mention(at: CGPoint(x: a.bounds.midX, y: a.bounds.midY), on: page), let l = link(for: m, on: page) else { return nil }
        return (m, l)
    }

    /// A page's mentions that find what they name, for their marks at rest; none standing on one of the PDF's own links
    /// (the PDF draws those as it likes). `known` keeps, by kind and label, what was found, for the next page.
    static func marks(on page: PDFPage, in doc: PDFDocument, known: inout [String: Bool]) -> [Mention] {
        let links = page.annotations.filter { $0.type == "Link" && target(of: $0) != nil }.map(\.bounds)
        // a citation in the bibliography is an entry's own label or year ("[Aho et al., 1972]"), not a mention of one
        let i = doc.index(for: page), bib = bibliography(in: doc)
        func inBibliography(_ m: Mention) -> Bool {
            guard let bib, m.isCited || m.kind == .citation else { return false }
            return i > bib.page || i == bib.page && m.place >= bib.at
        }
        var out: [Mention] = []
        for m in mentions(on: page) where !links.contains(where: { $0.intersects(m.rect) }) && !inBibliography(m) {
            let key = "\(m.kind)|\(m.label)"
            let found = known[key] ?? (m.isCited ? reference(for: m, in: doc) != nil : resolve(m, in: doc, from: page) != nil)
            known[key] = found
            if found { out.append(m) }
        }
        return out
    }

    /// A page's links inside the PDF, for their marks at rest beside the mentions': a link standing in a mention its
    /// whole span ("Figure 1" for a linked "1"), any other its own box.
    static func linkMarks(on page: PDFPage) -> [[CGRect]] {
        let links = page.annotations.filter { $0.type == "Link" && target(of: $0) != nil }
        guard !links.isEmpty else { return [] }
        var out: [[CGRect]] = [], spanned = Set<ObjectIdentifier>()
        for m in mentions(on: page) where link(for: m, on: page) != nil {
            let lines = span(of: m, on: page)
            out.append(lines)
            for a in links where lines.contains(where: { $0.intersects(a.bounds) }) { spanned.insert(ObjectIdentifier(a)) }
        }
        return out + links.filter { !spanned.contains(ObjectIdentifier($0)) }.map { [$0.bounds] }
    }

    /// Every mention on a page, for its marks (not yet found to name anything: reference(for:in:) and resolve say).
    static func mentions(on page: PDFPage) -> [Mention] {
        guard let s = page.string as NSString?, s.length > 0 else { return [] }
        return mentions(on: page, in: NSRange(location: 0, length: s.length), at: nil)
    }

    /// The mentions in a stretch of a page's text, in order, numbered and named ones before author-year citations; with
    /// a word and a point, only those the word stands in (a citation in brackets: the number under the point;
    /// "2020a,b": the year under the point).
    private static func mentions(on page: PDFPage, in stretch: NSRange, at: (word: NSRange, point: CGPoint)?) -> [Mention] {
        guard let s = page.string as NSString? else { return [] }
        // the text, a word hyphenated at a line's end joined ("Algo-" "rithm 1"), each character's place on the page kept
        let raw = s.substring(with: stretch) as NSString
        var units: [unichar] = [], place: [Int] = []
        var k = 0
        while k < raw.length {
            let c = raw.character(at: k)
            if c == 45, k + 1 < raw.length, raw.character(at: k + 1) == 10 || raw.character(at: k + 1) == 13 {
                k += 2
                if k < raw.length, raw.character(at: k - 1) == 13, raw.character(at: k) == 10 { k += 1 }
                continue
            }
            units.append(c); place.append(stretch.location + k); k += 1
        }
        let j = NSString(characters: units, length: units.count)
        func onPage(_ r: NSRange) -> NSRange { NSRange(location: place[r.location], length: place[r.location + r.length - 1] + 1 - place[r.location]) }
        func under(_ r: NSRange) -> Bool { at.map { NSIntersectionRange(r, $0.word).length > 0 || NSLocationInRange($0.word.location, r) } ?? true }
        // text the page holds but never shows (HiddenText: a figure's cropped-off page) names nothing
        func shown(_ r: NSRange) -> Bool { !HiddenText.hides(r, on: page) }
        var out: [Mention] = []
        for m in mentionPattern.matches(in: j as String, range: NSRange(location: 0, length: j.length)) {
            let r = onPage(m.range)
            guard under(r), shown(r), let sel = page.selection(for: r) else { continue }
            let rect = sel.bounds(for: page), lines = sel.selectionsByLine().map { $0.bounds(for: page) }
            if m.range(at: 4).location != NSNotFound {   // a citation: the number under the point, else the first
                let inner = j.substring(with: m.range(at: 4)), pointed = at.map { s.substring(with: $0.word).filter(\.isNumber) } ?? ""
                let numbers = inner.split(whereSeparator: { !$0.isNumber }).map(String.init)
                out.append(Mention(kind: .citation, label: numbers.contains(pointed) ? pointed : (numbers.first ?? ""), rect: rect, lines: lines, place: r.location)); continue
            }
            if m.range(at: 3).location != NSNotFound { out.append(Mention(kind: .section, label: j.substring(with: m.range(at: 3)), rect: rect, lines: lines, place: r.location)); continue }
            let w = j.substring(with: m.range(at: 1)).lowercased(), label = j.substring(with: m.range(at: 2))
            let kind: Mention.Kind
            switch w.first {
            case "f": kind = .figure
            case "t" where w.hasPrefix("tab"): kind = .table
            case "t": kind = .statement("Theorem")
            case "a" where w.hasPrefix("alg"): kind = .algorithm
            case "a" where w.hasPrefix("app"): kind = .section
            case "a": kind = .statement("Assumption")
            case "s": kind = .section
            case "e" where w.hasPrefix("eq"): kind = .equation
            case "e": kind = .statement("Example")
            case "l": kind = .statement("Lemma")
            case "p": kind = .statement("Proposition")
            case "c": kind = .statement("Corollary")
            case "d": kind = .statement("Definition")
            case "r": kind = .statement("Remark")
            default: continue
            }
            out.append(Mention(kind: kind, label: label, rect: rect, lines: lines, place: r.location))
        }
        // author-year citations, the one the point is on in a group ("(Dhurandhar et al. 2018; Mahajan, Tan, and Sharma 2019)")
        for m in citedPattern.matches(in: j as String, range: NSRange(location: 0, length: j.length)) {
            let r = onPage(m.range)
            guard under(r), shown(r), let sel = page.selection(for: r) else { continue }
            let rect = sel.bounds(for: page), lines = sel.selectionsByLine().map { $0.bounds(for: page) }
            let surname = j.substring(with: m.range(at: 1))
            let rest = m.range(at: 2).location == NSNotFound ? "" : j.substring(with: m.range(at: 2))
            let names = rest.replacingOccurrences(of: "(?:\\s*,)?\\s+(?:and|&)\\s+", with: ",", options: .regularExpression)
                .split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            var year = j.substring(with: m.range(at: 4)) + (m.range(at: 5).location == NSNotFound ? "" : j.substring(with: m.range(at: 5)))
            // "Smith 2019, 2020", "Karimi et al. 2020a,b": the year under the point, a letter alone taking the first's number
            if let point = at?.point, m.range(at: 6).location != NSNotFound, m.range(at: 6).length > 0 {
                let more = m.range(at: 6), each = try! NSRegularExpression(pattern: "(?:19|20)\\d{2}[a-z]?|[a-z]")
                for e in each.matches(in: j as String, range: more) where page.selection(for: onPage(e.range))?.bounds(for: page).insetBy(dx: -1, dy: -1).contains(point) == true {
                    let y = j.substring(with: e.range)
                    year = y.count == 1 ? j.substring(with: m.range(at: 4)) + y : y
                }
            }
            let etAl = m.range(at: 3).location != NSNotFound && m.range(at: 3).length > 0
            out.append(Mention(kind: .cited(surname, names.last, etAl ? 0 : names.count + 1, year), label: "\(surname) \(year)", rect: rect, lines: lines, place: r.location))
        }
        return out
    }

    /// A year near the point, the cheap look's other half: an author-year citation has one.
    private static let yearPattern = try! NSRegularExpression(pattern: "\\b(?:19|20)\\d{2}[a-z]?\\b")
    /// An author-year citation: a surname (its particles before it: "van der Schaar"), more names after commas or
    /// "and", or "et al.", then the year, in brackets or not, and more years or letters after it ("2019, 2020",
    /// "2020a,b"). A capitalised word before a year matches too ("In 2019"); only a bibliography's entry makes it a
    /// citation (reference(for:in:)).
    private static let citedPattern: NSRegularExpression = {
        let name = "(?:(?:van|von|de|der|den|di|du|da|del|la|le)\\s+)*\\p{Lu}[\\p{L}\\u00A8\\u00B4'’-]+"
        return try! NSRegularExpression(pattern: "(\(name))((?:\\s*,\\s*\(name))*(?:\\s*,?\\s+(?:and|&)\\s+\(name))?)?(\\s+et\\s+al\\.?)?\\s*,?\\s*\\(?((?:19|20)\\d{2})([a-z]?)((?:\\s*,\\s*(?:(?:19|20)\\d{2}[a-z]?|[a-z](?![\\p{L}.])))*)\\)?")
    }()

    /// Where the bibliography starts: the page of the last "References" heading (or "Bibliography", "Literature Cited",
    /// "Works Cited"), and the place in its text just after it.
    static func bibliography(in doc: PDFDocument) -> (page: Int, at: Int)? {
        let heading = try! NSRegularExpression(pattern: "^\\s*(?:\\d+\\.?\\s*)?(References|REFERENCES|Bibliography|BIBLIOGRAPHY|Literature Cited|Works Cited)\\s*$")
        for i in stride(from: doc.pageCount - 1, through: 0, by: -1) {
            guard let p = doc.page(at: i), let s = p.string as NSString? else { continue }
            var found: Int?
            s.enumerateSubstrings(in: NSRange(location: 0, length: s.length), options: .byLines) { sub, r, _, _ in
                if let sub, heading.firstMatch(in: sub, range: NSRange(location: 0, length: (sub as NSString).length)) != nil { found = NSMaxRange(r) }
            }
            if let found { return (i, found) }
        }
        return nil
    }

    /// A text folded for comparing names: no case, no accents (nor a PDF's loose ones, "¨" "´"), no hyphens,
    /// apostrophes or spaces.
    static func fold(_ s: some StringProtocol) -> String {
        String(s).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter(\.isLetter)
    }
    /// The names in a list of authors, split at commas, "and" and "&".
    static func names(_ list: String) -> [String] {
        list.replacingOccurrences(of: "\\s+(?:and|&)\\s+", with: ",", options: .regularExpression).split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && $0 != "and" && $0 != "&" }
    }

    /// An author-year citation's entry in the bibliography (a paper with no links: AAAI's style forbids hyperref), with
    /// where it starts. The entries are read from the text after the last "References" heading, each opening a line
    /// after one that ended a sentence, surname first, initials first or under a label (below); it is the one whose
    /// first author is the surname and whose text holds the year (and its letter), with one author for a citation
    /// naming one, more for more, the last named among them. Cut from its own lines, a piece a column.
    static func reference(for m: Mention, in doc: PDFDocument) -> (entry: CiteFinder.Entry, page: PDFPage, point: CGPoint)? {
        guard case let .cited(surname, last, named, year) = m.kind else { return nil }
        // the lines from the last heading on: a page's string, line by line, with where each stands in it
        var lines: [(page: PDFPage, range: NSRange, text: String)] = []
        guard let start = bibliography(in: doc) else { return nil }
        // a running head or foot ("Published as a conference paper at ICLR 2020"): a line at a page's top or foot that
        // other pages have too, its numbers aside; left out, or the entry after it is taken into the one before
        func key(_ t: String) -> String { fold(t.filter { !$0.isNumber }) }
        // (a page's first or last line only, on two pages at least and half of those read: a reference's own line can
        // stand at the top of two pages, "In Proceedings of the AAAI Conference on Artificial Intelligence,")
        var seen: [String: Set<Int>] = [:]
        let read = max(0, start.page - 3)..<doc.pageCount
        for i in read {
            guard let t = doc.page(at: i)?.string else { continue }
            let ls = t.split(separator: "\n").map(String.init).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            for l in ls.prefix(1) + ls.suffix(1) where key(l).count > 3 { seen[key(l), default: []].insert(i) }
        }
        let heads = Set(seen.filter { $0.value.count >= max(2, (read.count + 1) / 2) }.keys)
        for i in start.page..<doc.pageCount {
            guard let p = doc.page(at: i), let s = p.string as NSString? else { continue }
            let from = i == start.page ? start.at : 0
            s.enumerateSubstrings(in: NSRange(location: from, length: s.length - from), options: .byLines) { sub, r, _, _ in
                guard let sub, !sub.trimmingCharacters(in: .whitespaces).isEmpty, !heads.contains(key(sub)) else { return }
                lines.append((p, r, sub))
            }
        }
        // where entries start, after a line ending a sentence (a lone page number between pages passed over), in one of
        // three forms: the surname first ("Aho, A. V.;", ICML's "Bengio, Yoshua,", a body's "IBM. 2018."), the initials
        // first ("G. Aglin, S. Nijssen, and P. Schaus."), or a label ("[Alvarez Melis and Jaakkola, 2018] David…",
        // IJCAI's)
        enum Form { case surname, initials, label }
        let particle = "(?:(?:van|von|de|der|den|di|du|da|del|la|le)\\s+)*"
        let forms: [(Form, NSRegularExpression)] = [
            (.label, try! NSRegularExpression(pattern: "^\\s*\\[[^\\]]{2,80}?(?:19|20)\\d{2}[a-z]?\\]")),
            (.surname, try! NSRegularExpression(pattern: "^\\s*" + particle + "\\p{Lu}[\\p{L}\\u00A8\\u00B4'’ -]{0,40}?,\\s|^\\s*\\p{Lu}[\\p{L}&' -]{0,40}?\\.\\s+(?:19|20)\\d{2}")),
            (.initials, try! NSRegularExpression(pattern: "^\\s*(?:\\p{Lu}\\.[\\s-]*)+" + particle + "\\p{Lu}[\\p{L}\\u00A8\\u00B4'’-]+(?:,|\\.|\\s+and\\s)")),
        ]
        var starts: [(k: Int, form: Form)] = []
        var before = ""
        for (k, l) in lines.enumerated() {
            let t = l.text.trimmingCharacters(in: .whitespaces)
            if k == 0 || before.hasSuffix(".") || before.hasSuffix(".)") || before.hasSuffix("]"),
               let f = forms.first(where: { $0.1.firstMatch(in: t, range: NSRange(location: 0, length: (t as NSString).length)) != nil }) { starts.append((k, f.0)) }
            if t.count > 3, !t.allSatisfy(\.isNumber) { before = t }
        }
        // a page's number between entries (the last in a column runs on to it) is no entry's
        func isFolio(_ t: String) -> Bool { let t = t.trimmingCharacters(in: .whitespaces); return !t.isEmpty && t.allSatisfy(\.isNumber) }
        func end(_ n: Int) -> Int { n + 1 < starts.count ? starts[n + 1].k : min(lines.count, starts[n].k + 8) }
        func text(_ n: Int) -> String {
            var out = ""
            for l in lines[starts[n].k..<end(n)] where !isFolio(l.text) {
                let t = l.text.trimmingCharacters(in: .whitespaces)
                out = out.hasSuffix("-") ? String(out.dropLast()) + t : out + (out.isEmpty ? "" : " ") + t
            }
            return out
        }
        let yearRe = try! NSRegularExpression(pattern: "\\b" + NSRegularExpression.escapedPattern(for: year) + (year.last!.isLetter ? "" : "(?![a-z])"))
        var candidates: [(n: Int, fits: Bool)] = []
        for n in starts.indices {
            let t = text(n)
            guard yearRe.firstMatch(in: t, range: NSRange(location: 0, length: (t as NSString).length)) != nil else { continue }
            // the first author's surname, and how many authors, by the entry's form
            let first: String, count: Int
            // where a list of authors ends: at its year (AAAI's), or at the first word of two letters or more ending a
            // sentence ("Courville, Aaron.", "P. Schaus."), initials passed over
            let listEnd = t.range(of: "\\p{L}{2,}\\.(?:\\s|$)", options: .regularExpression)?.upperBound ?? t.endIndex
            switch starts[n].form {
            case .surname:
                first = String(t.prefix(while: { $0 != "," && $0 != "." }))
                let list = String(t[..<min(t.range(of: year)?.lowerBound ?? t.endIndex, listEnd)])
                // AAAI's "Aho, A. V.; Garey, M. R.; and Ullman, J. D."; ICML's names in pairs, "Bengio, Yoshua, Goodfellow, Ian J, and Courville, Aaron"
                count = list.contains(";") ? list.split(separator: ";").count : max(1, Self.names(list).count / 2)
            case .initials:
                let rest = t.replacingOccurrences(of: "^\\s*(?:\\p{Lu}\\.[\\s-]*)+", with: "", options: .regularExpression)
                first = rest.components(separatedBy: " and ")[0].prefix(while: { $0 != "," && $0 != "." }).description
                count = Self.names(String(t[..<listEnd])).count
            case .label:
                let label = String(t.drop(while: { $0 != "[" }).dropFirst().prefix(while: { $0 != "]" }))
                first = label.components(separatedBy: " et al")[0].components(separatedBy: " and ")[0].components(separatedBy: " & ")[0].prefix(while: { $0 != "," }).description
                count = label.contains("et al") ? 3 : label.contains(" and ") || label.contains("&") ? 2 : 1
            }
            // compared folded (case, accents, hyphens: a small-caps list, "R´enyi", "Santos-Rodriguez" broken at a line's end)
            guard fold(first) == fold(surname) || fold(first).hasSuffix(fold(surname)) else { continue }
            let fits = named == 0 ? count >= 3 : count == named && (last.map { fold(t[..<listEnd]).contains(fold($0)) } ?? true)
            candidates.append((n, fits))
        }
        // one entry only, or the one that fits; two that fit equally, or none of several, find nothing (Zotero refuses
        // a tie rather than guess)
        let fitting = candidates.filter(\.fits)
        guard let pick = candidates.count == 1 ? candidates.first : fitting.count == 1 ? fitting.first : nil else { return nil }
        // the entry's lines, a piece for each run on one page in one column
        var pieces: [(page: PDFPage, rect: CGRect)] = []
        for l in lines[starts[pick.n].k..<end(pick.n)] where !isFolio(l.text) {
            guard let b = l.page.selection(for: l.range)?.bounds(for: l.page), !b.isEmpty else { continue }
            if let last = pieces.last, last.page === l.page, abs(last.rect.minX - b.minX) < 40 || (b.minX > last.rect.minX && b.minX < last.rect.maxX) {
                pieces[pieces.count - 1].rect = last.rect.union(b)
            } else { pieces.append((l.page, b)) }
        }
        guard let top = pieces.first else { return nil }
        let entry = CiteFinder.Entry(pieces: pieces.map { ($0.page, $0.rect.insetBy(dx: -6, dy: -2)) }, text: text(pick.n))
        return (entry, top.page, CGPoint(x: top.rect.minX, y: top.rect.maxY + 1))
    }

    /// Where a mention's target stands: the top of the first line naming it, a caption opening with its label, a
    /// heading (its label and a capitalised word, in type no smaller than the text around the mention), a line ending
    /// in the equation's number at the column's right, a statement, or the last bibliography entry "[n]" (the
    /// references come last). Nil when none is found.
    static func resolve(_ m: Mention, in doc: PDFDocument, from page: PDFPage) -> (page: PDFPage, point: CGPoint)? {
        let esc = NSRegularExpression.escapedPattern(for: m.label)
        let pattern: String
        switch m.kind {
        case .figure: pattern = "(?m)^[ \\t]*(?:Figure|Fig\\.|FIGURE|FIG\\.)[ \\t]*\(esc)[ \\t]*[:.|]"
        case .table: pattern = "(?m)^[ \\t]*(?:Table|TABLE|Tab\\.)[ \\t]*\(esc)[ \\t]*[:.|]"
        case .algorithm: pattern = "(?m)^[ \\t]*(?:Algorithm|ALGORITHM)[ \\t]*\(esc)[ \\t]*[:.|]?"
        case .section: pattern = "(?m)^[ \\t]*(?:Appendix[ \\t]+)?\(esc)\\.?[ \\t]+\\p{Lu}"
        case .equation: pattern = "(?m)\\(\(esc)\\)[ \\t]*$"
        case .statement(let w): pattern = "(?mi)^[ \\t]*\(w)[ \\t]+\(esc)[ \\t]*[.(:]"
        case .cited: return reference(for: m, in: doc).map { ($0.page, $0.point) }
        case .citation: pattern = "(?m)^[ \\t]*\\[\(esc)\\]"
        }
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        // the mention is the thing itself (a caption's "Figure 1:", a theorem's "Theorem 1 (", a heading): it names
        // nothing, else a restatement in an appendix would be taken for what it names
        if let s = page.string, m.place >= 0,
           re.matches(in: s, range: NSRange(location: 0, length: (s as NSString).length)).contains(where: { NSLocationInRange(m.place, $0.range) || NSLocationInRange($0.range.location, NSRange(location: m.place, length: 12)) && (page.selection(for: $0.range)?.bounds(for: page).intersects(m.rect) ?? false) }) { return nil }
        let body = fontSize(page, m.rect.insetBy(dx: -60, dy: 0))
        var found: (page: PDFPage, point: CGPoint, size: CGFloat)?
        for i in 0..<doc.pageCount {
            guard let p = doc.page(at: i), let s = p.string else { continue }
            let box = p.bounds(for: .mediaBox)
            for r in re.matches(in: s, range: NSRange(location: 0, length: (s as NSString).length)) {
                guard let b = p.selection(for: r.range)?.bounds(for: p), !b.isEmpty else { continue }
                if p == page, b.intersects(m.rect) { continue }   // the mention itself, opening a line
                if HiddenText.hides(r.range, on: p) { continue }   // a caption or a heading the page never shows
                if m.kind == .equation, b.maxX < box.midX { continue }   // a number at the column's right, not in the text
                let at = (page: p, point: CGPoint(x: b.minX, y: b.maxY + 1))
                switch m.kind {
                case .citation: found = (at.page, at.point, 0)   // the last: the references come after the text
                case .section:   // the heading: the largest type of the lines opening with the number, never under the text's
                    let size = fontSize(p, b)
                    if body > 0, size < body * 0.98 { continue }
                    if found == nil || size > found!.size + 0.5 { found = (at.page, at.point, size) }
                default: return at
                }
            }
        }
        return found.map { ($0.page, $0.point) }
    }

    /// A page's text columns: its text's extent, and the gutter near its middle, the widest run of x that (almost) no
    /// character crosses (two columns when that run is 6 points or more).
    struct Columns {
        let left: CGFloat, right: CGFloat, mid: CGFloat, two: Bool
        init(_ t: CiteFinder.PageText, _ box: CGRect) {
            // the text's edges, leaving out only a few characters standing apart: up to 3% of them set off from the
            // rest by an empty band of 20 points or more. Not by percentiles: on a page of tables the cells are most of
            // the characters and the margin's first letters fell outside ("able 1:")
            let mins = t.chars.map(\.rect.minX).sorted(), maxs = t.chars.map(\.rect.maxX).sorted()
            func apart(_ xs: [CGFloat]) -> CGFloat? {
                guard xs.count > 1 else { return xs.first }
                let few = max(1, xs.count * 3 / 100)
                for i in 0..<min(few, xs.count - 1) where abs(xs[i + 1] - xs[i]) >= 20 { return xs[i + 1] }
                return xs.first
            }
            let l = apart(mins) ?? box.minX + 50, r = apart(Array(maxs.reversed())) ?? box.maxX - 50
            let centre = (l + r) / 2, allowed = t.chars.count / 200
            var best = 0, bestMid = centre, run = 0
            for xi in stride(from: Int(centre - 50), through: Int(centre + 50), by: 1) {
                let x = CGFloat(xi)
                let crossing = t.chars.reduce(0) { $0 + ($1.rect.minX < x && $1.rect.maxX > x ? 1 : 0) }
                if crossing <= allowed { run += 1; if run > best { best = run; bestMid = x - CGFloat(run) / 2 } } else { run = 0 }
            }
            // two columns when the lines say so: many lines wholly on each side of the gap, more than run over it
            var leftSide = 0, rightSide = 0, across = 0
            if best >= 6 {
                for line in CiteFinder.lines(t, in: box, keepFrom: 0) where line.rect.width > (r - l) * 0.15 {
                    let row = t.chars.filter { line.rect.contains(CGPoint(x: $0.rect.midX, y: $0.rect.midY)) }
                    let leftChars = row.filter { $0.rect.maxX < bestMid }, rightChars = row.filter { $0.rect.minX > bestMid }
                    let lastLeft = leftChars.map(\.rect.maxX).max(), firstRight = rightChars.map(\.rect.minX).min()
                    let crossing = row.contains { $0.rect.minX < bestMid && $0.rect.maxX > bestMid }
                    if crossing { across += 1; continue }
                    if let la = lastLeft, let fr = firstRight, fr - la < t.height * 0.8 { across += 1; continue }
                    // a side counts when the line fills most of it, as a column's lines do (a table's cells are short)
                    let leftSpan: CGFloat = leftChars.isEmpty ? 0 : (lastLeft ?? 0) - (leftChars.map(\.rect.minX).min() ?? 0)
                    let rightSpan: CGFloat = rightChars.isEmpty ? 0 : (rightChars.map(\.rect.maxX).max() ?? 0) - (firstRight ?? 0)
                    if leftSpan >= (bestMid - l) * 0.6 { leftSide += 1 }
                    if rightSpan >= (r - bestMid) * 0.6 { rightSide += 1 }
                }
            }
            let fewer = min(leftSide, rightSide), more = max(leftSide, rightSide)
            left = l; right = r; mid = bestMid
            two = best >= 6 && fewer >= 4 && Double(fewer) >= 0.3 * Double(more) && (leftSide + rightSide) / 2 > across
        }
        /// The column a point stands in: its left and right edges, 2 points either side of the gutter's middle (6 cut
        /// the first letter of IEEE's right column: "ABLE 5.")
        func column(at x: CGFloat) -> (CGFloat, CGFloat) { two ? (x < mid ? (left, mid - 2) : (mid + 2, right)) : (left, right) }
    }

    private static func lines(_ t: CiteFinder.PageText, _ box: CGRect, _ x: CGFloat, _ r: CGFloat) -> [CiteFinder.Line] {
        CiteFinder.lines(t, in: CGRect(x: x - 2, y: box.minY, width: r - x + 4, height: box.height), keepFrom: x + 8, keepLabels: true)
    }
    /// The lower quartile of the gaps between lines, as CiteFinder's column's.
    private static func pitch(_ ls: [CiteFinder.Line]) -> CGFloat {
        let gaps = zip(ls, ls.dropFirst()).map { $0.rect.midY - $1.rect.midY }.filter { $0 > 2 }.sorted()
        return gaps.isEmpty ? 12 : gaps[gaps.count / 4]
    }

    /// The type size of a region: the median point size of its characters, from the selection's fonts (PDFKit keeps the
    /// sizes, though it names every font Helvetica; a selection's boxes barely change with the size). 0 when empty.
    static func fontSize(_ page: PDFPage, _ r: CGRect) -> CGFloat {
        guard let s = page.selection(for: r)?.attributedString, s.length > 0 else { return 0 }
        var sizes: [CGFloat] = []
        s.enumerateAttribute(.font, in: NSRange(location: 0, length: s.length)) { v, range, _ in
            sizes += Array(repeating: (v as? NSFont)?.pointSize ?? 0, count: range.length)
        }
        sizes.sort()
        return sizes[sizes.count / 2]
    }

    static let captions = ["Figure", "Fig.", "Table", "Tab.", "Algorithm", "Listing"]
    static let statements = ["Theorem", "Lemma", "Definition", "Proposition", "Corollary", "Example", "Assumption", "Remark",
                             "Conjecture", "Claim", "Hypothesis", "Problem", "Fact", "Observation", "Property", "Condition", "Axiom"]

    /// A link's label: the number it shows ("3", "2.1", "A.2", "(4)" read as 4), a letter alone (an appendix), or a
    /// roman numeral alone (IEEE's sections); empty when it shows none.
    static func label(of s: String) -> String {
        let s = s.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: ".:,;"))
        if let m = s.range(of: "([A-Z]\\.)?\\d+(\\.\\d+)*", options: .regularExpression) { return String(s[m]) }
        if s.range(of: "^(Appendix |Section |§)?[A-Z]$", options: .regularExpression) != nil { return String(s.suffix(1)) }
        if s.range(of: "^[IVX]+$", options: .regularExpression) != nil { return s }
        // IEEE's subsection "IV-A": its own letter
        if s.range(of: "^[IVX]+-[A-Z]$", options: .regularExpression) != nil { return String(s.suffix(1)) }
        return ""
    }
    static func squeezed(_ s: String) -> String { s.filter { !$0.isWhitespace } }
    /// Whether a line (squeezed) opens with a word and the label, the label not the start of a longer one ("Figure 1"
    /// is not "Figure 10", nor "Figure 1.2").
    static func opens(_ line: String, _ word: String, _ label: String) -> Bool {
        let line = line.uppercased(), key = (word + label).uppercased()
        guard line.hasPrefix(key) else { return false }
        let rest = line.dropFirst(key.count)
        guard let next = rest.first else { return true }
        if next.isNumber { return false }
        if next == ".", let after = rest.dropFirst().first, after.isNumber { return false }
        return true
    }
    /// Whether a line is a section's heading for the label: the label (after "Appendix" at most), a full stop at most,
    /// then a capitalised word.
    static func isHeading(_ line: String, _ label: String) -> Bool {
        let esc = NSRegularExpression.escapedPattern(for: label)
        if line.range(of: "^(Appendix\\s+)?\(esc)\\.?\\s+\\p{Lu}", options: .regularExpression) != nil { return true }
        // a number set close to its title ("2Method" as PDFKit reads it): the number, then a letter
        let sq = squeezed(line)
        guard label.first?.isNumber == true, sq.hasPrefix(label), let next = sq.dropFirst(label.count).first else { return false }
        // a capital, not a letter with none: Swift calls ℓ uppercase too (it does not change when uppercased), and an
        // algorithm's line "1 ℓ ← …" was read as section 1's heading
        return next.isUppercase && !next.isLowercase
    }
}
