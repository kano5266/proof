// Find: Proof's search, as Capsule's editor finds, rebuilt over PDFKit's own search. The field grows out of the
// header's search button (Sidebar.swift), which stays at its end and turns into its close, and stays: the words
// searched as typed, any case, accent or width; how many matches and which this is; previous and next; close. Return
// and ⇧Return go to the next and previous match, the keys staying in the field; Esc in the field hands the keys to the
// page, the field kept, so n, N, j and k work; Esc on the page, or the close button, ends the search. The matches are
// also listed in the column, a view of its own while a search is on (Results): by page, each with its line, the words
// in bold; a click goes to that match.
import AppKit
import PDFKit
import SwiftUI

// ---------- the field ----------

/// The header's search open: its field, the count, previous and next, close, on one glass, as the editor's find capsule.
struct FindField: View {
    @ObservedObject var model: SidebarModel
    @Environment(\.cardGlass) private var glass   // Proof's floating glass (Sidebar.swift, ProofGlass)
    @Environment(\.chrome) private var chrome   // the header's size (Chrome.window)
    /// The field's keys, the header's to give (PageSheets), as Capsule Slides' Ask holds its field's in the bar that stays.
    var focused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).padding(.leading, 4)
            TextField("Search", text: $model.query).textFieldStyle(.plain).focused(focused)
                .onSubmit { model.step(1) }
                .onKeyPress(.return, phases: .down) { press in
                    guard press.modifiers.contains(.shift) else { return .ignored }
                    model.step(-1); return .handled
                }
                .onExitCommand { model.leaveField() }
            if !model.query.isEmpty, model.foundCount > 0 || !model.seeking {
                (model.foundCount == 0 ? Text("No Results") : Text("\(model.foundAt + 1) of \(model.foundCount)", comment: "Search: the match shown of all found"))
                    .font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1).fixedSize()
                FindPart(symbol: "chevron.up", help: "Previous (⇧Return, N)") { model.step(-1) }.disabled(model.foundCount == 0)
                FindPart(symbol: "chevron.down", help: "Next (Return, n)") { model.step(1) }.disabled(model.foundCount == 0)
            }
        }
        .padding(.leading, 10).padding(.trailing, 2)
        .frame(width: 300 - chrome.size, height: chrome.size)   // with the button at its end, 300 in all
        .contentShape(Capsule())
        .onTapGesture { focused.wrappedValue = true }
        /* the button's glass, joined to it (Sidebar.swift): one glass, interactive as the button's, since joined glass
           is one kind */
        .glassEffect((glass ?? .regular).interactive(), in: Capsule())
    }
}

/// A small round part of the field, its own hover and press as the selection bar's parts (BarFill).
struct FindPart: View {
    let symbol: String, help: LocalizedStringResource
    let action: () -> Void
    @State private var over = false
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).frame(width: 22, height: 22)
                .foregroundStyle(enabled ? .primary : .tertiary)
                .background(Circle().fill(Color.primary.opacity(over && enabled ? 0.09 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain).help(Text(help)).onHover { over = $0 }
    }
}

// ---------- the results, in the column ----------

/// A search's matches as the column lists them: by page, each with its line.
enum ResultRow { case page(Int), match(Int, NSAttributedString) }

/// The matches of the search, a view of the column of its own: each page's matches under it, each with its line of
/// text, the words found in bold; a click or Return goes to that match, and the match gone to is chosen here.
final class ResultList: NSTableView, NSTableViewDataSource, NSTableViewDelegate {
    private(set) var rows: [ResultRow] = []
    var onPick: ((Int) -> Void)?
    var onLeave: (() -> Void)?
    var count: Int { rows.reduce(0) { if case .match = $1 { return $0 + 1 }; return $0 } }
    /// No more rows than this: a search for "the" in a book does not list ten thousand lines.
    static let most = 500

