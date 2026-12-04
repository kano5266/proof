// Tools: the marks that do not start from selected text, from a rail down the window's right edge. A sticky note at a
// spot, text written on the page, a drawing with the pen, an area (a box round a figure or an equation, which a
// selection cannot mark, Zotero's image annotation). Each a standard PDF annotation (Text, FreeText, Ink, Square),
// saved into the PDF as the marks are (Marks.swift) and listed with them. The rail folds into one button under the
// header's last (⇧⌘A, Preview's key for its Markup toolbar); a tool chosen turns the pointer into it until Esc, the
// same button or folding. A build's PDF takes none, as it takes no marks.
import AppKit
import PDFKit
import NaturalLanguage
import SwiftUI

// ---------- the tools ----------

/// The tools. `area` is the Shape tool: its case and its id kept from when it drew only an area, so the commands' ids
/// and the trials stand; it draws a rectangle (still the area, the one shape that quotes what it holds), an oval, an
/// arrow or a line.
enum Tool: String, CaseIterable, Identifiable {
    case note, text, draw, area, symbol
    var id: String { rawValue }
    /// SF Symbols free to use: pencil.tip is kept for PencilKit's drawing and pencil.tip.crop.circle for Apple's
    /// Markup, so Draw is the scribble and the rail the pencil over a box.
    static let railSymbol = "pencil.and.outline"
    /// Its symbol on the rail: the pen's scribble and the shape's own shape drawn at their width's weight (S5), so the
    /// rail says each tool's setting with no tool chosen.
    var symbol: String {
        switch self { case .note: return "note.text"; case .text: return "character.textbox"; case .draw: return "scribble"; case .area: return style.shape.symbol; case .symbol: return style.symbol.symbol }
    }
    var symbolWeight: Font.Weight {
        switch self { case .draw, .area: return ToolStyle.weights[style.width]; default: return .regular }
    }
    var title: LocalizedStringResource {
        switch self {
        case .note: return LocalizedStringResource("Sticky Note", comment: "Markup tool and annotation kind")
        case .text: return LocalizedStringResource("Text", comment: "Markup tool: text written on the page")
        case .draw: return LocalizedStringResource("Draw", comment: "Markup tool, and the undo name for a drawing made")
        case .area: return LocalizedStringResource("Shape", comment: "Markup tool: a rectangle, an oval, an arrow or a line drawn on the page")
        case .symbol: return LocalizedStringResource("Symbol", comment: "Markup tool: a question mark, an exclamation mark, a check, a cross or a star placed on the page")
        }
    }
    var cursor: NSCursor {
        switch self { case .note: return .pointingHand; case .text: return .iBeam; case .draw, .area, .symbol: return .crosshair }
    }
    /// Whether it has settings beyond its colour: the pen its width, the shape its shape, width and fill, the symbol
    /// its symbol, sized afterwards by its corner (a second rail beside it, R5); the note and the text none (a text's
    /// face is its bar's, the one chosen last kept for the next).
    var hasSettings: Bool { self == .draw || self == .area || self == .symbol }
    /// Its colours: the pen's and the text's six, black among them (S3); the others' the marks' five.
    var tones: [Tone] { self == .draw || self == .text || self == .symbol ? Tone.pens : Tone.allCases }   // the text black too
    /// Its settings, each tool's own and kept apart (a thick pen never thickens the next arrow).
    var style: ToolStyle {
        get {
            let d = UserDefaults.standard, k = "tool.\(rawValue)."
            var s = ToolStyle(tone: d.string(forKey: k + "tone").flatMap(Tone.init) ?? Tone.last)
            if !tones.contains(s.tone) { s.tone = .blue }
            if let w = d.object(forKey: k + "width") as? Int, ToolStyle.widths.indices.contains(w) { s.width = w }
            if let sh = d.string(forKey: k + "shape").flatMap(ShapeKind.init) { s.shape = sh }
            s.fill = d.bool(forKey: k + "fill")
            if let f = d.string(forKey: k + "face").flatMap(TextFace.init) { s.face = f }
            if let y = d.string(forKey: k + "symbol").flatMap(SymbolKind.init) { s.symbol = y }
            return s
        }
        nonmutating set {
            let d = UserDefaults.standard, k = "tool.\(rawValue)."
            d.set(newValue.tone.rawValue, forKey: k + "tone"); d.set(newValue.width, forKey: k + "width")
            d.set(newValue.shape.rawValue, forKey: k + "shape"); d.set(newValue.fill, forKey: k + "fill"); d.set(newValue.face.rawValue, forKey: k + "face")
            d.set(newValue.symbol.rawValue, forKey: k + "symbol")
        }
    }
}

/// What the Shape tool draws. Each a standard annotation (Square, Circle, Line, a Line with an arrow at its end), so
/// Preview and other readers show them.
enum ShapeKind: String, CaseIterable, Identifiable {
    case rectangle, oval, arrow, line
    var id: String { rawValue }
    var symbol: String {
        switch self { case .rectangle: return "rectangle"; case .oval: return "oval"; case .arrow: return "arrow.up.right"; case .line: return "line.diagonal" }
    }
    var title: LocalizedStringResource {
        switch self {
        case .rectangle: return LocalizedStringResource("Rectangle", comment: "A shape the Shape tool draws")
        case .oval: return LocalizedStringResource("Oval", comment: "A shape the Shape tool draws")
        case .arrow: return LocalizedStringResource("Arrow", comment: "A shape the Shape tool draws")
        case .line: return LocalizedStringResource("Line", comment: "A shape the Shape tool draws")
        }
    }
    /// Whether it has an inside to tint: an arrow or a line has none.
    var fills: Bool { self == .rectangle || self == .oval }
}

/// What the Symbol tool places: a few strokes with round ends, saved as ink, the pen's kind of mark, so every reader
/// draws it from its strokes and Zotero brings it in as a drawing. Which symbol it is is written in the annotation's
/// name (/NM, "proof-symbol-question-…"), a standard entry other apps keep and ignore, for the marks list to tell a
/// question from a drawing.
enum SymbolKind: String, CaseIterable, Identifiable {
    case question, important, check, cross, star
    var id: String { rawValue }
    /// Its SF Symbol, on the rail (none restricted).
    var symbol: String {
        switch self { case .question: return "questionmark"; case .important: return "exclamationmark"; case .check: return "checkmark"; case .cross: return "xmark"; case .star: return "star" }
    }
    var title: LocalizedStringResource {
        switch self {
        case .question: return LocalizedStringResource("Question Mark", comment: "A symbol the Symbol tool places")
        case .important: return LocalizedStringResource("Exclamation Mark", comment: "A symbol the Symbol tool places")
        case .check: return LocalizedStringResource("Check Mark", comment: "A symbol the Symbol tool places")
        case .cross: return LocalizedStringResource("Cross", comment: "A symbol the Symbol tool places")
        case .star: return LocalizedStringResource("proof.symbol.star", defaultValue: "Star", comment: "A symbol the Symbol tool places")   // "Star" is also a verb
        }
    }
    /// Its strokes in a 20-unit box, y down, each a list of points (one point: a dot).
    var strokes: [[CGPoint]] {
        func arc(_ c: CGPoint, _ r: CGFloat, _ a0: CGFloat, _ a1: CGFloat, _ n: Int = 14) -> [CGPoint] {
            (0...n).map { i in let a = a0 + (a1 - a0) * CGFloat(i) / CGFloat(n); return CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a)) }
        }
        switch self {
        case .question: return [arc(CGPoint(x: 10, y: 7.2), 3.9, .pi * 1.05, .pi * 2.25) + [CGPoint(x: 10, y: 11.2), CGPoint(x: 10, y: 12.6)], [CGPoint(x: 10, y: 16.4)]]
        case .important: return [[CGPoint(x: 10, y: 3.6), CGPoint(x: 10, y: 12.6)], [CGPoint(x: 10, y: 16.4)]]
        case .check: return [[CGPoint(x: 4.4, y: 10.6), CGPoint(x: 8.4, y: 14.6), CGPoint(x: 15.8, y: 5.4)]]
        case .cross: return [[CGPoint(x: 5.2, y: 5.2), CGPoint(x: 14.8, y: 14.8)], [CGPoint(x: 14.8, y: 5.2), CGPoint(x: 5.2, y: 14.8)]]
        case .star:
            let c = CGPoint(x: 10, y: 10.6)
            let p = (0..<10).map { i -> CGPoint in let a = -CGFloat.pi / 2 + CGFloat(i) * .pi / 5, r: CGFloat = i % 2 == 0 ? 7 : 2.9; return CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a)) }
            return [p + [p[0]]]
        }
    }
    static let prefix = "proof-symbol-"
    /// The symbol an annotation is, by its name; a drawing of the pen's, or another app's, none.
    static func of(_ a: PDFAnnotation) -> SymbolKind? {
        guard a.type == "Ink", let n = a.value(forAnnotationKey: .name) as? String, n.hasPrefix(prefix) else { return nil }
        return SymbolKind(rawValue: String(n.dropFirst(prefix.count).prefix { $0 != "-" }))
    }
}

