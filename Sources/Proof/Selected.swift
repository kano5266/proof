// Selected: what the tools drew (a sticky note, a text, a drawing, a shape), picked by a click, then moved, resized,
// put in another colour or taken away. Decided 2026-12-01: a click selects, selecting before editing, as Preview, PDF
// Expert and Skim do; its bar holds only what may change after it is made: a shape's kind and width are never changed
// afterwards. A press on it and a drag moves it at once; its handles resize it (a rectangle or an oval both ways, a
// drawing from its corners, a text's width from its sides, an arrow or a line by its ends; a sticky note only moves);
// the arrows move it a point, with Shift ten; Delete takes it away, Return opens its note (a double-click a text's or a
// sticky note's), Esc or a click elsewhere puts it down. Each move, resize or change is a step of the undo. A highlight
// or an underline belongs to its text: a click still opens its note. Said 2026-12-02: a shape or a drawing is picked
// with its bar, when made, clicked or moved (a line drawn needs no note: its note is the bar's); a sticky note has its
// popover instead, never a bar; a text is typed with its bar. And later that day: a highlight or an underline clicked
// shows the same bar, its note being rare; one with a note, of any kind, shows its popover alone (the bar and the
// popover do the same, one with the note's field: never both at once); a click away from the picked one only puts it
// down, whatever tool is chosen, and it is dragged whatever tool is chosen; a drawing is picked only a moment after the
// pen lifts, as more strokes may follow.
import AppKit
import PDFKit
import SwiftUI

/// Where a press takes the picked one: its body (a move), a handle (a resize), or an end of an arrow or a line.
enum Grip: Equatable {
    case body
    case handle(left: Bool, right: Bool, bottom: Bool, top: Bool)   // the edges it moves, in the page's space (y up)
    case start, end
}

/// What can be put back: an annotation's place and shape (its bounds, a line's ends, a drawing's paths and line width,
/// a text's size).
struct Geometry {
    var bounds: CGRect, start: CGPoint, end: CGPoint, paths: [NSBezierPath], font: NSFont?, width: CGFloat?
    init(_ a: PDFAnnotation) {
        bounds = a.bounds; start = a.startPoint; end = a.endPoint; font = a.font; width = a.border?.lineWidth
        paths = (a.paths ?? []).map { $0.copy() as! NSBezierPath }
    }
    func apply(to a: PDFAnnotation) {
        a.bounds = bounds
        if a.type == "Line" { a.startPoint = start; a.endPoint = end }
        if a.type == "Ink" {
            (a.paths ?? []).forEach { a.remove($0) }
            paths.forEach { a.add($0.copy() as! NSBezierPath) }
            if let width { let b = PDFBorder(); b.lineWidth = width; a.border = b }
        }
        if a.type == "FreeText", let font { a.font = font }
    }
}

extension Reader {
   // ---------- picking ----------

