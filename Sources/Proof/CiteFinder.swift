// CiteFinder: the bibliography entry a citation link points at, found from the PDF's own links and its printed lines. A
// citation in a hyperref build is a link to an anchor at its \bibitem; every anchor on that page comes from the
// document's links, and the entry is the run of printed lines from its anchor until the next entry begins. PDFKit only:
// no view, so the survey that measured it on the Papers library runs this same file. The rules, each from a paper that
// broke the one before:
// - lines are built from the characters' own boxes (PDFKit's line pieces came out of order in an ACM paper, and split a
// justified line at a wide space);
// - a column's edges come from its anchors: it ends where the next column's anchors begin;
// - the entry's first line is the leftmost line just under its anchor (ACM's labels are right-aligned, APA's anchors
// stand 5 points above their entry);
// - it ends at the next entry's first line (found the same way), at a gap wider than the column's line pitch (a heading,
// the space before an uncited entry), or, when it hangs (its second line indented), at a line back at its first line's
// edge; NeurIPS's and ICML's entries do not hang, so that rule waits for an indent;
// - an entry that runs off a column's foot goes on just above the next column's first entry (this page's next column, or
// the next page's first), the run of lines kept at its pitch and indent (a table or a running head above ends it).
import PDFKit

enum CiteFinder {
    /// One printed line: its box on the page and its text.
    struct Line { var rect: CGRect; var text: String }
    /// An entry: its pieces in reading order (one, or two when it runs on into the next column), each a page and the
    /// rectangle to show, padded; its text, for the trial; and a point to dot, in the first piece's page (LinkFinder's
    /// window marks its target).
    struct Entry { var pieces: [(page: PDFPage, rect: CGRect)]; var text: String; var mark: CGPoint? = nil }

    /// Every link's destination point in a document, by page: the anchors. Built once a document.
    final class Anchors {
        private var byPage: [ObjectIdentifier: [CGPoint]] = [:]
        /// Every link to an anchor, by the anchor, with the page it stands on: a citation's names, set apart from its
        /// year (natbib's \citet: "Liu et al. (2018)"), are a citation when any link to the same anchor is.
        private var toAnchor: [String: [(PDFAnnotation, PDFPage)]] = [:]
        init(_ doc: PDFDocument) {
            for i in 0..<doc.pageCount {
                guard let page = doc.page(at: i) else { continue }
                for a in page.annotations where a.type == "Link" {
                    guard let d = CiteFinder.destination(a), let to = d.page else { continue }
                    byPage[ObjectIdentifier(to), default: []].append(d.point)
                    toAnchor[Anchors.key(d), default: []].append((a, page))
                }
            }
        }
        func on(_ page: PDFPage) -> [CGPoint] { byPage[ObjectIdentifier(page)] ?? [] }
        private static func key(_ d: PDFDestination) -> String { "\(ObjectIdentifier(d.page!).hashValue) \(d.point.x) \(d.point.y)" }
        /// A citation by its own text, or by any other link to its anchor.
        func isCitation(_ a: PDFAnnotation, on page: PDFPage) -> Bool {
            if CiteFinder.isCitation(a, on: page) { return true }
            guard let d = CiteFinder.destination(a) else { return false }
            return (toAnchor[Anchors.key(d)] ?? []).contains { o, p in o !== a && CiteFinder.isCitation(o, on: p) }
        }
    }

    /// A link's destination inside the document with a point on its page (a link to a whole page has none: nothing to cut).
    static func destination(_ a: PDFAnnotation) -> PDFDestination? {
        guard let d = a.destination ?? (a.action as? PDFActionGoTo)?.destination, d.page != nil,
              d.point.y < 100_000, d.point.x < 100_000 else { return nil }   // kPDFDestinationUnspecifiedValue is FLT_MAX
        return d
    }

