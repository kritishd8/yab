import AppKit
import SwiftUI
import Observation

struct NoteClip: Equatable {
    let text: String
    let url: String?
    let title: String

    /// ProseMirror content, with the source kept as a clickable link.
    var blocks: [[String: Any]] {
        if let url, text == url, let address = URL(string: url),
           ["http", "https"].contains(address.scheme?.lowercased() ?? "") {
            let link: [String: Any] = ["type": "text", "text": title.isEmpty ? url : title,
                                       "marks": [["type": "link", "attrs": ["href": url]]]]
            return [["type": "paragraph", "content": [link]]]
        }
        let lines = text.components(separatedBy: .newlines)
        let paragraphs: [[String: Any]] = lines.map { line in
            var block: [String: Any] = ["type": "paragraph"]
            if !line.isEmpty { block["content"] = [["type": "text", "text": line]] }
            return block
        }
        var result: [[String: Any]] = paragraphs.isEmpty ? [["type": "paragraph"]] : paragraphs
        if let url, let address = URL(string: url), ["http", "https"].contains(address.scheme?.lowercased() ?? "") {
            let link: [String: Any] = ["type": "text", "text": title.isEmpty ? url : title,
                                       "marks": [["type": "link", "attrs": ["href": url]]]]
            result.append(["type": "paragraph", "content": [link]])
        }
        return [["type": "blockquote", "content": result]]
    }
}

struct NoteSlashState: Equatable {
    var x: CGFloat
    var y: CGFloat
    var labels: [String]
    var selected: Int
}

/// A note has its own tab identity. Its address is local and never loaded by a web engine.
enum NotePage {
    static func url(_ id: UUID) -> URL {
        URL(string: "yab-note://note/\(id.uuidString)")!
    }

    static func matches(_ url: URL?) -> Bool {
        url?.scheme == "yab-note" && url?.host == "note"
    }
}

@MainActor
@Observable
final class TabNote {
    private static let richPrefix = "yab-rtf-v1:"
    private static let documentPrefix = "yab-doc-v1:"
    @ObservationIgnored var richData: Data?
    @ObservationIgnored var document: String?
    @ObservationIgnored var html: String?
    @ObservationIgnored weak var editor: NoteBridge?
    var activeFormats: Set<String> = []
    var slashMenu: NoteSlashState?
    var incomingClip: NoteClip?
    var text: String {
        didSet { if text != oldValue { edited?() } }
    }

    @ObservationIgnored var edited: (() -> Void)?

    init(text: String = "") {
        if text.hasPrefix(Self.documentPrefix),
           let data = Data(base64Encoded: String(text.dropFirst(Self.documentPrefix.count))),
           let json = String(data: data, encoding: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            document = json
            self.text = Self.plainText(object)
        } else if text.hasPrefix(Self.richPrefix),
           let data = Data(base64Encoded: String(text.dropFirst(Self.richPrefix.count))),
           let contents = try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil) {
            self.text = contents.string
            richData = data
        } else {
            self.text = text
        }
    }

    var saved: String {
        if let document { return Self.documentPrefix + Data(document.utf8).base64EncodedString() }
        return richData.map { Self.richPrefix + $0.base64EncodedString() } ?? text
    }

    private static func plainText(_ node: [String: Any]) -> String {
        if let text = node["text"] as? String { return text }
        let children = (node["content"] as? [[String: Any]] ?? []).map(plainText)
        let type = node["type"] as? String
        return children.joined(separator: type == "doc" || type == "table" || type == "bulletList" || type == "orderedList" || type == "taskList" ? "\n" : "")
    }

    var initialContent: [String: String] {
        if let document { return ["doc": document] }
        if let richData,
           let rich = try? NSAttributedString(data: richData, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil),
           let data = try? rich.data(from: NSRange(location: 0, length: rich.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.html]),
           let html = String(data: data, encoding: .utf8) { return ["html": html] }
        return ["text": text]
    }

    func changed(document: String, plain: String, html: String) {
        self.document = document
        self.html = html
        richData = nil
        if text != plain { text = plain } else { edited?() }
    }

    var title: String {
        let first = text.split(whereSeparator: \.isNewline).first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return first.isEmpty ? "New Note" : String(first.prefix(60))
    }

    func append(_ clip: NoteClip, scroll: Bool = false) {
        if let editor, editor.ready {
            editor.append(clip, scroll: scroll)
            return
        }
        if let richData,
           let existing = try? NSAttributedString(data: richData, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil) {
            let result = NSMutableAttributedString(attributedString: existing)
            let paragraph = NSMutableParagraphStyle()
            paragraph.headIndent = 18
            paragraph.firstLineHeadIndent = 18
            result.append(NSAttributedString(string: "\n" + clip.text + "\n", attributes: [.paragraphStyle: paragraph]))
            if let url = clip.url, let address = URL(string: url), ["http", "https"].contains(address.scheme?.lowercased() ?? "") {
                result.append(NSAttributedString(string: clip.title.isEmpty ? url : clip.title,
                                                 attributes: [.link: address, .paragraphStyle: paragraph]))
            }
            if let data = try? result.data(from: NSRange(location: 0, length: result.length),
                                           documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]) {
                self.richData = data
                text = result.string
            }
            return
        }
        var doc: [String: Any]
        if let document, let data = document.data(using: .utf8),
           let existing = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            doc = existing
        } else {
            var content: [[String: Any]] = text.components(separatedBy: .newlines).map { line in
                var p: [String: Any] = ["type": "paragraph"]
                if !line.isEmpty { p["content"] = [["type": "text", "text": line]] }
                return p
            }
            if text.isEmpty { content = [] }
            doc = ["type": "doc", "content": content]
        }
        doc["content"] = (doc["content"] as? [[String: Any]] ?? []) + clip.blocks
        guard let data = try? JSONSerialization.data(withJSONObject: doc),
              let json = String(data: data, encoding: .utf8) else { return }
        changed(document: json, plain: Self.plainText(doc), html: "")
    }
}