/// A text's face: fonts that come with macOS, so Proof carries none. A text is saved as its letters' outlines, so other
/// readers show the face whatever fonts they have; its PostScript name is kept in the text's appearance string and read
/// back (PageText.readStyles).
enum TextFace: String, CaseIterable, Identifiable {
    case plain, rounded, handwritten
    var id: String { rawValue }
    var title: LocalizedStringResource {
        switch self {
        case .plain: return LocalizedStringResource("proof.face.plain", defaultValue: "Plain", comment: "A text's face: Helvetica")   // "Plain" is also the vim app's name
        case .rounded: return LocalizedStringResource("Rounded", comment: "A text's face: a rounded font")
        case .handwritten: return LocalizedStringResource("Handwritten", comment: "A text's face: a font like handwriting")
        }
    }
    /// Its Latin font's PostScript name, the one written in the text's appearance string: Helvetica, Hiragino Maru
    /// Gothic, Chalkboard SE.
    var name: String {
        switch self { case .plain: return "Helvetica"; case .rounded: return "HiraMaruProN-W4"; case .handwritten: return "ChalkboardSE-Regular" }
    }
    /// Its partner for Japanese or Chinese words, as Word keeps a Latin and an Asian font: the same characters are
    /// drawn apart in Japan and China, so the partner follows the text's language. Hiragino Maru has Japanese of its
    /// own; Klee is macOS's one Japanese handwriting face.
    func partner(_ lang: TextLang) -> String? {
        switch (self, lang) {
        case (_, .latin): return nil
        case (.plain, .japanese): return "HiraginoSans-W3"
        case (.plain, .simplified): return "PingFangSC-Regular"
        case (.plain, .traditional): return "PingFangTC-Regular"
        case (.rounded, .japanese): return nil
        case (.rounded, .simplified): return "STYuanti-SC-Regular"
        case (.rounded, .traditional): return "STYuanti-TC-Regular"
        case (.handwritten, .japanese): return "Klee-Demibold"
        case (.handwritten, .simplified): return "HannotateSC-W5"
        case (.handwritten, .traditional): return "HannotateTC-W5"
        }
    }
    /// The face at a size for words in a language: its Latin font, then its partner for the letters it lacks, then the
    /// other language's partner, so a Chinese character in a Japanese note (设) or a Japanese one in a Chinese note (図)
    /// stays in the face rather than the system's font; a note is one language, and mixing the two in one note is rare.
    /// A font macOS keeps for download (Klee, Yuanti, Hannotate) is asked for, the system's font standing in meanwhile.
    func font(_ size: CGFloat, _ lang: TextLang = .latin) -> NSFont {
        guard let f = NSFont(name: name, size: size) else { return .systemFont(ofSize: size) }
        guard lang != .latin else { return f }
        let names = [partner(lang), partner(lang == .japanese ? .simplified : .japanese)].compactMap { $0 }
        guard !names.isEmpty else { return f }
        names.forEach(FontFetch.ensure)
        return NSFont(descriptor: f.fontDescriptor.addingAttributes([.cascadeList: names.map { NSFontDescriptor(name: $0, size: size) }]), size: size) ?? f
    }
    /// The face a font is, by its name; another app's font is none of them.
    static func of(_ f: NSFont?) -> TextFace? { allCases.first { $0.name == f?.fontName } }
    /// The font a text is drawn, typed and measured in, at a scale of its size (the editor's, the page's zoom): its
    /// face's own for its words' language, made at that size, since PDFKit keeps only a font's name and size and
    /// NSFont.withSize drops the fallback (tried: the editor showed Hiragino Mincho where the page drew Klee); another
    /// app's font as it is.
    static func drawn(_ a: PDFAnnotation, scale: CGFloat = 1) -> NSFont {
        guard let f = a.font else { return Drawn.font.withSize(Drawn.font.pointSize * scale) }
        return of(f)?.font(f.pointSize * scale, TextLang.of(a.contents ?? "")) ?? f.withSize(f.pointSize * scale)
    }
    /// Whether a letter drawn in a font is thickened: Klee, lighter than Chalkboard even at Demibold (J2).
    static func thickened(_ f: NSFont) -> Bool { f.fontName.hasPrefix("Klee") }
    /// How much a thickened letter's outline is stroked, of its size: 3%, as NSAttributedString's strokeWidth counts.
    static let thickening: CGFloat = 0.03
    /// "Aa" in the face, as its button shows it.
    func sample(_ size: CGFloat) -> some View { Text(verbatim: "Aa").font(Font(font(size + 2) as CTFont)).foregroundStyle(.primary) }
}

/// The language a text's words are in, for its face's partner: kana means Japanese; a Chinese character no Japanese
/// font has (Hiragino Sans holds Japan's whole set) means Chinese; other Chinese characters with no kana are read by
/// the Natural Language framework, alone, since Latin words beside them leave it with no answer (tried: "abcd 假设" none,
/// "假设" simplified Chinese at 1.00); anything else Latin. A guess too close to call follows the Mac's preferred
/// languages.
enum TextLang {
    case latin, japanese, simplified, traditional
    nonisolated(unsafe) private static let known = NSCache<NSString, Box>()
    private final class Box { let lang: TextLang; init(_ l: TextLang) { lang = l } }
    static func of(_ words: String) -> TextLang {
        if let b = known.object(forKey: words as NSString) { return b.lang }
        let lang = read(words)
        known.setObject(Box(lang), forKey: words as NSString)
        return lang
    }
    private static func read(_ words: String) -> TextLang {
        var han = String.UnicodeScalarView()
        for u in words.unicodeScalars {
            switch u.value {
            case 0x3040...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9D: return .japanese
            case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x2FA1F: han.append(u)
            default: break
            }
        }
        guard !han.isEmpty else { return .latin }
        let chinese = han.contains { !japanese($0) }
        let r = NLLanguageRecognizer()
        r.languageConstraints = chinese ? [.simplifiedChinese, .traditionalChinese] : [.japanese, .simplifiedChinese, .traditionalChinese]
        r.processString(String(han))
        let p = r.languageHypotheses(withMaximum: 3)
        let ranked = p.sorted { $0.value > $1.value }
        if let top = ranked.first, top.value - (ranked.dropFirst().first?.value ?? 0) > 0.2 { return lang(top.key) }
        for l in Locale.preferredLanguages {
            if l.hasPrefix("ja"), !chinese { return .japanese }
            if l.hasPrefix("zh-Hant") || l.hasPrefix("zh-TW") || l.hasPrefix("zh-HK") { return .traditional }
            if l.hasPrefix("zh") { return .simplified }
        }
        return ranked.first.map { lang($0.key) } ?? .simplified
    }
    /// Whether a Japanese font has a character.
    private static func japanese(_ u: Unicode.Scalar) -> Bool {
        var chars = Array(String(u).utf16), glyphs = [CGGlyph](repeating: 0, count: chars.count)
        return CTFontGetGlyphsForCharacters(japaneseFont, &chars, &glyphs, chars.count)
    }
    nonisolated(unsafe) private static let japaneseFont = CTFontCreateWithName("HiraginoSans-W3" as CFString, 12, nil)
    private static func lang(_ l: NLLanguage) -> TextLang { l == .japanese ? .japanese : l == .traditionalChinese ? .traditional : .simplified }
}

/// A font macOS keeps for download, asked for once when a text needs it, as Pages fetches a document's fonts: Core Text
/// fetches it, and the texts are drawn again when it has come.
enum FontFetch {
    nonisolated(unsafe) private static var asked = Set<String>()
    private static let lock = NSLock()
    static let arrived = Notification.Name("ProofFontArrived")
    static func ensure(_ name: String) {
        lock.lock(); defer { lock.unlock() }
        guard !asked.contains(name), NSFont(name: name, size: 12) == nil else { return }
        asked.insert(name)
        let want = [CTFontDescriptorCreateWithAttributes([kCTFontNameAttribute: name] as CFDictionary)] as CFArray
        CTFontDescriptorMatchFontDescriptorsWithProgressHandler(want, nil) { state, _ in
            if state == .didFinish { DispatchQueue.main.async { NotificationCenter.default.post(name: arrived, object: nil) } }
            return true
        }
    }
}

/// A tool's settings: its colour, and the pen's and the shape's width, the shape's shape and fill.
struct ToolStyle: Equatable {
    var tone: Tone
    var width = 1
    var shape = ShapeKind.rectangle
    var fill = false
    var face = TextFace.plain
    var symbol = SymbolKind.question
    /// Thin, medium and thick, in the page's points; the icon's weight for each (S5).
    static let widths: [CGFloat] = [1, 2, 4]
    static let weights: [Font.Weight] = [.ultraLight, .regular, .black]
    var line: CGFloat { Self.widths[width] }
}

