<div align="center">
  <img width="230" height="230" src="/assets/icon.png" alt="Semperine logo">
  <h1><b>Semperine</b></h1>
  <p>
    A private web browser for Mac and iPhone, built on WebKit.
    <br>
    <a href="https://semperine.app">semperine.app</a>
  </p>
</div>

Semperine is based on [Nook](https://github.com/nook-browser/Nook) and is licensed under [GPL-3.0](./LICENSE). It is a separate project and is not endorsed by Nook.

Semperine is in testing. Expect rough edges.

## What Semperine is

- **No AI features.** There is no assistant, chatbot, summary or tab organizer. Translation and dictation run on the device.
- **No tracking.** The app has no analytics and no Semperine server. Sync goes through your own iCloud account.
- **Private tabs keep nothing.** They use an in-memory data store, write no history and never sync. On iPhone they lock with Face ID when you leave and close after a time you choose.
- **A content blocker is built in.** Ads and trackers are blocked with EasyList, EasyPrivacy and uBlock Origin filter lists, converted by adblock-rust.
- **Sidebar tabs on the Mac,** with spaces, favorites, pinned tabs and folders. These sync between the Mac and the iPhone.
- **No update feed.** Nook's updater is switched off, so a build never replaces itself with a Nook release.

## Launchers (Mac)

Raycast, Alfred and scripts can drive Semperine with `semperine://` links. They are off until you turn on Allow semperine:// links in Settings.

- Open a page: `open "semperine://open?url=https://example.com&space=Work&reuse=1"` (`space` and `reuse` are optional; `reuse=1` selects a tab that already shows the page)
- Search: `open "semperine://search?q=swift%20concurrency&space=Work"`
- Switch space: `open "semperine://space?name=Work"`

A space is matched by its exact name (any case) or its UUID. Only `http` and `https` pages open.

## Build from source

- Mac app: macOS 15.5 or later, Apple Silicon. iPhone app: iOS 26 or later.
- Xcode 26 or later, with the Metal Toolchain component

```bash
xcodebuild -downloadComponent MetalToolchain
open Semperine.xcodeproj
```

The schemes are `Semperine` (Mac) and `SemperineiOS` (iPhone). The Swift packages keep their Nook names so changes from upstream merge cleanly. Set your own Development Team and bundle ID in Signing to build locally.

To build the Release Mac app and install it in Applications, run `./scripts/install.sh`. It quits a running Semperine, replaces the app and opens the new one; tabs and settings stay. If the build fails, it prints the errors.

## Project structure

```
├── App/                 # Mac entry point, AppDelegate, window scene, menu commands
├── Semperine/           # Mac app: managers, models, views, settings, WebKit helpers
├── SemperineiOS/        # iPhone app
├── Packages/            # Swift packages shared by both apps
│   ├── NookTabsCore/    # Tab tree model: spaces, items, ordering, on-disk store
│   ├── NookSync/        # iCloud sync of spaces, favorites, pinned tabs and folders
│   ├── NookSettings/    # Settings service and every persisted value type
│   ├── NookDesign/      # Design tokens shared by both apps
│   ├── NookBlocker/     # Content blocker: filter lists, adblock-rust conversion, cosmetic engine
│   ├── NookWeb/         # Tabs controller, page sessions, history, favicons, search
│   └── NookUI/          # Shared SwiftUI: rows, context menus, spaces list, toasts, settings
├── CommandPalette/      # Mac command palette
├── Navigation/          # Mac sidebar structure
├── Onboarding/          # Mac first-run flow
├── UI/                  # Shared buttons and controls
├── website/             # semperine.app, a static Astro site
├── docs/                # Ad blocker architecture notes
├── scripts/             # Filter list refresh, scriptlet and redirect generators, checks
└── assets/              # Static assets
```
