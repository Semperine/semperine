// Licensed under GPL-3.0. See LICENSE.
//
//  NookDesign.swift
//  Nook
//
//  Single source of truth for radii, spacing, sizes, type, motion,
//  surfaces, and elevation. No literal radius, font size, shadow, or
//  animation duration may appear in the UI layer outside this file.
//

import SwiftUI
#if canImport(AppKit)
import AppKit
import CoreText
#elseif canImport(UIKit)
import UIKit
#endif

public enum NookDesign {

    // MARK: - Radius (all continuous / squircle)

    public enum Radius {
        public static let xs: CGFloat = 4      // favicon
        public static let sm: CGFloat = 6      // icon button, menu item, small chip
        #if os(macOS)
        // Rounder than AppKit's, toward the phone's 18 pt rows and 30 pt cards, at pointer size.
        public static let md: CGFloat = 10     // tab row, nav button, URL bar
        public static let lg: CGFloat = 16     // essentials tile, card, settings group
        public static let xl: CGFloat = 20     // dialog, toast
        #else
        public static let md: CGFloat = 8      // tab row, nav button, URL bar
        public static let lg: CGFloat = 12     // essentials tile, card, settings group
        public static let xl: CGFloat = 16     // dialog, toast
        #endif
        public static let xxl: CGFloat = 24    // command palette
        /// The website frame. Concentric with the macOS window corner (about 22) across the 8pt inset.
        public static let page: CGFloat = 14

        public static func shape(_ radius: CGFloat) -> RoundedRectangle {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
        }
    }

    // MARK: - Spacing

    public enum Spacing {
        public static let xxs: CGFloat = 2
        public static let xs: CGFloat = 4
        public static let sm: CGFloat = 6
        public static let md: CGFloat = 8
        public static let lg: CGFloat = 12
        public static let xl: CGFloat = 16
        public static let xxl: CGFloat = 20
        public static let xxxl: CGFloat = 24

        public static let sidebarInset: CGFloat = 8
        public static let favoriteGap: CGFloat = 8     // between favorite tiles
        public static let rowGap: CGFloat = 2
        public static let sectionGap: CGFloat = 10
        #if os(iOS)
        // A phone row is read at arm's length and tapped with a thumb: more room at the edges.
        public static let rowPadding: CGFloat = 18
        #else
        public static let rowPadding: CGFloat = 11
        #endif
        #if os(iOS)
        // Depth 5 at 20 would eat 100 of a 390pt phone row.
        public static let folderIndent: CGFloat = 16
        #else
        public static let folderIndent: CGFloat = 20
        #endif
        public static let sidebarTop: CGFloat = 52     // the unified title band; the lights sit centred in it
        public static let trafficLights: CGFloat = 88  // leading space the traffic lights take in the title row
        public static let titleFade: CGFloat = 20      // trailing fade on long row titles
    }

    // MARK: - Browser Frame

    public enum Chrome {
        /// Window inset around web content (20px on Retina).
        public static let pageInset: CGFloat = 10
    }

    // MARK: - Size

