import AppKit
import SwiftUI
import WebKit
import UniformTypeIdentifiers

struct NoteEditor: View {
    @Bindable var note: TabNote
    let wantsFocus: Bool
    let close: () -> Void
    var toaster: Toaster? = nil
    var bandHeight: CGFloat? = nil
    var carriedTab: Tab? = nil
    var browser: Browser? = nil
    var attached = false
    @State private var formats = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: bandHeight == nil ? 8 : 2) {
                if bandHeight != nil {
                    Text(note.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .modifier(AttachedBandDrag(enabled: attached, fromNote: true))
                        .modifier(NoteTabCarry(tab: carriedTab, browser: browser))
                } else {
                    Spacer()
                }
                tool("Aa", label: "Text formatting") { formats.toggle() }
                    .popover(isPresented: $formats, arrowEdge: .top) {
                        NoteFormats(note: note) { formats = false }
                            .modifier(ActionMenuGlass())
                    }
                tool("checklist", label: "Checklist") { note.editor?.run("check") }
                tool("tablecells", label: "Insert table") { note.editor?.run("table") }
                tool("doc.on.doc", label: "Copy note") {
                    note.editor?.export("copy")
                }
                tool("arrow.down.to.line", label: "Save Markdown") { note.editor?.export("save") }
                tool(attached ? "minus" : "xmark", label: attached ? "Minimize note" : "Close note", action: close)
            }
            .padding(.horizontal, bandHeight == nil ? 16 : 8)
            .padding(.vertical, bandHeight == nil ? 12 : 0)
            .frame(height: bandHeight)
            .overlay(alignment: .bottom) {
                if bandHeight != nil {
                    Rectangle().fill(Palette.ink.opacity(0.06)).frame(height: 1).allowsHitTesting(false)
                }
            }
            NoteWebArea(note: note, wantsFocus: wantsFocus, toaster: toaster)
                .overlay(alignment: .topLeading) {
                    GeometryReader { _ in
                        if let menu = note.slashMenu {
                            NoteSlashMenu(menu: menu) { note.editor?.choose($0) }
                                .position(x: menu.x + 115, y: menu.y + NoteSlashMenu.height(menu) / 2)
                        }
                    }
                    .allowsHitTesting(note.slashMenu != nil)
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func tool(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        NoteTool(icon: icon, label: label, action: action)
    }
}

private struct NoteSlashMenu: View {
    let menu: NoteSlashState
    let choose: (Int) -> Void
    @State private var hovered: Int?

    static func height(_ menu: NoteSlashState) -> CGFloat {
        min(260, CGFloat(menu.labels.count) * MenuMetrics.row + MenuMetrics.pad * 2)
    }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(spacing: MenuMetrics.gap) {
                    ForEach(Array(menu.labels.enumerated()), id: \.offset) { index, label in
                        Button { choose(index) } label: {
                            HStack(spacing: MenuMetrics.iconGap) {
                                Image(systemName: symbol(label))
                                    .frame(width: MenuMetrics.mark, height: MenuMetrics.mark)
                                Text(label)
                                Spacer(minLength: 0)
                            }
                            .font(.system(size: MenuMetrics.words))
                            .foregroundStyle(Palette.ink)
                            .padding(.horizontal, MenuMetrics.inset)
                            .frame(height: MenuMetrics.row)
                            .background(index == menu.selected || index == hovered ? Color.primary.opacity(0.10) : .clear,
                                        in: RoundedRectangle(cornerRadius: Radius.control))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .focusable(false)
                        .onHover { if $0 { hovered = index } else if hovered == index { hovered = nil } }
                        .id(index)
                    }
                }
                .padding(MenuMetrics.pad)
            }
            .scrollIndicators(.never)
            .onChange(of: menu.selected) { _, index in reader.scrollTo(index) }
        }
        .frame(width: 230, height: Self.height(menu))
        .modifier(ActionMenuGlass())
    }

    private func symbol(_ label: String) -> String {
        if label.hasPrefix("Heading") { return "textformat.size" }
        switch label {
        case "Text": return "text.alignleft"
        case "To-do list": return "checklist"
        case "Bulleted list": return "list.bullet"
        case "Numbered list": return "list.number"
        case "Block quote": return "text.quote"
        case "Code block": return "chevron.left.forwardslash.chevron.right"
        case "Table": return "tablecells"
        default: return "minus"
        }
    }
}

