import Foundation

/// Ren tilstandsmaskine for Face ID-låsen og privatlivsdækket (uden UIKit, så den er nem at enhedsteste).
struct LockMachine: Equatable {
    enum Phase: Equatable { case active, inactive, background }

    var enabled: Bool
    var hideInSwitcher: Bool
    var lockAfter: TimeInterval

    private(set) var locked = false
    private(set) var covered = false
    private(set) var authenticating = false
    private(set) var backgroundedAt: Date?
    private(set) var shouldPrompt = false

    init(enabled: Bool, hideInSwitcher: Bool = true, lockAfter: TimeInterval = 0) {
        self.enabled = enabled
        self.hideInSwitcher = hideInSwitcher
        self.lockAfter = lockAfter
    }

    var shouldCover: Bool { enabled || hideInSwitcher }
    var showsWindow: Bool { locked || covered }

    mutating func launch() {
        locked = enabled
        shouldPrompt = enabled
    }

    mutating func scene(_ phase: Phase, at now: Date = Date()) {
        switch phase {
        case .inactive:
            if !authenticating && shouldCover { covered = true }
        case .background:
            if backgroundedAt == nil { backgroundedAt = now }
            if shouldCover { covered = true }
            if enabled && lockAfter <= 0 { locked = true }
            shouldPrompt = false
        case .active:
            if let t = backgroundedAt, enabled, now.timeIntervalSince(t) >= lockAfter {
                locked = true
            }
            backgroundedAt = nil
            if !authenticating { covered = false }
            shouldPrompt = locked && !authenticating
        }
    }

    mutating func lockNow() {
        guard enabled else { return }
        locked = true
        shouldPrompt = false
    }

    mutating func beginAuth() {
        authenticating = true
        shouldPrompt = false
    }

    mutating func endAuth(success: Bool) {
        authenticating = false
        if success {
            locked = false
            covered = false
        }
    }

    mutating func disable() {
        enabled = false
        locked = false
        covered = false
        shouldPrompt = false
    }

    mutating func promptHandled() {
        shouldPrompt = false
    }
}