// ---------- what they make ----------

enum Drawn {
    static let kinds: Set<String> = ["Text", "FreeText", "Ink", "Square", "Circle", "Line"]
    static func isDrawn(_ a: PDFAnnotation) -> Bool { kinds.contains(a.type ?? "") }
    /// A Line with an arrow at either end: the Shape tool's arrow.
    static func isArrow(_ a: PDFAnnotation) -> Bool { a.type == "Line" && (a.endLineStyle != .none || a.startLineStyle != .none) }
    /// The kind's word, for the list: each shape by its own form, as Oval, Arrow and Line. A rectangle still quotes
    /// what it holds.
    static func title(_ a: PDFAnnotation) -> String {
        switch a.type {
        case "Text": return String(localized: "Sticky Note", comment: "Markup tool and annotation kind")
        case "FreeText": return String(localized: "Text", comment: "Markup tool: text written on the page")
        case "Ink": return SymbolKind.of(a).map { String(localized: $0.title) } ?? String(localized: "Drawing", comment: "Annotation kind: a drawing made with the pen")
        case "Square": return String(localized: "Rectangle", comment: "A shape the Shape tool draws")
        case "Circle": return String(localized: "Oval", comment: "A shape the Shape tool draws")
        case "Line": return isArrow(a) ? String(localized: "Arrow", comment: "A shape the Shape tool draws") : String(localized: "Line", comment: "A shape the Shape tool draws")
        default: return ""
        }
    }
    /// The undo's name for one made, and for one taken away.
    static func addName(_ a: PDFAnnotation) -> String {
        switch a.type {
        case "Text": return String(localized: "Add Sticky Note", comment: "Undo action name")
        case "FreeText": return String(localized: "Add Text", comment: "Undo action name: text written on the page")
        case "Ink": return SymbolKind.of(a) != nil ? String(localized: "Add Symbol", comment: "Undo action name: a symbol placed on the page") : String(localized: "Draw", comment: "Markup tool, and the undo name for a drawing made")
        case "Square": return String(localized: "Add Rectangle", comment: "Undo action name: a box drawn on the page")
        default: return String(localized: "Add Shape", comment: "Undo action name: an oval, an arrow or a line drawn on the page")
        }
    }
    static func deleteName(_ a: PDFAnnotation) -> String {
        switch a.type {
        case "Text": return String(localized: "Delete Sticky Note", comment: "Undo action name")
        case "FreeText": return String(localized: "Delete Text", comment: "Undo action name: text written on the page")
        case "Ink": return SymbolKind.of(a) != nil ? String(localized: "Delete Symbol", comment: "Undo action name: a symbol placed on the page") : String(localized: "Delete Drawing", comment: "Undo action name")
        case "Square": return String(localized: "Delete Rectangle", comment: "Undo action name: a box drawn on the page")
        case "Circle", "Line": return String(localized: "Delete Shape", comment: "Undo action name: an oval, an arrow or a line")
        default: return String(localized: "Delete Mark", comment: "Undo action name")
        }
    }
    /// What the list quotes: the words inside an area, a text's own words; a note or a drawing quotes nothing.
    static func quote(_ a: PDFAnnotation, on page: PDFPage) -> String {
        switch a.type {
        case "Square": return page.selection(for: a.bounds)?.string?.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces) ?? ""
        case "FreeText": return a.contents ?? ""
        default: return ""
        }
    }
    /// Whether a point of the page takes a mark the tools drew: only where it is drawn (docs/PROOF-POINTER.md), so a
    /// shape's inside stays the page's. A sticky note's card and a text's box; a drawing within 4 points of a stroke; a
    /// rectangle or an oval in a band 6 points inside its line and 3 outside; an arrow or a line within 4 points, or
    /// half its width and 2. The reach is on the screen (scale: the view's), the same at any zoom.
    static func taken(_ a: PDFAnnotation, _ p: CGPoint, scale: CGFloat) -> Bool {
        guard isDrawn(a) else { return false }
        let s = 1 / max(scale, 0.01)
        guard shown(a).insetBy(dx: -4 * s, dy: -4 * s).contains(p) else { return false }   // a stroke is taken 4 out
        switch a.type {
        case "Square": return !a.bounds.insetBy(dx: 6 * s, dy: 6 * s).contains(p)
        case "Circle":
            // the point's place on the ellipse's scale: 1 on the line
            let r = a.bounds, rx = r.width / 2, ry = r.height / 2
            guard rx > 0, ry > 0 else { return false }
            let dx = (p.x - r.midX) / rx, dy = (p.y - r.midY) / ry, e = (dx * dx + dy * dy).squareRoot(), unit = min(rx, ry)
            return e >= 1 - 6 * s / unit && e <= 1 + 3 * s / unit
        case "Line":
            let o = a.bounds.origin
            let from = CGPoint(x: o.x + a.startPoint.x, y: o.y + a.startPoint.y), to = CGPoint(x: o.x + a.endPoint.x, y: o.y + a.endPoint.y)
            return distance(p, from, to) <= max(4 * s, (a.border?.lineWidth ?? line) / 2 + 2 * s)
        case "Ink":
            let o = a.bounds.origin
            return (a.paths ?? []).contains { path in
                var pts = [NSPoint](repeating: .zero, count: 3), last: CGPoint?
                for i in 0..<path.elementCount {
                    let kind = path.element(at: i, associatedPoints: &pts)
                    let q = kind == .cubicCurveTo ? pts[2] : kind == .quadraticCurveTo ? pts[1] : pts[0]
                    let at = CGPoint(x: o.x + q.x, y: o.y + q.y)
                    if kind != .closePath, distance(p, kind == .moveTo ? at : last ?? at, at) <= 4 * s + path.lineWidth / 2 { return true }   // a dot too
                    if kind != .closePath { last = at }
                }
                return false
            }
        default: return true
        }
    }
    /// A point's distance from a segment.
    static func distance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let vx = b.x - a.x, vy = b.y - a.y, len2 = vx * vx + vy * vy
        let t = len2 > 0 ? max(0, min(1, ((p.x - a.x) * vx + (p.y - a.y) * vy) / len2)) : 0
        return hypot(p.x - (a.x + t * vx), p.y - (a.y + t * vy))
    }

    /// Typed text's font: Helvetica, a PDF's standard face, the one readers fall back to when they draw a text
    /// themselves.
    static let font = TextFace.plain.font(12)
    static let line: CGFloat = 2   // a drawing's and an area's line, in the page's points
    static let tint: CGFloat = 0.3   // a tinted shape's inside: its colour at 30%, as a highlight lies on text
    static let rest: TimeInterval = 1.5   // how long the pen rests before its last stroke is picked
    private static func signed(_ a: PDFAnnotation) -> PDFAnnotation { a.userName = Marks.author; a.modificationDate = Date(); return a }
    private static func border(_ w: CGFloat) -> PDFBorder { let b = PDFBorder(); b.lineWidth = w; return b }

    /// A sticky note at a point of the page, centred there: Proof's card (StickyNote) in the colour's fill.
    static func note(at p: CGPoint, _ tone: Tone) -> PDFAnnotation {
        let s = StickyNote.size
        let a = StickyNote(bounds: CGRect(x: p.x - s / 2, y: p.y - s / 2, width: s, height: s), forType: .text, withProperties: nil)
        a.iconType = .note
        a.color = tone.color
        return signed(a)
    }
    /// Text at a point of the page, its top left there, in the colour's pen; sized to its words as they are typed (fit).
    static func text(at p: CGPoint, _ tone: Tone, face: TextFace = .plain) -> PDFAnnotation {
        let a = PageText(bounds: CGRect(x: p.x, y: p.y - 18, width: 24, height: 18), forType: .freeText, withProperties: nil)
        a.font = face.font(12); a.fontColor = tone.pen; a.color = .clear; a.alignment = .left
        a.border = border(0)
        return signed(a)
    }
    /// A text's box fitted to its words, its top left kept, its lines no wider than 220 points and never past its
    /// page's right edge: placed near it, the box moves left rather than its words run off the page.
    static func fit(_ a: PDFAnnotation) {
        let words = (a.contents ?? "").isEmpty ? " " : a.contents!
        let edge = a.page?.bounds(for: .mediaBox).maxX ?? .greatestFiniteMagnitude
        let most = min(220, max(80, edge - a.bounds.minX - 4))
        let r = TextLines.size(words, TextFace.drawn(a), width: most)
        let w = max(24, ceil(r.width) + 8), h = ceil(r.height) + 6
        a.bounds = CGRect(x: min(a.bounds.minX, edge - w - 4), y: a.bounds.maxY - h, width: w, height: h)
    }
    /// A text's box at a width given (its side dragged, Selected.swift): its words wrapped to it, its top kept, and its
    /// left side, or its right when that is the side kept.
    static func fit(_ a: PDFAnnotation, width: CGFloat, keepLeft: Bool) {
        let words = (a.contents ?? "").isEmpty ? " " : a.contents!, w = max(24, width)
        let r = TextLines.size(words, TextFace.drawn(a), width: w - 8)
        let h = ceil(r.height) + 6, top = a.bounds.maxY
        a.bounds = CGRect(x: keepLeft ? a.bounds.minX : a.bounds.maxX - w, y: top - h, width: w, height: h)
    }
    /// A drawing through points of the page, its path kept relative to its box, as PDFKit writes an ink's. Where a mark
    /// is drawn on its page, which its outline, handles and bar frame: a sticky note's card at its box's top left
    /// (StickyNote); a drawing's or a symbol's strokes, and a line's or an arrow's line with its head, each with half a
    /// stroke round it, since their boxes keep room for a stroke or a head on every side; the rest their box.
    static func shown(_ a: PDFAnnotation) -> CGRect {
        if let n = a as? StickyNote { return n.shown }
        let w = a.border?.lineWidth ?? line, o = a.bounds.origin
        switch a.type {
        case "Ink": return inked(a.paths ?? [], at: o, width: w) ?? a.bounds
        case "Line":
            let s = CGPoint(x: o.x + a.startPoint.x, y: o.y + a.startPoint.y), e = CGPoint(x: o.x + a.endPoint.x, y: o.y + a.endPoint.y)
            return sketch(isArrow(a) ? .arrow : .line, s, e, width: w).boundingBoxOfPath.insetBy(dx: -w / 2, dy: -w / 2)
        default: return a.bounds
        }
    }
    /// What an ink's paths, drawn from an origin, cover on the page, with half a stroke round them.
    static func inked(_ paths: [NSBezierPath], at o: CGPoint, width w: CGFloat) -> CGRect? {
        let r = paths.reduce(CGRect.null) { $0.union($1.bounds) }
        return r.isNull ? nil : r.offsetBy(dx: o.x, dy: o.y).insetBy(dx: -w / 2, dy: -w / 2)
    }
    /// Whether a stroke lies near a drawing: within 40 points of its box, about two lines of text (a stroke farther off
    /// begins a drawing of its own, so a note in one margin never joins one written next in the other).
    static func near(_ a: PDFAnnotation, _ pts: [CGPoint]) -> Bool {
        let xs = pts.map(\.x), ys = pts.map(\.y)
        let box = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
        return a.bounds.insetBy(dx: -40, dy: -40).intersects(box)
    }
    /// A stroke added to a drawing as one more of its paths: its box grown round it, the paths it had moved with the
    /// box's corner (a path is drawn from it).
    static func join(_ a: PDFAnnotation, _ pts: [CGPoint], width: CGFloat) {
        let xs = pts.map(\.x), ys = pts.map(\.y), pad = max(line, width) * 2
        let box = a.bounds.union(CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!).insetBy(dx: -pad, dy: -pad))
        let shift = AffineTransform(translationByX: a.bounds.minX - box.minX, byY: a.bounds.minY - box.minY)
        let old = (a.paths ?? []).map { p -> NSBezierPath in let c = p.copy() as! NSBezierPath; c.transform(using: shift); return c }
        (a.paths ?? []).forEach { a.remove($0) }
        a.bounds = box
        old.forEach { a.add($0) }
        let path = NSBezierPath()
        path.move(to: CGPoint(x: pts[0].x - box.minX, y: pts[0].y - box.minY))
        for p in pts.dropFirst() { path.line(to: CGPoint(x: p.x - box.minX, y: p.y - box.minY)) }
        path.lineWidth = width; path.lineCapStyle = .round; path.lineJoinStyle = .round
        a.add(path)
    }
    static func ink(_ pts: [CGPoint], _ tone: Tone, width: CGFloat = line) -> PDFAnnotation? {
        guard pts.count > 1 else { return nil }
        let xs = pts.map(\.x), ys = pts.map(\.y)
        let pad = max(line, width) * 2
        let box = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!).insetBy(dx: -pad, dy: -pad)
        let a = PDFAnnotation(bounds: box, forType: .ink, withProperties: nil)
        let path = NSBezierPath()
        path.move(to: CGPoint(x: pts[0].x - box.minX, y: pts[0].y - box.minY))
        for p in pts.dropFirst() { path.line(to: CGPoint(x: p.x - box.minX, y: p.y - box.minY)) }
        path.lineWidth = width; path.lineCapStyle = .round; path.lineJoinStyle = .round
        a.add(path)
        a.border = border(width)
        a.color = tone.pen
        return signed(a)
    }
    /// A symbol centred on a point of the page, 18 points across (sized afterwards by its corner), its stroke a ninth
    /// of it, in a pen colour: ink of its strokes, named for its symbol (SymbolKind).
    static func symbol(_ kind: SymbolKind, at p: CGPoint, _ pen: NSColor, size: CGFloat = 18) -> PDFAnnotation {
        let side = size * 11 / 9   // the symbol and a stroke's width round it
        let a = PDFAnnotation(bounds: CGRect(x: p.x - side / 2, y: p.y - side / 2, width: side, height: side), forType: .ink, withProperties: nil)
        draw(kind, in: a)
        a.color = pen
        a.setValue(SymbolKind.prefix + kind.rawValue + "-" + UUID().uuidString, forAnnotationKey: .name)
        return signed(a)
    }
    /// A symbol's strokes drawn afresh for its box, a square: the symbol nine elevenths of it, its stroke a ninth of
    /// the symbol, a stroke's width of room round it. Made so when placed and again when resized, so a symbol is never
    /// stretched and its weight always fits its size.
    static func draw(_ kind: SymbolKind, in a: PDFAnnotation) {
        let side = min(a.bounds.width, a.bounds.height), size = side * 9 / 11, w = size / 9, k = size / 20
        (a.paths ?? []).forEach { a.remove($0) }
        for stroke in kind.strokes {
            // a dot is a stroke of no length, drawn round by its cap
            let pts = stroke.count == 1 ? [stroke[0], CGPoint(x: stroke[0].x + 0.01, y: stroke[0].y)] : stroke
            func at(_ u: CGPoint) -> CGPoint { CGPoint(x: w + u.x * k, y: side - w - u.y * k) }
            let path = NSBezierPath()
            path.move(to: at(pts[0])); pts.dropFirst().forEach { path.line(to: at($0)) }
            path.lineWidth = w; path.lineCapStyle = .round; path.lineJoinStyle = .round
            a.add(path)
        }
        a.border = border(w)
    }
    /// An area between two corners, a line in the colour's pen; too small to mean anything, none.
    static func area(_ from: CGPoint, _ to: CGPoint, _ tone: Tone) -> PDFAnnotation? {
        shape(.rectangle, from, to, ToolStyle(tone: tone))
    }
    /// The Shape tool's shape between two points: a rectangle or an oval in the box they span, tinted inside if asked
    /// (the colour's tint at 30%, as a highlight lies on text); an arrow or a line from the first to the second. Too
    /// small to mean anything, none.
    static func shape(_ kind: ShapeKind, _ from: CGPoint, _ to: CGPoint, _ style: ToolStyle) -> PDFAnnotation? {
        let r = CGRect(x: min(from.x, to.x), y: min(from.y, to.y), width: abs(to.x - from.x), height: abs(to.y - from.y))
        let a: PDFAnnotation
        switch kind {
        case .rectangle, .oval:
            guard r.width > 4, r.height > 4 else { return nil }
            a = ProofShape(bounds: r, forType: kind == .oval ? .circle : .square, withProperties: nil)
            if style.fill { a.interiorColor = style.tone.color.withAlphaComponent(tint) }
        case .arrow, .line:
            guard hypot(to.x - from.x, to.y - from.y) > 6 else { return nil }
            let box = r.insetBy(dx: -(style.line * 3 + 4), dy: -(style.line * 3 + 4))   // room for the arrow's head
            a = ProofShape(bounds: box, forType: .line, withProperties: nil)
            a.startPoint = CGPoint(x: from.x - box.minX, y: from.y - box.minY)
            a.endPoint = CGPoint(x: to.x - box.minX, y: to.y - box.minY)
            if kind == .arrow { a.endLineStyle = .openArrow }
        }
        a.border = border(style.line)
        a.color = style.tone.pen
        return signed(a)
    }
    /// The shape's outline while it is drawn, in the view's points (Sketch).
    static func sketch(_ kind: ShapeKind, _ a: CGPoint, _ b: CGPoint, width: CGFloat) -> CGPath {
        let p = CGMutablePath(), r = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
        switch kind {
        case .rectangle: p.addRect(r)
        case .oval: p.addEllipse(in: r)
        case .line: p.move(to: a); p.addLine(to: b)
        case .arrow:
            p.move(to: a); p.addLine(to: b)
            // PDFKit's open arrow: two strokes back from the tip, 30° either side of the line, three widths and four long
            let ang = atan2(b.y - a.y, b.x - a.x), len = width * 3 + 4
            for s in [-1.0, 1.0] { p.move(to: b); p.addLine(to: CGPoint(x: b.x - len * cos(ang + s * .pi / 6), y: b.y - len * sin(ang + s * .pi / 6))) }
        }
        return p
    }
}

