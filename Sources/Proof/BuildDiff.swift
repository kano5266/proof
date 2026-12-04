// BuildDiff: what a rebuild changed, found from the two PDFs alone, word by word (no source, no SyncTeX), for the
// diff's two sides (Diff.swift). Each build's words and their boxes in reading order, compared as one text, so a
// paragraph added on page 1 moves the words of every page after it and only what was written or taken out is a change.
// The words the two share are the links that keep the sides on the same text. PDFKit alone, so tools/proof-diff.sh
// compiles it on its own. Read on a real paper, so before and after the comparison:
// 1. a running head or foot is left out: a line in a page's top or bottom tenth whose text, digits aside, is on a
// quarter of the pages and two at least (a title page has none);
// 2. a word broken at a line's end is joined to the next line's first word when that begins in lower case, and hyphens
// are left out of what is compared, so "decision-making" and "decision- making" are one word;
// 3. a histogram diff over the words (git's: the rarest shared run first, so a moved block stays whole for step 4);
// 4. a move is no change: a run of 5 words or more taken out in one place and written in another (a float LaTeX placed
// elsewhere, a paragraph read in another order beside it), the two blocks round it compared again so that an edit
// inside the move is one change at both its places, and a short run of the same words taken out and written;
// nothing is drawn for it (B5: the diff reads only text, and an outline round a moved figure missed its frame), it
// is no step and gives no link;
// 5. a rewrite is one change, after diff-match-patch's semantic cleanup (Neil Fraser, "Diff Strategies"): an unchanged
// run between two changes joins them when it is under 8 words, no longer in letters than the larger change beside
// it and no more than three times the smaller (Fraser's own rule, no longer than either, stopped at a one-word
// change inside a rewrite); after a join the run before is weighed again. Two changes with only a moved block
// between them (a float inside what was written) are one too;
// 6. the same words at both ends of a change are taken off it (diff-match-patch's merge cleanup: Myers may take a new
// subsection's last "The" for the next paragraph's, leaving that one taken out); a change whose letters are the
// same with the spaces taken out is none (PDFKit reads a tight line without them), nor are the pieces of a word
// broken at a page's end with a float before its rest;
// 7. a change read without spaces on one side (PDFKit reads a tight line as one word, "WenextcompareRewardCE-Opt…
// Table5compares", and the whole line was marked for "??" made "5", 2026-11-28) is compared again letter by letter,
// spaces left out, and only what differs is marked, widened to the words either side shows; the letters' difference
// after diff-match-patch's semantic cleanup (an unchanged run no longer than the changes on both sides of it joins
// them). A line read without spaces on both sides is known by a word of 30 letters or more, and inside it only the
// letters that differ are marked. Any other change stays as its words mark it.
import PDFKit

/// A place in a document: a page's index plus how far down that page, as a share of its height (0 its top).
typealias DiffPlace = Double

enum BuildDiff {
    /// A word's box on its page, the line it is on (a line number running through the document) and where it is in the
    /// page's text; a word broken at a line's end has two.
    struct Part { let page: Int; let rect: CGRect; let line: Int; let range: NSRange }
    /// A word as compared: its text, the key it is compared by (hyphens out), its boxes and its place.
    struct Word { var text: String; var key: String; var parts: [Part]; let place: DiffPlace }
    struct Change {
        var before: [Int: [CGRect]] = [:], now: [Int: [CGRect]] = [:]   // each side's marks, a rect a line, by page
        var gone = "", new = ""
        var beforeAt: DiffPlace = 0, nowAt: DiffPlace = 0   // where each side shows it
        var caret: (page: Int, rect: CGRect)?   // a removal with nothing in its place: its place on Now
    }
    struct Result {
        var changes: [Change] = []
        var links: [(before: DiffPlace, now: DiffPlace)] = []   // a line of shared words each, in order on both sides
        var column: (minX: CGFloat, maxX: CGFloat)?   // the text's column on Now's pages, in the page's points
    }

