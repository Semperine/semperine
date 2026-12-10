// Licensed under GPL-3.0. See LICENSE.
//
//  LegacyDataMigration.swift
//  Nook
//
//  Nook shipped as io.browsewithnook.nook (1.0.x) and com.baingurley.nook (1.1 to 1.2.1) before
//  com.gstudios.nook, and Semperine shipped as com.aaronrolston.semperine until it became
//  app.semperine.browser. Application Support, WebKit's per-space data stores and UserDefaults are
//  all keyed by bundle id, so the first launch under the new id copies them across. Runs before
//  SwiftUI constructs anything, from Main.swift.
//
//  Semperine's earlier id was sandboxed, so its data is in that id's own container, which this
//  app reads (never writes) through a read-only sandbox exception in Semperine.entitlements. The
//  sync state is left behind on purpose: the new iCloud container starts empty, and with no record
//  of earlier uploads the sync engine sends every space, favorite and pinned tab up again, which is
//  how the iPhone, which cannot read another app's data, gets them back.
//

import Foundation
import OSLog

/// The folder under Application Support that Nook names itself, not by bundle id: extension
/// packages and the AI configuration.
enum SharedSupportFolder {
    /// "Semperine" for the shipping app. A copy built under another bundle id (a perf or test build)
    /// gets its own, so it never rewrites the installed app's extensions or AI settings.
    static var name: String {
        let id = Bundle.main.bundleIdentifier ?? "Nook"
        return id == LegacyDataMigration.shippingBundleID ? "Semperine" : id
    }
}

enum LegacyDataMigration {
    /// Newest first: anyone with both ran the fork after the original.
    /// Semperine is built on Nook, so a first launch picks up tabs and logins from a Nook install.
    static let previousBundleIDs = ["com.gstudios.nook", "com.baingurley.nook", "io.browsewithnook.nook"]
    static let shippingBundleID = "app.semperine.browser"

    /// Semperine's id until 2026-12. Its data is in its own sandbox container, not this one's.
    /// Remove this, and the entitlement exception, once no installed copy is that old.
    static let previousSandboxedID = "com.aaronrolston.semperine"

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Nook", category: "Migration")

