// Licensed under GPL-3.0. See LICENSE.
import CloudKit
import Foundation
import NookTabsCore

/// One device's open regular tabs, published read-only. Single writer per
/// record, so these never conflict.
public struct DeviceTabsPayload: Codable, Equatable, Sendable {
    public struct Tab: Codable, Equatable, Sendable {
        public var url: URL
        public var title: String
        public var spaceID: UUID

        public init(url: URL, title: String, spaceID: UUID) {
            self.url = url
            self.title = title
            self.spaceID = spaceID
        }
    }

    public var deviceID: UUID
    public var name: String
    public var lastSeen: Date
    public var tabs: [Tab]

    public init(deviceID: UUID, name: String, lastSeen: Date, tabs: [Tab]) {
        self.deviceID = deviceID
        self.name = name
        self.lastSeen = lastSeen
        self.tabs = tabs
    }
}

public enum DeviceTabs {
    public static func recordName(for deviceID: UUID) -> String { "device-\(deviceID.uuidString)" }

    /// The SF Symbol for a device, guessed from the name it published: an iPhone and an iPad
    /// say so in theirs, and anything else is taken for a Mac.
    public static func symbolName(forDeviceNamed name: String) -> String {
        let lowered = name.lowercased()
        if lowered.contains("iphone") { return "iphone" }
        if lowered.contains("ipad") { return "ipad" }
        return "laptopcomputer"
    }

    /// Live tabs-section tabs across all spaces, space order then row order,
    /// folder contents in place. Pinned, favorites and tombstones never appear.
    ///
    /// A tab sitting on one of the `blank` pages (the new-tab page) is left out: there is nothing
    /// on it to pick up from another device.
    public static func payload(tree: TabTree, deviceID: UUID, name: String, blank: [URL] = [],
                               now: Date = Date()) -> DeviceTabsPayload {
        var tabs: [DeviceTabsPayload.Tab] = []
        for space in tree.orderedSpaces {
            collect(tree: tree, parent: .tabs(spaceID: space.id), spaceID: space.id, into: &tabs)
        }
        let hidden = Set(blank.map(pageKey))
        tabs.removeAll { hidden.contains(pageKey($0.url)) }
        return DeviceTabsPayload(deviceID: deviceID, name: name, lastSeen: now, tabs: tabs)
    }

    /// One page whatever its spelling: `https://www.google.com`, `https://www.google.com/`, and
    /// the same page after the site has added a query of its own on load.
    static func pageKey(_ url: URL) -> String {
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.query = nil
        parts?.fragment = nil
        var text = (parts?.string ?? url.absoluteString).lowercased()
        while text.hasSuffix("/") { text.removeLast() }
        return text
    }

    private static func collect(tree: TabTree, parent: Parent, spaceID: UUID,
                                into tabs: inout [DeviceTabsPayload.Tab]) {
        for child in tree.children(of: parent) {
            switch child.kind {
            case .tab(let url, let pageTitle):
                tabs.append(.init(url: url, title: child.displayTitle.isEmpty ? pageTitle : child.displayTitle,
                                  spaceID: spaceID))
            case .folder:
                collect(tree: tree, parent: .folder(itemID: child.id), spaceID: spaceID, into: &tabs)
            }
        }
    }

    // MARK: - Record mapping

    public static func record(for payload: DeviceTabsPayload, base: CKRecord?) -> CKRecord {
        let id = CKRecord.ID(recordName: recordName(for: payload.deviceID), zoneID: RecordMapper.zoneID)
        let record = base ?? CKRecord(recordType: SyncRecordType.device, recordID: id)
        record["deviceID"] = payload.deviceID.uuidString
        record["lastSeen"] = payload.lastSeen
        record.encryptedValues["payload"] = try? JSONEncoder().encode(payload)
        return record
    }

    public static func payload(from record: CKRecord) -> DeviceTabsPayload? {
        guard record.recordType == SyncRecordType.device,
              let data = record.encryptedValues["payload"] as? Data,
              let payload = try? JSONDecoder().decode(DeviceTabsPayload.self, from: data)
        else { return nil }
        return payload
    }
}
