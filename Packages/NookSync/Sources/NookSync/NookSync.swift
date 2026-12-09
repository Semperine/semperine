// Licensed under GPL-3.0. See LICENSE.
import Foundation
import NookTabsCore

/// Namespace marker; the sync engine and mapping types live in their own files.
public enum NookSync {}

/// Semperine's CloudKit container, the same on the Mac and the iPhone so they sync with each other.
public enum SyncContainer {
    public static let id = "iCloud.com.aaronrolston.semperine"
}