    static func migrateIfNeeded(
        currentBundleID: String = Bundle.main.bundleIdentifier ?? "Nook",
        library: URL = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0],
        defaults: UserDefaults = .standard,
        home: URL = LegacyDataMigration.realHome
    ) {
        // A copy built under another bundle id (a perf or test build) starts empty. Migrated, it
        // held the person's cookies and extension rows that point at the installed app's packages.
        guard currentBundleID == shippingBundleID else { return }
        let fm = FileManager.default
        let appSupport = library.appendingPathComponent("Application Support", isDirectory: true)
        let webKit = library.appendingPathComponent("WebKit", isDirectory: true)
        let target = appSupport.appendingPathComponent(currentBundleID, isDirectory: true)

        // Anything already under the new id means this ran, or the user started fresh here.
        guard !fm.fileExists(atPath: target.appendingPathComponent("default.store").path),
              !fm.fileExists(atPath: target.appendingPathComponent("Tabs").path)
        else { return }
        // Where each earlier copy kept its Library. Outside the sandbox (the Developer ID download)
        // that is first this app's own container, where the TestFlight build keeps its data; then
        // Semperine's earlier container; then Nook's ids, which shared this app's Library.
        let ownContainer = home.appendingPathComponent("Library/Containers/\(currentBundleID)/Data/Library", isDirectory: true)
        var sources: [(String, URL)] = []
        if ownContainer.standardizedFileURL.path != library.standardizedFileURL.path {
            sources.append((currentBundleID, ownContainer))
        }
        sources.append((previousSandboxedID, home.appendingPathComponent("Library/Containers/\(previousSandboxedID)/Data/Library", isDirectory: true)))
        sources += previousBundleIDs.map { ($0, library) }
        guard let found = sources.first(where: { source in
            fm.fileExists(atPath: source.1.appendingPathComponent("Application Support")
                .appendingPathComponent(source.0).appendingPathComponent("default.store").path)
        }) else { return }
        let (old, oldLibrary) = found

        log.notice("Migrating data from \(old, privacy: .public) to \(currentBundleID, privacy: .public)")
        let oldSupport = oldLibrary.appendingPathComponent("Application Support", isDirectory: true)
        let source = oldSupport.appendingPathComponent(old, isDirectory: true)
        for name in ["default.store", "default.store-shm", "default.store-wal", "Tabs"] {
            copy(source.appendingPathComponent(name), to: target.appendingPathComponent(name))
        }
        copyDataStores(
            from: oldLibrary.appendingPathComponent("WebKit").appendingPathComponent(old).appendingPathComponent("WebsiteDataStore"),
            to: webKit.appendingPathComponent(currentBundleID).appendingPathComponent("WebsiteDataStore"))

        if oldLibrary != library {
            // Extension packages, kept by name rather than by id, also live in the old container.
            merge(oldSupport.appendingPathComponent("Semperine"), into: appSupport.appendingPathComponent("Semperine"))
        }

        // In the sandbox `persistentDomain(forName:)` reads only this container's preferences, so
        // the earlier container's settings are read from its file.
        let domain = oldLibrary == library
            ? defaults.persistentDomain(forName: old)
            : NSDictionary(contentsOf: oldLibrary.appendingPathComponent("Preferences")
                .appendingPathComponent("\(old).plist")) as? [String: Any]
        if let domain {
            for (key, value) in domain where defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
            log.notice("Copied \(domain.count) defaults from \(old, privacy: .public)")
        }
    }

    /// The person's real home folder. In the sandbox `NSHomeDirectory()` is this app's container,
    /// so it comes from the password database.
    static var realHome: URL {
        let path = getpwuid(getuid()).flatMap { $0.pointee.pw_dir }.map { String(cString: $0) } ?? NSHomeDirectory()
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    /// Caches WebKit refills on demand. Copying them doubles disk use and makes the first launch
    /// after an update wait on hundreds of MB for nothing: measured at 468 MB of NetworkCache in
    /// one space alone. Logins and site data live in the other directories, so those still move.
    private static let regenerableStoreDirectories: Set<String> = ["NetworkCache", "MediaCache"]

    /// Copies each per-space data store, leaving the regenerable caches behind.
    private static func copyDataStores(from: URL, to: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: from.path), !fm.fileExists(atPath: to.path) else { return }
        guard let stores = try? fm.contentsOfDirectory(at: from, includingPropertiesForKeys: nil) else {
            // Unreadable source: fall back to the whole-directory copy rather than migrating nothing.
            copy(from, to: to)
            return
        }
        var skipped = 0
        for store in stores {
            let target = to.appendingPathComponent(store.lastPathComponent, isDirectory: true)
            guard let children = try? fm.contentsOfDirectory(at: store, includingPropertiesForKeys: nil) else {
                copy(store, to: target)
                continue
            }
            do { try fm.createDirectory(at: target, withIntermediateDirectories: true) } catch { continue }
            for child in children {
                if regenerableStoreDirectories.contains(child.lastPathComponent) {
                    skipped += 1
                    continue
                }
                copy(child, to: target.appendingPathComponent(child.lastPathComponent))
            }
        }
        log.notice("Copied \(stores.count, privacy: .public) data stores, skipped \(skipped, privacy: .public) regenerable caches")
    }

    /// Copies what `into` lacks, folder by folder. A folder left by an older build outside the
    /// sandbox (an empty `Extensions`, say) would otherwise stop the whole copy.
    private static func merge(_ from: URL, into to: URL) {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: to.path, isDirectory: &isDir), isDir.boolValue,
              fm.fileExists(atPath: from.path, isDirectory: &isDir), isDir.boolValue,
              let children = try? fm.contentsOfDirectory(at: from, includingPropertiesForKeys: nil)
        else { return copy(from, to: to) }
        for child in children {
            merge(child, into: to.appendingPathComponent(child.lastPathComponent))
        }
    }

    private static func copy(_ from: URL, to: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: from.path), !fm.fileExists(atPath: to.path) else { return }
        do {
            try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: from, to: to)
            log.notice("Copied \(from.lastPathComponent, privacy: .public)")
        } catch {
            log.error("Copy of \(from.path, privacy: .public) failed: \(String(describing: error), privacy: .public)")
        }
    }
}