    /// Picked: its outline and handles, and its bar unless its popover is to open instead (a sticky note's); its row
    /// chosen in the marks list, if it is shown.
    func pick(_ a: PDFAnnotation, on page: PDFPage, bar: Bool = true) {
        pickedMark = (a, page)
        if sidebarOpen(), contents.mode == .marks { contents.marks.choose(a) }
        if noteHover.mark?.0 === a { noteHover.show(nil) }   // its bar or its popover out instead
        pdf.clearSelection(); updateBar()
        signs.redraw()
        if bar { showPickBar() } else { pickBar.show(false) }
    }
    /// One's popover opened on it, picked with no bar: a sticky note's is all it has; another's is its bar with the note.
    func openPicked(_ a: PDFAnnotation, on page: PDFPage) {
        pick(a, on: page, bar: false)
        openNote(a, on: page)
    }
    /// A mark chosen in the marks list (a click, the arrows, j, k): the page gone to it and the mark picked there, its
    /// bar out (a sticky note's outline alone), the keys left in the list, as Notes shows the note an arrow chose; the
    /// whole going through the list one back jump (browseList), so Ctrl-o returns to where it began.
    func browse(to a: PDFAnnotation, on page: PDFPage) {
        closeNote(); endTyping()
        let at = Marks.lines(a).first ?? Drawn.shown(a)
        browseList { [weak self] in self?.pdf.reveal(at, on: page) }
        pick(a, on: page, bar: a.type != "Text")
    }
    /// Return or a double-click on a row: into the page, the keys there and the mark shown as a click on it shows it
    /// (its popover when it has a note).
    func enter(_ a: PDFAnnotation, on page: PDFPage) {
        if pickedMark?.0 !== a { browse(to: a, on: page) }
        backToPage()
        present(a, on: page)
    }
    /// Delete in the marks list, or Delete Mark (⌘⌫): the chosen mark taken away, a step of the undo; in the list the
    /// next row then chosen, as the Finder's list goes on.
    func deleteChosen() {
        let list = contents.marks, row = list.selectedRow, inList = view.window?.firstResponder === list
        deletePicked()
        if inList, row >= 0 { list.chooseRow(near: row) }
    }
    /// Delete Mark: the chosen mark, on the page or in the list, taken away; while words are typed, the keys are theirs
    /// (delete to the line's start), as Papers' are.
    func deleteMarkCommand() {
        if let editor = view.window?.firstResponder as? NSTextView, editor.isEditable { editor.deleteToBeginningOfLine(nil); return }
        deleteChosen()
    }
    /// One opened (a double-click, Return): a text's words to type, the rest's popover.
    func openMark(_ a: PDFAnnotation, on page: PDFPage) {
        if a.type == "FreeText" { typeText(a, on: page) } else { openPicked(a, on: page) }
    }
    /// One shown as it is chosen: its popover alone when it has a note (a sticky note always), else its bar.
    func present(_ a: PDFAnnotation, on page: PDFPage) {
        if a.type == "Text" || (a.type != "FreeText" && Marks.hasNote(a)) { openPicked(a, on: page) } else { pick(a, on: page) }
    }
    /// The mark whose popover is open, and its page.
    var noteMark: (PDFAnnotation, PDFPage)? { (notePopover?.contentViewController as? NoteEditor).map { ($0.mark, $0.page) } }
    /// Whether a press falls on the mark whose popover is open: then the popover is not closed by it.
    func pressOnOpenNote(_ e: NSEvent?) -> Bool {
        guard let e, e.type == .leftMouseDown, e.window === pdf.window, notePopover?.isShown == true, let (a, page) = noteMark else { return false }
        let p = pdf.convert(e.locationInWindow, from: nil)
        guard pdf.page(for: p, nearest: false) === page else { return false }
        let at = pdf.convert(p, to: page)
        if Drawn.isDrawn(a) { if case .mark(let m, _) = target(at: p) { return m === a }; return false }
        return Marks.lines(a).contains { $0.insetBy(dx: -1, dy: -1).contains(at) }
    }
    /// A popover's watch, as a transient popover's but letting the press through: a press outside it closes it, one on
    /// its mark leaves it.
    func watchNote(_ pop: NSPopover) {
        if let (_, m) = noteWatch { NSEvent.removeMonitor(m) }
        let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self, weak pop] e in
            guard let self, let pop, pop.isShown, self.notePopover === pop else { return e }
            let inside = e.window != nil && e.window === pop.contentViewController?.view.window
            if !inside, !self.pressOnOpenNote(e) { self.closeNote() }
            return e
        }
        noteWatch = (pop, m as Any)
    }
    func unpick() {
        guard pickedMark != nil else { return }
        pickedMark = nil
        pickBar.show(false)
        signs.redraw()
    }

    /// What a point of the view means for the marks (docs/PROOF-POINTER.md): the one answer the press, the cursor and
    /// the note bubble read. The selected mark's handle; a mark the tools drew, where it is drawn (Drawn.taken), the
    /// pen's only the selected one, since the pen writes across the rest; else the page's (its text, a link, a
    /// highlight, a shape's inside, nothing).
    enum Target { case handle(PDFAnnotation, PDFPage, Grip), mark(PDFAnnotation, PDFPage), page }
    func target(at p: NSPoint) -> Target {
        guard canMark, let page = pdf.page(for: p, nearest: false) else { return .page }
        let at = pdf.convert(p, to: page), k = pdf.scaleFactor
        if let (a, pg) = pickedMark, pg === page, Drawn.isDrawn(a), let g = grip(at: at, of: a) {
            if g != .body { return .handle(a, page, g) }
            return .mark(a, page)
        }
        guard pdf.tool != .draw, let a = page.annotations.reversed().first(where: { Drawn.taken($0, at, scale: k) }) else { return .page }
        return .mark(a, page)
    }
    /// The cursor where a press takes a mark: a handle's resize, the open hand on a mark; nil on the page (the tool's
    /// or PDFKit's).
    func markCursor(at p: NSPoint) -> NSCursor? {
        switch target(at: p) {
        case .handle(_, _, let g): return Self.cursor(for: g)
        case .mark: return .openHand
        case .page: return nil
        }
    }
    /// A handle's cursor: the system's resize for the edges it moves (the page's top is the screen's), the crosshair on
    /// a line's end.
    static func cursor(for g: Grip) -> NSCursor {
        switch g {
        case .body: return .openHand
        case .start, .end: return .crosshair
        case .handle(let l, let r, let b, let t):
            let at: NSCursor.FrameResizePosition = t ? (l ? .topLeft : r ? .topRight : .top) : b ? (l ? .bottomLeft : r ? .bottomRight : .bottom) : l ? .left : .right
            return .frameResize(position: at, directions: .all)
        }
    }

    /// A press on the page, before the tools, by what it falls on (target): a handle resizes; a mark is picked and
    /// follows the mouse until let go (a double-click types in a text or opens a sticky note; a click on the picked
    /// text types in it); the page's puts down what is picked, typed or open, the press then going on to the page with
    /// no tool and doing nothing more with one (a click away only ends a selection). True when taken.
    func pickDown(_ e: NSEvent) -> Bool {
        let p = pdf.convert(e.locationInWindow, from: nil), tool = pdf.tool
        browsingList = false   // the page used: the next going through a list begins its own back jump
        pickLater?.cancel(); pickLater = nil   // a stroke's pick waiting: the pen goes on writing
        // what this press ends: a selection, a text typed, a popover open (or closed by this very press, Marks.swift)
        let busy = pickedMark != nil || typing != nil || notePopover?.isShown == true || noteClosedBy == e.timestamp
        func away() -> Bool { endTyping(); closeNote(); unpick(); return tool != nil && busy }
        if pressOnOpenNote(e), let (a, _) = noteMark, !Drawn.isDrawn(a) { return true }   // a highlight's popover stays open
        // on the picked highlight or underline: left picked with its bar; with no tool the press still the page's, so
        // text may be selected from it (Marks.swift, clicked)
        if let page = pdf.page(for: p, nearest: false), let (a, pg) = pickedMark, pg === page, Marks.isMark(a),
           Marks.lines(a).contains(where: { $0.insetBy(dx: -1, dy: -1).contains(pdf.convert(p, to: page)) }) { return tool != nil }
        switch target(at: p) {
        case .handle(let a, let page, let g):
            follow(e, a, on: page, g)
        case .mark(let a, let page):
            // a shape or a drawing a double-click only picks: most are not meant to have a note
            if e.clickCount >= 2, a.type == "FreeText" || a.type == "Text" { openMark(a, on: page); return true }
            // the one picked already is left as it is, its bar too (picked again, its bar would blink)
            let again = pickedMark?.0 === a
            if !again { pick(a, on: page, bar: false) }
            follow(e, a, on: page, .body, opens: again)   // a text: picked by a click, typed by the next
        case .page:
            return away()
        }
        return true
    }

    /// A key while one is picked: the arrows move it (Shift: ten points), Delete takes it away, Return opens its note,
    /// Esc puts it down. Any other key is the page's, as before.
    func pickKey(_ e: NSEvent) -> Bool {
        guard let (a, page) = pickedMark else { return false }
        let mods = e.modifierFlags.intersection([.command, .control, .option])
        guard mods.isEmpty, let k = e.charactersIgnoringModifiers?.unicodeScalars.first else { return false }
        let step: CGFloat = e.modifierFlags.contains(.shift) ? 10 : 1
        switch Int(k.value) {
        case NSLeftArrowFunctionKey: nudge(a, on: page, dx: -step, dy: 0)
        case NSRightArrowFunctionKey: nudge(a, on: page, dx: step, dy: 0)
        case NSUpArrowFunctionKey: nudge(a, on: page, dx: 0, dy: step)
        case NSDownArrowFunctionKey: nudge(a, on: page, dx: 0, dy: -step)
        case 0x7f, NSDeleteFunctionKey: deletePicked()
        case 0x0d, 0x03: openMark(a, on: page)
        case 0x1b: unpick()
        default: return false
        }
        return true
    }

   // ---------- moving and resizing ----------

    /// The handles of a picked one, in the page's points, with what each moves: a rectangle and an oval eight, a
    /// drawing its four corners, a text its two sides, an arrow or a line its ends; a sticky note none.
    func handles(of a: PDFAnnotation) -> [(CGPoint, Grip)] {
        let r = Drawn.shown(a), b = a.bounds   // a box's handles on what is drawn; a line's ends from its box
        func h(_ l: Bool, _ ri: Bool, _ b: Bool, _ t: Bool) -> Grip { .handle(left: l, right: ri, bottom: b, top: t) }
        let corners: [(CGPoint, Grip)] = [(CGPoint(x: r.minX, y: r.minY), h(true, false, true, false)), (CGPoint(x: r.maxX, y: r.minY), h(false, true, true, false)),
                                          (CGPoint(x: r.minX, y: r.maxY), h(true, false, false, true)), (CGPoint(x: r.maxX, y: r.maxY), h(false, true, false, true))]
        let sides: [(CGPoint, Grip)] = [(CGPoint(x: r.midX, y: r.minY), h(false, false, true, false)), (CGPoint(x: r.midX, y: r.maxY), h(false, false, false, true)),
                                        (CGPoint(x: r.minX, y: r.midY), h(true, false, false, false)), (CGPoint(x: r.maxX, y: r.midY), h(false, true, false, false))]
        switch a.type {
        case "Square", "Circle": return corners + sides
        case "Ink": return corners
        case "FreeText": return Array(sides.suffix(2))
        case "Line": return [(CGPoint(x: b.minX + a.startPoint.x, y: b.minY + a.startPoint.y), .start), (CGPoint(x: b.minX + a.endPoint.x, y: b.minY + a.endPoint.y), .end)]
        default: return []
        }
    }
    /// What a point of the page takes hold of: a handle within 6 points on the screen, else the body where it is drawn.
    fileprivate func grip(at p: CGPoint, of a: PDFAnnotation) -> Grip? {
        let reach = 6 / max(pdf.scaleFactor, 0.01)
        if let near = handles(of: a).min(by: { hypot($0.0.x - p.x, $0.0.y - p.y) < hypot($1.0.x - p.x, $1.0.y - p.y) }),
           hypot(near.0.x - p.x, near.0.y - p.y) <= reach { return near.1 }
        return Drawn.taken(a, p, scale: pdf.scaleFactor) ? .body : nil
    }

    /// The mouse followed until let go, the picked one changed as it goes, as Preview moves a shape: its bar away
    /// meanwhile, back where it lands (a sticky note's popover instead). A press with no drag on a text's body types in
    /// it when asked (opens).
    fileprivate func follow(_ e: NSEvent, _ a: PDFAnnotation, on page: PDFPage, _ g: Grip, opens: Bool = false) {
        let was = Geometry(a), start = pdf.convert(pdf.convert(e.locationInWindow, from: nil), to: page)
        let keep = notePopover?.isShown == true && noteMark?.0 === a   // its popover open: away while it moves, back after
        var moved = false
        while let ev = pdf.window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if ev.type == .leftMouseUp { break }
            let q = pdf.convert(pdf.convert(ev.locationInWindow, from: nil), to: page)
            let dx = q.x - start.x, dy = q.y - start.y
            guard moved || hypot(dx, dy) * pdf.scaleFactor > 3 else { continue }   // a click's tremor is no move
            if !moved { moved = true; pickBar.show(false); if keep { noteMoving = a; closeNote() }; if g == .body { NSCursor.closedHand.set() } }
            was.apply(to: a)
            reshape(a, g, dx: dx, dy: dy, from: was, keep: ev.modifierFlags.contains(.shift))
            pdf.annotationsChanged(on: page); signs.redraw(); placeTyping()
        }
        if moved { changed(a, on: page, from: was, name: g == .body ? String(localized: "Move", comment: "Undo action name: a mark moved on the page") : String(localized: "Resize", comment: "Undo action name: a mark's size changed")) }
        if keep { if moved { openPicked(a, on: page) }; noteMoving = nil; return }   // back where it lands; a click leaves it as it was
        if !moved, opens, g == .body, a.type == "FreeText" { typeText(a, on: page, at: e.locationInWindow); return }
        if typing?.mark === a { showPickBar() } else { present(a, on: page) }
    }
    /// The change a drag of (dx, dy) makes from where it began: the body moved; a handle's edges moved, kept at least 4
    /// points apart (Shift keeps a corner's proportions); a drawing's paths scaled with its box; a text's words wrapped
    /// to its new width; a line's end moved, its box grown round both ends.
    func reshape(_ a: PDFAnnotation, _ g: Grip, dx: CGFloat, dy: CGFloat, from was: Geometry, keep: Bool) {
        let r = was.bounds
        switch g {
        case .body:
            a.bounds = r.offsetBy(dx: dx, dy: dy)
        case .start, .end:
            let s = CGPoint(x: r.minX + was.start.x, y: r.minY + was.start.y), e = CGPoint(x: r.minX + was.end.x, y: r.minY + was.end.y)
            let ns = g == .start ? CGPoint(x: s.x + dx, y: s.y + dy) : s, ne = g == .end ? CGPoint(x: e.x + dx, y: e.y + dy) : e
            let pad = (a.border?.lineWidth ?? Drawn.line) * 3 + 4
            let box = CGRect(x: min(ns.x, ne.x), y: min(ns.y, ne.y), width: abs(ne.x - ns.x), height: abs(ne.y - ns.y)).insetBy(dx: -pad, dy: -pad)
            a.bounds = box
            a.startPoint = CGPoint(x: ns.x - box.minX, y: ns.y - box.minY); a.endPoint = CGPoint(x: ne.x - box.minX, y: ne.y - box.minY)
        case .handle(let left, let right, let bottom, let top):
            if let kind = SymbolKind.of(a) {
                // a symbol kept square from the corner opposite, the larger move deciding, and drawn afresh at its size
                let grow = max(right ? dx : left ? -dx : -.infinity, top ? dy : bottom ? -dy : -.infinity)
                let side = min(96, max(10, r.width + grow))
                a.bounds = CGRect(x: left ? r.maxX - side : r.minX, y: bottom ? r.maxY - side : r.minY, width: side, height: side)
                Drawn.draw(kind, in: a)
                return
            }
            // the handles are on what is drawn (Drawn.shown): a drawing's strokes, not its box with room round them
            let ink = a.type == "Ink", e = ink ? Drawn.inked(was.paths, at: r.origin, width: was.width ?? Drawn.line) ?? r : r
            var x0 = e.minX, x1 = e.maxX, y0 = e.minY, y1 = e.maxY
            var ddx = dx, ddy = dy
            if keep, (left || right), (bottom || top), e.width > 0, e.height > 0 {
                // a corner with Shift: the larger of the two moves decides, the other follows the box's proportions
                let sx = (right ? dx : -dx) / e.width, sy = (top ? dy : -dy) / e.height, k = max(sx, sy)
                ddx = (right ? 1 : -1) * k * e.width; ddy = (top ? 1 : -1) * k * e.height
            }
            if left { x0 = min(x0 + ddx, x1 - 4) }; if right { x1 = max(x1 + ddx, x0 + 4) }
            if bottom { y0 = min(y0 + ddy, y1 - 4) }; if top { y1 = max(y1 + ddy, y0 + 4) }
            let nb = CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
            guard ink else { a.bounds = nb; if a.type == "FreeText" { Drawn.fit(a, width: nb.width, keepLeft: !left) }; return }
            // the strokes scaled from where they were drawn to where they are now, the box keeping its room round them
            let box = CGRect(x: nb.minX - (e.minX - r.minX), y: nb.minY - (e.minY - r.minY), width: nb.width + r.width - e.width, height: nb.height + r.height - e.height)
            var t = AffineTransform(translationByX: -(e.minX - r.minX), byY: -(e.minY - r.minY))
            t.append(AffineTransform(scaleByX: nb.width / max(e.width, 1), byY: nb.height / max(e.height, 1)))
            t.append(AffineTransform(translationByX: nb.minX - box.minX, byY: nb.minY - box.minY))
            (a.paths ?? []).forEach { a.remove($0) }
            for p in was.paths { let c = p.copy() as! NSBezierPath; c.transform(using: t); a.add(c) }
            a.bounds = box
        }
    }
    /// The arrows' step, a move of its own.
    private func nudge(_ a: PDFAnnotation, on page: PDFPage, dx: CGFloat, dy: CGFloat) {
        guard Drawn.isDrawn(a) else { return }   // a highlight or an underline belongs to its text
        let was = Geometry(a)
        a.bounds = a.bounds.offsetBy(dx: dx, dy: dy)
        changed(a, on: page, from: was, name: String(localized: "Move", comment: "Undo action name: a mark moved on the page"))
    }
    /// A change done: a step of the undo, which puts the old geometry back (and its own undo the new), the page, the
    /// list and the file told.
    func changed(_ a: PDFAnnotation, on page: PDFPage, from was: Geometry, name: String) {
        let now = Geometry(a)
        a.modificationDate = Date()
        undoable(name) { r in was.apply(to: a); r.changed(a, on: page, from: now, name: name) }
        pdf.annotationsChanged(on: page)
        signs.redraw()
        positionPickBar()
        marksChanged()
    }

   // ---------- the bar ----------

    func showPickBar() {
        guard let (a, _) = pickedMark else { pickBar.show(false); return }
        let m = pickBar.model
        m.tones = a.type == "Ink" || a.type == "FreeText" ? Tone.pens : Tone.allCases
        m.pale = Marks.filled(a)
        m.text = a.type == "FreeText"
        m.tone = Marks.tone(a)
        m.onTone = { [weak self] t in self?.retone(t) }
        m.onNote = { [weak self] in if let (a, p) = self?.pickedMark { self?.openPicked(a, on: p) } }   // the bar gives way to it
        m.onSize = { [weak self] d in self?.resize(text: d) }
        m.face = TextFace.of(a.font)
        m.onFace = { [weak self] f in self?.reface(f) }
        m.onDelete = { [weak self] in self?.deletePicked() }
        pickBar.fit()
        positionPickBar(coming: true)
        pickBar.show(true)
    }
    /// When it comes, by the one rule of a bar over a mark (wordsBar): a highlight's or an underline's at the end of
    /// its words nearer the pointer, any other's at the end of what is drawn (Drawn.shown) nearer it, its start the top
    /// left and its end the bottom right, beside it and never over it. After that it keeps its place from the box's top
    /// left, following the box as the page scrolls or zooms, so a change made from it (Smaller shrinking the box, a
    /// face) or typing never moves its buttons from under the pointer; placed again only where the box would cover it
    /// or it would leave the window.
    func positionPickBar(coming: Bool = false) {
        placeTyping()
        guard coming || pickBar.isShown, let (a, page) = pickedMark else { return }
        let r = view.convert(pdf.convert(Drawn.shown(a), from: page), from: pdf).insetBy(dx: -4, dy: -4)
        let s = pickBar.frame.size, room = NSRect(x: 8, y: 0, width: view.bounds.width - 16, height: view.bounds.height - barInset - 4)
        if !coming, let k = pickBarAnchor {
            let kept = NSRect(origin: NSPoint(x: r.minX + k.x, y: r.maxY + k.y), size: s)
            if !kept.intersects(r), room.contains(kept) { pickBar.setFrameOrigin(kept.origin); return }
        }
        let o: NSPoint
        if Marks.isMark(a), let first = Marks.lines(a).first, let last = Marks.lines(a).last {
            // a highlight or an underline by its words, as a selection's bar (wordsBar): at the end nearer the click
            let f = view.convert(pdf.convert(first, from: page), from: pdf), l = view.convert(pdf.convert(last, from: page), from: pdf)
            o = wordsBar(s, first: f, last: l, atEnd: nearerEnd(first: f, last: l))
        } else {
            // what is drawn by the same rule as words, its top and bottom edges its first and last lines: the edge
            // nearer the pointer, the bar centred on it across (a box's start and end corners would put it far from a
            // click near its other corner)
            let top = CGRect(x: r.minX, y: r.maxY, width: r.width, height: 0), bottom = CGRect(x: r.minX, y: r.minY, width: r.width, height: 0)
            let p = pdf.pointer.map { view.convert($0, from: pdf) }
            o = wordsBar(s, first: top, last: bottom, atEnd: p.map { $0.y < r.midY } ?? true, across: p?.x)
        }
        pickBar.setFrameOrigin(o)
        pickBarAnchor = CGPoint(x: o.x - r.minX, y: o.y - r.maxY)
    }
    /// The picked one put in another colour: a sticky note its tint, the rest their pen, a tinted shape's inside with
    /// it; the old colours the undo's.
    private func retone(_ t: Tone) {
        guard let (a, page) = pickedMark else { return }
        let text = a.type == "FreeText"
        let was = (text ? a.fontColor : a.color, a.interiorColor)
        func set(_ c: NSColor?, _ inside: NSColor?) { if text { a.fontColor = c } else if let c { a.color = c }; if a.interiorColor != nil || inside != nil { a.interiorColor = inside } }
        set(Marks.filled(a) ? t.color : t.pen, a.interiorColor == nil ? nil : t.color.withAlphaComponent(Drawn.tint))
        a.modificationDate = Date()
        let name = String(localized: "Change Colour", comment: "Undo action name")
        undoable(name) { r in set(was.0, was.1); r.pdf.annotationsChanged(on: page); r.marksChanged(); r.pickBar.model.tone = Marks.tone(a) }
        pdf.annotationsChanged(on: page)
        pickBar.model.tone = t
        placeTyping()
        marksChanged()
    }
    /// A text's words a step smaller or larger (2 points, 8 to 36), its box fitted to them.
    private func resize(text d: CGFloat) {
        guard let (a, page) = pickedMark, a.type == "FreeText" else { return }
        let was = Geometry(a), size = a.font?.pointSize ?? Drawn.font.pointSize
        let next = min(36, max(8, size + d))
        guard next != size else { NSSound.beep(); return }
        a.font = (a.font ?? Drawn.font).withSize(next)
        Drawn.fit(a)
        changed(a, on: page, from: was, name: d < 0 ? String(localized: "Smaller Text", comment: "Undo action name") : String(localized: "Larger Text", comment: "Undo action name"))
    }
    /// A text's words in another face, at their size, its box fitted to them.
    private func reface(_ f: TextFace) {
        guard let (a, page) = pickedMark, a.type == "FreeText", TextFace.of(a.font) != f else { return }
        let was = Geometry(a)
        a.font = f.font(a.font?.pointSize ?? Drawn.font.pointSize)
        Drawn.fit(a)
        pickBar.model.face = f
        var next = Tool.text.style; next.face = f; Tool.text.style = next   // the next text in it too
        changed(a, on: page, from: was, name: String(localized: "Change Font", comment: "Undo action name: a text's face changed"))
    }
    func deletePicked() {
        guard let (a, page) = pickedMark else { return }
        remove([(a, page)], name: Drawn.deleteName(a))   // put down, its editor too, as the document changes (marksChanged)
    }
}

