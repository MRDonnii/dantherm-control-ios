import Foundation
import Observation
import WidgetKit

@MainActor
@Observable
final class AppSettings {
    var homeURL: String {
        didSet { SharedSettings.homeURL = homeURL }
    }
    var outsideURL: String {
        didSet { SharedSettings.outsideURL = outsideURL }
    }
    var connectionMode: ConnectionMode {
        didSet { SharedSettings.connectionMode = connectionMode }
    }
    var chromeStyle: ChromeStyle {
        didSet { SharedSettings.chromeStyle = chromeStyle }
    }
    var faceIDLock: Bool {
        didSet { SharedSettings.faceIDLock = faceIDLock }
    }
    var hideInSwitcher: Bool {
        didSet { SharedSettings.hideInSwitcher = hideInSwitcher }
    }
    var lockAfterSeconds: Int {
        didSet { SharedSettings.lockAfterSeconds = lockAfterSeconds }
    }
    var showOnLockScreen: Bool {
        didSet {
            SharedSettings.showOnLockScreen = showOnLockScreen
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
    var setupCompleted: Bool {
        didSet { SharedSettings.setupCompleted = setupCompleted }
    }
    var hasAPIKey: Bool

    init() {
        self.homeURL = SharedSettings.homeURL
        self.outsideURL = SharedSettings.outsideURL
        self.connectionMode = SharedSettings.connectionMode
        self.chromeStyle = SharedSettings.chromeStyle
        self.faceIDLock = SharedSettings.faceIDLock
        self.hideInSwitcher = SharedSettings.hideInSwitcher
        self.lockAfterSeconds = SharedSettings.lockAfterSeconds
        self.showOnLockScreen = SharedSettings.showOnLockScreen
        self.setupCompleted = SharedSettings.setupCompleted
        self.hasAPIKey = !(KeychainStore.get(.apiKey)?.isEmpty ?? true)
    }

    var normalizedHomeURL: String? {
        URLNormalization.normalize(homeURL, defaultHTTPS: false)
    }

    var normalizedOutsideURL: String? {
        URLNormalization.normalize(outsideURL, defaultHTTPS: true)
    }

    var hasAnyAddress: Bool {
        normalizedHomeURL != nil || normalizedOutsideURL != nil
    }

    var allowedOrigins: Set<String> {
        var set = Set<String>()
        if let h = normalizedHomeURL, let u = URL(string: h), let o = u.originKey { set.insert(o) }
        if let oURL = normalizedOutsideURL, let u = URL(string: oURL), let o = u.originKey { set.insert(o) }
        return set
    }

    func saveAPIKey(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        KeychainStore.set(trimmed.isEmpty ? nil : trimmed, for: .apiKey)
        hasAPIKey = !trimmed.isEmpty
        DanthermAPIClient().reloadAllSystemSurfaces()
    }

    func readAPIKey() -> String {
        KeychainStore.get(.apiKey) ?? ""
    }
}
