import Foundation
import Testing
@testable import Fast

@MainActor
@Suite(.serialized)
struct SplitReviewTests {
    @Test func remappingPreservesAllSplitFields() throws {
        let pair = Session.Pair(first: 0, second: 1, share: 0.4, minimized: 2,
                                more: [2, 3], parked: [3], name: "Research", sizes: [0: 1, 1: 2, 2: 3, 3: 4])
        let mapped = try #require(pair.remapped { $0 + 5 })
        #expect(mapped.first == 5 && mapped.second == 6)
        #expect(mapped.more == [7, 8])
        #expect(mapped.minimized == 7 && mapped.parked == [8])
        #expect(mapped.name == "Research" && mapped.sizes?[8] == 4)
    }

    @Test func sharedRowsKeepEveryPaneAndParkingState() throws {
        let entries = (0..<4).map { index in
            Session.Entry(url: "https://example.com/\(index)", title: "Page \(index)",
                          kept: true, id: UUID().uuidString)
        }
        let pair = Session.Pair(first: 0, second: 1, share: 0.4, minimized: 2,
                                more: [2, 3], parked: [3], name: "Research", sizes: [0: 1, 1: 2, 2: 3, 3: 4])
        let shape = Session.Shape(tabs: entries, front: 0, pairs: [pair])
        let reversed = Array(entries.reversed())
        let joined = try #require(KeptEverywhere.joined(shape, list: reversed, today: false).shape.pairs?.first)
        let replaced = try #require(KeptEverywhere.replaced(shape, with: reversed, today: false).pairs?.first)
        for mapped in [joined, replaced] {
            #expect(mapped.first == 3 && mapped.second == 2)
            #expect(mapped.more == [1, 0])
            #expect(mapped.minimized == 1 && mapped.parked == [0])
            #expect(mapped.sizes?[0] == 4 && mapped.name == "Research")
        }
        var pins = entries
        for index in pins.indices { pins[index].pin = "P\(index)" }
        let pinnedShape = Session.Shape(tabs: pins, front: 0, pairs: [pair])
        let pinPairs = SharedPins.pinPairs(pinnedShape)
        let unfolded = SharedPins.unfolded(pinnedShape)
        let folded = SharedPins.folded(unfolded.pins, into: unfolded.rest, pinPairs: pinPairs)
        let restored = try #require(folded.pairs?.first)
        #expect(restored.more == [2, 3] && restored.parked == [3] && restored.minimized == 2)
        #expect(restored.sizes?[3] == 4 && restored.name == "Research")
    }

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

    @Test func sharedWindowCopiesAndUpdatesNoteContents() throws {
        try withBrowser { browser in
            let entry = Session.Entry(url: NotePage.url(UUID()).absoluteString, title: "Shared", kept: true,
                                      id: UUID().uuidString, note: "Shared\nOriginal")
            let tab = try #require(browser.keptCopy(entry, space: UUID()))
            defer { tab.close() }
            #expect(tab.note?.saved == entry.note)
            var changed = entry
            changed.note = "Shared\nUpdated"
            var nests: [String: Nest] = [:]
            browser.takeKept(changed, into: tab, nests: &nests)
            #expect(tab.note?.saved == changed.note)
            let note = tab.note
            browser.takeKept(changed, into: tab, nests: &nests)
            #expect(tab.note === note)
        }
    }



}