// ---------- a shape, drawn as its preview ----------

/// A shape Proof drew, drawn by Proof with round corners and round ends from the path its preview shows (Drawn.sketch),
/// its line inside its box; PDFKit saves this drawing as the shape's picture, which other readers show. A standard
/// rectangle, oval or line holds no corner style of its own, so an app that redraws one from its border draws it sharp.
/// Another app's shape is PDFKit's.
final class ProofShape: PDFAnnotation {
    override func draw(with box: PDFDisplayBox, in context: CGContext) {
        guard userName == Marks.author, let kind else { super.draw(with: box, in: context); return }
        guard shouldDisplay else { return }
        let w = border?.lineWidth ?? Drawn.line, r = bounds.insetBy(dx: w / 2, dy: w / 2), o = bounds.origin
        let path = kind.fills ? Drawn.sketch(kind, r.origin, CGPoint(x: r.maxX, y: r.maxY), width: w)
            : Drawn.sketch(kind, CGPoint(x: o.x + startPoint.x, y: o.y + startPoint.y), CGPoint(x: o.x + endPoint.x, y: o.y + endPoint.y), width: w)
        context.saveGState()
        if kind.fills, let inside = tint { context.setFillColor(inside.cgColor); context.addPath(path); context.fillPath() }
        context.setStrokeColor(color.cgColor); context.setLineWidth(w); context.setLineJoin(.round); context.setLineCap(.round)
        context.addPath(path); context.strokePath()
        context.restoreGState()
    }
    /// Its inside's colour at the tint's 30%: a PDF keeps a fill colour with no transparency, so PDFKit reads it back
    /// solid (tried: made at 0.30, read back at 1.00); the saved picture keeps the 30%.
    var tint: NSColor? { interiorColor.map { $0.withAlphaComponent(Drawn.tint) } }
    private var kind: ShapeKind? {
        switch type { case "Square": .rectangle; case "Circle": .oval; case "Line": Drawn.isArrow(self) ? .arrow : .line; default: nil }
    }
}