    /// A page's characters with their boxes, each from a one-character selection (4 ms a page): PDFKit's
    /// characterBounds(at:) counts characters otherwise than the page's string, its boxes drifting a line and more down
    /// a page. The boxes are the line's height; their median height is the page's line. Spaces are kept for the text,
    /// left out of the geometry. Cached a page.
    final class PageText {
        let chars: [(rect: CGRect, c: Character)]
        let height: CGFloat
        init(_ page: PDFPage) {
            let s = (page.string ?? "") as NSString
            var out: [(CGRect, Character)] = []
            out.reserveCapacity(s.length)
            for i in 0..<s.length {
                guard let u = UnicodeScalar(s.character(at: i)), !Character(u).isWhitespace,
                      let r = page.selection(for: NSRange(location: i, length: 1))?.bounds(for: page), r.width > 0.1, r.height > 0.1 else { continue }
                out.append((r, Character(u)))
            }
            chars = out
            let hs = out.map(\.0.height).sorted()
            height = hs.isEmpty ? 12 : hs[hs.count / 2]
        }
    }

    /// The printed lines inside a rectangle, top to bottom: the characters whose middles lie in it, joined into a line
    /// when their middles stand within 0.45 of a line's height of the line's first (the boxes are the line's own
    /// height, so a superscript's stays in its line), and a line's run that stands apart at its left, short of
    /// `keepFrom` (the end of a line of the column beside), left out.
    static func lines(_ text: PageText, in rect: CGRect, keepFrom: CGFloat, keepLabels: Bool = false) -> [Line] {
        let h = text.height
        let inside = text.chars.filter { rect.contains(CGPoint(x: $0.rect.midX, y: $0.rect.midY)) }.sorted { $0.rect.midY > $1.rect.midY }
        var groups: [[(rect: CGRect, c: Character)]] = []
        var mid: CGFloat = .infinity
        for ch in inside {
            if !groups.isEmpty, mid - ch.rect.midY < 0.45 * h { groups[groups.count - 1].append(ch) }
            else { groups.append([ch]); mid = ch.rect.midY }
        }
        var out: [Line] = []
        for g in groups {
            let row = g.sorted { $0.rect.minX < $1.rect.minX }
            // runs split at a gap wider than most of a line's height; a short run ending before `keepFrom` belongs to
            // the column beside (a hyphen at its line's end)
            var runs: [[(rect: CGRect, c: Character)]] = [[row[0]]]
            for ch in row.dropFirst() {
                if ch.rect.minX - runs[runs.count - 1].last!.rect.maxX > 0.8 * h { runs.append([ch]) } else { runs[runs.count - 1].append(ch) }
            }
            // (with `keepLabels`, a run holding a letter or a digit stays: a heading's number set apart from its title,
            // "2 Framework", "B Proofs")
            let kept = runs.filter { run in !(run.last!.rect.maxX < keepFrom && run.count <= 3 && !(keepLabels && run.contains { $0.c.isLetter || $0.c.isNumber })) }.flatMap { $0 }
            guard !kept.isEmpty else { continue }
            var r = CGRect.null, s = ""
            for (i, ch) in kept.enumerated() {
                if i > 0, ch.rect.minX - kept[i - 1].rect.maxX > 0.12 * h { s += " " }
                s.append(ch.c); r = r.union(ch.rect)
            }
            out.append(Line(rect: r, text: s))
        }
        return out
    }