// ---------- a text typed on the page ----------

/// A text is typed where it is written, as Preview and PDF Expert do and as Skim lays an editor over the page: a text
/// view over the annotation, in its font at the page's zoom and in its colour, the annotation hidden under it until the
/// typing ends, its box growing with the words. Esc, ⌘Return or a click elsewhere ends it; a text left with no words is
/// taken away; one with words is picked. Decided 2026-12-02, as Keynote edits a text box: inside, the words alone (a
/// click puts the caret, a drag selects); the box moved by a band round it, outside the words, where its outline and
/// handles are drawn as when it is picked.
final class TypedText: NSObject, NSTextViewDelegate {
    let mark: PDFAnnotation, page: PDFPage
    weak var reader: Reader?
    /// The editor: AppKit's own text view with TextKit 1, whose lines the page's rule sets (TextLines), its delegate
    /// this; in its frame, the band round it.
    let view = TypedTextView(usingTextLayoutManager: false)
    let frame = TypedTextFrame()
    init(_ a: PDFAnnotation, on page: PDFPage, reader: Reader) {
        mark = a; self.page = page; self.reader = reader
        super.init()
        frame.owner = self
        frame.addSubview(view)
        view.drawsBackground = false
        view.isRichText = false; view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false; view.isAutomaticDashSubstitutionEnabled = false
        view.textContainer?.lineFragmentPadding = 0
        view.layoutManager?.delegate = TextLines.shared
        view.isVerticallyResizable = false; view.isHorizontallyResizable = false
        view.string = a.contents ?? ""
        view.delegate = self
    }