private struct NoteTool: View {
    let icon: String
    let label: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Group {
                if icon == "Aa" { Text(icon).font(.system(size: 13, weight: .medium)) }
                else { Image(systemName: icon).font(.system(size: 13, weight: .medium)) }
            }
            .foregroundStyle(Palette.ink)
            .frame(width: Door.Size.band.side, height: Door.Size.band.side)
            .background(hover ? Color.primary.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: Radius.control))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { hover = $0 }
        .keyTip(label)
        .accessibilityLabel(label)
    }
}

private struct NoteFormats: View {
    let note: TabNote
    let dismiss: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                inline("B", label: "Bold", kind: "bold")
                inline("I", label: "Italic", kind: "italic")
                inline("S", label: "Strikethrough", kind: "strike")
            }
            Divider().padding(.vertical, 4)
            ForEach(Array(["Heading 1", "Heading 2", "Heading 3", "Body"].enumerated()), id: \.offset) { index, title in
                row(title, size: [22.0, 20, 17, 15][index], active: note.activeFormats.contains(["h1", "h2", "h3", "body"][index])) {
                    note.editor?.run("h", value: [1, 2, 3, 0][index])
                }
            }
            Divider().padding(.vertical, 4)
            row("Bulleted List", symbol: "list.bullet", active: note.activeFormats.contains("bulletList")) { note.editor?.run("bullet") }
            row("Numbered List", symbol: "list.number", active: note.activeFormats.contains("orderedList")) { note.editor?.run("number") }
            row("Block Quote", symbol: "text.quote", active: note.activeFormats.contains("blockquote")) { note.editor?.run("quote") }
        }
        .padding(12)
        .frame(width: 220)
    }

    private func inline(_ title: String, label: String, kind: String) -> some View {
        return Button {
            note.editor?.run(kind)
            dismiss()
        } label: {
            Text(title)
                .font(.system(size: 15, weight: kind == "bold" ? .bold : .regular))
                .italic(kind == "italic")
                .strikethrough(kind == "strike")
                .frame(maxWidth: .infinity, minHeight: 32)
                .background(note.activeFormats.contains(kind) ? Color.accentColor.opacity(0.28) : .clear,
                            in: RoundedRectangle(cornerRadius: Radius.control))
        }
        .buttonStyle(NoteMenuStyle())
        .accessibilityLabel(label)
    }

    private func row(_ title: String, symbol: String? = nil, size: CGFloat = 15, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            action()
            dismiss()
        } label: {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol).frame(width: 18) }
                Text(title).font(.system(size: size, weight: size > 15 ? .semibold : .regular))
                Spacer()
                if active { Image(systemName: "checkmark").font(.system(size: 12)) }
            }
            .frame(minHeight: max(30, size + 8))
        }
        .buttonStyle(NoteMenuStyle())
    }
}

private struct NoteMenuStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        NoteMenuFace(configuration: configuration)
    }
    struct NoteMenuFace: View {
        let configuration: ButtonStyle.Configuration
        @State private var hover = false
        var body: some View {
            configuration.label
                .padding(.horizontal, 8)
                .background(Color.primary.opacity(configuration.isPressed ? 0.16 : hover ? 0.09 : 0),
                            in: RoundedRectangle(cornerRadius: Radius.control))
                .contentShape(Rectangle())
                .onHover { hover = $0 }
        }
    }
}

/// The editor runs in an isolated, nonpersistent web view. Only the bundled
/// editor can send messages, and it has no network or navigation access.
private struct NoteWebArea: NSViewRepresentable {
    @Environment(\.colorScheme) private var scheme
    let note: TabNote
    let wantsFocus: Bool
    let toaster: Toaster?

    func makeCoordinator() -> NoteBridge { NoteBridge(note: note, toaster: toaster) }

