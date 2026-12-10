// Licensed under GPL-3.0. See LICENSE.
//
//  Main.swift
//  Nook
//
//  The process entry. The bundle-id migration must finish before NookApp's stored properties are
//  built, since those already read UserDefaults and Application Support.
//

import Darwin

@main
enum Main {
    static func main() {
        // A write to a pipe whose reader has gone (a native messaging host that quit or was
        // killed, as Apple's iCloud Passwords helper is for a browser not on its list) must fail
        // with EPIPE, not end the browser with SIGPIPE.
        signal(SIGPIPE, SIG_IGN)
        LegacyDataMigration.migrateIfNeeded()
        NookApp.main()
    }
}
