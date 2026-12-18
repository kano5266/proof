// the MCP server "proof" for the agent of a PDF's Chat, one address a chat. It adds only what the person sees and can
// undo: highlights and underlines signed Agent, and their notes. It never changes what is the person's, never moves the
// view, and reaches nothing past this PDF.
import AppKit
import PDFKit
import ProofCore

@MainActor enum ProofTools {
    static let author = "Agent"
    /// by the chat's name in the address
    private static var pdfs: [String: String] = [:]
    /// for a turn's foot's Undo, as well as each mark's own step of ⌘Z; `turn`, each chat's turn under way
    static var added: [UUID: [(PDFAnnotation, PDFPage)]] = [:]
    static var turn: [String: UUID] = [:]

    static let server = ToolServer(name: "proof", title: "Proof", port: 23123, instructions: instructions, tools: tools) { chat, tool, args in
        await ProofTools.call(chat, tool, args)
    }
    static func address(chat: String, pdf: URL) -> String {
        pdfs[chat] = pdf.standardizedFileURL.path
        return server.address(for: chat)
    }

    private static let instructions = "Proof's view of the PDF the reader has open, and the marks they see on it. Use get_view to know which page they are on and what they selected, read_pages to read its text (the text your citations are found in) and see_page to see a page's figures and tables, list_marks before adding any, find_text to check a quote before citing it (Proof finds your citations with the same text), add_mark to highlight or underline a quote when asked. Your marks are signed Agent; the reader's own are never yours to change."
    private static let page: [String: Any] = ["type": "integer", "minimum": 1, "description": "A page's number, from 1."]
    private static let quote: [String: Any] = ["type": "string", "description": "The words, as they are in the PDF: a short phrase. Case, accents, spaces, hyphens and ligatures do not count."]
    private static let markID: [String: Any] = ["type": "string", "description": "A mark's id, as list_marks or add_mark gives it."]
    private static let tools: [[String: Any]] = [
        ToolServer.tool("get_view", "Where the reader is", "The PDF's file name and number of pages, the page in view, and the text the reader has selected with its page (none when nothing is selected). Use it for 'this page', 'this paragraph', 'what I selected'."),
        ToolServer.tool("list_marks", "The marks", "Every highlight, underline, note and drawing on the PDF, in reading order: its id, kind, colour, page, the words it covers, its note, its author and date. The reader's marks and yours alike; only yours may be changed.", ["page": page]),
        ToolServer.tool("find_text", "Where words are", "Each place the words are in the PDF, with its page and the words just before and after it, as Proof reads the text (the text your citations are found in). Use it to check a quote before you cite it, and to tell places apart before add_mark.", ["text": quote, "page": page], required: ["text"]),
        ToolServer.tool("get_outline", "The sections", "The PDF's outline: each section's title, depth and page. Empty when the PDF has none."),
        ToolServer.tool("add_mark", "Mark a quote", "A highlight or an underline on the quoted words, signed Agent, seen at once by the reader. Give before or after (a few words just before or after the quote, as find_text shows them) when the words are in more than one place: then nothing is marked and the places are returned. At most 30 marks a turn.",
                        ["quote": quote,
                         "before": ["type": "string", "description": "A few words just before the quote, to say which place."],
                         "after": ["type": "string", "description": "A few words just after the quote, to say which place."],
                         "page": page,
                         "kind": ["type": "string", "enum": ["highlight", "underline"]],
                         "colour": ["type": "string", "enum": Tone.allCases.map(\.rawValue)],
                         "note": ["type": "string", "description": "A note on the mark, shown when the reader clicks it."]],
                        required: ["quote", "kind", "colour"], reads: false),
        ToolServer.tool("note_mark", "Note on a mark", "The note of one of your marks, written or replaced; an empty text removes it.", ["mark": markID, "text": ["type": "string"]], required: ["mark", "text"], reads: false),
        ToolServer.tool("remove_mark", "Remove a mark", "One of your marks taken away. The reader's own marks cannot be.", ["mark": markID], required: ["mark"], reads: false),
    ] + PageTools.tools()

   // ---------- the calls ----------

