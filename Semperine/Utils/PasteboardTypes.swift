// Licensed under GPL-3.0. See LICENSE.
import AppKit

struct PasteboardType {
    static let tab = NSPasteboard.PasteboardType("com.Nook.tab")
}


extension NSPasteboard {
    /// Writes `string` in place of what the pasteboard held. `localOnly` keeps it on this Mac,
    /// off Universal Clipboard: a private window's copies must not reach the owner's other devices.
    func setString(_ string: String, localOnly: Bool) {
        prepareForNewContents(with: localOnly ? .currentHostOnly : [])
        setString(string, forType: .string)
    }
}