    /// Laid over the annotation's box at the page's zoom: its font scaled, the insets Drawn.fit leaves (4 points
    /// across, 3 down), in the text's colour.
    func place() {
        guard let reader else { return }
        let k = reader.pdf.scaleFactor
        let box = reader.view.convert(reader.pdf.convert(mark.bounds, from: page), from: reader.pdf), b = TypedTextFrame.band
        frame.frame = box.insetBy(dx: -b, dy: -b)
        view.frame = NSRect(x: b, y: b, width: box.width, height: box.height)
        frame.window?.invalidateCursorRects(for: frame)
        dress(k)
        view.textColor = mark.fontColor ?? .labelColor
        view.insertionPointColor = mark.fontColor ?? .labelColor
        view.textContainerInset = NSSize(width: 4 * k, height: 3 * k)
        view.textContainer?.containerSize = NSSize(width: max(1, view.frame.width - 8 * k), height: .greatestFiniteMagnitude)
    }
    /// The editor's font for the words as they are now (a face's partner follows their language), never set while a
    /// word is being composed, since a font set under an input method's marked text ends it. Every letter is given the
    /// face's font again, the partner named only where the face lacks a letter: the text system names a fallback in the
    /// text itself, and a letter typed after it took that font (English after Japanese in Klee, Chalkboard on the
    /// page); then Klee's letters thickened, as the page draws them.
    private var dressed = ""
    private func dress(_ k: CGFloat) {
        guard !view.hasMarkedText() else { return }
        let f = TextFace.drawn(mark, scale: k), cascade = (f.fontDescriptor.object(forKey: .cascadeList) as? [NSFontDescriptor])?.first?.postscriptName ?? ""
        let key = "\(f.fontName) \(f.pointSize) \(cascade)"
        if key != dressed { view.font = f; dressed = key }
        view.typingAttributes[.font] = f; view.typingAttributes[.strokeWidth] = nil
        guard let ts = view.textStorage, ts.length > 0 else { return }
        let all = NSRange(location: 0, length: ts.length)
        ts.beginEditing()
        ts.addAttribute(.font, value: f, range: all)
        ts.fixAttributes(in: all)
        ts.removeAttribute(.strokeWidth, range: all)
        ts.enumerateAttribute(.font, in: all) { v, r, _ in
            if let g = v as? NSFont, TextFace.thickened(g) { ts.addAttributes([.strokeWidth: -TextFace.thickening * 100, .strokeColor: mark.fontColor ?? NSColor.labelColor], range: r) }
        }
        ts.endEditing()
    }
    func textDidChange(_ n: Notification) {
        guard let reader else { return }
        reader.setNote(mark, on: page, to: view.string)   // the words kept on the mark, its box fitted to them
        reader.positionPickBar()   // the editor and its bar kept on the box as it grows
        reader.signs.redraw()   // its outline and handles too
    }
    /// What a point of the window takes hold of on the text: a handle, or the body (nil off it).
    fileprivate func grip(_ w: NSPoint) -> Grip? {
        guard let reader else { return nil }
        return reader.grip(at: reader.pdf.convert(reader.pdf.convert(w, from: nil), to: page), of: mark)
    }
    /// A press on the band: the text moved, or resized from a handle, the keys left in it.
    fileprivate func drag(_ e: NSEvent) {
        let g = grip(e.locationInWindow).flatMap { if case .handle = $0 { $0 } else { nil } } ?? .body
        reader?.follow(e, mark, on: page, g)
    }
    /// Esc and ⌘Return end the typing; Return is a new line.
    func textView(_ v: NSTextView, doCommandBy s: Selector) -> Bool {
        if s == #selector(NSResponder.cancelOperation(_:)) { reader?.endTyping(); return true }
        if s == #selector(NSResponder.insertNewline(_:)) || s == Selector(("noop:")), NSApp.currentEvent?.modifierFlags.contains(.command) == true { reader?.endTyping(); return true }
        return false
    }
    /// The keys gone elsewhere (a click on the page, another window): the typing ends.
    func textDidEndEditing(_ n: Notification) {
        DispatchQueue.main.async { [weak self] in if let self, self.reader?.typing === self { self.reader?.endTyping() } }
    }
}

