import SwiftUI

/// The same actions are available from the address band and the sidebar plate.
struct SplitAddDoor: View {
    let browser: Browser
    let tab: Tab
    let inBand: Bool
    @State private var showing = false
    @State private var hovering = false
    @State private var search = ""
    @FocusState private var searching: Bool
    @Environment(\.tone) private var tone

    var body: some View {
        Button {
            search = ""
            showing.toggle()
        } label: {
            if inBand {
                HStack(spacing: 4) {
                    Symbol(showing ? "sidebar.right" : "plus", size: 12, weight: .semibold)
                    Text("Add").font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(Color(red: 0, green: 0.46, blue: 0.34), in: Capsule())
                .opacity(hovering || showing ? 1 : 0.92)
            } else {
                Symbol(showing ? "sidebar.right" : "plus", size: SidePlate.glyph + 1, weight: .medium)
                    .foregroundStyle(showing || hovering ? Palette.ink : Palette.muted(on: tone))
                    .frame(width: SidePlate.door, height: SidePlate.door)
                    .background(showing || hovering ? Palette.hover(on: tone) : .clear,
                                in: RoundedRectangle(cornerRadius: Radius.control))
            }
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { hovering = $0 }
        .accessibilityLabel("Add to Split View")
        .popover(isPresented: $showing, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 12) {
                TextField("Search split options", text: $search)
                    .focused($searching)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .padding(8)
                    .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: Radius.control))
                    .onSubmit { if let first = filtered.first { choose(first) } }
                Text("Add to Split")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.muted)
                HStack(spacing: 10) {
                    ForEach(filtered) { option in
                        Button {
                            choose(option)
                        } label: {
                            VStack(spacing: 8) {
                                Symbol(option.icon, size: 23, weight: .medium)
                                    .foregroundStyle(Palette.ink)
                                    .frame(width: 62, height: 44)
                                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: Radius.control))
                                Text(option.title).font(.system(size: 12, weight: .medium))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(4)
                            .background(hoveredOption == option || (!search.isEmpty && filtered.first == option) ? Color.primary.opacity(0.10) : .clear,
                                        in: RoundedRectangle(cornerRadius: Radius.control))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { hoveredOption = $0 ? option : nil }
                    }
                }
            }
            .padding(16)
            .frame(width: 294)
            .modifier(ActionMenuGlass())
            .onAppear { searching = true }
        }
    }

    @State private var hoveredOption: Option?

    private enum Option: String, Identifiable, CaseIterable {
        case webpage = "Webpage", chat = "Chat", note = "Note"
        var id: Self { self }
        var title: String { rawValue }
        var icon: String {
            switch self {
            case .webpage: return "globe"
            case .chat: return "yab.chat"
            case .note: return "note.text"
            }
        }
    }

    private var options: [Option] { Option.allCases }
    private var filtered: [Option] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return options.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
    }

    private func choose(_ option: Option) {
        showing = false
        DispatchQueue.main.async { perform(option) }
    }

    private func perform(_ option: Option) {
        browser.focus(tab)
        switch option {
        case .webpage: browser.openFresh(.split)
        case .chat:
            browser.newChat()
            browser.moveChat(open: true)
        case .note: browser.splitNote(beside: tab)
        }
    }
}
