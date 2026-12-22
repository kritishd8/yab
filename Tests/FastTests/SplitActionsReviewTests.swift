import Foundation
import Testing
@testable import Fast

@MainActor
@Suite(.serialized)
struct SplitActionsReviewTests {
    private func withBrowser(_ body: (Browser) throws -> Void) rethrows {
        let id = UUID(), browser = Browser(windowID: id)
        defer {
            browser.dozing?.invalidate()
            browser.stuck.timer?.invalidate()
            browser.pressure?.cancel()
            for tab in browser.tabs + browser.parkedTabs { tab.close() }
            try? FileManager.default.removeItem(at: Store.file("session-window-\(id.uuidString).json"))
            Store.settings.removeObject(forKey: "window.\(id.uuidString).space")
        }
        try body(browser)
    }

    @Test func navigatingFromNoteKeepsDocument() throws {
        try withBrowser { browser in
            let tab = try #require(browser.newNote(markdown: "Important note"))
            let note = try #require(tab.note)
            let url = URL(string: "https://example.com/destination")!
            tab.go(to: url)
            #expect(tab.note === note)
            #expect(note.saved.contains("Important note"))
            #expect(browser.tabs.contains { $0 !== tab && $0.address == url })
        }
    }

    @Test func duplicateCopiesNoteInSingleAndGroupActions() throws {
        try withBrowser { browser in
            let note = try #require(browser.newNote(markdown: "First line\n\nSecond line"))
            browser.duplicate(note)
            let single = try #require(browser.tabs.first { $0 !== note && $0.note != nil })
            #expect(single.note !== note.note)
            #expect(single.note?.saved == note.note?.saved)
            let before = Set(browser.tabs.map(\.id))
            browser.duplicate([note, single])
            let copies = browser.tabs.filter { !before.contains($0.id) }
            #expect(copies.count == 2)
            #expect(copies.allSatisfy { $0.note?.saved == note.note?.saved })
        }
    }

    @Test func duplicateSplitIncludesEveryPaneAndShelfState() throws {
        try withBrowser { browser in
            let tabs = (0..<3).map { index -> Fast.Tab in
                let tab = Fast.Tab()
                browser.prepare(tab)
                tab.restore(url: URL(string: "https://example.com/\(index)")!, title: "Page \(index)")
                return tab
            }
            browser.lay(tabs)
            browser.activeID = tabs[0].id
            let pair = Pair(first: tabs[0].id, second: tabs[1].id, minimized: tabs[2].id, more: [tabs[2].id], name: "Research")
            browser.pairs = [pair]
            browser.duplicateSplit(pair)
            let copy = try #require(browser.pairs.last)
            #expect(copy.members.count == 3)
            #expect(copy.resting.count == 1)
            #expect(copy.name == "Research")
            #expect(Set(copy.members).isDisjoint(with: Set(pair.members)))
        }
    }


}