    public enum Size {
        #if os(iOS)
        public static let row: CGFloat = 44
        #else
        public static let row: CGFloat = 32
        #endif
        public static let iconButton: CGFloat = 28
        public static let favoriteTile: CGFloat = 40   // a favorite tile's height; at the default sidebar width tiles are 55 pt wide
        public static let favoriteBorder: CGFloat = 2  // the selected favorite's edge
        public static let favoriteGlowScale: CGFloat = 2   // pixels per point of the blurred favicon behind a tile
        public static let favoriteGlowBlur: CGFloat = 0.25 // its blur radius as a fraction of the tile
        public static let themeKnob: CGFloat = 56      // the theme editor's noise knob
        #if os(iOS)
        public static let favicon: CGFloat = 22
        #else
        public static let favicon: CGFloat = 18
        #endif
        public static let essentialsTile: CGFloat = 44
        public static let essentialsFavicon: CGFloat = 20
        public static let navRow: CGFloat = 28
        #if os(iOS)
        // The floating bar's control row. 50 clears the 44pt touch minimum with
        // room for the field's own inset.
        public static let bottomBar: CGFloat = 52
        #else
        public static let bottomBar: CGFloat = 40
        #endif
        #if os(iOS)
        public static let spaceIcon: CGFloat = 19      // switcher and header symbol
        public static let rowGlyph: CGFloat = 16       // inline glyphs in a row: audio, lock, chevron
        #else
        public static let spaceIcon: CGFloat = 14      // switcher and header symbol
        public static let rowGlyph: CGFloat = 13       // inline glyphs in a row: audio, lock, chevron
        #endif
        public static let rowButton: CGFloat = 20      // hover-only close/unload button in a row
        public static let cornerButton: CGFloat = 14   // button tucked into a tile corner, kept off the tile's centre
        public static let hairlineWidth: CGFloat = 1   // 1pt rule
        public static let loadBar: CGFloat = 2         // page load progress along the top of Peek and the mini window
        public static let dropTail: CGFloat = 100      // empty drop target height below the last row
        public static let dialogMaxWidth: CGFloat = 500
        public static let chromeControl: CGFloat = 32  // title row, URL bar and search field height
        public static let pipSkip: CGFloat = 48        // PiP skip buttons, as in the system PiP window
        public static let pipPlay: CGFloat = 64        // PiP play/pause, as in the system PiP window
        public static let pipScrub: CGFloat = 4        // PiP scrubber track
        public static let spaceTarget: CGFloat = 32    // space switcher button
        public static let libraryList: CGFloat = 420   // preferred width of the library's History and Downloads
        public static let librarySpaces: CGFloat = 840 // ...and of its Spaces page
        public static let libraryMin: CGFloat = 417    // narrowest the library gets, whatever the window
        public static let libraryEdgeGap: CGFloat = 56 // window width the library leaves uncovered

        // Settings
        public static let settingsChip: CGFloat = 22           // tinted icon chip in the settings sidebar
        public static let settingsIcon: CGFloat = 32           // icon tile in a settings list row
        public static let statusDot: CGFloat = 8               // inline state dot in a settings row
        public static let fieldNarrow: CGFloat = 100           // numeric field, inline progress bar
        public static let textEditorHeight: CGFloat = 200      // multi-line editor, scrolling value box

        // Sheet scale, smallest to largest
        public static let sheetSmallWidth: CGFloat = 450       // single-record editor
        public static let sheetSmallHeight: CGFloat = 360
        public static let sheetMediumWidth: CGFloat = 600      // record detail
        public static let sheetMediumHeight: CGFloat = 500
        public static let sheetLargeWidth: CGFloat = 800       // data management browser
        public static let sheetLargeHeight: CGFloat = 600
    }

    /// Sidebar navigation/footer controls, sized independently of inline row actions.
    public enum SidebarChrome {
        /// Resize indicator colors for a space with no custom palette.
        public static let defaultResizeLight = Color(.sRGB, red: 130 / 255, green: 149 / 255, blue: 247 / 255)
        public static let defaultResizeDark = Color(.sRGB, red: 145 / 255, green: 153 / 255, blue: 172 / 255)
        public static let icon: CGFloat = 15
        public static let button: CGFloat = 30
        public static let gap: CGFloat = 2
        public static let trafficLightsInset: CGFloat = 84   // 12pt past the zoom button, as in Arc
        public static let footerSideReserve: CGFloat = 66
    }

    /// Sidebar tab cards. Keep these separate from general chrome/control sizing.
    public enum Tab {
        #if os(iOS)
        // A tad more compact (owner, 2026-12-15: rows and the current tab's plate "a bit too
        // big"); it was 58 with an 18 pt corner and an 18 pt title.
        public static let height: CGFloat = 50
        #else
        // The phone's row at pointer size: the same proportions of height, corner, icon and
        // type (58, 18, 22 and 18 there), so a tab reads as the same object on both.
        public static let height: CGFloat = 40   // 36 until the minimal sidebar (owner, 2026-12-13)
        #endif
        public static let verticalInset: CGFloat = 1
        public static let stride: CGFloat = height + verticalInset * 2
        #if os(iOS)
        public static let radius: CGFloat = 15
        #else
        public static let radius: CGFloat = 11
        #endif
        #if os(iOS)
        public static let font = NookDesign.Font.allo(17, weight: .semibold)  // tab title, a point under the body
        #else
        /// Medium, a step lighter than the rest of the chrome, so a column of titles reads
        /// quietly (owner, 2026-12-13: "too many conflicting… tones of white").
        public static let font = NookDesign.Font.allo(15, weight: .medium) // a size up, big and calm (owner, 2026-12-13)
        /// Titles of tabs other than the current one sit a step back; the current one is whole.
        public static let restingTitleOpacity: Double = 0.72
        #endif

