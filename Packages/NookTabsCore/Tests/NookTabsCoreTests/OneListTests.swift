// Licensed under GPL-3.0. See LICENSE.
import Foundation
import Testing
@testable import NookTabsCore

struct OneListTests {
    @Test func oneSpaceIsLeftAlone() {
        var tree = TabTree()
        let only = UUID()
        tree.createSpace(id: only, name: "A", icon: "a", accentHex: "#000", after: nil, now: fixedNow)
        let changed = tree.foldIntoOneSpace(now: fixedNow)
        #expect(changed == false)
        #expect(tree.sharedSpaceID == only)
    }

    @Test func theSpaceWithTheListWinsWhateverItsOrder() {
        // B sorts after A but holds the pinned items, as a Mac does next to a fresh phone.
        var f = Fixture()
        f.tab("phone tab", in: .tabs(spaceID: f.spaceA))
        f.tab("pin 1", in: .pinned(spaceID: f.spaceB))
        let folder = f.folder("Work", in: .pinned(spaceID: f.spaceB))
        f.tab("inside", in: .folder(itemID: folder))
        f.tab("mac tab", in: .tabs(spaceID: f.spaceB))

        #expect(f.tree.sharedSpaceID == f.spaceB)
        let changed = f.tree.foldIntoOneSpace(now: fixedNow)
        #expect(changed)

        #expect(f.tree.space(f.spaceA) == nil)
        #expect(f.tree.orderedSpaces.map(\.id) == [f.spaceB])
        #expect(f.titles(.pinned(spaceID: f.spaceB)) == ["pin 1", "Work"])
        #expect(f.titles(.folder(itemID: folder)) == ["inside"])
        // The losing device's own tabs come along, after the ones already there.
        #expect(f.titles(.tabs(spaceID: f.spaceB)) == ["mac tab", "phone tab"])
        // Nothing is left pointing at the deleted space, so repair has nothing to do.
        var again = f.tree
        let repaired = again.repair(now: fixedNow)
        let refolded = again.foldIntoOneSpace(now: fixedNow)
        #expect(repaired == false)
        #expect(refolded == false)
    }

    @Test func tiesGoToDisplayOrderAndFavoritesAreNotDoubled() {
        var f = Fixture()
        f.tab("same", in: .favorites(spaceID: f.spaceA))
        f.tab("same", in: .favorites(spaceID: f.spaceB))
        f.tab("a pin", in: .pinned(spaceID: f.spaceA))
        f.tab("b only", in: .favorites(spaceID: f.spaceB))
        f.tab("b pin", in: .pinned(spaceID: f.spaceB))
        // A has 2 synced items, B has 3: B wins. Take one away for the tie.
        let extra = f.tree.children(of: .pinned(spaceID: f.spaceB))[0].id
        _ = try! f.tree.close(extra, now: fixedNow)

        #expect(f.tree.sharedSpaceID == f.spaceA)
        let changed = f.tree.foldIntoOneSpace(now: fixedNow)
        #expect(changed)
        #expect(f.titles(.favorites(spaceID: f.spaceA)) == ["same", "b only"])
        #expect(f.titles(.pinned(spaceID: f.spaceA)) == ["a pin"])
    }

    @Test func twoDevicesFoldingAloneAgree() {
        // Each device folds its own copy; a last-writer-wins exchange of the results is stable.
        var f = Fixture()
        f.tab("pin", in: .pinned(spaceID: f.spaceB))
        f.tab("fav", in: .favorites(spaceID: f.spaceA))
        f.tab("fav 2", in: .favorites(spaceID: f.spaceB))
        var mac = f.tree, phone = f.tree
        mac.foldIntoOneSpace(now: fixedNow)
        phone.foldIntoOneSpace(now: fixedNow.addingTimeInterval(5))
        #expect(mac.orderedSpaces.map(\.id) == phone.orderedSpaces.map(\.id))
        #expect(Set(mac.children(of: .favorites(spaceID: f.spaceB)).map(\.id))
                == Set(phone.children(of: .favorites(spaceID: f.spaceB)).map(\.id)))
    }

    @Test func tabsLeftInASpaceAnotherDeviceDeletedComeAlong() {
        // The Mac folded first and its deletion of the phone's space arrived before the phone moved.
        var f = Fixture()
        f.tab("pin", in: .pinned(spaceID: f.spaceB))
        f.tab("phone tab", in: .tabs(spaceID: f.spaceA))
        f.tree.spaces[f.spaceA]?.deletedAt = fixedNow
        let changed = f.tree.foldIntoOneSpace(now: fixedNow)
        #expect(changed)
        #expect(f.titles(.tabs(spaceID: f.spaceB)) == ["phone tab"])
        #expect(f.titles(.pinned(spaceID: f.spaceB)) == ["pin"])
    }

    @Test func bothSpacesDeletedBringsOneBackWithEverything() {
        // Two devices folded at once and each deleted the other's space.
        var f = Fixture()
        f.tab("pin a", in: .pinned(spaceID: f.spaceA))
        f.tab("pin b", in: .pinned(spaceID: f.spaceB))
        f.tab("pin b2", in: .pinned(spaceID: f.spaceB))
        f.tree.spaces[f.spaceA]?.deletedAt = fixedNow
        f.tree.spaces[f.spaceB]?.deletedAt = fixedNow
        #expect(f.tree.orderedSpaces.isEmpty)
        let changed = f.tree.foldIntoOneSpace(now: fixedNow)
        #expect(changed)
        #expect(f.tree.orderedSpaces.map(\.id) == [f.spaceB])
        #expect(f.titles(.pinned(spaceID: f.spaceB)) == ["pin b", "pin b2", "pin a"])
        var again = f.tree
        let refolded = again.foldIntoOneSpace(now: fixedNow)
        #expect(refolded == false)
    }
}
