// Licensed under GPL-3.0. See LICENSE.
import Foundation
import Testing
import NookTabsCore
@testable import NookSync

struct BlankTabsTests {
    @Test func aTabOnTheNewTabPageIsNotListed() throws {
        var tree = TabTree()
        let space = UUID()
        tree.createSpace(id: space, name: "A", icon: "a", accentHex: "#000", after: nil)
        try tree.createTab(url: URL(string: "https://www.google.com/")!, title: "New Tab", in: .tabs(spaceID: space), after: nil)
        try tree.createTab(url: URL(string: "https://www.google.com/?zx=1&no_sw_cr=1")!, title: "Google", in: .tabs(spaceID: space), after: nil)
        try tree.createTab(url: URL(string: "https://www.google.com/search?q=x")!, title: "x", in: .tabs(spaceID: space), after: nil)
        try tree.createTab(url: URL(string: "https://example.com/")!, title: "Example", in: .tabs(spaceID: space), after: nil)
        let blank = [URL(string: "https://www.google.com")!]
        let listed = DeviceTabs.payload(tree: tree, deviceID: UUID(), name: "Mac", blank: blank).tabs
        #expect(Set(listed.map(\.title)) == ["x", "Example"])
        #expect(DeviceTabs.payload(tree: tree, deviceID: UUID(), name: "Mac").tabs.count == 4)
    }
}