        public static let pressScale: CGFloat = 0.985
        public static let dragScale: CGFloat = 1.025
        public static let dragOpacity: Double = 0.96
        public static let previewPadding: CGFloat = 12
        public static let liftShadowRadius: CGFloat = 8
        public static let liftShadowY: CGFloat = 3
        public static let liftShadowOpacity: Double = 0.20
        public static let dropIndicatorHeight: CGFloat = 2
        public static let dropIndicatorDot: CGFloat = 6
    }

    // MARK: - Type

    public enum Font {
        // Both apps are set in Allo (SIL Open Font License): the phone at arm's length, larger
        // and a step heavier; the Mac at pointer size. Each app bundles the four faces. A
        // missing face falls back to the system font at the same size.
        private static func allo(_ size: CGFloat, _ face: String) -> SwiftUI.Font {
            .custom("Allo-\(face)", fixedSize: size)
        }

        /// Allo at a size no token covers, for a view that must pick its own. The four bundled
        /// faces stand for every weight: bold and heavier are Bold, lighter than medium is Regular.
        public static func allo(_ size: CGFloat, weight: SwiftUI.Font.Weight = .regular) -> SwiftUI.Font {
            let face: String
            switch weight {
            case .bold, .heavy, .black: face = "Bold"
            case .semibold: face = "SemiBold"
            case .medium: face = "Medium"
            default: face = "Regular"
            }
            return allo(size, face)
        }

        #if os(macOS)
        /// Registers the Allo faces bundled with the Mac app, before the first window draws. The
        /// phone lists them under `UIAppFonts` instead.
        public static func registerBundledFonts(in bundle: Bundle = .main) {
            let urls = (bundle.urls(forResourcesWithExtension: "otf", subdirectory: nil) ?? [])
                + (bundle.urls(forResourcesWithExtension: "otf", subdirectory: "Fonts") ?? [])
            let faces = urls.filter { $0.lastPathComponent.hasPrefix("Allo-") }
            guard !faces.isEmpty else { return }
            CTFontManagerRegisterFontURLs(faces as CFArray, .process, true, nil)
        }
        #endif

        #if os(iOS)
        public static let hero = allo(56, "SemiBold")
        public static let display = allo(32, "Bold")
        public static let titleLarge = allo(24, "Bold")
        public static let heading = allo(20, "SemiBold")
        public static let serifTitle = SwiftUI.Font.system(size: 26, weight: .semibold, design: .serif)
        public static let title = allo(19, "SemiBold")
        public static let label = allo(18, "SemiBold")
        public static let body = allo(18, "SemiBold")
        public static let bodyRegular = allo(17, "Regular")
        public static let secondary = allo(15, "Medium")
        public static let caption = allo(14, "SemiBold")
        public static let captionStrong = allo(14, "SemiBold")
        public static let micro = allo(11, "SemiBold")
        public static let mono = SwiftUI.Font.system(size: 14, weight: .regular, design: .monospaced)
        #else
        // The Mac keeps its pointer-sized scale. Each role has the phone's face, so the two
        // scales differ in size only.
        public static let hero = allo(48, "SemiBold")          // empty-state glyphs only
        public static let display = allo(28, "Bold")           // empty-state titles
        public static let titleLarge = allo(20, "Bold")        // panel titles
        public static let heading = allo(17, "SemiBold")       // settings pane title, dialog title
        public static let serifTitle = SwiftUI.Font.system(size: 22, weight: .semibold, design: .serif) // load error page title
        public static let title = allo(15, "SemiBold")         // palette input, toast title
        public static let label = allo(13, "SemiBold")         // space name, folder name
        public static let body = allo(13, "SemiBold")          // tab title, menu item, settings row
        public static let bodyRegular = allo(13, "Regular")    // paragraphs, descriptions
        public static let secondary = allo(12, "Medium")       // URL bar, popup button
        public static let caption = allo(11, "SemiBold")       // counts, shortcuts, subtitles
        public static let captionStrong = allo(11, "SemiBold") // section headers
        public static let micro = allo(9, "SemiBold")          // badges only
        public static let mono = SwiftUI.Font.system(size: 12, weight: .regular, design: .monospaced) // developer bar address
        #endif
    }

