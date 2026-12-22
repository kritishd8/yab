import Foundation
import Testing
@testable import Fast

@MainActor
@Suite(.serialized)
struct SplitReviewTests {
    @Test func resizingKeepsParkedPaneWeight() {
        let ids = (0..<4).map { _ in UUID() }
        var pair = Pair(first: ids[0], second: ids[1], minimized: ids[0], more: [ids[2], ids[3]],
                        sizes: [ids[0]: 1.5, ids[1]: 0.5, ids[2]: 1, ids[3]: 1])
        pair.setVisibleSizes([0.3, 0.3, 0.4])
        #expect(pair.sizes?[ids[0]] == 1.5)
        let visibleTotal = ids.dropFirst().reduce(CGFloat(0)) { $0 + (pair.sizes?[$1] ?? 0) }
        #expect(abs(visibleTotal - 2.5) < 0.0001)
        pair.unpark(ids[0])
        #expect(abs((pair.visibleSizes.first ?? 0) - 0.375) < 0.0001)
    }

    @Test func toolbarWidthUsesEachPaneAndLiveDrag() {
        withBrowser { browser in
            let ids = (0..<3).map { _ in UUID() }
            browser.splitBook.place = CGRect(x: 0, y: 0, width: 1500, height: 900)
            browser.stagePair = Pair(first: ids[0], second: ids[1], more: [ids[2]],
                                     sizes: [ids[0]: 160, ids[1]: 600, ids[2]: 724])
            #expect(abs(browser.splitBandWidth(ids[0]) - 160) < 0.01)
            #expect(browser.compactSplitBand(ids[0]))
            #expect(!browser.compactSplitBand(ids[1]))
            browser.splitDrag.many = [0.4, 0.3, 0.3]
            #expect(!browser.compactSplitBand(ids[0]))
        }
    }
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

    @Test func unrelatedSharedChangesDoNotEraseLocalNoteEdits() throws {
        try withBrowser { browser in
            let entry = Session.Entry(url: NotePage.url(UUID()).absoluteString, title: "Shared", kept: true,
                                      id: UUID().uuidString, note: "Original")
            let tab = try #require(browser.keptCopy(entry, space: browser.spaceID))
            var nests: [String: Nest] = [:]
            browser.takeKept(entry, into: tab, nests: &nests)
            browser.lay([tab])
            browser.activeID = tab.id
            let note = try #require(tab.note)
            note.text = "Local edit"
            var renamed = entry
            renamed.name = "Renamed elsewhere"
            browser.followKept([renamed], in: browser.spaceID)
            #expect(tab.note === note && tab.note?.saved == "Local edit")
            #expect(note.sharedVersion == "Local edit")
            var remote = renamed
            remote.note = "Remote edit"
            browser.takeKept(remote, into: tab, nests: &nests)
            #expect(tab.note?.saved == "Remote edit")
        }
    }



}