    /// A document's words in reading order, running heads and feet left out and words broken at a line's end joined. A
    /// word's box is its selection's (selection(for:), which counts as the page's text does). Not its characters'
    /// boxes: characterBounds(at:) counts without the text's line breaks and takes a ligature (ff) as one, so a box
    /// read at the text's own index drifted a character a line and a page's last words had none.
    static func words(_ doc: PDFDocument) -> [Word] {
        var lines: [(words: [Word], edge: Bool)] = [], lineID = 0
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i), let s = page.string else { continue }
            let box = page.bounds(for: .cropBox), ns = s as NSString, n = ns.length
            var line: [Word] = []
            func endLine() {
                defer { line = []; lineID += 1 }
                let rects = line.flatMap(\.parts).map(\.rect)
                guard let top = rects.map(\.maxY).max(), let bottom = rects.map(\.minY).min() else { return }
                lines.append((line, (box.maxY - top) / max(1, box.height) < 0.1 || (bottom - box.minY) / max(1, box.height) < 0.1))
            }
            var k = 0
            while k < n {
                let c = ns.character(at: k)
                if isBreak(c) { endLine(); k += 1; continue }
                if isSpace(c) { k += 1; continue }
                var e = k
                while e < n, !isBreak(ns.character(at: e)), !isSpace(ns.character(at: e)) { e += 1 }
                let range = NSRange(location: k, length: e - k)
                if let r = page.selection(for: range)?.bounds(for: page), !r.isEmpty {
                    let t = ns.substring(with: range)
                    line.append(Word(text: t, key: t, parts: [Part(page: i, rect: r, line: lineID, range: range)],
                                     place: Double(i) + Double((box.maxY - r.midY) / max(1, box.height))))
                }
                k = e
            }
            endLine()
        }
        // 1. running heads and feet (a page number alone is one: its digits aside, it is the same on every page)
        func shape(_ l: [Word]) -> String { String(l.map(\.text).joined(separator: " ").map { $0.isNumber ? "#" : $0 }) }
        var pagesOf: [String: Set<Int>] = [:]
        for l in lines where l.edge { pagesOf[shape(l.words), default: []].insert(l.words[0].parts[0].page) }
        let least = max(2, doc.pageCount / 4)
        lines.removeAll { $0.edge && (pagesOf[shape($0.words)]?.count ?? 0) >= least }
        // 2. words broken at a line's end
        var out: [Word] = [], carry: Word?
        for (l, _) in lines {
            var l = l
            if let c = carry, let f = l.first, f.text.first?.isLowercase == true {
                l[0] = Word(text: c.text + f.text, key: c.key + f.key, parts: c.parts + f.parts, place: c.place)
            } else if let c = carry { out.append(c) }
            carry = nil
            if let last = l.last, last.text.count > 1, last.text.hasSuffix("-"), last.text.dropLast().last?.isLetter == true { carry = l.removeLast() }
            out += l
        }
        if let c = carry { out.append(c) }
        for x in out.indices { out[x].key = out[x].key.replacingOccurrences(of: "-", with: "") }
        return out
    }
    private static func isBreak(_ c: unichar) -> Bool { c == 10 || c == 13 || c == 0x2028 || c == 0x2029 }
    private static func isSpace(_ c: unichar) -> Bool { c == 32 || c == 9 || c == 12 || c == 0xA0 }

    /// Histogram diff (git's xhistogram.c, after JGit's HistogramDiff): the common run whose rarest word is rarest on
    /// the before side (the longer among equals) is kept, then each side of it is compared again. It keeps whole the
    /// blocks Myers cut. A range whose shared words are all common (on more than 64 places) is left to Myers, as git
    /// does. Returns what was taken out of `a` and written in `b`.
    static func histogram(_ a: [Int], _ b: [Int]) -> (removed: Set<Int>, inserted: Set<Int>) {
        let maxChain = 64
        var removed = Set<Int>(), inserted = Set<Int>()
        var ranges = [(a: 0..<a.count, b: 0..<b.count)]
        while let r = ranges.popLast() {
            var (aLo, aHi, bLo, bHi) = (r.a.lowerBound, r.a.upperBound, r.b.lowerBound, r.b.upperBound)
            while aLo < aHi, bLo < bHi, a[aLo] == b[bLo] { aLo += 1; bLo += 1 }
            while aLo < aHi, bLo < bHi, a[aHi - 1] == b[bHi - 1] { aHi -= 1; bHi -= 1 }
            if aLo == aHi { inserted.formUnion(bLo..<bHi); continue }
            if bLo == bHi { removed.formUnion(aLo..<aHi); continue }
            // the before side's words in this range: how often each comes, and where (a word on more than 64 places is
            // never a run's start)
            var count: [Int: Int] = [:], at: [Int: [Int]] = [:]
            for i in aLo..<aHi { count[a[i], default: 0] += 1 }
            for i in aLo..<aHi where count[a[i]]! <= maxChain { at[a[i], default: []].append(i) }
            var best: (a: Range<Int>, b: Range<Int>)?, rarest = maxChain + 1, shared = false
            var j = bLo
            while j < bHi {
                var next = j + 1
                if let c = count[b[j]] {
                    shared = true
                    if c <= rarest, let starts = at[b[j]] {
                        for s in starts {
                            var (as_, ae, bs, be, rc) = (s, s + 1, j, j + 1, c)
                            while as_ > aLo, bs > bLo, a[as_ - 1] == b[bs - 1] { as_ -= 1; bs -= 1; if rc > 1 { rc = min(rc, count[a[as_]]!) } }
                            while ae < aHi, be < bHi, a[ae] == b[be] { if rc > 1 { rc = min(rc, count[a[ae]]!) }; ae += 1; be += 1 }
                            next = max(next, be)
                            if (best?.a.count ?? 0) < ae - as_ || rc < rarest { best = (as_..<ae, bs..<be); rarest = rc }
                        }
                    }
                }
                j = next
            }
            if let m = best {
                ranges.append((aLo..<m.a.lowerBound, bLo..<m.b.lowerBound))
                ranges.append((m.a.upperBound..<aHi, m.b.upperBound..<bHi))
            } else if shared {   // only common words in common: Myers, as git falls back to
                for c in Array(b[bLo..<bHi]).difference(from: Array(a[aLo..<aHi])) {
                    switch c { case .remove(let o, _, _): removed.insert(aLo + o); case .insert(let o, _, _): inserted.insert(bLo + o) }
                }
            } else { removed.formUnion(aLo..<aHi); inserted.formUnion(bLo..<bHi) }
        }
        return (removed, inserted)
    }

    /// The two builds compared (the steps in the file's head).
    static func compare(before a: PDFDocument, now b: PDFDocument) -> Result {
        let A = words(a), B = words(b)
        var ids: [String: Int] = [:]
        func id(_ w: Word) -> Int { if let n = ids[w.key] { return n }; let n = ids.count; ids[w.key] = n; return n }
        let idA = A.map(id), idB = B.map(id)
        var (removed, inserted) = histogram(idA, idB)
        /* 4. moves: a block taken out here and written there, found by a run of 5 words or more the two share. Each
           side's block is the whole run of words taken out (written) round it, and the two are compared again: what
           they share moved and is no change, and an edit inside (a citation resolved in a paragraph a float moved past)
           is a change at both its places */
        let n = 5
        var at: [String: [Int]] = [:], movedA = Set<Int>(), movedB = Set<Int>(), innerA = Set<Int>(), innerB = Set<Int>()
        var inner: [(ri: Range<Int>, rj: Range<Int>)] = []
        for j in inserted.sorted() where j + n <= B.count && (j..<j + n).allSatisfy({ inserted.contains($0) }) {
            at[B[j..<j + n].map(\.key).joined(separator: " "), default: []].append(j)
        }
        for i in removed.sorted() where removed.contains(i) {
            guard i + n <= A.count, (i..<i + n).allSatisfy({ removed.contains($0) }),
                  let j = at[A[i..<i + n].map(\.key).joined(separator: " ")]?.first(where: { j in (j..<j + n).allSatisfy { inserted.contains($0) } })
            else { continue }
            var (a0, a1, b0, b1) = (i, i + n, j, j + n)
            while a0 > 0, removed.contains(a0 - 1) { a0 -= 1 }
            while a1 < A.count, removed.contains(a1) { a1 += 1 }
            while b0 > 0, inserted.contains(b0 - 1) { b0 -= 1 }
            while b1 < B.count, inserted.contains(b1) { b1 += 1 }
            let (gone, new) = histogram(Array(idA[a0..<a1]), Array(idB[b0..<b1]))
            /* the blocks walked together: what they share moved; a gap between shared words an edit inside the move,
               and so is a gap at either end when it is under 8 words on both sides (a moved paragraph beginning "Table
               ??", "Table 2" on the other side); a longer one, or one on one side only, left as it was (the block on
               one side may hold more than this move) */
            func edit(_ x0: Int, _ x1: Int, _ y0: Int, _ y1: Int) {
                inner.append((a0 + x0..<a0 + x1, b0 + y0..<b0 + y1))
                for k in a0 + x0..<a0 + x1 { removed.remove(k); innerA.insert(k) }
                for k in b0 + y0..<b0 + y1 { inserted.remove(k); innerB.insert(k) }
            }
            func edge(_ dx: Int, _ dy: Int) -> Bool { dx > 0 && dy > 0 && dx < 8 && dy < 8 }
            var (x, y, gapX, gapY, shared) = (0, 0, 0, 0, false)
            while x < a1 - a0 || y < b1 - b0 {
                if x < a1 - a0, gone.contains(x) { x += 1; continue }
                if y < b1 - b0, new.contains(y) { y += 1; continue }
                guard x < a1 - a0, y < b1 - b0 else { break }
                if shared ? x > gapX || y > gapY : edge(x, y) { edit(gapX, x, gapY, y) }
                removed.remove(a0 + x); inserted.remove(b0 + y); movedA.insert(a0 + x); movedB.insert(b0 + y)
                shared = true; x += 1; y += 1; gapX = x; gapY = y
            }
            if shared, edge(a1 - a0 - gapX, b1 - b0 - gapY) { edit(gapX, a1 - a0, gapY, b1 - b0) }
        }
        // the walk: runs of change, of the same, and of what moved (an edit inside a move set aside, made a change below)
        let skipA = movedA.union(innerA), skipB = movedB.union(innerB)
        enum Seg { case same(Range<Int>, Range<Int>), change(Range<Int>, Range<Int>), moved }
        var segs: [Seg] = [], i = 0, j = 0
        while i < A.count || j < B.count {
            if (i < A.count && skipA.contains(i)) || (j < B.count && skipB.contains(j)) {
                while i < A.count, skipA.contains(i) { i += 1 }
                while j < B.count, skipB.contains(j) { j += 1 }
                if case .moved = segs.last {} else { segs.append(.moved) }
                continue
            }
            let (si, sj) = (i, j)
            while (i < A.count && removed.contains(i)) || (j < B.count && inserted.contains(j)) {
                if i < A.count, removed.contains(i) { i += 1 } else { j += 1 }
            }
            if i > si || j > sj { segs.append(.change(si..<i, sj..<j)); continue }
            guard i < A.count, j < B.count else { break }
            while i < A.count, j < B.count, !removed.contains(i), !inserted.contains(j), !skipA.contains(i), !skipB.contains(j) { i += 1; j += 1 }
            segs.append(.same(si..<i, sj..<j))
        }
        // 5. a change broken by a block that only moved is one change; a rewrite is one change
        var m = 1
        while m < segs.count - 1 {
            if case .moved = segs[m], case .change(let ai, let aj) = segs[m - 1], case .change(let bi, let bj) = segs[m + 1] {
                segs.replaceSubrange(m - 1...m + 1, with: [.change(ai.lowerBound..<bi.upperBound, aj.lowerBound..<bj.upperBound)])
            } else { m += 1 }
        }
        func letters(_ ws: ArraySlice<Word>) -> Int { ws.reduce(0) { $0 + $1.text.count + 1 } }
        m = 1
        while m < segs.count - 1 {
            if case .same(let si, _) = segs[m], !si.isEmpty, case .change(let ai, let aj) = segs[m - 1], case .change(let bi, let bj) = segs[m + 1] {
                let e = letters(A[si]), left = max(letters(A[ai]), letters(B[aj])), right = max(letters(A[bi]), letters(B[bj]))
                if si.count < 8, e <= max(left, right), e <= 3 * min(left, right) {
                    segs.replaceSubrange(m - 1...m + 1, with: [.change(ai.lowerBound..<bi.upperBound, aj.lowerBound..<bj.upperBound)])
                    m = max(1, m - 1); continue
                }
            }
            m += 1
        }
        // 6. the changes made, and the links from what stayed the same
        var runs: [(ri: Range<Int>, rj: Range<Int>)] = [], r = Result(), lastLine = -1
        for s in segs {
            switch s {
            case .change(var ri, var rj):
                while let p = ri.last, let q = rj.last, !movedA.contains(p), !movedB.contains(q), A[p].key == B[q].key { ri = ri.dropLast(); rj = rj.dropLast() }
                while let p = ri.first, let q = rj.first, !movedA.contains(p), !movedB.contains(q), A[p].key == B[q].key { ri = ri.dropFirst(); rj = rj.dropFirst() }
                let ka = ri.filter { !movedA.contains($0) }.map { A[$0].key }.joined(), kb = rj.filter { !movedB.contains($0) }.map { B[$0].key }.joined()
                if ka != kb { runs.append((ri, rj)) }
            case .moved: break
            case .same(let ri, let rj):
                for (p, q) in zip(ri, rj) where B[q].parts[0].line != lastLine { lastLine = B[q].parts[0].line; r.links.append((A[p].place, B[q].place)) }
            }
        }
        func keys(_ ws: [Word], _ range: Range<Int>) -> String { ws[range].map(\.key).joined() }
        runs += inner.filter { keys(A, $0.ri) != keys(B, $0.rj) }   // the edits inside a move (a tight line's spaces none)
        var drop = Set<Int>()
        // a short run of the same words taken out here and written there: moved too
        let pure = runs.indices.filter { runs[$0].ri.isEmpty != runs[$0].rj.isEmpty }
        for p in pure where runs[p].rj.isEmpty {
            let g = keys(A, runs[p].ri)
            if let q = pure.first(where: { !drop.contains($0) && runs[$0].ri.isEmpty && keys(B, runs[$0].rj) == g }) { drop.insert(p); drop.insert(q) }
        }
        // a word broken at a page's end with a float before its rest (PDFKit reads the float between): its pieces on
        // one side, the word whole on the other
        let single = runs.indices.filter { !drop.contains($0) && runs[$0].ri.count <= 1 && runs[$0].rj.count <= 1 }
        for p in single where !drop.contains(p) {
            for q in single where q != p && !drop.contains(q) && !drop.contains(p) {
                let (lo, hi) = runs[p].ri.lowerBound <= runs[q].ri.lowerBound ? (runs[p], runs[q]) : (runs[q], runs[p])
                let gone = keys(A, lo.ri) + keys(A, hi.ri)
                if !gone.isEmpty, gone == keys(B, lo.rj) + keys(B, hi.rj) || gone == keys(B, hi.rj) + keys(B, lo.rj) { drop.insert(p); drop.insert(q) }
            }
        }
        func onNow(_ c: (ri: Range<Int>, rj: Range<Int>)) -> DiffPlace { !c.rj.isEmpty ? B[c.rj.lowerBound].place : c.rj.lowerBound > 0 ? B[c.rj.lowerBound - 1].place : 0 }
        let kept = runs.enumerated().filter { !drop.contains($0.offset) }.map(\.element).sorted { onNow($0) < onNow($1) }
        // 7. what differs inside a change, letter by letter
        let (la, lb) = (Letters(a, A), Letters(b, B))
        r.changes = kept.flatMap { k -> [Change] in
            let ri = k.ri.filter { !movedA.contains($0) }, rj = k.rj.filter { !movedB.contains($0) }
            let whole = change(A, ri, B, rj, at: (k.ri.lowerBound, k.rj.lowerBound))
            guard !ri.isEmpty, !rj.isEmpty else { return [whole] }
            let pieces = within(la, ri, lb, rj)
            return pieces.isEmpty ? [whole] : pieces
        }
        // the links kept in order on both sides (a float set elsewhere can cross them), so a place maps forward
        var inOrder: [(before: DiffPlace, now: DiffPlace)] = []
        for l in r.links where inOrder.last.map({ l.before >= $0.before && l.now >= $0.now }) ?? true { inOrder.append(l) }
        r.links = inOrder
        r.column = column(B)
        return r
    }
    /// A document's letters, a change's words read letter by letter for step 7: each letter's place in its page's text.
    final class Letters {
        struct Letter { let unit: UInt16; let word: Int; let page: Int; let line: Int; let at: Int }
        let doc: PDFDocument, words: [Word]
        private var texts: [Int: NSString] = [:]
        init(_ doc: PDFDocument, _ words: [Word]) { self.doc = doc; self.words = words }
        func text(_ page: Int) -> NSString {
            if let t = texts[page] { return t }
            let t = (doc.page(at: page)?.string ?? "") as NSString; texts[page] = t; return t
        }
        /// The words' letters in order, hyphens left out as the words' keys leave them out.
        func of(_ ws: [Int]) -> [Letter] {
            var out: [Letter] = []
            for w in ws {
                for p in words[w].parts {
                    let t = text(p.page)
                    guard NSMaxRange(p.range) <= t.length else { continue }
                    for o in 0..<p.range.length {
                        let u = t.character(at: p.range.location + o)
                        if u != 45 { out.append(Letter(unit: u, word: w, page: p.page, line: p.line, at: p.range.location + o)) }
                    }
                }
            }
            return out
        }
        /// The marks of some letters: a rect a line, each the selection of the line's letters from the first to the last.
        func marks(_ ls: ArraySlice<Letter>) -> [Int: [CGRect]] {
            var out: [Int: [CGRect]] = [:], i = ls.startIndex
            while i < ls.endIndex {
                var j = i
                while j + 1 < ls.endIndex, ls[j + 1].page == ls[i].page, ls[j + 1].line == ls[i].line { j += 1 }
                if let page = doc.page(at: ls[i].page),
                   let r = page.selection(for: NSRange(location: ls[i].at, length: ls[j].at - ls[i].at + 1))?.bounds(for: page), !r.isEmpty {
                    out[ls[i].page, default: []].append(r)
                }
                i = j + 1
            }
            return out
        }
        /// The letters' text as the page has it (a hyphen inside a word kept), a space between words.
        func text(_ ls: ArraySlice<Letter>) -> String {
            var s = "", i = ls.startIndex
            while i < ls.endIndex {
                var j = i
                while j + 1 < ls.endIndex, ls[j + 1].word == ls[i].word, ls[j + 1].page == ls[i].page, ls[j + 1].line == ls[i].line { j += 1 }
                if i > ls.startIndex, ls[i].word != ls[i - 1].word { s += " " }
                s += text(ls[i].page).substring(with: NSRange(location: ls[i].at, length: ls[j].at - ls[i].at + 1))
                i = j + 1
            }
            return s
        }
    }

    /// Step 7: what differs between a change's two sides, letter by letter, each piece a change of its own; none when
    /// neither side was read without spaces (the change then marked as its words are).
    private static func within(_ la: Letters, _ ri: [Int], _ lb: Letters, _ rj: [Int]) -> [Change] {
        let a = la.of(ri), b = lb.of(rj)
        guard !a.isEmpty, !b.isEmpty else { return [] }
        var gone = Set<Int>(), new = Set<Int>()
        for c in b.map(\.unit).difference(from: a.map(\.unit)) {
            switch c { case .remove(let o, _, _): gone.insert(o); case .insert(let o, _, _): new.insert(o) }
        }
        func starts(_ l: [Letters.Letter], _ i: Int) -> Bool { i <= 0 || i >= l.count || l[i - 1].word != l[i].word }
        /* read without spaces on one side: a word begins on one side and not on the other inside a run of letters the
           same on both, three at least before and after (twice at least: a tight line hides a space a word); else the
           change stays as its words mark it, and a rewrite one change (letter by letter it fell into pieces, "of" made
           "ling", and letters matched by chance hid a word's start twice) */
        var pairs: [(x: Int, y: Int)] = []
        var (x, y) = (0, 0)
        while x < a.count || y < b.count {
            if x < a.count, gone.contains(x) { x += 1; continue }
            if y < b.count, new.contains(y) { y += 1; continue }
            guard x < a.count, y < b.count else { break }
            pairs.append((x, y)); x += 1; y += 1
        }
        var hidden = 0, run = 0
        for (t, p) in pairs.enumerated() {
            run = t > 0 && pairs[t - 1].x == p.x - 1 && pairs[t - 1].y == p.y - 1 ? run + 1 : 0
            if run >= 3, t + 2 < pairs.count, pairs[t + 2].x == p.x + 2, pairs[t + 2].y == p.y + 2, starts(a, p.x) != starts(b, p.y) { hidden += 1 }
        }
        // or a word of 30 letters or more on either side: a line read as one word on both
        var size: [Int: Int] = [:]
        for l in a { size[-1 - l.word, default: 0] += 1 }
        for l in b { size[l.word, default: 0] += 1 }
        func glued(_ l: [Letters.Letter], _ i: Int, _ side: Int) -> Bool { i >= 0 && i < l.count && size[side == 0 ? -1 - l[i].word : l[i].word]! >= 30 }
        guard hidden >= 2 || a.indices.contains(where: { glued(a, $0, 0) }) || b.indices.contains(where: { glued(b, $0, 1) }) else { return [] }
        // the edits, in order, the letters between them the same on both sides
        var edits: [(a: Range<Int>, b: Range<Int>)] = []
        (x, y) = (0, 0)
        while x < a.count || y < b.count {
            let (sx, sy) = (x, y)
            while (x < a.count && gone.contains(x)) || (y < b.count && new.contains(y)) { if x < a.count, gone.contains(x) { x += 1 } else { y += 1 } }
            if x > sx || y > sy { edits.append((sx..<x, sy..<y)); continue }
            guard x < a.count, y < b.count else { break }
            x += 1; y += 1
        }
        // diff-match-patch's semantic cleanup: an unchanged run no longer than the changes on both sides of it joins them
        var m = 1
        while m < edits.count {
            let (p, q) = (edits[m - 1], edits[m]), same = q.a.lowerBound - p.a.upperBound
            if same <= max(p.a.count, p.b.count), same <= max(q.a.count, q.b.count) {
                edits.replaceSubrange(m - 1...m, with: [(p.a.lowerBound..<q.a.upperBound, p.b.lowerBound..<q.b.upperBound)])
                m = max(1, m - 1)
            } else { m += 1 }
        }
        // each widened to the words either side shows: over the same letters on both sides, until a word begins (ends)
        // on either side, or inside a line read as one word on both (no word there to widen to)
        for k in edits.indices {
            var (a0, a1, b0, b1) = (edits[k].a.lowerBound, edits[k].a.upperBound, edits[k].b.lowerBound, edits[k].b.upperBound)
            let (fa, fb) = k > 0 ? (edits[k - 1].a.upperBound, edits[k - 1].b.upperBound) : (0, 0)
            let (ta, tb) = k + 1 < edits.count ? (edits[k + 1].a.lowerBound, edits[k + 1].b.lowerBound) : (a.count, b.count)
            while a0 > fa, b0 > fb, !starts(a, a0), !starts(b, b0), !(glued(a, a0 - 1, 0) && glued(b, b0 - 1, 1)) { a0 -= 1; b0 -= 1 }
            while a1 < ta, b1 < tb, !starts(a, a1), !starts(b, b1), !(glued(a, a1, 0) && glued(b, b1, 1)) { a1 += 1; b1 += 1 }
            edits[k] = (a0..<a1, b0..<b1)
        }
        // widened into each other: one
        m = 1
        while m < edits.count {
            if edits[m].a.lowerBound <= edits[m - 1].a.upperBound {
                edits.replaceSubrange(m - 1...m, with: [(edits[m - 1].a.lowerBound..<edits[m].a.upperBound, edits[m - 1].b.lowerBound..<edits[m].b.upperBound)])
            } else { m += 1 }
        }
        return edits.map { e in
            var c = Change()
            let ga = a[e.a], gb = b[e.b]
            c.before = la.marks(ga); c.now = lb.marks(gb)
            c.gone = la.text(ga); c.new = lb.text(gb)
            // a side with nothing: shown after the letter before
            let pa = ga.first ?? (e.a.lowerBound > 0 ? a[e.a.lowerBound - 1] : a[0]), pb = gb.first ?? (e.b.lowerBound > 0 ? b[e.b.lowerBound - 1] : b[0])
            c.beforeAt = la.words[pa.word].place; c.nowAt = lb.words[pb.word].place
            if gb.isEmpty, let page = lb.doc.page(at: pb.page), let r = page.selection(for: NSRange(location: pb.at, length: 1))?.bounds(for: page) {
                c.caret = (pb.page, CGRect(x: r.maxX + 1, y: r.minY - 1, width: 2, height: r.height + 2))
            }
            return c
        }
    }

    /// A change from its words on each side (a moved block inside it left out); `at` where it begins on each side, so a
    /// side with none of its words shows it after the word before.
    private static func change(_ A: [Word], _ ri: [Int], _ B: [Word], _ rj: [Int], at: (Int, Int)) -> Change {
        var c = Change()
        let a = ri.map { A[$0] }, b = rj.map { B[$0] }
        c.before = spans(a); c.now = spans(b)
        c.gone = a.map(\.text).joined(separator: " "); c.new = b.map(\.text).joined(separator: " ")
        c.beforeAt = a.first?.place ?? (at.0 > 0 ? A[at.0 - 1].place : 0)
        c.nowAt = b.first?.place ?? (at.1 > 0 ? B[at.1 - 1].place : 0)
        if b.isEmpty, at.1 > 0, let w = B[at.1 - 1].parts.last {
            c.caret = (w.page, CGRect(x: w.rect.maxX + 1, y: w.rect.minY - 1, width: 2, height: w.rect.height + 2))
        }
        return c
    }
    /// Words to marks: the boxes of one line one rect.
    private static func spans(_ ws: [Word]) -> [Int: [CGRect]] {
        var out: [Int: [CGRect]] = [:], line = -1
        for p in ws.flatMap(\.parts) {
            if p.line == line, var rs = out[p.page], let last = rs.popLast() { rs.append(last.union(p.rect)); out[p.page] = rs }
            else { out[p.page, default: []].append(p.rect); line = p.line }
        }
        return out
    }
    /// The text's column: where the lines of running text (five words or more) begin and end, a fiftieth of them left
    /// out at each side (a word in the margin, a wide equation).
    private static func column(_ ws: [Word]) -> (minX: CGFloat, maxX: CGFloat)? {
        let firsts = ws.map { $0.parts[0] }
        var count: [Int: Int] = [:]; for p in firsts { count[p.line, default: 0] += 1 }
        let body = firsts.filter { count[$0.line, default: 0] >= 5 }
        guard body.count > 20 else { return nil }
        let lo = body.map(\.rect.minX).sorted(), hi = body.map(\.rect.maxX).sorted()
        return (lo[lo.count / 50], hi[hi.count - 1 - hi.count / 50])
    }
    /// A place on one side to the other's, through the links: between two links, in proportion; past the last, as far.
    static func map(_ v: DiffPlace, _ links: [(before: DiffPlace, now: DiffPlace)], fromNow: Bool) -> DiffPlace {
        let from: ((before: DiffPlace, now: DiffPlace)) -> DiffPlace = fromNow ? { $0.now } : { $0.before }
        let to: ((before: DiffPlace, now: DiffPlace)) -> DiffPlace = fromNow ? { $0.before } : { $0.now }
        guard let first = links.first, let last = links.last else { return v }
        if v <= from(first) { return to(first) + (v - from(first)) }
        for k in 1..<links.count where v <= from(links[k]) {
            let a = links[k - 1], b = links[k], span = from(b) - from(a)
            let t = span > 1e-6 ? (v - from(a)) / span : 0
            return to(a) + t * (to(b) - to(a))
        }
        return to(last) + (v - from(last))
    }
}