    /// A column of a page: its printed lines, and its line pitch (the lower quartile of the gaps between its lines, so
    /// that the space between entries and before headings does not count).
    struct Column {
        let lines: [Line]
        let pitch: CGFloat
        init(_ text: PageText, page: PDFPage, x: CGFloat, right: CGFloat) {
            let box = page.bounds(for: .mediaBox)
            lines = CiteFinder.lines(text, in: CGRect(x: x - 2, y: box.minY, width: right - x + 2, height: box.height), keepFrom: x + 12)
                .filter { $0.rect.maxX > x + 12 && $0.rect.minX < right - 12 }
            let gaps = zip(lines, lines.dropFirst()).map { $0.rect.midY - $1.rect.midY }.filter { $0 > 2 }.sorted()
            pitch = gaps.isEmpty ? 12 : gaps[gaps.count / 4]
        }
        /// The first line of the entry whose anchor stands at `y`: the leftmost line within two pitches under it, the
        /// one nearest the anchor among equals.
        func first(under y: CGFloat) -> Int? {
            let near = lines.indices.filter { lines[$0].rect.maxY <= y + 3 && lines[$0].rect.maxY >= y - 2 * pitch }
            guard let minX = near.map({ lines[$0].rect.minX }).min() else { return nil }
            return near.filter { lines[$0].rect.minX <= minX + 2 }.min { abs(lines[$0].rect.maxY - y) < abs(lines[$1].rect.maxY - y) }
        }
        /// The entry's lines from `i`, until `floor` (the next entry's first line), a gap wider than the pitch, or,
        /// when it hangs, a line back at its first line's edge. `ranOut` when the column ended first.
        func take(from i: Int, until floor: CGFloat) -> (lines: [Line], ranOut: Bool) {
            var out = [lines[i]], hang: CGFloat?
            var j = i + 1
            while j < lines.count {
                let l = lines[j]
                if l.rect.midY < floor || lines[j - 1].rect.midY - l.rect.midY > pitch * 1.3 { return (out, false) }
                if out.count == 1, l.rect.minX > out[0].rect.minX + 3 { hang = l.rect.minX }
                if let hang, l.rect.minX < hang - 2 { return (out, false) }
                out.append(l); j += 1
            }
            return (out, true)
        }
    }

