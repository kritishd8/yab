import SwiftUI
import AppKit

/// The four-dot grip at the start of each split band.
struct SplitGrip: View {
    var body: some View {
        VStack(spacing: 4) {
            ForEach(0..<2) { _ in
                HStack(spacing: 4) {
                    Circle()
                    Circle()
                }
            }
        }
        .foregroundStyle(Palette.ink.opacity(0.55))
        .frame(width: 7, height: 7)
        .frame(width: 20, height: 24)
        .accessibilityHidden(true)
    }
}

/// An AppKit hit target for native hosted bands. SwiftUI's gesture on a
/// surrounding stack can lose the drag to the editor's WebKit responder.
struct SplitBandHandle: NSViewRepresentable {
    let tab: Tab
    let browser: Browser

    func makeNSView(context: Context) -> Handle {
        let view = Handle()
        view.tab = tab
        view.browser = browser
        return view
    }

    func updateNSView(_ view: Handle, context: Context) {
        view.tab = tab
        view.browser = browser
    }

    final class Handle: NSView {
        var tab: Tab?
        weak var browser: Browser?
        private var down: CGPoint?
        private var carrying = false

        override func mouseDown(with event: NSEvent) { down = event.locationInWindow }

        override func mouseDragged(with event: NSEvent) {
            guard let down, let tab, let browser else { return }
            let p = event.locationInWindow
            if !carrying, hypot(p.x - down.x, p.y - down.y) >= 6 {
                carrying = SplitDeck.shared.begin(tab, in: browser)
            }
            if carrying { SplitDeck.shared.move() }
        }

        override func mouseUp(with event: NSEvent) {
            if carrying, let tab, let browser, let drop = SplitDeck.shared.end() {
                browser.dropSplit(tab, drop)
            }
            carrying = false
            down = nil
        }
    }
}

/// The shelf uses the same deck as the split bands. A click restores in
/// place; crossing the drag threshold carries the preview instead.
struct SplitShelfHandle: NSViewRepresentable {
    let tab: Tab
    let browser: Browser

    func makeNSView(context: Context) -> Handle {
        let view = Handle()
        view.tab = tab
        view.browser = browser
        return view
    }

    func updateNSView(_ view: Handle, context: Context) {
        view.tab = tab
        view.browser = browser
    }

    final class Handle: NSView {
        var tab: Tab?
        weak var browser: Browser?
        private var down: CGPoint?
        private var tried = false
        private var carrying = false

        override func mouseDown(with event: NSEvent) {
            down = event.locationInWindow
            tried = false
            carrying = false
        }

        override func mouseDragged(with event: NSEvent) {
            guard let down, let tab, let browser else { return }
            let point = event.locationInWindow
            if !tried, hypot(point.x - down.x, point.y - down.y) >= 6 {
                tried = true
                if let content = window?.contentView {
                    let rect = content.convert(bounds, from: self)
                    let home = CGRect(x: rect.minX - content.bounds.minX,
                                      y: content.isFlipped ? rect.minY - content.bounds.minY : content.bounds.maxY - rect.maxY,
                                      width: rect.width, height: rect.height)
                    carrying = SplitDeck.shared.begin(tab, in: browser, home: home)
                }
            }
            if carrying { SplitDeck.shared.move() }
        }

        override func mouseUp(with event: NSEvent) {
            defer { down = nil; tried = false; carrying = false }
            guard let tab, let browser else { return }
            if carrying {
                if let drop = SplitDeck.shared.end() { browser.dropSplit(tab, drop) }
            } else if !tried, bounds.contains(convert(event.locationInWindow, from: nil)) {
                browser.restorePane(tab.id)
            }
        }
    }
}

/// The band of either kind of split tab carries through the same deck.
struct SplitBandCarry: ViewModifier {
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

