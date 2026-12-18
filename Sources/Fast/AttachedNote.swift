import SwiftUI

/// A small action on the site mark keeps the tab's close slot free.
struct AttachedNoteBadge: ViewModifier {
    @ObservedObject var tab: Tab
    let size: CGFloat

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottomTrailing) {
            if tab.attachedNote != nil, let browser = tab.delegate as? Browser {
                Button { browser.toggleAttachedNote(tab) } label: {
                    Image(systemName: "note.text")
                        .font(.system(size: max(7, size * 0.48), weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .frame(width: size * 0.78, height: size * 0.78)
                        .background(Palette.ground, in: RoundedRectangle(cornerRadius: Radius.small))
                        .overlay(RoundedRectangle(cornerRadius: Radius.small).strokeBorder(Palette.ink.opacity(0.22), lineWidth: 0.5))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusable(false)
                .offset(x: size * 0.27, y: size * 0.27)
                .keyTip("Toggle Tab Note")
                .accessibilityLabel("Toggle Tab Note")
            }
        }
    }
}

private struct AttachedDragActions {
    var changed: (Bool, DragGesture.Value) -> Void
    var ended: (Bool, DragGesture.Value) -> Void
}

private struct AttachedDragKey: EnvironmentKey {
    static let defaultValue: AttachedDragActions? = nil
}

/// Drag the unused part of either band to exchange the page and its note.
struct AttachedBandDrag: ViewModifier {
    let enabled: Bool
    var fromNote = false
    @Environment(\.attachedDrag) private var drag

    func body(content: Content) -> some View {
        if enabled {
            content.simultaneousGesture(
                DragGesture(minimumDistance: 6, coordinateSpace: .global)
                    .onChanged { drag?.changed(fromNote, $0) }
                    .onEnded { drag?.ended(fromNote, $0) }
            )
        } else {
            content
        }
    }
}

private extension EnvironmentValues {
    var attachedDrag: AttachedDragActions? {
        get { self[AttachedDragKey.self] }
        set { self[AttachedDragKey.self] = newValue }
    }
}

/// A standalone note in a pair uses the same drag deck as a web tab.
struct NoteTabCarry: ViewModifier {
    let tab: Tab?
    let browser: Browser?
    @State private var tried = false
    @State private var carrying = false

    func body(content: Content) -> some View {
        if let tab, let browser {
            content.gesture(
                DragGesture(minimumDistance: 6, coordinateSpace: .global)
                    .onChanged { value in
                        if !tried {
                            tried = true
                            let start = value.startLocation
                            carrying = SplitDeck.shared.begin(tab, in: browser, at: start,
                                home: CGRect(x: start.x - 90, y: start.y - 14, width: 180, height: 28))
                        }
                        if carrying { SplitDeck.shared.move(to: value.location) }
                    }
                    .onEnded { _ in
                        if carrying, let drop = SplitDeck.shared.end() { browser.dropSplit(tab, drop) }
                        carrying = false
                        tried = false
                    }
            )
        } else {
            content
        }
    }
}

struct AttachedSplitRoom<Page: View>: View {
    let browser: Browser
    @ObservedObject var tab: Tab
    let note: TabNote
    let height: CGFloat
    let corner: CGFloat
    @ViewBuilder let page: Page
    @State private var start: CGFloat?
    @State private var deckStarted = false
    @State private var tried = false

    var body: some View {
        GeometryReader { geometry in
            SplitLayout(share: tab.attachedNoteShare) {
                page
                    .layoutValue(key: SplitLayout.Place.self, value: tab.attachedNoteLeading ? .right : .left)
                NoteEditor(note: note, wantsFocus: true, close: { browser.hideAttachedNote(tab) },
                           toaster: browser.toaster, bandHeight: height, attached: true)
                    .background { ChatColumnGround(browser: browser) }
                    .modifier(ChatColumnScheme(browser: browser))
                    .clipShape(PageCut(corner: corner, flatTop: false, inset: 0))
                    .layoutValue(key: SplitLayout.Place.self, value: tab.attachedNoteLeading ? .left : .right)
                ZStack {
                    Capsule()
                        .fill(Palette.ink.opacity(0.28))
                        .frame(width: 3, height: 28)
                    EdgeHandle(changed: { travel in
                        if start == nil { start = tab.attachedNoteShare }
                        let width = max(1, geometry.size.width - Pair.gap)
                        tab.attachedNoteShare = Pair.held((start ?? 0.5) + travel / width, in: geometry.size.width)
                    }, ended: { _, _ in
                        start = nil
                        browser.rememberSession()
                    }, doubled: {
                        tab.attachedNoteShare = 0.5
                        browser.rememberSession()
                    })
                }
                .frame(width: Pair.gap)
                .layoutValue(key: SplitLayout.Place.self, value: .gap)
            }
            .environment(\.attachedDrag, AttachedDragActions(changed: { fromNote, value in
                if !tried {
                    tried = true
                    let source: Tab
                    if fromNote {
                        let proxy = Tab(shy: true, configuration: Web.configuration(shy: true))
                        proxy.installNote(note)
                        source = proxy
                    } else {
                        source = tab
                    }
                    let left = fromNote == tab.attachedNoteLeading
                    let layout = SplitLayout(share: tab.attachedNoteShare)
                    let bounds = geometry.frame(in: .global)
                    let target = layout.frame(for: left ? .right : .left, in: bounds)
                    let point = value.startLocation
                    deckStarted = SplitDeck.shared.begin(source, in: browser, at: point,
                        home: CGRect(x: point.x - 90, y: point.y - 14, width: 180, height: 28),
                        attachedTarget: target)
                }
                if deckStarted { SplitDeck.shared.move(to: value.location) }
            }, ended: { fromNote, value in
                if deckStarted {
                    let drop = SplitDeck.shared.end()
                    if drop == .swap {
                        browser.moveAttachedNote(tab, fromNote: fromNote, travel: value.translation.width)
                        SplitDeck.shared.land()
                    }
                }
                deckStarted = false
                tried = false
            }))
        }
    }

}