// ---------- the line or the box while it is drawn ----------

/// Over the page, never taking the mouse: the drawing or the area under the pointer until it is let go.
final class Sketch: NSView {
    private let shape = CAShapeLayer()
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        shape.fillColor = nil; shape.lineCap = .round; shape.lineJoin = .round
        layer?.addSublayer(shape)
    }
    required init?(coder: NSCoder) { fatalError("made in code") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() { super.layout(); shape.frame = bounds }
    func show(_ path: CGPath?, colour: NSColor, width: CGFloat) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        shape.path = path; shape.strokeColor = colour.cgColor; shape.lineWidth = width
        CATransaction.commit()
    }
}

// ---------- the rail ----------

/// Down the window's right edge under the header's last button, on its centre line: folded, its button; expanded, the
/// tools under it and, while one is chosen, the colours, all one capsule of glass. Built as Apple's "Applying Liquid
/// Glass to custom views" builds its expanding toolbar: one GlassEffectContainer, each piece its own glassEffect and
/// glassEffectID, joined at rest by glassEffectUnion; a piece added within the container's spacing morphs out of its
/// neighbour (the default,.matchedGeometry), the change made in withAnimation (SidebarModel.toggleRail, ReaderWindow's
/// tool). The pieces are the selection bar's parts (BarFill).
struct ToolRail: View {
    @ObservedObject var model: SidebarModel
    @Namespace private var glass
    @State private var glassAt = 0   // the tool the chosen glass is under; kept, faded, while no tool is chosen
    @Environment(\.chrome) private var chrome

    var body: some View {
        let m = MarkBar.metrics
        GlassEffectContainer(spacing: 8) {
            VStack(spacing: 0) {
                piece("toggle") {
                    RailPart(help: model.railOpen ? "Hide Markup Tools (⇧⌘A)" : "Show Markup Tools (⇧⌘A)") { model.toggleRail() } label: {
                        RailSymbol(name: model.railOpen ? "chevron.up" : Tool.railSymbol).contentTransition(.symbolEffect(.replace))
                    }
                }
                if model.railOpen {
                    /* the tools one piece, their chosen glass one shape moving between them as the selection bar's kind
                       does, on the sidebar switch's spring; fading in from none chosen and out to none */
                    piece("tools") {
                        VStack(spacing: 0) {
                            ForEach(Tool.allCases) { t in
                                RailPart(help: t.title, chosen: model.tool == t, drawsChosen: false) { model.chooseTool(model.tool == t ? nil : t) } label: { icon(t) }
                                    .modifier(ChosenGuide(on: model.tool == t))
                            }
                        }
                        /* the chosen glass marks the chosen tool, its settings' rail beside it or not */
                        .background(alignment: .top) {
                            ChosenGlass().frame(width: chrome.size - 4, height: chrome.size - 4).frame(width: chrome.size, height: chrome.size)
                                .offset(y: CGFloat(glassAt) * chrome.size)
                                .opacity(model.tool == nil ? 0 : 1)
                                .animation(.easeOut(duration: 0.15 * MarkBar.slow), value: model.tool == nil)
                                .allowsHitTesting(false)
                        }
                        .onAppear { glassAt = model.tool.flatMap { Tool.allCases.firstIndex(of: $0) } ?? 0 }
                        .onChange(of: model.tool) { was, t in
                            guard let t, let i = Tool.allCases.firstIndex(of: t) else { return }   // to none: it fades where it is
                            if was == nil { var x = Transaction(); x.disablesAnimations = true; withTransaction(x) { glassAt = i } }   // from none: there at once, fading in
                            else { withAnimation(.spring(duration: 0.3 * MarkBar.slow, bounce: 0.2)) { glassAt = i } }   // tool to tool: it slides
                        }
                    }
                    if let tool = model.tool {
                        /* the line between the tools and their colours, as the selection bar's between its colours and
                           its kinds, its measures turned upright: 16 long, 4 after the tools, 6 before the colours */
                        piece("line") { Divider().frame(width: m.line).frame(width: chrome.size).padding(.top, 4).padding(.bottom, 6) }
                        /* the chosen tool's own colours (the pen's six, black among them), its own colour ringed */
                        ForEach(tool.tones, id: \.self) { t in
                            piece("tone-" + t.rawValue) {
                                RailPart(help: t.title, height: chrome.size - 6) { model.setStyle(tool) { $0.tone = t } } label: { ToneDot(tone: t, chosen: model.style(tool).tone == t, pen: tool != .note) }
                            }
                        }
                    }
                }
            }
            /* the chosen tool's settings, a second upright rail beside the first, its middle level with the tool's
               icon; 10 apart, past the container's 8, so the two glasses never run together */
            .overlay(alignment: Alignment(horizontal: .leading, vertical: .chosenTool)) {
                if model.railOpen, let tool = model.tool, tool.hasSettings {
                    ToolSettings(model: model, tool: tool)
                        .clipShape(Capsule())   // what comes or goes covered by the glass's edge as it grows or closes, never outside it
                        .glassEffect((cardGlass ?? .regular).interactive(), in: Capsule())
                        .glassEffectID("settings", in: glass)
                        .alignmentGuide(.chosenTool) { $0[VerticalAlignment.center] }
                        .offset(x: -(chrome.size + 10))   // an alignment guide on.leading is not honoured here: moved by its width
                }
            }
        }
    }
    @Environment(\.cardGlass) private var cardGlass
    /// A tool's icon on the rail: the pen's scribble and the shape tool's shape at their width's weight (S5).
    private func icon(_ t: Tool) -> some View {
        let s = model.style(t)
        let name = t.symbol
        // a new shape or width shown by a cross-fade, its ease-out of the default length, 0.35 s
        return RailSymbol(name: name, weight: t == .draw || t == .area ? ToolStyle.weights[s.width] : nil).contentTransition(.opacity).animation(.easeOut.speed(1 / MarkBar.slow), value: name + "\(s.width)")
    }
    /// A piece of the rail: its own glass, named for the morph, joined to the rest.
    private func piece<C: View>(_ id: String, @ViewBuilder _ content: () -> C) -> some View {
        content().glassPiece(id, joined: "rail", in: glass)
    }
}