    /// Whether a link is a citation: its text holds a year (author and year), or it is a number in brackets ([12]) or
    /// set smaller than the text beside it (a superscript: PDFKit keeps the sizes, though it names every font
    /// Helvetica). A section's, a figure's or an equation's number is none of these, nor a footnote's mark (it links to
    /// its own page).
    static func isCitation(_ a: PDFAnnotation, on page: PDFPage) -> Bool {
        if isCitationAlone(a, on: page) { return true }
        // natbib's author and year are two links to one anchor ("Wachter et al." and "2017", the year at times on the
        // next line): the names are a citation when the year next to them in the page's links is
        guard let d = destination(a) else { return false }
        let links = page.annotations.filter { $0.type == "Link" }
        guard let i = links.firstIndex(where: { $0 === a }) else { return false }
        return [i - 1, i + 1].contains { j in
            links.indices.contains(j) && destination(links[j]).map { $0.page == d.page && $0.point == d.point } == true && isCitationAlone(links[j], on: page)
        }
    }
    private static func isCitationAlone(_ a: PDFAnnotation, on page: PDFPage) -> Bool {
        let b = a.bounds
        guard let sel = page.selection(for: b), let s = sel.string?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return false }
        if s.range(of: "(19|20)\\d\\d", options: .regularExpression) != nil { return true }
        guard s.allSatisfy({ $0.isNumber || ",-–".contains($0) }) else { return false }
        let wider = page.selection(for: b.insetBy(dx: -8, dy: 0))?.string ?? ""
        if wider.contains("[") || wider.contains("]") { return true }
        func largest(_ sel: PDFSelection?) -> CGFloat {
            guard let t = sel?.attributedString, t.length > 0 else { return 0 }
            var m: CGFloat = 0
            t.enumerateAttribute(.font, in: NSRange(location: 0, length: t.length)) { v, _, _ in m = max(m, (v as? NSFont)?.pointSize ?? 0) }
            return m
        }
        // a raised number linking to its own page is a footnote's mark, not a citation
        guard destination(a)?.page != page else { return false }
        let own = largest(sel), beside = largest(page.selection(for: b.insetBy(dx: -40, dy: 0)))
        return own > 0 && own < 0.8 * beside
    }

    /// The entry a citation link points at, or nil when the link is not a citation or no entry is found there; `force`
    /// for a link LinkFinder found landing on a bibliography's entry, which the citation test did not know.
    static func entry(for a: PDFAnnotation, on linkPage: PDFPage, in doc: PDFDocument, anchors: Anchors, force: Bool = false, text: (PDFPage) -> PageText) -> Entry? {
        guard let d = destination(a), let page = d.page, force || anchors.isCitation(a, on: linkPage) else { return nil }
        let x = d.point.x, y = d.point.y
        let here = anchors.on(page)
        let box = page.bounds(for: .mediaBox)
        let next = here.filter { abs($0.x - x) < 20 && $0.y < y - 2 }.map(\.y).max()
        let right = rightEdge(of: x, here, text(page), box)
        let c = Column(text(page), page: page, x: x, right: right)
        guard let i = c.first(under: y) else { return nil }
        let stop = next.flatMap { c.first(under: $0) }.map { c.lines[$0].rect.midY + 1 } ?? box.minY
        let (taken, ranOut) = c.take(from: i, until: stop)
        var pieces = [(page: page, rect: pad(taken, c.pitch))]
        var words = taken.map(\.text)
        // run off the column's foot: the rest just above the next column's first entry, kept while it keeps the pitch
        // and the hanging indent (or, with none, the first line's edge)
        if ranOut {
            var np = page, nx = here.map(\.x).filter { $0 > x + 100 }.min()
            if nx == nil, doc.index(for: page) + 1 < doc.pageCount, let p = doc.page(at: doc.index(for: page) + 1) { np = p; nx = anchors.on(p).map(\.x).min() }
            if let nx {
                let there = anchors.on(np), nbox = np.bounds(for: .mediaBox)
                let nright = rightEdge(of: nx, there, text(np), nbox)
                let nc = Column(text(np), page: np, x: nx, right: nright)
                let hang = taken.count > 1 && taken[1].rect.minX > taken[0].rect.minX + 3 ? taken[1].rect.minX - taken[0].rect.minX : nil
                if let top = there.filter({ abs($0.x - nx) < 20 }).map(\.y).max(), let f = nc.first(under: top), f > 0 {
                    let edge = nc.lines[f].rect.minX
                    var k = f - 1, run: [Line] = []
                    while k >= 0 {
                        let l = nc.lines[k], below = nc.lines[k + 1]
                        // the first step up crosses the space between two entries, which may be wider than a line
                        if l.rect.midY - below.rect.midY > nc.pitch * (k == f - 1 ? 2.2 : 1.3) { break }
                        if abs(l.rect.minX - (edge + (hang ?? 0))) > 2 { break }
                        run.insert(l, at: 0); k -= 1
                    }
                    if !run.isEmpty {
                        // from the column's edge, so its lines stay indented under the first piece's
                        var r = pad(run, nc.pitch); let w = r.maxX; r.origin.x = min(r.minX, edge - 6); r.size.width = w - r.minX
                        pieces.append((page: np, rect: r)); words += run.map(\.text)
                    }
                }
            }
        }
        return Entry(pieces: pieces, text: words.joined(separator: " "))
    }

    /// The lines' box, 6 wider each side. A line's box is its selection's, taller than the pitch where lines are set
    /// close (Nature's references): half the overlap is taken off top and bottom, or the lines before and after show
    /// their edges.
    private static func pad(_ ls: [Line], _ pitch: CGFloat) -> CGRect {
        let heights = ls.map(\.rect.height).sorted()
        let overlap = max(0, heights[heights.count / 2] - pitch)
        return ls.reduce(CGRect.null) { $0.union($1.rect) }.insetBy(dx: -6, dy: overlap / 2)
    }
    /// Where the column whose anchors stand at `x` ends: 2 short of where the next column's entries begin (their first
    /// lines' left edge, beside its anchors: an anchor may stand on its entry's label, as Nature's, or well left of its
    /// text, as natbib's), or 30 short of the page's edge when there is no next column.
    private static func rightEdge(of x: CGFloat, _ anchors: [CGPoint], _ text: PageText, _ box: CGRect) -> CGFloat {
        guard let nx = anchors.map(\.x).filter({ $0 > x + 100 }).min() else { return box.maxX - 30 }
        let starts = anchors.filter { abs($0.x - nx) < 20 }.compactMap { a in
            text.chars.filter { $0.rect.minX >= nx - 2 && $0.rect.minX < nx + 60 && $0.rect.maxY <= a.y + 3 && $0.rect.maxY >= a.y - 24 }.map(\.rect.minX).min() }
        return (starts.min() ?? nx + 10) - 2
    }
}