    // MARK: - Motion

    public enum Motion {
        public static let tabReorder = Animation.easeOut(duration: 0.10)
        public static let tabCloseDuration: TimeInterval = 0.20
        public static let tabClose = Animation.easeOut(duration: tabCloseDuration)
        public static let tabLandingDuration: TimeInterval = 0.10
        public static let quick = Animation.easeOut(duration: 0.12)      // hover, press
        /// A highlight under the pointer shows and leaves at once (owner, 2026-12-14: "Instant
        /// transition, I hate seeing it take a second to show stuff"); leaving faded until then.
        public static func hover(_ isOn: Bool) -> Animation? { nil }
        public static let standardDuration: TimeInterval = 0.22          // `standard`, for AppKit animations
        public static let standard = Animation.smooth(duration: standardDuration)    // selection, reveal, fold
        /// A folder opening or closing, on both apps: quick but smooth (owner, 2026-12-15:
        /// "Folders need to have a quick but smooth transition to open and close"; instant from
        /// 2026-12-14 until then). The rows below slide, the folder's own rows fade.
        public static let fold = Animation.smooth(duration: 0.2)
        /// The phone's chrome: quick, with a little overshoot. Bars, folds, tiles, the page stepping back.
        /// A touch quicker and calmer since 2026-12-19 (owner: the tab list's opening "a tiny bit
        /// faster but keep it super smooth, feels a little jittery"; was response 0.32, damping 0.86).
        public static let bouncy = Animation.spring(response: 0.28, dampingFraction: 0.92)
        public static let press = Animation.spring(response: 0.22, dampingFraction: 0.78)   // a control under the finger
        public static let pulseDuration: TimeInterval = 0.5              // one fade of `nookPulse`, down or back up
        public static let pulse = Animation.easeInOut(duration: pulseDuration).repeatForever(autoreverses: true)
        public static let pulseDim: Double = 0.4                          // opacity at the bottom of a pulse
        public static let spring = Animation.snappy(duration: 0.3)      // palette, dialog, toast, drag reorder, gesture-tracked motion
        public static let pageSettle = Animation.spring(response: 0.25, dampingFraction: 1)  // the space pager's settle, so the dots land with the pages
        public static let librarySpring = Spring(response: 0.25, dampingRatio: 1)   // library open, close and release, the pager's spring
        public static let libraryRubberBand: CGFloat = 0.55              // resistance past fully open
        public static let libraryVelocityWindow: TimeInterval = 0.1      // swipe samples older than this are dropped from the velocity
        public static let swipeAxisLock: CGFloat = 10                    // points of travel before a swipe commits to an axis
        public static let swipeIdleTimeout: TimeInterval = 1             // a tracked swipe with no event this long is over
    }

    // MARK: - Surface

