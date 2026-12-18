// Licensed under GPL-3.0. See LICENSE.
//
//  BrowserModel+PrivateLock.swift
//  NookiOS
//
//  Private tabs do not outlive attention. When the app leaves the screen they lock, and
//  the app comes back to the private list with the rows blurred under a small Unlock
//  button: Face ID is asked for only when that button is pressed, and the ghost in the
//  list's header always leaves private browsing without unlocking. Left
//  alone past the time set in Settings they are closed and their data store destroyed.
//  A phone with no passcode has nothing to lock with, so there only the timer applies.
//

import LocalAuthentication
import SwiftUI
import NookDesign

extension BrowserModel {
    /// Settings, Private Browsing: lock the private tabs with Face ID when the app is left.
    static let privateLockKey = "phone.private.lock"
    /// Settings, Private Browsing: minutes away before the private tabs close; 0 closes them
    /// as soon as the app is left, and -1 never.
    static let privateLifetimeKey = "phone.private.lifetime"

    static var privateLocks: Bool { UserDefaults.standard.object(forKey: privateLockKey) as? Bool ?? true }
    static var privateLifetimeMinutes: Int { UserDefaults.standard.object(forKey: privateLifetimeKey) as? Int ?? 10 }

    func sceneChanged(to phase: ScenePhase) {
        guard privateWindow != nil else { return }
        switch phase {
        case .background:
            if Self.privateLifetimeMinutes == 0 {
                closePrivate()
                return
            }
            privateLeftAt = privateLeftAt ?? Date()
            guard Self.privateLocks else { return }
            privateLocked = true
            // Back in the app, private tabs wait in the list, blurred, under the Unlock button.
            if isPrivate {
                isFinding = false
                showsSwitcher = false
                sheet = .list
            }
        case .active:
            let minutes = Self.privateLifetimeMinutes
            if let left = privateLeftAt, minutes > 0, Date().timeIntervalSince(left) > TimeInterval(minutes * 60) {
                closePrivate()
            }
            privateLeftAt = nil
        default:
            break
        }
    }

    /// Asks for Face ID, Touch ID or the passcode, and unlocks the private tabs on a yes.
    func unlockPrivate() async {
        guard privateLocked else { return }
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            privateLocked = false
            return
        }
        let passed = (try? await context.evaluatePolicy(
            .deviceOwnerAuthentication, localizedReason: "Unlock your private tabs")) ?? false
        if passed { privateLocked = false }
    }

    /// Every move in and out of private browsing: smooth, with no overshoot.
    static let privateMotion = Animation.spring(response: 0.42, dampingFraction: 1)
    /// Into and out of the private tabs at once, no slide (owner, 2026-12-14: nothing waits to show).
    static var instant: Transaction {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        return transaction
    }
}

/// What stands in front of private tabs in the app switcher's picture of the app, and for
/// the moment the app is not active. It has no buttons: the list's Unlock button is the
/// way back in.
struct PrivateLockCover: View {
    @EnvironmentObject private var model: BrowserModel
    @Environment(\.scenePhase) private var scenePhase

    private var isShown: Bool { model.isPrivate && scenePhase != .active }

    var body: some View {
        if isShown {
            ZStack {
                NookDesign.Surface.privateGround.ignoresSafeArea()
                Glyph("eye.slash.fill", size: NookDesign.Size.row)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