    private static func call(_ chat: String, _ tool: String, _ args: [String: Any]) async -> [String: Any] {
        guard let path = pdfs[chat], let app = NSApp.delegate as? App, let w = app.readers[path], let doc = w.reader.pdf.document else {
            return ToolServer.text("The PDF is not open in Proof now.", bad: true)
        }
        let r = w.reader, n = { (k: String) in (args[k] as? NSNumber)?.intValue }
        if let answer = PageTools.call(tool, args, doc) { return answer }
        if let p = n("page"), p < 1 || p > doc.pageCount { return ToolServer.text("Page \(p) is not in this PDF, which has \(doc.pageCount).", bad: true) }
        switch tool {
        case "get_view":
            var view: [String: Any] = ["pdf": r.url.lastPathComponent, "pages": doc.pageCount, "page_in_view": r.pdf.shownPage?.0 ?? 1]
            if let sel = r.pdf.currentSelection, let words = sel.string?.trimmingCharacters(in: .whitespacesAndNewlines), !words.isEmpty, let p = sel.pages.first {
                view["selection"] = ["text": words, "page": doc.index(for: p) + 1]
            } else { view["selection"] = NSNull() }
            return ToolServer.json(view)
        case "list_marks":
            var out: [[String: Any]] = []
            for i in 0..<doc.pageCount {
                if let only = n("page"), only != i + 1 { continue }
                guard let p = doc.page(at: i) else { continue }
                for (k, a) in Marks.onPage(p).enumerated() { out.append(describe(a, on: p, page: i + 1, index: k)) }
            }
            return ToolServer.json(["marks": out])
        case "find_text":
            guard let words = args["text"] as? String else { return ToolServer.text("Give the text.", bad: true) }
            let found = Quotes.places(words, in: doc, page: n("page"))
            if found.isEmpty { return ToolServer.text("Not found" + (n("page").map { " on page \($0)" } ?? "") + ": “\(words)”. Check the words against the PDF; a quote must be its exact words.") }
            let places = found.prefix(20).map { f -> [String: Any] in
                let (b, a) = Quotes.around(f.place, on: doc.page(at: f.page - 1)!)
                return ["page": f.page, "before": b, "after": a]
            }
            return ToolServer.json(["found": found.count, "places": Array(places)])
        case "get_outline":
            var out: [[String: Any]] = []
            func walk(_ o: PDFOutline, _ depth: Int) {
                for i in 0..<o.numberOfChildren {
                    guard let c = o.child(at: i) else { continue }
                    out.append(["title": c.label ?? "", "depth": depth, "page": c.destination?.page.map { doc.index(for: $0) + 1 } ?? NSNull()])
                    walk(c, depth + 1)
                }
            }
            if let root = doc.outlineRoot { walk(root, 1) }
            return ToolServer.json(["outline": out])
        case "add_mark":
            guard let words = args["quote"] as? String, let kind = args["kind"] as? String, let tone = Tone(rawValue: args["colour"] as? String ?? "") else {
                return ToolServer.text("Give the quote, the kind (highlight or underline) and the colour (\(Tone.allCases.map(\.rawValue).joined(separator: ", "))).", bad: true)
            }
            let id = turn[chat]
            if let id, (added[id]?.count ?? 0) >= 30 { return ToolServer.text("30 marks this turn already: no more until the reader asks again.", bad: true) }
            var found = Quotes.places(words, in: doc, page: n("page"), before: args["before"] as? String, after: args["after"] as? String)
            if found.isEmpty, n("page") != nil { found = Quotes.places(words, in: doc, before: args["before"] as? String, after: args["after"] as? String) }
            if found.isEmpty { return ToolServer.text("Not found: “\(words)”. Nothing marked. Look the words up with find_text.", bad: true) }
            if found.count > 1 {
                let places = found.prefix(10).map { f -> String in
                    let (b, a) = Quotes.around(f.place, on: doc.page(at: f.page - 1)!, 30)
                    return "page \(f.page): …\(b) [\(words)] \(a)…"
                }
                return ToolServer.text("\(found.count) places: nothing marked. Give before or after (the words around the one you mean), or its page.\n" + places.joined(separator: "\n"), bad: true)
            }
            guard let p = doc.page(at: found[0].page - 1), let sel = p.selection(for: found[0].place.range) else { return ToolServer.text("The words could not be marked.", bad: true) }
            let made = Marks.make(sel, kind == "underline" ? .underline : .highlight, tone)
            guard !made.isEmpty else { return ToolServer.text("The words could not be marked.", bad: true) }
            let mid = "agent-" + UUID().uuidString.prefix(8).lowercased()
            for (a, _) in made {
                a.userName = author
                a.setValue(mid, forAnnotationKey: .name)
                if let note = args["note"] as? String, !note.isEmpty { a.contents = note }
            }
            r.add(made, name: kind == "underline" ? String(localized: "Agent's Underline", comment: "Undo action name") : String(localized: "Agent's Highlight", comment: "Undo action name"))
            if let id { added[id, default: []] += made }
            return ToolServer.json(["marked": mid, "page": found[0].page, "words": sel.string ?? words])
        case "note_mark", "remove_mark":
            guard let mid = args["mark"] as? String else { return ToolServer.text("Give the mark's id.", bad: true) }
            let all = (0..<doc.pageCount).compactMap { doc.page(at: $0) }.flatMap { p in Marks.onPage(p).map { ($0, p) } }
            let mine = all.filter { ($0.0.value(forAnnotationKey: .name) as? String) == mid }
            guard !mine.isEmpty else { return ToolServer.text("No mark \(mid).", bad: true) }
            guard mine.allSatisfy({ $0.0.userName == author }) else { return ToolServer.text("Mark \(mid) is the reader's own: only they may change it.", bad: true) }
            if tool == "remove_mark" { r.remove(mine, name: String(localized: "Remove Agent's Mark", comment: "Undo action name")); return ToolServer.text("Removed \(mid).") }
            let text = args["text"] as? String ?? ""
            for (a, p) in mine { r.setNote(a, on: p, to: text) }
            return ToolServer.text(text.isEmpty ? "The note of \(mid) removed." : "Noted \(mid).")
        default:
            return ToolServer.text("No tool \(tool).", bad: true)
        }
    }

    /// The agent's by the id it was given, the reader's by page and place
    private static func describe(_ a: PDFAnnotation, on p: PDFPage, page: Int, index: Int) -> [String: Any] {
        let kind: String = switch a.type ?? "" {
        case "Highlight": "highlight"; case "Underline": "underline"; case "StrikeOut": "strikeout"
        case "Text": "sticky note"; case "FreeText": "text"; case "Ink": "drawing"; case "Square": "area"
        default: (a.type ?? "mark").lowercased()
        }
        var d: [String: Any] = ["id": (a.value(forAnnotationKey: .name) as? String).flatMap { $0.hasPrefix("agent-") ? $0 : nil } ?? "p\(page)-\(index + 1)",
                                "kind": kind, "colour": Marks.tone(a).rawValue, "page": page, "author": a.userName ?? ""]
        let words = Drawn.isDrawn(a) ? Drawn.quote(a, on: p) : Marks.text(a, on: p)
        if !words.isEmpty { d["words"] = words }
        if let note = a.contents, !note.isEmpty { d["note"] = note }
        if let date = a.modificationDate { d["date"] = ISO8601DateFormatter().string(from: date) }
        return d
    }
}
