// Licensed under GPL-3.0. See LICENSE.
import NookSettings
import SwiftUI
import NookDesign

// The site search list left Settings on 2026-12-12 (owner: "annoying, remove that"); the command
// palette still searches a site after its prefix and Tab, and draws the site's chip in this colour.
extension SiteSearchEntry {
    /// The swatch colour stored on the entry as a hex string.
    public var color: Color {
        Color(hex: colorHex)
    }
}