    public enum Surface {
        #if os(macOS)
        // On the Mac every grey leans toward the accent's blue (owner, 2026-12-08), so these
        // are the tinted ink, not the neutral primary.
        public static let fill = ink.opacity(0.045)                     // hover, idle tile
        public static let fillPressed = ink.opacity(0.08)
        #else
        public static let fill = Color.primary.opacity(0.045)           // hover, idle tile
        /// The address capsule, round buttons and tiles: in dark, `plateTint` rather than white,
        /// which read as a flat grey on the blue-grey chrome (owner, 2026-12-12: "make the
        /// regular dark mode tabs less gray too"); black over the light ground.
        public static let fillPressed = Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: plateTint.red, green: plateTint.green, blue: plateTint.blue, alpha: 0.09)
                : UIColor.black.withAlphaComponent(0.08)
        })
        #endif
        /// What the chosen tab's plate and the pressed fills lay over dark chrome, on both apps:
        /// a pale blue, so they come out a darker, bluer step of the ground instead of the mid
        /// grey white made.
        public static let plateTint = (red: 0.75, green: 0.80, blue: 1.0)
        public static let tintOpacity: Double = 0.18                       // accent-tinted control: chosen chip, own chat message
        public static let mediaScrim = Color.black.opacity(0.35)           // controls over video
        #if os(macOS)
        public static let hairline = ink.opacity(0.08)
        #else
        public static let hairline = Color.primary.opacity(0.08)
        #endif
        public static let unloadedOpacity: Double = 1   // every row reads the same; selection is the only state shown
        /// A selected favorite tile's fill, as Arc draws it: white, halved in an inactive window.
        public static func favoriteSelectedFill(dark: Bool, dimmed: Bool) -> Color {
            Color.white.opacity((dark ? 0.45 : 0.8) * (dimmed ? 0.5 : 1))
        }
        /// Opacity of the blurred favicon behind a favorite tile.
        public static func favoriteGlowOpacity(dark: Bool, hovered: Bool, dimmed: Bool) -> Double {
            // No colored halo: tiles stay neutral and the favicon is the only color.
            0
        }
        public static let favoriteDimmedBorderOpacity: Double = 0.2
        public static let dropBorderIdle = Color.secondary.opacity(0.3)    // dashed empty-state drop target
        public static let dropBorderActive = Color.primary.opacity(0.4)    // dashed drop target while dragging
        /// Destructive action fill. Kept at the value the dialog buttons shipped with.
        public static let danger = Color(hex: "#F60000")
        public static let scrim = Color.black.opacity(0.4)                 // modal dimming behind a dialog

        // MARK: Shared with the phone
        // The Mac and the phone read these same values, so a change here changes both apps.

        /// One colour for each appearance, the same on the Mac and the phone. sRGB components.
        public static func appearance(light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat)) -> Color {
            #if os(macOS)
            Color(nsColor: NSColor(name: nil) { appearance in
                let c = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
                return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
            })
            #else
            Color(uiColor: UIColor { traits in
                let c = traits.userInterfaceStyle == .dark ? dark : light
                return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
            })
            #endif
        }
        /// The app's one flat colour, for a switch that is on and a mark that is checked: the
        /// system's blue turned a hair toward green. Kept in step with each app's AccentColor
        /// asset. On the phone, chosen buttons wear the whole film instead.
        public static let accent = appearance(light: (0, 0.518, 0.960), dark: (0.039, 0.573, 0.980))
        // Two steps, both neutral with a slight lean toward the accent's blue (owner,
        // 2026-12-12: "neutral with a slight tint of the blue, make sure its all matching and
        // not like random things being more black"). `ground` is everything the app stands on;
        // `raised` is anything that sits on it. No surface of the app's own is darker than
        // `ground`, except private browsing's.

        /// The one ground: the phone's bar and sheets, the Mac's sidebar, window, Settings and
        /// menus. Light grey, or a dark grey leaning a little blue.
        public static let ground = appearance(light: (0.941, 0.945, 0.957), dark: (0.098, 0.106, 0.125))
        /// The app's chrome: the phone's bar docked at the foot of the screen and the Mac's
        /// sidebar and window frame. The ground itself.
        public static let bar = ground
        /// Floating cards, the chosen row of a set, an active tile: one clear step up from the
        /// ground, white in light.
        public static let raised = appearance(light: (1, 1, 1), dark: (0.137, 0.147, 0.170))
        /// A sheet's own background, under the cards on it: the phone's sheets and the Mac's
        /// Settings window and menus. The ground itself.
        public static let sheet = ground
        /// Private browsing's ground on both apps: near black with the slightest trace of blue
        /// (owner, 2026-12-12: the navy was "wayyyyy too bright blue… basically black on private
        /// with the slightest blue tint", then "make the phone's private tabs near black too").
        /// The same in either appearance: private is always dark. A Mac private window's chrome.
        public static let privateGround = Color(red: 0.039, green: 0.043, blue: 0.059)
        /// Private browsing's bar and Menu on the phone, and a card in a Mac private window (the
        /// palette, the address list, the page menu's cards): one step up from its ground.
        public static let privateBar = Color(red: 0.082, green: 0.088, blue: 0.110)
        /// The Mac's names for the same two.
        public static let privateWindow = privateGround
        public static let privateRaised = privateBar
        /// What sits on private chrome: the current tab's plate, the address capsule, round
        /// buttons and tiles. One more step of the same blue-black, in place of the white
        /// overlays, which read as flat mid grey on near black (owner, 2026-12-12: "the tabs
        /// color is still too light and gray in dark mode").
        public static let privatePlate = Color(red: 0.125, green: 0.133, blue: 0.165)
        /// The selected plate and the pressed fill, or `privatePlate` in private browsing.
        public static func selection(private isPrivate: Bool) -> Color { isPrivate ? privatePlate : selection }
        public static func fillPressed(private isPrivate: Bool) -> Color { isPrivate ? privatePlate : fillPressed }
        /// The hover fill, or a half step toward the plate in private browsing, so a hovered row
        /// stays blue-black rather than the white overlay's flat grey.
        public static let privateHover = Color(red: 0.104, green: 0.110, blue: 0.138)
        public static func fill(private isPrivate: Bool) -> Color { isPrivate ? privateHover : fill }

        /// The ground and the card colour for a Mac window, private or not.
        public static func ground(private isPrivate: Bool) -> Color { isPrivate ? privateWindow : ground }
        public static func raised(private isPrivate: Bool) -> Color { isPrivate ? privateRaised : raised }

        /// The neutral accent a private window's chrome uses in place of a space's. Keep in step
        /// with `SpaceGradient.incognito`, which is the persisted form of the same color.
        public static let incognitoAccent = Color(hex: "#8E8E93")
        /// Onboarding's fixed backdrop: the private navy with the accent's blue lighting the top
        /// left and a deeper blue the far corner, as the orb icon is. No orange. The stages draw
        /// white text on it, so it stays dark in either appearance.
        public static let onboardingBackdrop = MeshGradient(
            width: 3, height: 3,
            points: [[0, 0], [0.5, 0], [1, 0], [0, 0.5], [0.6, 0.45], [1, 0.5], [0, 1], [0.5, 1], [1, 1]],
            colors: [
                Color(hex: "#0B4A86"), Color(hex: "#0E2547"), Color(hex: "#0A1427"),
                Color(hex: "#0F2B52"), Color(hex: "#0C182E"), Color(hex: "#070E1C"),
                Color(hex: "#060C18"), Color(hex: "#08101F"), Color(hex: "#122A5C"),
            ])
        public static let grainOpacity: Double = 0.08         // film grain over a fixed backdrop
        public static let themeGrainOpacity: Double = 0.4     // a space theme's noise at the knob's maximum
        /// A space theme's color over the blurred desktop: mostly see-through at the slider's
        /// left end, nearly solid at its right.
        public static func themeTintOpacity(intensity: Double) -> Double { 0.3 + 0.62 * intensity }

        #if os(macOS)
        /// Text and symbols on the Mac, set at each window's root: white, or near black, with a
        /// trace of the accent's blue. The secondary and tertiary levels come from it, so the
        /// quiet labels and icons are tinted greys, never pure grey (owner, 2026-12-08).
        public static let ink = Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(srgbRed: 0.91, green: 0.94, blue: 1.0, alpha: 1)
                : NSColor(srgbRed: 0.07, green: 0.09, blue: 0.15, alpha: 1)
        })
        /// Behind pages and around them: the ground, so nothing is blacker than the chrome.
        public static let windowBackground = ground
        /// The page frame's own ground, under a page and in place of one (an error, History, a
        /// page open in another window): one step up from the sidebar, so the frame never melts
        /// into it in dark mode (owner, 2026-12-13: "the sidebar in dark mode needs to be a
        /// different color than the base background color when there's an error"). White in light.
        public static let pageBackground = raised
        /// The page frame, or the private card colour in a private window.
        public static func pageBackground(private isPrivate: Bool) -> Color { raised(private: isPrivate) }
        /// Link preview cards: a raised card, as every other card is.
        public static let previewCard = raised
        /// The chosen row and the address field: the ink laid over the ground, so they carry
        /// the same trace of blue as the ground and the text (plain white read as a neutral grey
        /// apart from the rest; owner, 2026-12-12). White in light, as the raised cards are.
        public static let selection = Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(srgbRed: plateTint.red, green: plateTint.green, blue: plateTint.blue, alpha: 0.09)
                : NSColor.white.withAlphaComponent(0.85)
        })
        #else
        // The phone's dark appearance is the ground, and cards one clear step up from it.
        // Light appearance keeps the system's white under pages.
        public static let windowBackground = Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(red: 0.098, green: 0.106, blue: 0.125, alpha: 1) : .systemBackground
        })
        /// A bubble's film as a fill: pale, many-coloured, light enough for a dark glyph.
        public static let film = LinearGradient(
            colors: [Color(hex: "#FFD0E8"), Color(hex: "#FFE6C4"), Color(hex: "#C9F7E4"), Color(hex: "#C6E1FF"), Color(hex: "#DDD0FF")],
            startPoint: .topLeading, endPoint: .bottomTrailing)
        /// What shows around the page when it steps back for typing.
        public static let backdrop = Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(red: 0.098, green: 0.106, blue: 0.125, alpha: 1) : UIColor(red: 0.872, green: 0.876, blue: 0.892, alpha: 1)
        })
        /// The chosen tab's plate: `plateTint` in dark, as on the Mac; white over the light ground,
        /// as the Mac's is (it was a grey overlay until 2026-12-14).
        public static let selection = Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: plateTint.red, green: plateTint.green, blue: plateTint.blue, alpha: 0.09)
                : UIColor.white.withAlphaComponent(0.85)
        })
        /// A sheet's round header buttons: the pressed fill in dark, white on the light ground, as
        /// the tiles beside them and the Mac's round buttons are; the private plate when private.
        public static func roundButton(private isPrivate: Bool) -> Color {
            isPrivate ? privatePlate : Color(uiColor: UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: plateTint.red, green: plateTint.green, blue: plateTint.blue, alpha: 0.09)
                    : .white
            })
        }
        public static let previewCard = Color(uiColor: .systemBackground)
        #endif

        /// Sidebar/window chrome fill: the space accent fading to the system window background.
        /// The top stop is a tint, not the raw accent, so it reads as light/washed out for every
        /// color. Inactive windows blend further toward that background, approximating the dimming
        /// NSVisualEffectView.followsWindowActiveState used to give the old blur for free.
        public static func containerGradient(accent: Color, isActive: Bool) -> LinearGradient {
            let end = windowBackground
            let topBlend = isActive ? 0.55 : 0.8
            #if os(macOS)
            // Blend per appearance: `blended` freezes `.windowBackgroundColor` to whatever
            // appearance is current when the body runs, which flips the top light/dark.
            let base = NSColor(accent)
            let top = Color(nsColor: NSColor(name: nil) { appearance in
                var color = base
                appearance.performAsCurrentDrawingAppearance {
                    color = base.blended(withFraction: topBlend, of: .windowBackgroundColor) ?? base
                }
                return color
            })
            #else
            // ponytail: iOS not built yet; NSColor.blended(withFraction:of:) has no UIKit
            // equivalent. Flat opacity tint stands in until an iOS window chrome exists.
            let top = accent.opacity(1 - topBlend)
            #endif
            return LinearGradient(colors: [top, end], startPoint: .top, endPoint: .bottom)
        }
    }

    // MARK: - Elevation

    public enum Elevation {
        case raised    // hairline + tight shadow: active row, tile, settings group
        case floating  // menu, palette, toast, dialog, popover
        case flat      // no shadow; for conditional elevation
    }
}

// MARK: - View helpers

private struct NookElevationModifier: ViewModifier {
    let level: NookDesign.Elevation

    func body(content: Content) -> some View {
        content
            .shadow(color: .black.opacity(level == .floating ? 0.16 : 0), radius: level == .floating ? 32 : 0, y: level == .floating ? 12 : 0)
            // Raised only. A 2pt shadow hugs the shape and reads as a dark stroke, which a
            // floating card does not want: `nookFloatingSurface` draws its own hairline.
            .shadow(color: .black.opacity(level == .raised ? 0.05 : 0), radius: level == .raised ? 2 : 0, y: level == .raised ? 1 : 0)
    }
}

public extension View {
    func nookElevation(_ level: NookDesign.Elevation) -> some View {
        modifier(NookElevationModifier(level: level))
    }
}
