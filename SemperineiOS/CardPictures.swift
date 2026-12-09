// Licensed under GPL-3.0. See LICENSE.
//
//  CardPictures.swift
//  NookiOS
//
//  The tab view's pictures, kept between launches, so a tab that has not been opened since
//  the app started still shows its page rather than a blank card. Saved tabs only: a
//  private page's picture never leaves memory. The files sit in the app's own cache,
//  unreadable while the phone is locked, and go when their tab does.
//

import UIKit
import NookWeb

@MainActor
enum CardPictures {
    private static let memory = NSCache<NSUUID, UIImage>()
    private static let folder: URL = {
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TabPictures", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    private static func file(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString + ".jpg") }

    /// Every picture a saved page takes of itself from here on is kept.
    static func start() {
        PageSession.onSwitcherSnapshot = { id, image in
            memory.setObject(image, forKey: id as NSUUID)
            let url = file(id)
            Task.detached(priority: .utility) {
                guard let data = image.jpegData(compressionQuality: 0.6) else { return }
                try? data.write(to: url, options: [.atomic, .completeFileProtection])
            }
        }
    }

    static func picture(for id: UUID) -> UIImage? {
        if let image = memory.object(forKey: id as NSUUID) { return image }
        guard let image = UIImage(contentsOfFile: file(id).path) else { return nil }
        memory.setObject(image, forKey: id as NSUUID)
        return image
    }

    /// Drops the pictures of tabs that are no longer open.
    static func prune(isOpen: (UUID) -> Bool) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names {
            guard let id = UUID(uuidString: String(name.dropLast(4))), !isOpen(id) else { continue }
            memory.removeObject(forKey: id as NSUUID)
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }
}