extension Browser {
    func sendPageToNote() {
        guard let source = active, !source.hasNativePage, !source.isBlank else { return }
        selectionCommands.peek(on: source) { [weak self, weak source] selection in
            guard let self, let source else { return }
            if let selection {
                self.sendToNote(selection.text, from: source, link: false)
            } else if let url = source.address, ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                self.sendToNote(url.absoluteString, from: source, link: true)
            }
        }
    }

    /// Choose a destination without taking the source page out of its split.
    func sendToNote(_ text: String, from source: Tab, link: Bool) {
        guard windowPurpose == .normal || windowPurpose == .privateOnly,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let notes = tabs.filter { $0.note != nil && $0.shy == source.shy }
        let picker = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 300, height: 28), pullsDown: false)
        picker.addItem(withTitle: "New Note")
        for note in notes { picker.addItem(withTitle: note.note?.title ?? "New Note") }
        let alert = NSAlert()
        alert.messageText = "Send to Note"
        alert.addButton(withTitle: "Send")
        alert.addButton(withTitle: "Cancel")
        alert.accessoryView = picker
        let clip = NoteClip(text: text, url: link ? text : source.address?.absoluteString,
                            title: link ? text : source.title)
        let send: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            let index = picker.indexOfSelectedItem - 1
            let destination = index >= 0 && index < notes.count ? notes[index] : self.newNote(markdown: "")
            destination?.note?.append(clip)
        }
        if let window = BrowserWindows.shared.window(for: self) ?? Links.window {
            alert.beginSheetModal(for: window, completionHandler: send)
        } else { send(alert.runModal()) }
    }
    /// Connect the editor to the tab's title and the session writer.
    func installNote(_ note: TabNote, on tab: Tab) {
        tab.installNote(note)
        note.edited = { [weak self, weak tab] in
            guard let self, let tab else { return }
            tab.updateNoteTitle()
            self.rememberSession()
        }
    }

    func newNote() {
        _ = newNote(markdown: "")
    }

    @discardableResult
    func newNote(markdown: String) -> Tab? {
        guard windowPurpose == .normal || windowPurpose == .privateOnly else { return nil }
        let shy = privateBrowsing
        let tab = Tab(shy: shy, configuration: shy ? Web.configuration(shy: true) : configuration(for: NotePage.url(UUID())))
        prepare(tab)
        installNote(TabNote(text: markdown), on: tab)
        putNoteInRow(tab)
        return tab
    }

    /// Create an ordinary note tab and pair it with the current page.
    func splitNote(beside page: Tab) {
        guard splitFits, canHost(page) || pair(of: page.id) != nil,
              tabs.contains(where: { $0 === page }),
              windowPurpose == .normal || windowPurpose == .privateOnly else { return }
        let shy = privateBrowsing
        let tab = Tab(shy: shy, configuration: shy ? Web.configuration(shy: true) : configuration(for: NotePage.url(UUID())))
        prepare(tab)
        installNote(TabNote(), on: tab)
        var row = tabs
        let index = row.firstIndex(where: { $0 === page }) ?? row.count - 1
        row.insert(tab, at: min(index + 1, row.count))
        lay(row)
        if canCarry(tab, beside: page) { split(tab, with: page) } else { select(tab) }
        rememberSession()
    }

    private func putNoteInRow(_ tab: Tab) {
        let at = Browser.askedLanding(count: tabs.count, keptEnd: keptEnd, strip: !prefs.sidebar)
        var row = tabs
        row.insert(tab, at: at)
        lay(row)
        select(tab)
        rememberSession()
    }
}
