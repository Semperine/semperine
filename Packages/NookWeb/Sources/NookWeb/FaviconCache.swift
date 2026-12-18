// Licensed under GPL-3.0. See LICENSE.
//
//  FaviconCache.swift
//  Nook
//
//  Global favicon cache, shared across profiles by design to raise the hit rate and avoid
//  duplicate downloads. Memory LRU of 200 entries plus a disk cache at
//  ~/Library/Caches/FaviconCache/{key}.png that survives relaunch. Disk I/O runs on a
//  background queue.
//

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import SwiftUI

public final class FaviconCache: @unchecked Sendable {
    public static let shared = FaviconCache()

    public static let maxMemoryEntries = 200

    private struct Entry {
        let nsImage: PlatformImage
        let image: SwiftUI.Image
    }

    private var memory: [String: Entry] = [:]
    /// Insertion order for LRU eviction.
    private var order: [String] = []
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "favicon.cache", attributes: .concurrent)

    public let directory: URL = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        let dir = caches.appendingPathComponent("FaviconCache")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private init() {}

    /// Cache key for a page: the host, plus `_port` when the port is not the scheme's default.
    public static func key(for url: URL) -> String? {
        guard let host = url.host else { return nil }
        guard let port = url.port, port != (url.scheme == "https" ? 443 : 80) else { return host }
        return "\(host)_\(port)"
    }

    // MARK: - Lookup

    /// Memory cache only, synchronous.
    public func image(for key: String) -> PlatformImage? {
        lock.withLock { memory[key]?.nsImage }
    }

    /// Memory cache only, as a SwiftUI image.
    public func swiftUIImage(for key: String) -> SwiftUI.Image? {
        lock.withLock { memory[key]?.image }
    }

    /// Memory first, then disk off the main thread. A disk hit is promoted to memory.
    public func cachedImage(for key: String) async -> PlatformImage? {
        if let hit = image(for: key) { return hit }
        return await withCheckedContinuation { continuation in
            queue.async {
                let image = self.readFromDisk(key)
                if let image { self.insert(Entry(nsImage: image, image: SwiftUI.Image(platformImage: image)), for: key) }
                continuation.resume(returning: image)
            }
        }
    }

    /// Synchronous disk read with promotion to memory. For startup restore of a few visible rows.
    public func imageFromDiskSync(for key: String) -> PlatformImage? {
        guard let image = readFromDisk(key) else { return nil }
        insert(Entry(nsImage: image, image: SwiftUI.Image(platformImage: image)), for: key)
        return image
    }

    /// How long a stored favicon is trusted before a visit fetches it again.
    public static let maxAge: TimeInterval = 24 * 60 * 60

    /// True when the disk copy is older than `maxAge`. Memory-only entries (private pages) are never stale.
    public func isStale(_ key: String) async -> Bool {
        let url = fileURL(key)
        return await withCheckedContinuation { continuation in
            queue.async {
                let modified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
                continuation.resume(returning: modified.map { -$0.timeIntervalSinceNow > Self.maxAge } ?? false)
            }
        }
    }

    // MARK: - Store

    /// Stores in memory and writes a PNG to disk.
    public func store(_ image: PlatformImage, for key: String) {
        store(image, for: key, toDisk: true)
    }

    func store(_ image: PlatformImage, for key: String, toDisk: Bool) {
        insert(Entry(nsImage: image, image: SwiftUI.Image(platformImage: image)), for: key)
        guard toDisk else { return }
        // PNG encoding is CPU work, not I/O; do it on the caller.
        guard let png = Self.flattenedPNG(image) ?? image.pngData() else { return }
        let url = fileURL(key)
        queue.async(flags: .barrier) {
            try? png.write(to: url)
        }
    }

    // MARK: - Maintenance

    public func clear() {
        lock.withLock {
            memory.removeAll()
            order.removeAll()
        }
        let dir = directory
        queue.async(flags: .barrier) {
            try? FileManager.default.removeItem(at: dir)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    /// Entry counts in memory and on disk.
    public func stats() -> (memory: Int, disk: Int) {
        let memoryCount = lock.withLock { memory.count }
        let diskCount = (try? FileManager.default.contentsOfDirectory(atPath: directory.path).count) ?? 0
        return (memoryCount, diskCount)
    }

    /// Keys currently in memory.
    public var memoryKeys: [String] {
        lock.withLock { Array(memory.keys) }
    }

    // MARK: - Private

    private func insert(_ entry: Entry, for key: String) {
        var evicted: [String] = []
        lock.withLock {
            memory[key] = entry
            order.removeAll { $0 == key }
            order.append(key)
            if memory.count > Self.maxMemoryEntries {
                let count = memory.count - Self.maxMemoryEntries + 20
                evicted = Array(order.prefix(count))
                for old in evicted { memory.removeValue(forKey: old) }
                order.removeFirst(min(count, order.count))
            }
        }
        guard !evicted.isEmpty else { return }
        let urls = evicted.map(fileURL)
        queue.async(flags: .barrier) {
            for url in urls { try? FileManager.default.removeItem(at: url) }
        }
    }

    private func fileURL(_ key: String) -> URL {
        directory.appendingPathComponent(fileName(key))
    }

    /// Only [A-Za-z0-9._-] survive; the rest (IPv6 colons, slashes) become `_`.
    func fileName(_ key: String) -> String {
        let safe = key.unicodeScalars.map { c -> Character in
            let ok = c.isASCII && (c.properties.isAlphabetic || ("0"..."9").contains(c) || "._-".unicodeScalars.contains(c))
            return ok ? Character(c) : "_"
        }
        return String(safe) + ".png"
    }

    private func readFromDisk(_ key: String) -> PlatformImage? {
        guard let data = try? Data(contentsOf: fileURL(key)), let image = PlatformImage(data: data) else { return nil }
        // One stored before downloads were checked: drop it so the site's icon is fetched again.
        guard Self.isVisible(image) else {
            try? FileManager.default.removeItem(at: fileURL(key))
            return nil
        }
        return image
    }

    /// The icon redrawn into a plain RGBA bitmap, then encoded. An `.ico` with a 1-bit mask
    /// (Wikipedia's) draws solid, but encoded as it was decoded on the phone it kept only its
    /// faint raw alpha, so it came back from disk a ghost.
    static func flattenedPNG(_ image: PlatformImage) -> Data? {
        #if os(macOS)
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        #else
        guard let cg = image.cgImage else { return nil }
        #endif
        guard let context = CGContext(
            data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        guard let flat = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, flat, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// False for an icon that decodes as next to nothing. Wikipedia's 16-colour `.ico` comes out of
    /// the system decoder at about 5% opacity everywhere (seen 2026-12-14), a ghost of a W on any ground.
    public static func isVisible(_ image: PlatformImage) -> Bool {
        #if os(macOS)
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return false }
        #else
        guard let cg = image.cgImage else { return false }
        #endif
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(
            data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return true }
        context.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
        var solid = 0
        for i in stride(from: 3, to: pixels.count, by: 4) where pixels[i] > 128 { solid += 1 }
        return solid >= 4
    }
}