extension Reader {
    /// A text typed on the page: the annotation hidden, its editor over it with the keys, the caret where it was
    /// clicked (at: a point of the window) or after the last word.
    func typeText(_ a: PDFAnnotation, on page: PDFPage, at click: NSPoint? = nil) {
        endTyping()
        unpick(); closeNote()
        let t = TypedText(a, on: page, reader: self)
        a.shouldDisplay = false
        pdf.annotationsChanged(on: page)
        typing = t
        view.addSubview(t.frame)
        t.place()
        pick(a, on: page)   // its bar while it is typed, the same as when it is picked after
        if let c = t.view.textContainer { t.view.layoutManager?.ensureLayout(for: c) }   // laid out, to find the clicked letter
        let caret = click.map { t.view.characterIndexForInsertion(at: t.view.convert($0, from: nil)) } ?? (t.view.string as NSString).length
        t.view.setSelectedRange(NSRange(location: min(caret, (t.view.string as NSString).length), length: 0))
        view.window?.makeFirstResponder(t.view)
    }
    /// The typing ended: the annotation shown again with its words, or taken away when it has none; one kept is picked.
    func endTyping() {
        guard let t = typing else { return }
        typing = nil
        let a = t.mark, page = t.page
        t.frame.removeFromSuperview()
        a.shouldDisplay = true
        pdf.annotationsChanged(on: page)
        // the keys back to the page: the editor gone, AppKit leaves them with the window itself
        let keys = view.window?.firstResponder
        if keys == nil || keys === t.view || keys === view.window { view.window?.makeFirstResponder(pdf) }
        if (a.contents ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { unpick(); noteClosed(a, on: page) }
        else { pick(a, on: page) }
    }
    /// The editor kept on its text as the page scrolls or zooms.
    func placeTyping() { typing?.place() }
    /// Texts of Proof's own left hidden in a file, written while they were typed: shown again, or taken away when they
    /// have no words. True when one was mended, for the file to be written again.
    static func mendHidden(_ doc: PDFDocument) -> Bool {
        var mended = false
        for page in (0..<doc.pageCount).compactMap({ doc.page(at: $0) }) {
            for a in page.annotations where a.type == "FreeText" && !a.shouldDisplay && a.userName == Marks.author {
                if (a.contents ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { page.removeAnnotation(a) } else { a.shouldDisplay = true }
                mended = true
            }
        }
        return mended
    }
}

/// The typed text's view: its caret as tall as the rule's line on an empty line too, where TextKit sizes the caret by
/// the font's own line (half again as tall for Hiragino or Klee).
final class TypedTextView: NSTextView {
    override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {
        var r = rect
        if let f = font { r.size.height = TextLines.line(f).height }
        super.drawInsertionPoint(in: r, color: color, turnedOn: flag)
    }
}

/// The band round the words being typed: its outline and handles drawn under it on the page (SignsView.drawPick), the
/// open hand over it; a press on it moves the text, or on a side handle sets its width. The words inside are the text
/// view's alone.
final class TypedTextFrame: NSView {
    weak var owner: TypedText?
    /// Its width round the words, in the window's points: the outline 4 out, the rest for the hand.
    static let band: CGFloat = 8
    override func hitTest(_ p: NSPoint) -> NSView? {
        guard !isHidden, frame.contains(p) else { return nil }
        if let w = superview?.convert(p, to: nil), case .handle = owner?.grip(w) { return self }   // a handle over the words' edge
        return super.hitTest(p) ?? self
    }
    override func mouseDown(with e: NSEvent) { owner?.drag(e) }
    override func resetCursorRects() {
        let b = bounds, w = Self.band
        for r in [NSRect(x: b.minX, y: b.minY, width: b.width, height: w), NSRect(x: b.minX, y: b.maxY - w, width: b.width, height: w),
                  NSRect(x: b.minX, y: b.minY, width: w, height: b.height), NSRect(x: b.maxX - w, y: b.minY, width: w, height: b.height)] {
            addCursorRect(r, cursor: .openHand)
        }
        // the side handles, as far as a press reaches them (Reader.grip): the width's resize
        for (x, g) in [(b.minX + w, Grip.handle(left: true, right: false, bottom: false, top: false)), (b.maxX - w, Grip.handle(left: false, right: true, bottom: false, top: false))] {
            addCursorRect(NSRect(x: x - 6, y: b.midY - 6, width: 12, height: 12), cursor: Reader.cursor(for: g))
        }
    }
}

// ---------- the picked one on its page ----------

extension Reader: NSPopoverDelegate {
    /// A note's popover closed, however: its watch ended (a newer popover's left alone).
    func popoverDidClose(_ n: Notification) {
        guard let (p, m) = noteWatch, p === n.object as? NSPopover else { return }
        NSEvent.removeMonitor(m); noteWatch = nil
    }
}

extension SignsView {
    /// The picked one's selection, drawn in the page's overlay so it scrolls and zooms with the page: a line in the
    /// system's accent 4 points outside it, and its handles, white rounds 9 across with an accent edge (H1), all sized
    /// on the screen. An arrow or a line has its ends alone, a sticky note the line alone; a text being typed has them
    /// under its editor's band.
    func drawPick() {
        guard let reader, let (a, pg) = reader.pickedMark, pg === page, Drawn.isDrawn(a) else { return }   // a highlight is its own sign
        let box = page.bounds(for: .cropBox), k = bounds.width / max(box.width, 1)
        let px = 1 / max(reader.pdf.scaleFactor, 0.01)
        func here(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - box.minX) * k, y: (p.y - box.minY) * k) }
        let accent = NSColor.controlAccentColor
        if a.type != "Line" {
            let shown = Drawn.shown(a)   // a sticky note's card, at its box's top left
            let o = here(shown.origin)
            let r = CGRect(x: o.x, y: o.y, width: shown.width * k, height: shown.height * k).insetBy(dx: -4 * px, dy: -4 * px)
            let line = NSBezierPath(rect: r); line.lineWidth = px
            accent.setStroke(); line.stroke()
        }
        for (p, g) in reader.handles(of: a) {
            let c = here(p), d = 9 * px
            var at = c
            // a box's handles on its selection line, 4 points out; an end of a line on the end itself
            if case .handle(let l, let ri, let b, let t) = g { at = CGPoint(x: c.x + (l ? -4 : ri ? 4 : 0) * px, y: c.y + (b ? -4 : t ? 4 : 0) * px) }
            let dot = NSBezierPath(ovalIn: CGRect(x: at.x - d / 2, y: at.y - d / 2, width: d, height: d))
            NSColor.white.setFill(); dot.fill()
            dot.lineWidth = 1.5 * px; accent.setStroke(); dot.stroke()
        }
    }
}