extension View {
    /// A piece of Proof's joined glass, the one way its groups of controls are built: its own glass, Proof's
    /// (\.cardGlass), answering the pointer, named for the morph and joined by the system to the group's other pieces
    /// (glassEffectUnion) inside a GlassEffectContainer. The tools rail and the zoom group are built of these.
    func glassPiece(_ id: String, joined group: String, in namespace: Namespace.ID) -> some View {
        modifier(GlassPiece(id: id, group: group, namespace: namespace))
    }
}
private struct GlassPiece: ViewModifier {
    let id: String, group: String, namespace: Namespace.ID
    @Environment(\.cardGlass) private var glass
    func body(content: Content) -> some View {
        content.glassEffect((glass ?? .regular).interactive(), in: Capsule())
            .glassEffectID(id, in: namespace)
            .glassEffectUnion(id: group, namespace: namespace)
    }
}

/// A symbol as the selection bar draws its kinds.
struct RailSymbol: View {
    let name: String
    var weight: Font.Weight? = nil   // a weight of its own: a tool's width shown on its icon (S5)
    @Environment(\.chrome) private var chrome   // the window's 15 regular, as the Mac's toolbars; else the bar's 13 semibold
    var body: some View {
        Image(systemName: name).font(chrome.symbol.map { .system(size: $0, weight: weight ?? .regular) } ?? .system(size: MarkBar.metrics.symbol, weight: weight ?? MarkBar.metrics.weight)).foregroundStyle(.primary)
    }
}

/// Where the chosen tool's middle lies on the rail: its settings' rail is centred on it (R5).
extension VerticalAlignment {
    private enum ChosenTool: AlignmentID { static func defaultValue(in d: ViewDimensions) -> CGFloat { d[.top] } }
    static let chosenTool = VerticalAlignment(ChosenTool.self)
}
/// The chosen tool's middle given as the rail's chosenTool guide; the other tools give none.
private struct ChosenGuide: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.alignmentGuide(.chosenTool) { $0[VerticalAlignment.center] } } else { content }
    }
}

/// The chosen tool's settings, the second rail: the shape's shapes, then the width as three lines (thin, medium,
/// thick), then for a rectangle or an oval its fill, the outline alone or tinted inside. The pen has the width alone;
/// the symbol its five symbols. Each part 30 tall as the colours are, the chosen one on the chosen glass.
struct ToolSettings: View {
    @ObservedObject var model: SidebarModel
    let tool: Tool
    @Environment(\.chrome) private var chrome
    var body: some View {
        let s = model.style(tool), h = chrome.size - 6
        VStack(spacing: 0) {
            if tool == .area {
                ForEach(ShapeKind.allCases) { k in
                    // in the glass's motion, as a tool changes: the fill's two go and come, the rail closing up round them
                    RailPart(help: k.title, chosen: s.shape == k, height: h) { withAnimation(SidebarModel.glassMotion) { model.setStyle(tool) { $0.shape = k } } } label: { RailSymbol(name: k.symbol) }
                }
                line
            }
            if tool == .symbol {
                ForEach(SymbolKind.allCases) { k in
                    RailPart(help: k.title, chosen: s.symbol == k, height: h) { model.setStyle(tool) { $0.symbol = k } } label: { RailSymbol(name: k.symbol) }
                }
            }
            if tool != .symbol { ForEach(ToolStyle.widths.indices, id: \.self) { w in
                RailPart(help: Self.widthTitle[w], chosen: s.width == w, height: h) { model.setStyle(tool) { $0.width = w } } label: {
                    Capsule().fill(Color(nsColor: .labelColor)).frame(width: 16, height: [1, 2, 3.5][w])   // .primary drew grey on the glass, the symbols black
                }
            } }
            if tool == .area, s.shape.fills {
                line
                RailPart(help: LocalizedStringResource("No Fill", comment: "A shape's fill: its outline alone"), chosen: !s.fill, height: h) { model.setStyle(tool) { $0.fill = false } } label: { RailSymbol(name: s.shape.symbol) }
                RailPart(help: LocalizedStringResource("Tinted", comment: "A shape's fill: its colour's tint inside"), chosen: s.fill, height: h) { model.setStyle(tool) { $0.fill = true } } label: {
                    ZStack {
                        Image(systemName: s.shape.symbol + ".fill").font(.system(size: chrome.symbol ?? MarkBar.metrics.symbol)).foregroundStyle(Color(nsColor: s.tone.color).opacity(0.6))
                        RailSymbol(name: s.shape.symbol)
                    }
                }
            }
        }
        .padding(.vertical, 3)
    }
    private var line: some View { Divider().frame(width: MarkBar.metrics.line).frame(width: chrome.size).padding(.vertical, 5) }
    static let widthTitle: [LocalizedStringResource] = [
        LocalizedStringResource("Thin", comment: "A line's width"), LocalizedStringResource("Medium", comment: "A line's width"), LocalizedStringResource("Thick", comment: "A line's width"),
    ]
}

