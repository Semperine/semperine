// Licensed under GPL-3.0. See LICENSE.
//
//  Downloads.swift
//  NookiOS
//
//  WKDownload straight into the app's Documents directory, which Files shows
//  because Info.plist sets UIFileSharingEnabled. The Mac's DownloadManager,
//  with its panel and its resume data, does not come along.
//
//  A private tab's download goes to a temporary folder instead, which closing the
//  private tabs (and the next launch) empties: it is kept only where the person
//  chooses to save it from the share sheet that opens when it finishes.
//

import Foundation
import WebKit
import OSLog

final class IOSDownload: NSObject, WKDownloadDelegate {
    private let logger = Logger(subsystem: "com.gstudios.nook", category: "Downloads")
    let isPrivate: Bool
    /// Where the file is being written, once WebKit has asked.
    private(set) var destination: URL?
    private(set) var succeeded = false
    private let onFinish: @MainActor (IOSDownload) -> Void

    init(isPrivate: Bool, onFinish: @escaping @MainActor (IOSDownload) -> Void) {
        self.isPrivate = isPrivate
        self.onFinish = onFinish
    }

    func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String,
        completionHandler: @escaping (URL?) -> Void
    ) {
        let target = Self.destination(for: suggestedFilename, isPrivate: isPrivate)
        destination = target
        completionHandler(target)
    }

    func downloadDidFinish(_ download: WKDownload) {
        logger.notice("download finished")
        succeeded = true
        finish()
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        logger.error("download failed: \(error.localizedDescription, privacy: .public)")
        finish()
    }

    private func finish() {
        Task { @MainActor in onFinish(self) }
    }

    /// Private downloads wait here until saved elsewhere or thrown away.
    static var privateDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Private Downloads", isDirectory: true)
    }

    /// Deletes every private download still on the device.
    static func clearPrivateDownloads() {
        try? FileManager.default.removeItem(at: privateDirectory)
    }

    /// A free path in Documents, or in the private folder. WKDownload refuses a destination that exists.
    static func destination(for suggestedFilename: String, isPrivate: Bool) -> URL {
        let name = suggestedFilename.isEmpty ? "download" : suggestedFilename
        let folder: URL
        if isPrivate {
            folder = privateDirectory
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } else {
            folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        }
        var target = folder.appendingPathComponent(name)
        var index = 1
        while FileManager.default.fileExists(atPath: target.path) {
            let base = (name as NSString).deletingPathExtension
            let ext = (name as NSString).pathExtension
            let candidate = ext.isEmpty ? "\(base) \(index)" : "\(base) \(index).\(ext)"
            target = folder.appendingPathComponent(candidate)
            index += 1
        }
        return target
    }
}