// ---------- its bar ----------

/// The picked one's bar (S3): its colours (a drawing's six, black among them; a sticky note's tints), then Note and
/// Delete, or for a text its face (a menu), Smaller, Larger and Delete. Made as the selection's bar is (MarkBar): its
/// SwiftUI row in Proof's glass, formed and taken away by.materialize.
final class PickBar: NSView {
    let model = PickBarModel()
    private lazy var host: NSHostingView<ModifiedContent<PickGlassView, ProofGlassRoot>> = {
        let h = NSHostingView(rootView: PickGlassView(model: model).modifier(ProofGlassRoot()))
        h.sizingOptions = []; h.safeAreaRegions = []
        return h
    }()
    var isShown: Bool { model.on }
    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 200, height: MarkBar.metrics.height))
        host.frame = bounds; host.autoresizingMask = [.width, .height]
        addSubview(host)
        model.onFaces = { [weak self] in self?.showFaces() }
    }
    /// The faces' menu under its button, each named in itself, the text's ticked.
    private func showFaces() {
        let menu = NSMenu()
        for f in TextFace.allCases {
            let name = String(localized: f.title)
            let item = NSMenuItem(title: "", action: #selector(chooseFace(_:)), keyEquivalent: "")
            item.image = Self.picture(name, in: f); item.setAccessibilityLabel(name)
            if #available(macOS 27, *) { item.preferredImageVisibility = .visible }   // macOS 27 hides an item's image by default, and the name is the image
            item.target = self; item.representedObject = f.rawValue; item.state = model.face == f ? .on : .off
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: model.facesAt, y: -4), in: self)
    }
    /// A face's name as its menu item shows it: a picture Proof draws (PageText.draw), one line of the rule (TextLines)
    /// as tall as the menu font's, a template the menu tints. A menu sizes and places a title by its font's own line
    /// and takes no line height or baseline shift from it (measured: the names 49.5 and 45 pixels apart at 2x,
    /// Handwritten 4.5 above its tick), so a name in its own face cannot be centred as text.
    static func picture(_ words: String, in face: TextFace) -> NSImage {
        let system = NSFont.menuFont(ofSize: 0), font = face.font(system.pointSize, TextLang.of(words))
        let h = ceil(NSLayoutManager().defaultLineHeight(for: system)), w = ceil(TextLines.size(words, font, width: 1000).width) + 2
        let img = NSImage(size: NSSize(width: w, height: h), flipped: false) { _ in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            PageText.draw(words, font, width: w + 10, at: CGPoint(x: 0, y: (h + TextLines.line(font).height) / 2), colour: NSColor.black.cgColor, in: c)
            return true
        }
        img.isTemplate = true
        return img
    }
    @objc private func chooseFace(_ item: NSMenuItem) {
        if let f = (item.representedObject as? String).flatMap(TextFace.init) { model.onFace(f) }
    }
    required init?(coder: NSCoder) { fatalError("the bar is made in code") }
    /// Its width for what it holds.
    func fit() { setFrameSize(NSSize(width: model.width, height: MarkBar.metrics.height)) }
    func show(_ on: Bool) {
        guard on != model.on else { return }
        withTransaction(Transaction(animation: window == nil ? nil : MarkBar.motion(on))) { model.on = on }
    }
    override func hitTest(_ p: NSPoint) -> NSView? { model.on ? super.hitTest(p) : nil }
}