    func makeNSView(context: Context) -> NoteWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(context.coordinator, name: "note")
        if let url = Bundle.main.url(forResource: "editor", withExtension: "js", subdirectory: "NoteEditor"),
           let script = try? String(contentsOf: url, encoding: .utf8) {
            config.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
        let web = NoteWebView(frame: .zero, configuration: config)
        web.setValue(false, forKey: "drawsBackground")
        web.navigationDelegate = context.coordinator
        web.bridge = context.coordinator
        context.coordinator.web = web
        context.coordinator.dark = scheme == .dark
        context.coordinator.wantsFocus = wantsFocus
        note.editor = context.coordinator
        if let url = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "NoteEditor"),
           let html = try? String(contentsOf: url, encoding: .utf8) {
            web.loadHTMLString(html, baseURL: nil)
        }
        return web
    }

    func updateNSView(_ web: NoteWebView, context: Context) {
        let bridge = context.coordinator
        let dark = scheme == .dark
        if bridge.dark != dark {
            bridge.dark = dark
            if bridge.ready { bridge.call("window.yabNote.theme(dark)", ["dark": dark]) }
        }
        if bridge.wantsFocus != wantsFocus {
            bridge.wantsFocus = wantsFocus
            if wantsFocus { bridge.focus() }
        }
    }

    static func dismantleNSView(_ web: NoteWebView, coordinator: NoteBridge) {
        web.configuration.userContentController.removeScriptMessageHandler(forName: "note")
        web.navigationDelegate = nil
        coordinator.web = nil
        coordinator.note.slashMenu = nil
        if coordinator.note.editor === coordinator { coordinator.note.editor = nil }
        web.stopLoading()
    }
}

@MainActor
final class NoteBridge: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    let note: TabNote
    weak var toaster: Toaster?
    weak var web: NoteWebView?
    var dark = true
    var wantsFocus = false
    var ready = false

    init(note: TabNote, toaster: Toaster?) {
        self.note = note
        self.toaster = toaster
    }

    func call(_ script: String, _ arguments: [String: Any] = [:]) {
        web?.callAsyncJavaScript(script, arguments: arguments, in: nil, in: .page, completionHandler: nil)
    }

    func run(_ action: String, value: Int = 0) {
        guard ready else { return }
        call("window.yabNote.run(action, value)", ["action": action, "value": value])
    }

    func choose(_ index: Int) {
        call("window.yabNote.choose(index)", ["index": index])
    }

    func export(_ action: String) {
        guard ready else { return }
        call("window.yabNote.exportMarkdown(action)", ["action": action])
    }

    private func save(_ markdown: String) {
        guard let window = web?.window else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        let name = note.title.components(separatedBy: CharacterSet(charactersIn: "/:")).joined(separator: "-")
        panel.nameFieldStringValue = name + ".md"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try markdown.write(to: url, atomically: true, encoding: .utf8)
                self?.toaster?.pop("Note saved", mark: "checkmark.circle")
            } catch {
                self?.toaster?.pop("Couldn’t save the note", mark: "exclamationmark.triangle")
            }
        }
    }

    func focus() {
        guard ready, wantsFocus, let web, let window = web.window else { return }
        window.makeFirstResponder(web)
        call("window.yabNote.focus()")
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        call("window.yabNote.init(initial, dark)", ["initial": note.initialContent, "dark": dark])
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(navigationAction.request.url?.absoluteString == "about:blank" ? .allow : .cancel)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }
        switch type {
        case "ready":
            ready = true
            focus()
        case "state":
            note.activeFormats = Set(body["active"] as? [String] ?? [])
        case "doc":
            guard let doc = body["doc"] as? String, let text = body["text"] as? String,
                  let html = body["html"] as? String else { return }
            note.changed(document: doc, plain: text, html: html)
        case "menu":
            guard body["visible"] as? Bool == true,
                  let x = body["x"] as? Double, let y = body["y"] as? Double,
                  let labels = body["labels"] as? [String], let selected = body["selected"] as? Int else {
                note.slashMenu = nil
                return
            }
            note.slashMenu = NoteSlashState(x: x, y: y, labels: labels, selected: selected)
        case "markdown":
            guard let text = body["text"] as? String, let action = body["action"] as? String else { return }
            if action == "copy" {
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                if pasteboard.setString(text, forType: .string) { toaster?.pop("Markdown copied", mark: "doc.on.doc") }
            } else if action == "save" {
                save(text)
            }
        default: break
        }
    }
}

@MainActor
final class NoteWebView: WKWebView {
    weak var bridge: NoteBridge?

    static func containing(_ view: NSView) -> NoteWebView? {
        var current: NSView? = view
        while let next = current {
            if let note = next as? NoteWebView { return note }
            current = next.superview
        }
        return nil
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard let responder = window?.firstResponder as? NSView,
              responder === self || responder.isDescendant(of: self) else {
            return super.performKeyEquivalent(with: event)
        }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = event.charactersIgnoringModifiers?.lowercased()
        if flags == .command, key == "b" || key == "i" {
            bridge?.run(key == "b" ? "bold" : "italic")
            return true
        }
        if flags == [.command, .shift], key == "x" {
            bridge?.run("strike")
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
