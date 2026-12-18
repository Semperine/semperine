// Licensed under GPL-3.0. See LICENSE.
//
//  PageSession+Translate.swift
//  Nook
//
//  Whole-page translation on the Mac with the Translation framework. The script and its
//  handler live in the NookTranslate world, so a page can neither read nor feed them.
//

import Foundation
import Translation
import WebKit

extension PageSession {
    static let translateWorld = WKContentWorld.world(name: "NookTranslate")
    static let translateHandlerName = "nookTranslate"

    /// Hosts that got "Not Now" or Show Original this session: they stay in their own language.
    private static var declinedTranslationHosts: Set<String> = []
    /// Languages whose download was turned down or failed this session, so automatic
    /// translation does not ask again on every page.
    private static var declinedTranslationLanguages: Set<String> = []
    private static let minimumTextForOffer = 200
    /// The system translates a short string in roughly a fifth to half a second, so a page of
    /// several hundred pieces takes minutes end to end. Small batches on several sessions at
    /// once, nearest text first, put what the reader is looking at in English within seconds.
    /// Measured on an M4 Pro: 4 sessions give 4.2 pieces a second, 8 give 5.6, 16 give 6.5.
    private static let translationLanes = 12
    private static let translationBatchSize = 6
    private static let minimumPiecesForProgress = 40

    private static let translateScript: String = {
        guard let url = Bundle.module.url(forResource: "page-translate", withExtension: "js", subdirectory: "Bundled"),
              let source = try? String(contentsOf: url, encoding: .utf8)
        else { return "" }
        return source
    }()

    /// An ordinary web page that is not a PDF.
    public var canTranslate: Bool {
        guard !isDisplayingPDF, let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }

    /// The name of the language pages are translated into: the reader's first preferred
    /// language, as "English" rather than "English (United States)". Named in English, as the
    /// app's own words are: "Translate to French", never "Translate to français".
    public static var translationTargetName: String {
        PageLanguage.reader.languageCode.flatMap { Locale(identifier: "en").localizedString(forLanguageCode: $0.identifier) }
            ?? "Your Language"
    }

    /// The one entry point for menus and the palette: translate, or show the original.
    public func toggleTranslation() {
        if isTranslated {
            // Chosen by the person: the site stays in its own language until the app quits.
            if let host = url.host?.lowercased() { Self.declinedTranslationHosts.insert(host) }
            showOriginal()
        } else {
            if let host = url.host?.lowercased() { Self.declinedTranslationHosts.remove(host) }
            Task { await translatePage() }
        }
    }

    public func showOriginal() {
        resetTranslation()
        Task { _ = await callTranslateScript("restore()") }
    }

    public func declineTranslationOffer() {
        if let host = url.host?.lowercased() { Self.declinedTranslationHosts.insert(host) }
        translationOffer = nil
    }

    /// Ends any translation in flight. The page's text stays as it is.
    func resetTranslation() {
        translationGeneration &+= 1
        translationFeed?.finish()
        translationFeed = nil
        installedTranslation?.cancel()
        installedTranslation = nil
        translationRequest = nil
        translationOffer = nil
        translationSource = nil
        translationForeignOnly = false
        translationProgress = nil
        isTranslated = false
    }

    // MARK: - Offer

    /// After a main-frame load: reads a 2 KB sample of what the page shows and offers translation
    /// when it is in another language the system can translate.
    func offerTranslationIfNeeded() {
        guard canTranslate, !isTranslated,
              let host = url.host?.lowercased(), !Self.declinedTranslationHosts.contains(host)
        else { return }
        let generation = translationGeneration
        Task {
            // Called at commit, before the page has much text. Look again soon and often, so
            // translation starts as the first text arrives rather than after the load ends.
            var detected = await detectSourceLanguage(minimumLength: Self.minimumTextForOffer)
            for delay in [0.15, 0.3, 0.5, 1.0, 2.0] where detected == nil {
                try? await Task.sleep(for: .seconds(delay))
                guard generation == translationGeneration else { return }
                detected = await detectSourceLanguage(minimumLength: Self.minimumTextForOffer)
            }
            guard let source = detected, generation == translationGeneration,
                  PageLanguage.needsTranslation(source, into: PageLanguage.reader)
            else { return }
            let status = await LanguageAvailability().status(from: source, to: PageLanguage.reader)
            guard status != .unsupported, generation == translationGeneration, !isTranslated else { return }
            translationSource = source
            if controller?.settings.translateAutomatically == true,
               !Self.declinedTranslationLanguages.contains(source.minimalIdentifier) {
                Self.log.notice("Translating automatically from \(source.minimalIdentifier, privacy: .public)")
                await translatePage()
                return
            }
            Self.log.notice("Offering translation from \(source.minimalIdentifier, privacy: .public)")
            translationOffer = source
        }
    }

    // MARK: - Translate

