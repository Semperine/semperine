// Licensed under GPL-3.0. See LICENSE.
//
//  RecentSearches.swift
//  NookiOS
//
//  What was searched for from the address field, most recent first, as Safari keeps it.
//  Kept on this phone only: never synced, never sent. Private tabs add nothing, and Clear
//  History in Settings clears it too.
//

import Foundation
import Observation

@MainActor
@Observable
final class RecentSearches {
    static let shared = RecentSearches()

    private static let key = "phone.recentSearches"
    private static let limit = 20

    private(set) var items: [String]

    private init() {
        items = UserDefaults.standard.stringArray(forKey: Self.key) ?? []
    }

    /// Puts a search first, once: the same words searched again move up rather than repeat.
    func add(_ query: String) {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, query.count <= 200 else { return }
        items.removeAll { $0.caseInsensitiveCompare(query) == .orderedSame }
        items.insert(query, at: 0)
        if items.count > Self.limit { items.removeLast(items.count - Self.limit) }
        save()
    }

    func remove(_ query: String) {
        items.removeAll { $0 == query }
        save()
    }

    func clear() {
        items = []
        save()
    }

    private func save() {
        UserDefaults.standard.set(items, forKey: Self.key)
    }
}