    func setUp() {
        let column = NSTableColumn(identifier: .init("result")); column.resizingMask = .autoresizingMask
        addTableColumn(column)
        headerView = nil
        style = .sourceList
        // on the column's glass, as Contents and Pages: page headers that float drew a ground of their own under the
        // list
        floatsGroupRows = false; backgroundColor = .clear
        selectionHighlightStyle = .none   // the match gone to on the frame's glass (GlassRowView)
        usesAutomaticRowHeights = true
        dataSource = self; delegate = self
        target = self; action = #selector(clicked)
    }
    /// The matches listed again: each with its whole line, as PDFKit reads it, the words found in bold.
    func reload(_ matches: [PDFSelection], in doc: PDFDocument?) {
        rows = []
        var page = -1
        for (i, m) in matches.prefix(ResultList.most).enumerated() {
            guard let p = m.pages.first, let n = doc?.index(for: p) else { continue }
            if n != page { rows.append(.page(n + 1)); page = n }
            rows.append(.match(i, ResultList.line(of: m, on: p)))
        }
        reloadData()
    }
    private static func line(of m: PDFSelection, on p: PDFPage) -> NSAttributedString {
        let words = m.string ?? ""
        // a selection of its own, the match added to it, stretched to its line: a copy of the match shares it, and
        // stretching the copy stretched the match on the page
        guard let doc = p.document else { return NSAttributedString(string: words) }
        let whole = PDFSelection(document: doc); whole.add(m)
        whole.extendForLineBoundaries()
        let text = (whole.string ?? words).replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        let out = NSMutableAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.labelColor])
        let r = (text as NSString).range(of: words, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive])
        if r.location != NSNotFound { out.addAttribute(.font, value: NSFont.systemFont(ofSize: 12, weight: .bold), range: r) }
        return out
    }
    func numberOfRows(in t: NSTableView) -> Int { rows.count }
    func tableView(_ t: NSTableView, rowViewForRow r: Int) -> NSTableRowView? { GlassRowView() }
    func tableView(_ t: NSTableView, isGroupRow r: Int) -> Bool { if case .page = rows[r] { return true }; return false }
    func tableView(_ t: NSTableView, shouldSelectRow r: Int) -> Bool { !self.tableView(t, isGroupRow: r) }
    func tableView(_ t: NSTableView, viewFor column: NSTableColumn?, row r: Int) -> NSView? {
        switch rows[r] {
        case .page(let n):
            let id = NSUserInterfaceItemIdentifier("resultPage")
            let c = t.makeView(withIdentifier: id, owner: nil) as? NSTableCellView ?? {
                let c = NSTableCellView(); c.identifier = id
                let l = NSTextField(labelWithString: ""); l.translatesAutoresizingMaskIntoConstraints = false; c.addSubview(l); c.textField = l
                NSLayoutConstraint.activate([l.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 2), l.centerYAnchor.constraint(equalTo: c.centerYAnchor)])
                return c
            }()
            c.textField?.stringValue = String(localized: "Page \(n)"); c.textField?.font = .systemFont(ofSize: 12, weight: .semibold); c.textField?.textColor = .secondaryLabelColor
            return c
        case .match(_, let line):
            let id = NSUserInterfaceItemIdentifier("result")
            let c = t.makeView(withIdentifier: id, owner: nil) as? ResultCell ?? { let c = ResultCell(); c.identifier = id; return c }()
            c.show(line, width: (column?.width ?? t.bounds.width) - 14)   // the cell less the line's 8 and 6 (- 20 wrapped 6 early)
            return c
        }
    }
    @objc func clicked() { guard clickedRow >= 0, case .match(let i, _) = rows[clickedRow] else { return }; onPick?(i) }
    /// The row of the match gone to, chosen without going there.
    func choose(_ i: Int) {
        guard let r = rows.firstIndex(where: { if case .match(let j, _) = $0 { return j == i }; return false }) else { deselectAll(nil); return }
        selectRowIndexes([r], byExtendingSelection: false); scrollRowToVisible(r)
    }
    private func move(_ by: Int) {
        var r = selectedRow
        repeat { r += by } while r >= 0 && r < rows.count && tableView(self, isGroupRow: r)
        guard r >= 0, r < rows.count else { return }
        selectRowIndexes([r], byExtendingSelection: false); scrollRowToVisible(r)
    }
    override func keyDown(with e: NSEvent) {
        let mods = e.modifierFlags.intersection([.command, .control, .option])
        guard mods.isEmpty, let k = e.charactersIgnoringModifiers, VimKeys.on || k == "\r" || k == "\u{1b}" else { super.keyDown(with: e); return }
        switch k {
        case "j": move(1)
        case "k": move(-1)
        case "\r": if selectedRow >= 0, case .match(let i, _) = rows[selectedRow] { onPick?(i) }
        case "\u{1b}": onLeave?()
        default: super.keyDown(with: e)
        }
    }
}

/// A match's row: its line, two lines at most, the words found in bold. A label of its own, not the cell's text field,
/// which a source list's rows restyle whole (the chosen row's all bold, the others' bold lost).
final class ResultCell: NSTableCellView {
    private let line = NSTextField(wrappingLabelWithString: "")
    init() {
        super.init(frame: .zero)
        line.maximumNumberOfLines = 2; line.lineBreakMode = .byWordWrapping; line.cell?.truncatesLastVisibleLine = true
        line.isSelectable = false; line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8), line.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            line.topAnchor.constraint(equalTo: topAnchor, constant: 6), line.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6)
        ])
    }
    required init?(coder: NSCoder) { fatalError("made in code") }
    func show(_ text: NSAttributedString, width: CGFloat) { line.attributedStringValue = text; line.preferredMaxLayoutWidth = max(60, width) }
}