    private func translatePage() async {
        guard canTranslate, !isTranslated else { return }
        let generation = translationGeneration
        let target = PageLanguage.reader
        var source = translationSource
        if source == nil { source = await detectSourceLanguage(minimumLength: 1) }
        var foreignOnly = false
        if source.map({ PageLanguage.needsTranslation($0, into: target) }) != true {
            // Mostly in the reader's language already (an English site with Japanese listings, a
            // feed with posts in several languages): translate the parts in another script.
            source = await detectForeignLanguage()
            foreignOnly = true
        }
        guard let source, generation == translationGeneration,
              PageLanguage.needsTranslation(source, into: target)
        else {
            Self.log.notice("Translate: nothing on this page to translate")
            return
        }
        translationForeignOnly = foreignOnly
        translationSource = source
        Self.log.notice("Translating from \(source.minimalIdentifier, privacy: .public), foreign text only: \(foreignOnly)")
        let status = await LanguageAvailability().status(from: source, to: target)
        guard generation == translationGeneration, !isTranslated else { return }
        translationOffer = nil
        switch status {
        case .installed, .supported:
            isTranslated = true
            translationProgress = 0
            if status == .installed, #available(macOS 26, iOS 26, *) {
                let session = TranslationSession(installedSource: source, target: target)
                installedTranslation = Task { await runTranslation(with: session) }
            } else {
                // The host view's .translationTask hands back a session that can show the download
                // sheet; Sequoia has no other way to make one.
                translationRequest = TranslationSession.Configuration(source: source, target: target)
            }
        default:
            return
        }
    }

    /// Translates the page's text, then whatever the page adds, until the translation is reset or
    /// the caller's task ends. Safe to call again for the same page: only untranslated text is sent.
    public func runTranslation(with translator: TranslationSession) async {
        let generation = translationGeneration
        guard isTranslated else { return }
        let (stream, feed) = AsyncStream.makeStream(of: [[String: Any]].self)
        translationFeed?.finish()
        translationFeed = feed
        if let first = await callTranslateScript("start(\(translationForeignOnly))") as? [[String: Any]] { feed.yield(first) }

        // More sessions for the same pair, when the system lets one be made without a view.
        var translators = [translator]
        if #available(macOS 26, iOS 26, *), installedTranslation != nil, let source = translationSource {
            for _ in 1..<Self.translationLanes {
                translators.append(TranslationSession(installedSource: source, target: PageLanguage.reader))
            }
        }

        // A private page's text is kept out of the shared memory, and takes nothing from it.
        let memory = isPrivate ? nil : translationSource.map {
            TranslationMemory.shared.phrases(from: $0, to: PageLanguage.reader)
        }
        let queue = TranslationQueue(memory: memory)
        for await nodes in stream {
            guard generation == translationGeneration else { return }
            // Text seen before (a menu repeated in the footer, a label on every card) is written
            // straight back; the rest waits its turn, nearest the reader first.
            let known = queue.add(nodes)
            if !known.isEmpty { _ = await callTranslateScript("apply(pairs)", arguments: ["pairs": known]) }
            let started = Date()
            let count = queue.pendingCount
            // The first pass always shows its progress; later ones only when the page adds a lot,
            // so a ticker or a chat widget does not keep the ring flickering.
            let showsProgress = translationProgress != nil || count >= Self.minimumPiecesForProgress
            translationPassDone = 0
            translationPassTotal = count
            translationProgress = showsProgress && count > 0 ? 0 : nil
            await withTaskGroup(of: Void.self) { group in
                for translator in translators {
                    group.addTask { @MainActor in await self.drain(queue, with: translator, generation: generation) }
                }
            }
            guard generation == translationGeneration else { return }
            translationProgress = nil
            Self.log.notice("Translated \(count) pieces in \(Date().timeIntervalSince(started), format: .fixed(precision: 1)) s")
        }
    }

    /// One session's share of the queue: takes the nearest few pieces, translates them, writes
    /// them into the page, and goes back for more.
    private func drain(_ queue: TranslationQueue, with translator: TranslationSession, generation: Int) async {
        while generation == translationGeneration, !Task.isCancelled {
            let batch = queue.next(Self.translationBatchSize)
            guard !batch.isEmpty else { return }
            let requests = batch.map { TranslationSession.Request(sourceText: $0.text, clientIdentifier: String($0.index)) }
            do {
                let responses = try await translator.translations(from: requests)
                guard generation == translationGeneration else { return }
                translationPassDone += batch.count
                if translationProgress != nil, translationPassTotal > 0 {
                    translationProgress = min(1, Double(translationPassDone) / Double(translationPassTotal))
                }
                let pairs = responses.flatMap { response -> [[String]] in
                    guard let index = response.clientIdentifier.flatMap(Int.init) else { return [] }
                    return queue.finish(index, with: response.targetText)
                }
                if !pairs.isEmpty { _ = await callTranslateScript("apply(pairs)", arguments: ["pairs": pairs]) }
            } catch {
                // Cancelled download sheet, missing model, or the task ended: put the page back.
                guard generation == translationGeneration, !Task.isCancelled else { return }
                Self.log.error("Translation failed: \(error.localizedDescription, privacy: .public)")
                // A turned-down download fails here too: do not ask for that language on every page.
                if let source = translationSource { Self.declinedTranslationLanguages.insert(source.minimalIdentifier) }
                showOriginal()
                return
            }
        }
    }

    // MARK: - Script

    private func detectSourceLanguage(minimumLength: Int) async -> Locale.Language? {
        guard let sample = await callTranslateScript("sample()") as? [String: Any],
              let text = sample["text"] as? String, text.count >= minimumLength
        else { return nil }
        let declared = sample["lang"] as? String
        // About 15 ms for a full sample, so not on the main actor.
        return await Task.detached(priority: .utility) { PageLanguage.detect(sample: text, declared: declared) }.value
    }

    /// The language of the page's text that is in a script other than Latin, if it has any.
    private func detectForeignLanguage() async -> Locale.Language? {
        guard let sample = await callTranslateScript("foreign()") as? [String: Any],
              let text = sample["text"] as? String, !text.isEmpty
        else { return nil }
        return await Task.detached(priority: .utility) { PageLanguage.detect(sample: text, declared: nil) }.value
    }

    /// Installs the script in the main frame's NookTranslate world if needed, then runs `call`.
    private func callTranslateScript(_ call: String, arguments: [String: Any] = [:]) async -> Any? {
        guard let webView = primaryWebView, !Self.translateScript.isEmpty else { return nil }
        let body = Self.translateScript + "\nreturn window.__nookTranslate.\(call);"
        do {
            return try await webView.callAsyncJavaScript(body, arguments: arguments, in: nil, contentWorld: Self.translateWorld)
        } catch {
            Self.log.error("Translate script failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}

/// The pieces of a page waiting for translation, nearest the reader first, with each distinct
/// string translated once however many places it appears.
@MainActor
final class TranslationQueue {
    struct Piece {
        let index: Int
        let text: String
    }

    private struct Entry {
        let text: String
        var ids: [String]
        var rank: Int
        var translation: String?
        var taken = false
    }

    private var entries: [Entry] = []
    private var indexByText: [String: Int] = [:]
    private var order: [Int] = []
    private let memory: TranslationMemory.Phrases?

    init(memory: TranslationMemory.Phrases? = nil) { self.memory = memory }

    var pendingCount: Int { entries.filter { !$0.taken && $0.translation == nil }.count }

    /// Files the pieces. Returns id and translation pairs for any whose text is already known.
    func add(_ nodes: [[String: Any]]) -> [[String]] {
        var known: [[String]] = []
        for node in nodes {
            guard let id = node["id"] as? String, let text = node["text"] as? String else { continue }
            let place = (node["p"] as? Int ?? 1) * 1_000_000 + min(node["d"] as? Int ?? 0, 999_999)
            if let index = indexByText[text] {
                if let translation = entries[index].translation {
                    known.append([id, translation])
                } else {
                    entries[index].ids.append(id)
                    entries[index].rank = min(entries[index].rank, place)
                }
            } else if let remembered = memory?.translation(of: text) {
                // Translated earlier this session, on this page or another: no wait at all.
                indexByText[text] = entries.count
                entries.append(Entry(text: text, ids: [], rank: place, translation: remembered))
                known.append([id, remembered])
            } else {
                indexByText[text] = entries.count
                entries.append(Entry(text: text, ids: [id], rank: place))
            }
        }
        order = entries.indices.filter { !entries[$0].taken && entries[$0].translation == nil }
            .sorted { entries[$0].rank < entries[$1].rank }
        return known
    }

    /// The next few pieces nobody has taken.
    func next(_ count: Int) -> [Piece] {
        let taken = Array(order.prefix(count))
        order.removeFirst(taken.count)
        for index in taken { entries[index].taken = true }
        return taken.map { Piece(index: $0, text: entries[$0].text) }
    }

    /// Records a translation and returns the id and translation pair for every place it goes.
    func finish(_ index: Int, with translation: String) -> [[String]] {
        guard entries.indices.contains(index) else { return [] }
        entries[index].translation = translation
        memory?.remember(entries[index].text, as: translation)
        let ids = entries[index].ids
        entries[index].ids = []
        return ids.map { [$0, translation] }
    }
}

/// Phrases already translated since launch, by language pair, so a site's menus and labels are
/// instant on its second page and in other tabs. Memory only: nothing is written to disk, and
/// private pages are never added.
@MainActor
final class TranslationMemory {
    static let shared = TranslationMemory()

    final class Phrases {
        private static let limit = 20_000
        private var translations: [String: String] = [:]

        func translation(of text: String) -> String? { translations[text] }

        func remember(_ text: String, as translation: String) {
            // Simple and bounded: past the limit the memory starts over.
            if translations.count >= Self.limit { translations.removeAll(keepingCapacity: true) }
            translations[text] = translation
        }
    }

    private var pairs: [String: Phrases] = [:]

    func phrases(from source: Locale.Language, to target: Locale.Language) -> Phrases {
        let key = source.minimalIdentifier + ">" + target.minimalIdentifier
        if let existing = pairs[key] { return existing }
        let made = Phrases()
        pairs[key] = made
        return made
    }
}