@MainActor final class PickBarModel: ObservableObject {
    @Published var on = false
    @Published var tones = Tone.allCases
    @Published var tone = Tone.yellow
    @Published var pale = false   // a sticky note: its tints
    @Published var text = false   // a text: its face, Smaller and Larger in Note's place
    @Published var face: TextFace? = .plain   // a text's face; another app's font, none
    var onTone: (Tone) -> Void = { _ in }
    var onNote: () -> Void = {}
    var onSize: (CGFloat) -> Void = { _ in }
    var onFace: (TextFace) -> Void = { _ in }
    var onFaces: () -> Void = {}   // the faces' menu asked for (PickBar)
    var onDelete: () -> Void = {}
    var width: CGFloat { let m = MarkBar.metrics; return m.ends * 2 + m.dotRoom * CGFloat(tones.count) + 6 + 1 + 4 + m.symbolRoom * (text ? 4 : 2) }
    /// Where the faces' button begins, from the bar's left.
    var facesAt: CGFloat { let m = MarkBar.metrics; return m.ends + m.dotRoom * CGFloat(tones.count) + 6 + 1 + 4 }
}

struct PickGlassView: View {
    @ObservedObject var model: PickBarModel
    @Environment(\.cardGlass) private var glass
    var body: some View {
        GlassEffectContainer(spacing: 0) {
            ZStack {
                Color.clear
                if model.on {
                    PickRow(model: model)
                        .frame(width: model.width, height: MarkBar.metrics.height)
                        .glassEffect((glass ?? .regular).interactive(), in: Capsule())
                        .glassEffectTransition(.materialize)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea()
    }
}

struct PickRow: View {
    @ObservedObject var model: PickBarModel
    @State private var over: Int?
    var body: some View {
        let m = MarkBar.metrics
        HStack(spacing: 0) {
            ForEach(Array(model.tones.enumerated()), id: \.offset) { i, t in
                part(i, help: t.title, width: m.dotRoom) { model.onTone(t) } label: { ToneDot(tone: t, chosen: model.tone == t, pen: !model.pale) }
            }
            Divider().frame(height: m.line).padding(.leading, 6).padding(.trailing, 4)
            if model.text {
                part(9, help: LocalizedStringResource("Font", comment: "A text's face, its button on the bar"), width: m.symbolRoom) { model.onFaces() } label: { (model.face ?? .plain).sample(m.symbol) }
                part(10, help: LocalizedStringResource("Smaller", comment: "A text's words a size smaller"), width: m.symbolRoom) { model.onSize(-2) } label: { symbol("textformat.size.smaller") }
                part(11, help: LocalizedStringResource("Larger", comment: "A text's words a size larger"), width: m.symbolRoom) { model.onSize(2) } label: { symbol("textformat.size.larger") }
            } else {
                part(10, help: LocalizedStringResource("Note", comment: "A mark's note"), width: m.symbolRoom) { model.onNote() } label: { symbol("text.bubble") }
            }
            part(12, help: LocalizedStringResource("Delete", comment: "Takes a mark away"), width: m.symbolRoom) { model.onDelete() } label: { symbol("trash") }
        }
        .padding(.horizontal, m.ends)
    }
    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: MarkBar.metrics.symbol, weight: MarkBar.metrics.weight)).foregroundStyle(.primary)
    }
    private func part<L: View>(_ n: Int, help: LocalizedStringResource, width: CGFloat, _ action: @escaping () -> Void, @ViewBuilder label: () -> L) -> some View {
        Button(action: action) { label().frame(width: width, height: MarkBar.metrics.height).contentShape(Rectangle()) }
            .buttonStyle(BarFill(over: over == n, chosen: false))
            .onHover { over = $0 ? n : (over == n ? nil : over) }
            .help(Text(help))
            .accessibilityLabel(Text(help))
    }
}