/// One of the rail's parts: the bar's height turned on its side, 30 wide and 28 tall (a colour 26), a plain button
/// drawing its own state as the bar's parts do (BarFill).
struct RailPart<Label: View>: View {
    let help: LocalizedStringResource
    var chosen = false
    var height: CGFloat? = nil   // the part's height; none, the place's button size (Chrome)
    var drawsChosen = true   // false where one chosen ground moves behind the parts (the tools)
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var over = false
    @Environment(\.chrome) private var chrome
    var body: some View {
        Button(action: action) { label().frame(width: chrome.size, height: height ?? chrome.size).contentShape(Rectangle()) }
            .buttonStyle(BarFill(over: over, chosen: chosen && drawsChosen))
            .onHover { over = $0 }
            .help(Text(help))
            .accessibilityLabel(String(localized: help).replacingOccurrences(of: #"\s*\(.*\)$"#, with: "", options: .regularExpression))
            .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

// ---------- the reader's tools ----------

extension Reader {
    /// A tool chosen, or none: the selection put away, the pointer the tool's. None on a build.
    func setTool(_ t: Tool?) {
        let t = canMark ? t : nil
        pdf.tool = t
        if t != nil { pdf.clearSelection(); updateBar(); unpick() }
        pickLater?.cancel(); pickLater = nil; inkGroup = nil
        (t?.cursor ?? .arrow).set()
        onTool?(t)
    }
    /// The mouse down with a tool: a note or a text placed where it went down, its editor open; a drawing or an area
    /// followed until the mouse is let go.
    func toolDown(_ e: NSEvent) {
        unpick()   // the picked one put down (the pen's press never reaches picking)
        let p = pdf.convert(e.locationInWindow, from: nil)
        guard let tool = pdf.tool, let page = pdf.page(for: p, nearest: true) else { return }
        let at = pdf.convert(p, to: page), tone = tool.style.tone
        switch tool {
        case .note: let n = Drawn.note(at: at, tone); place(n, on: page, open: false); openPicked(n, on: page)   // its popover, to write in
        case .text: let t = Drawn.text(at: at, tone, face: tool.style.face); place(t, on: page, open: false); typeText(t, on: page)   // typed on the page
        case .draw, .area: follow(e, tool, from: at, on: page)
        case .symbol: let y = Drawn.symbol(tool.style.symbol, at: at, tone.pen); place(y, on: page, open: false); pick(y, on: page)   // its bar at once, as a shape's
        }
    }
    /// The colour the tools use: the chosen tool's own (each tool keeps its own); with none chosen, the marks' last.
    var toolTone: Tone { pdf.tool?.style.tone ?? Tone.last }

    private func follow(_ e: NSEvent, _ tool: Tool, from start: CGPoint, on page: PDFPage) {
        var pts = [start]
        let style = tool.style, width = style.line * pdf.scaleFactor
        func onSketch(_ q: CGPoint) -> CGPoint { sketch.convert(pdf.convert(q, from: page), from: pdf) }
        while let ev = pdf.window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let q = pdf.convert(pdf.convert(ev.locationInWindow, from: nil), to: page)
            if tool == .draw { pts.append(q) } else { pts = [start, q] }
            let path: CGPath
            if tool == .draw { let m = CGMutablePath(); m.addLines(between: pts.map(onSketch)); path = m }
            else { path = Drawn.sketch(style.shape, onSketch(start), onSketch(q), width: width) }
            sketch.show(path, colour: style.tone.pen, width: width)
            if ev.type == .leftMouseUp { break }
        }
        sketch.show(nil, colour: .clear, width: 0)
        if tool != .draw {
            guard let made = Drawn.shape(style.shape, start, pts.last ?? start, style) else { return }
            place(made, on: page, open: false); pick(made, on: page)   // its bar at once
            return
        }
        // a drawing is what is written without stopping: a stroke begun within the pen's rest of the last one, near it
        // and in its colour and width, is one more path of it, a step of the undo of its own
        let made: PDFAnnotation
        if let (g, gp, ended) = inkGroup, gp === page, g.page === page, e.timestamp - ended <= Drawn.rest, pts.count > 1,
           Drawn.near(g, pts), Marks.tone(g) == style.tone, g.border?.lineWidth == style.line {
            let was = Geometry(g)
            Drawn.join(g, pts, width: style.line)
            changed(g, on: page, from: was, name: Drawn.addName(g))
            made = g
        } else {
            guard let ink = Drawn.ink(pts, style.tone, width: style.line) else { return }
            place(ink, on: page, open: false)
            made = ink
        }
        inkGroup = (made, page, ProcessInfo.processInfo.systemUptime)   // the clock events are stamped by
        // the drawing picked only when the pen rests, as a word is written in strokes; the next stroke begun sooner
        // cancels it (Selected.swift, pickDown)
        let later = DispatchWorkItem { [weak self] in self?.pickLater = nil; if made.page === page { self?.pick(made, on: page) } }
        pickLater = later
        DispatchQueue.main.asyncAfter(deadline: .now() + Drawn.rest, execute: later)
    }
    /// A made thing put on its page, a step of the undo; a note's or a text's editor opened on it.
    func place(_ a: PDFAnnotation, on page: PDFPage, open: Bool) {
        add([(a, page)], name: Drawn.addName(a))
        if a.type == "Text" { notesMade.insert(ObjectIdentifier(a)) }
        if open { openNote(a, on: page) }
    }
    /// A text left with no words when its editor closes, or a sticky note placed while the file is open and closed with
    /// none, taken away: a mark that says nothing. An empty note already in the file is left as it is (as Acrobat
    /// does).
    func noteClosed(_ a: PDFAnnotation, on page: PDFPage) {
        // picked to show its popover (a click, Selected.swift): put down with it, unless its popover opened again or
        // the mouse is moving it
        if let (m, _) = pickedMark, m === a, !pickBar.isShown, (notePopover?.contentViewController as? NoteEditor)?.mark !== a, NSEvent.pressedMouseButtons == 0 { unpick() }
        let away = noteMoving === a || (notePopover?.contentViewController as? NoteEditor)?.mark === a   // only out of the way, or open again
        guard a.type == "FreeText" || (notesMade.contains(ObjectIdentifier(a)) && !away), (a.contents ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, a.page === page else { return }
        page.removeAnnotation(a)
        marksChanged()
    }
}

// ---------- a sticky note, Proof's card at a fixed size on the page ----------

/// A sticky note as Proof draws it: a card with a band across its top and two lines, the rail's note.text in B's way
/// (the note's colour inside, its pen for the outline, the band and the lines), one sign for every note, what a mark
/// means being the Mark tool's to come. D2 of prototype/proof-note-symbol-compare.html: note.text's own proportions,
/// measured at 200 points, ink 15 by 13.8 on the square of 20, the band a quarter of it, the lines' middles at 47% and
/// 69%. 16 points at its box's top left, growing with the page as in Preview and Zotero. PDFKit saves this drawing as
/// the note's picture, which Preview draws: from 2026-12-02 (c745bfc6) Proof drew PDFKit's icon the same size on the
/// screen, and the picture came out shrunk into a corner. The box is not the card's measure: PDFKit reads every note
/// back 24 points square, its top left kept. A note under another of the PDF's signs (Comment, Help, Key, another app's
/// or Proof's before) is PDFKit's to draw, in its box.
final class StickyNote: PDFAnnotation {
    static let size: CGFloat = 16   // on the page, in points
    /// Proof's card: a note under the PDF's Note sign.
    private var card: Bool { iconType == .note }
    /// Where it is drawn on its page: the card at its box's top left, or another sign's box.
    var shown: CGRect {
        guard card else { return bounds }
        let s = min(Self.size, bounds.width, bounds.height)
        return CGRect(x: bounds.minX, y: bounds.maxY - s, width: s, height: s)
    }
    override func draw(with box: PDFDisplayBox, in context: CGContext) {
        guard card else { super.draw(with: box, in: context); return }
        guard shouldDisplay else { return }
        let r = shown, k = r.width / 20, pen = Marks.tone(self).pen.cgColor
        context.saveGState()
        context.translateBy(x: r.minX, y: r.maxY); context.scaleBy(x: k, y: -k)   // the prototype's square of 20, downward
        let sheet = CGPath(roundedRect: CGRect(x: 3.15, y: 3.75, width: 13.7, height: 12.5), cornerWidth: 2.3, cornerHeight: 2.3, transform: nil)
        context.setLineWidth(1.3); context.setLineCap(.round); context.setLineJoin(.round)
        context.setStrokeColor(pen); context.setFillColor(color.cgColor)
        context.addPath(sheet); context.drawPath(using: .fillStroke)
        context.saveGState(); context.addPath(sheet); context.clip()
        context.setFillColor(pen); context.fill(CGRect(x: 0, y: 0, width: 20, height: 6.76))   // the band
        context.restoreGState()
        context.move(to: CGPoint(x: 6.66, y: 9.55)); context.addLine(to: CGPoint(x: 13.27, y: 9.55))
        context.move(to: CGPoint(x: 6.66, y: 12.57)); context.addLine(to: CGPoint(x: 10.95, y: 12.57))
        context.strokePath()
        context.restoreGState()
    }
    /// Proof's own notes saved with the shrunk picture drawn again, so the file's picture is the card: a colour set has
    /// PDFKit draw a note's picture again, a date alone does not. The date moves to now, so a note is mended once, and
    /// a card made since is never written on opening. Whether any was.
    static func mend(_ doc: PDFDocument) -> Bool {
        let iso = ISO8601DateFormatter()
        guard let from = iso.date(from: "2026-12-02T08:09:04Z"), let until = iso.date(from: "2026-12-03T14:50:00Z") else { return false }
        var any = false
        for i in 0..<doc.pageCount {
            for a in doc.page(at: i)?.annotations ?? [] where a is StickyNote && a.iconType == .note && a.userName == Marks.author {
                guard let d = a.modificationDate, d > from, d < until else { continue }
                a.color = a.color; a.modificationDate = Date(); any = true
            }
        }
        return any
    }
}

// ---------- typed text, drawn as its letters' outlines ----------

/// The one line rule for a text, wherever it is laid out (on the page, in its editor, measured for its box): every line
/// 1.2 times its size, Helvetica's own line, with the baseline where the capitals' middle is the line's middle. A
/// font's own lines differ: Hiragino and Klee carry a gap of half their size, all of it below the letters (150 at 100
/// points, the letters at the line's top, a caret reaching far below them), and Chalkboard a tall ascent (113 at 100),
/// room above the letters; the capitals' and the kana's middles all lie 33 to 38 above the baseline, so one rule
/// centres every face.
final class TextLines: NSObject, NSLayoutManagerDelegate {
    nonisolated(unsafe) static let shared = TextLines()
    /// A line's height and its baseline from its top, for a font.
    static func line(_ f: NSFont) -> (height: CGFloat, baseline: CGFloat) {
        let h = f.pointSize * 1.2
        return (h, h / 2 + f.capHeight / 2)
    }
    func layoutManager(_ layoutManager: NSLayoutManager, shouldSetLineFragmentRect lineFragmentRect: UnsafeMutablePointer<NSRect>,
                       lineFragmentUsedRect: UnsafeMutablePointer<NSRect>, baselineOffset: UnsafeMutablePointer<CGFloat>,
                       in textContainer: NSTextContainer, forGlyphRange glyphRange: NSRange) -> Bool {
        guard let s = layoutManager.textStorage, s.length > 0 else { return false }
        let at = min(layoutManager.characterIndexForGlyph(at: glyphRange.location), s.length - 1)
        // the line's first letter's font: a fallback letter's is the same size, its capitals a few hundredths taller
        let l = Self.line(s.attribute(.font, at: at, effectiveRange: nil) as? NSFont ?? Drawn.font)
        lineFragmentRect.pointee.size.height = l.height
        lineFragmentUsedRect.pointee.size.height = l.height
        baselineOffset.pointee = l.baseline
        return true
    }
    /// The room a text's words take at a width, laid out by the rule.
    static func size(_ words: String, _ font: NSFont, width: CGFloat) -> CGSize {
        let storage = NSTextStorage(string: words, attributes: [.font: font])
        let layout = NSLayoutManager(), room = NSTextContainer(size: NSSize(width: width, height: .greatestFiniteMagnitude))
        room.lineFragmentPadding = 0
        layout.delegate = shared
        layout.addTextContainer(room); storage.addLayoutManager(layout)
        layout.ensureLayout(for: room)
        return layout.usedRect(for: room).size
    }
}

/// Text typed on the page, drawn by Proof as its letters' outlines rather than by PDFKit in a font. PDFKit saves a
/// text's picture with its font embedded, and on macOS 27 writes that font's stream with no length, whatever the font.
/// Drawn as outlines, the picture holds no font and saves clean; the words stay in the annotation's contents and its
/// font in its appearance string, for a reader that draws them itself. Laid out as its editor lays them out (TypedText,
/// in Selected.swift): TextKit, 4 points in across and 3 down, wrapped to the box. PDFKit draws on a queue of its own
/// as well as the main thread, and TextKit first started there locked the two: its start posts a notification the main
/// thread must answer while it waits on that start. So TextKit is started once on the main thread before a document is
/// read (ProofAnnotations). Core Text instead spaces lines its own way, the editor's lines and the picture's apart. A
/// text with a fill or a border (another app's) is left to PDFKit.
final class PageText: PDFAnnotation {
    /// Plain words, as Proof writes them: no fill, no border.
    private var plain: Bool { color.cgColor.alpha == 0 && (border?.lineWidth ?? 0) == 0 }   // read back, a clear colour has no components: alphaComponent would fail
    override func draw(with box: PDFDisplayBox, in context: CGContext) {
        guard plain else { super.draw(with: box, in: context); return }
        guard shouldDisplay, let words = contents, !words.isEmpty else { return }
        Self.draw(words, TextFace.drawn(self), alignment: alignment, width: bounds.width - 8, at: CGPoint(x: bounds.minX + 4, y: bounds.maxY - 3),
                  colour: (fontColor ?? .black).cgColor, in: context)
    }
    /// Words laid out by the line rule (TextLines) at a width and drawn as their letters' outlines from a top left (y
    /// up): each letter in the font TextKit gave it (a face's partner for a letter its Latin font lacks), Klee's
    /// thickened.
    static func draw(_ words: String, _ font: NSFont, alignment: NSTextAlignment = .left, width: CGFloat, at origin: CGPoint, colour: CGColor, in context: CGContext) {
        let style = NSMutableParagraphStyle(); style.alignment = alignment
        let storage = NSTextStorage(string: words, attributes: [.font: font, .paragraphStyle: style])
        let layout = NSLayoutManager(), room = NSTextContainer(size: NSSize(width: max(1, width), height: .greatestFiniteMagnitude))
        room.lineFragmentPadding = 0
        layout.delegate = TextLines.shared
        layout.addTextContainer(room); storage.addLayoutManager(layout)
        let plain = CGMutablePath(), thick = CGMutablePath()
        layout.enumerateLineFragments(forGlyphRange: layout.glyphRange(for: room)) { line, _, _, range, _ in
            for g in range.location..<NSMaxRange(range) where !layout.propertyForGlyph(at: g).contains(.null) {
                let at = layout.location(forGlyphAt: g)
                guard let f = storage.attribute(.font, at: layout.characterIndexForGlyph(at: g), effectiveRange: nil) as? NSFont,
                      let path = CTFontCreatePathForGlyph(f, layout.cgGlyph(at: g), nil) else { continue }
                let place = CGAffineTransform(translationX: origin.x + line.minX + at.x, y: origin.y - line.minY - at.y)
                (TextFace.thickened(f) ? thick : plain).addPath(path, transform: place)
            }
        }
        context.saveGState()
        context.setFillColor(colour)
        context.addPath(plain); context.fillPath()
        if !thick.isEmpty {
            context.setStrokeColor(colour); context.setLineWidth(font.pointSize * TextFace.thickening); context.setLineJoin(.round)
            context.addPath(thick); context.drawPath(using: .fillStroke)
        }
        context.restoreGState()
    }
}

extension PageText {
    /// Each text's font and colour read back from the file. PDFKit writes them (the appearance string, /DA) as a name,
    /// its spaces escaped twice, where the standard wants a string, and reading the file again drops the entry: every
    /// text came back black at 12 points. Core Graphics' parser keeps the entry, so it is read there, a text matched by
    /// its box. A system font named there comes back as Helvetica.
    static func readStyles(_ doc: PDFDocument, from url: URL) {
        let texts = (0..<doc.pageCount).map { doc.page(at: $0)?.annotations.compactMap { $0 as? PageText } ?? [] }
        guard texts.contains(where: { !$0.isEmpty }), let file = CGPDFDocument(url as CFURL) else { return }
        for (i, mine) in texts.enumerated() where !mine.isEmpty {
            var annots: CGPDFArrayRef?
            guard let page = file.page(at: i + 1)?.dictionary, CGPDFDictionaryGetArray(page, "Annots", &annots), let annots else { continue }
            for j in 0..<CGPDFArrayGetCount(annots) {
                var d: CGPDFDictionaryRef?, sub: UnsafePointer<CChar>?, r: CGPDFArrayRef?
                guard CGPDFArrayGetDictionary(annots, j, &d), let d, CGPDFDictionaryGetName(d, "Subtype", &sub), let sub, String(cString: sub) == "FreeText",
                      CGPDFDictionaryGetArray(d, "Rect", &r), let r, CGPDFArrayGetCount(r) == 4, let style = appearance(d) else { continue }
                var n = [CGPDFReal](repeating: 0, count: 4)
                for k in 0..<4 { CGPDFArrayGetNumber(r, k, &n[k]) }
                let box = CGRect(x: min(n[0], n[2]), y: min(n[1], n[3]), width: abs(n[2] - n[0]), height: abs(n[3] - n[1]))
                for a in mine where abs(a.bounds.minX - box.minX) < 0.01 && abs(a.bounds.minY - box.minY) < 0.01 && abs(a.bounds.width - box.width) < 0.01 {
                    a.font = style.font; if let c = style.color { a.fontColor = c }
                }
            }
        }
    }
    /// The font and colour an appearance string names ("/Helvetica 12 Tf 0.5 0.15 0.78 rg"), from a string or from the
    /// name PDFKit writes in its place.
    private static func appearance(_ d: CGPDFDictionaryRef) -> (font: NSFont, color: NSColor?)? {
        var str: CGPDFStringRef?, name: UnsafePointer<CChar>?
        var da: String
        if CGPDFDictionaryGetString(d, "DA", &str), let str, let t = CGPDFStringCopyTextString(str) { da = t as String }
        else if CGPDFDictionaryGetName(d, "DA", &name), let name { da = String(cString: name) }
        else { return nil }
        for _ in 0..<2 where da.contains("#") { da = unescape(da) }   // PDFKit's #2320: a space escaped twice
        let w = da.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let tf = w.firstIndex(of: "Tf"), tf >= 2, let size = Double(w[tf - 1]), size > 0 else { return nil }
        let face = w[tf - 2].hasPrefix("/") ? String(w[tf - 2].dropFirst()) : w[tf - 2]
        let font = (face.hasPrefix(".") ? nil : NSFont(name: face, size: size)) ?? Drawn.font.withSize(size)
        func nums(before i: Int, _ k: Int) -> [CGFloat]? { guard i >= k else { return nil }; let v = w[(i - k)..<i].compactMap(Double.init); return v.count == k ? v.map { CGFloat($0) } : nil }
        var color: NSColor?
        // in Generic RGB, the space PDFKit writes a colour in (the yellow pen, sRGB 0.85 0.62 0, written 0.810 0.556 0.027)
        if let i = w.firstIndex(of: "rg"), let c = nums(before: i, 3) { color = NSColor(colorSpace: .genericRGB, components: [c[0], c[1], c[2], 1], count: 4) }
        else if let i = w.firstIndex(of: "g"), let c = nums(before: i, 1) { color = NSColor(white: c[0], alpha: 1) }
        else if let i = w.firstIndex(of: "k"), let c = nums(before: i, 4) { color = NSColor(deviceCyan: c[0], magenta: c[1], yellow: c[2], black: c[3], alpha: 1) }
        return (font, color)
    }
    /// A name's #xx escapes undone.
    private static func unescape(_ s: String) -> String {
        var out = [UInt8](), b = Array(s.utf8), i = 0
        while i < b.count {
            if b[i] == UInt8(ascii: "#"), i + 2 < b.count, let v = UInt8(String(bytes: b[(i + 1)...(i + 2)], encoding: .ascii) ?? "", radix: 16) { out.append(v); i += 3 }
            else { out.append(b[i]); i += 1 }
        }
        return String(decoding: out, as: UTF8.self)
    }
}

/// A document's annotations made as Proof draws them, the file's own and those made after: its sticky notes
/// StickyNotes, its texts PageTexts, its rectangles, ovals and lines ProofShapes.
final class ProofAnnotations: NSObject, PDFDocumentDelegate {
    static let shared = ProofAnnotations()
    /// Made on the main thread as the first document is read: TextKit started there, before PDFKit draws a PageText on
    /// its own queue (PageText).
    private override init() {
        let text = NSTextStorage(string: " "), layout = NSLayoutManager(), room = NSTextContainer()
        layout.addTextContainer(room); text.addLayoutManager(layout); layout.ensureLayout(for: room)
        super.init()
    }
    func `class`(forAnnotationType type: String) -> AnyClass {
        switch type {
        case "Text", "/Text": StickyNote.self
        case "FreeText", "/FreeText": PageText.self
        case "Square", "/Square", "Circle", "/Circle", "Line", "/Line": ProofShape.self
        default: PDFAnnotation.self
        }
    }
}
