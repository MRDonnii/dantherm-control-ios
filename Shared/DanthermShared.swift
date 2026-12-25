import Foundation
import Security

/// Fælles konfiguration for hovedappen og WidgetKit/Kontrolcenter-udvidelsen.
/// App Group og Keychain Access Group udledes dynamisk fra `DTAppBundleID` i Info.plist,
/// så enhver bruger kan bygge med sit eget unikke bundle-id uden hårdkodede id'er i koden.
enum DTShared {
    static var appBundleID: String {
        if let id = Bundle.main.object(forInfoDictionaryKey: "DTAppBundleID") as? String,
           !id.isEmpty, !id.hasPrefix("$(") {
            return id
        }
        let own = Bundle.main.bundleIdentifier ?? "dk.danthermcontrol.app"
        if own.hasSuffix(".widgets") {
            return String(own.dropLast(".widgets".count))
        }
        return own
    }

    static var appGroup: String { "group.\(appBundleID)" }
    static let homeWidgetKind = "DanthermHomeWidget"
    static let lockWidgetKind = "DanthermLockWidget"

    static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroup) ?? .standard
    }

    static var containerURL: URL {
        if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) {
            return url
        }
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    }

    static var cacheDirectory: URL {
        let dir = containerURL.appendingPathComponent("dantherm-cache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var hasAppGroup: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) != nil
    }
}

enum ConnectionMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto = "auto"
    case home = "home"
    case outside = "outside"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "Automatisk"
        case .home: return "Kun hjemme"
        case .outside: return "Kun udefra"
        }
    }

    var hint: String {
        switch self {
        case .auto: return "Prøver hjemme først (2 s) og skifter selv til udeadressen udenfor."
        case .home: return "Bruger kun adressen på dit lokale netværk."
        case .outside: return "Bruger altid din eksterne adresse (fx Tailscale HTTPS)."
        }
    }
}

enum ChromeStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case pill = "pill"
    case clean = "clean"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .pill: return "Diskret statusknap"
        case .clean: return "Ren fuldskærm"
        }
    }

    var hint: String {
        switch self {
        case .pill: return "Lille svævende knap nederst/øverst til hurtige iOS-indstillinger."
        case .clean: return "Ingen synlig knap – tryk tre gange hurtigt på skærmen for at åbne iOS-indstillinger."
        }
    }
}

/// Indstillinger der deles mellem appen og widget-udvidelsen.
/// Adresser spejles også i nøgleringen, så widgets stadig virker hvis App Group er slået fra i et usigneret byg.
enum SharedSettings {
    private static var d: UserDefaults { DTShared.defaults }

    private enum K {
        static let homeURL = "dt.homeURL"
        static let outsideURL = "dt.outsideURL"
        static let connectionMode = "dt.connectionMode"
        static let lastGood = "dt.lastGood"
        static let showOnLockScreen = "dt.showOnLockScreen"
        static let webTheme = "dt.webTheme"
        static let pendingDeepLink = "dt.pendingDeepLink"
        static let chromeStyle = "dt.chromeStyle"
        static let faceIDLock = "dt.faceIDLock"
        static let hideInSwitcher = "dt.hideInSwitcher"
        static let lockAfter = "dt.lockAfter"
        static let setupDone = "dt.setupDone"
    }

    static var homeURL: String {
        get {
            let v = d.string(forKey: K.homeURL) ?? KeychainStore.get(.homeURL) ?? ""
            return v.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        set {
            let cleaned = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            d.set(cleaned, forKey: K.homeURL)
            KeychainStore.set(cleaned.isEmpty ? nil : cleaned, for: .homeURL)
        }
    }

    static var outsideURL: String {
        get {
            let v = d.string(forKey: K.outsideURL) ?? KeychainStore.get(.outsideURL) ?? ""
            return v.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        set {
            let cleaned = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            d.set(cleaned, forKey: K.outsideURL)
            KeychainStore.set(cleaned.isEmpty ? nil : cleaned, for: .outsideURL)
        }
    }

    static var connectionMode: ConnectionMode {
        get { ConnectionMode(rawValue: d.string(forKey: K.connectionMode) ?? "") ?? .auto }
        set { d.set(newValue.rawValue, forKey: K.connectionMode) }
    }

    static var chromeStyle: ChromeStyle {
        get { ChromeStyle(rawValue: d.string(forKey: K.chromeStyle) ?? "") ?? .pill }
        set { d.set(newValue.rawValue, forKey: K.chromeStyle) }
    }

    /// "home" eller "outside" – den adresse der sidst svarede.
    static var lastGoodEndpoint: String? {
        get { d.string(forKey: K.lastGood) }
        set { d.set(newValue, forKey: K.lastGood) }
    }

    static var showOnLockScreen: Bool {
        get { d.object(forKey: K.showOnLockScreen) == nil ? true : d.bool(forKey: K.showOnLockScreen) }
        set { d.set(newValue, forKey: K.showOnLockScreen) }
    }

    static var webTheme: String {
        get { d.string(forKey: K.webTheme) ?? "dark" }
        set { d.set(newValue, forKey: K.webTheme) }
    }

    static var pendingDeepLink: String? {
        get { d.string(forKey: K.pendingDeepLink) }
        set { d.set(newValue, forKey: K.pendingDeepLink) }
    }

    static var faceIDLock: Bool {
        get { d.bool(forKey: K.faceIDLock) }
        set { d.set(newValue, forKey: K.faceIDLock) }
    }

    static var hideInSwitcher: Bool {
        get { d.object(forKey: K.hideInSwitcher) == nil ? true : d.bool(forKey: K.hideInSwitcher) }
        set { d.set(newValue, forKey: K.hideInSwitcher) }
    }

    static var lockAfterSeconds: Int {
        get { d.object(forKey: K.lockAfter) == nil ? 0 : d.integer(forKey: K.lockAfter) }
        set { d.set(newValue, forKey: K.lockAfter) }
    }

    static var setupCompleted: Bool {
        get { d.bool(forKey: K.setupDone) }
        set { d.set(newValue, forKey: K.setupDone) }
    }
}

/// Enhedslåst Keychain delt mellem hovedappen og WidgetKit via `keychain-access-groups`.
/// Læsbar efter første oplåsning, så widgets kan opdatere på låseskærmen; medtages aldrig i iCloud-backup.
enum KeychainStore {
    enum Key: String {
        case apiKey = "dt.apiKey"
        case homeURL = "dt.homeURL"
        case outsideURL = "dt.outsideURL"
    }

    static var accessGroup: String? {
        guard let prefix = Bundle.main.object(forInfoDictionaryKey: "AppIdentifierPrefix") as? String,
              !prefix.isEmpty, !prefix.hasPrefix("$(") else {
            return nil
        }
        return prefix + DTShared.appBundleID + ".shared"
    }

    private static func baseQuery(_ key: Key, group: String?) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "dk.danthermcontrol",
            kSecAttrAccount as String: key.rawValue,
        ]
        if let group {
            q[kSecAttrAccessGroup as String] = group
        }
        return q
    }

    static func get(_ key: Key) -> String? {
        for group in [accessGroup, nil] {
            var q = baseQuery(key, group: group)
            q[kSecReturnData as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var out: AnyObject?
            if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
               let data = out as? Data {
                return String(decoding: data, as: UTF8.self)
            }
            if group == nil { break }
        }
        return nil
    }

    @discardableResult
    static func set(_ value: String?, for key: Key) -> Bool {
        for group in [accessGroup, nil] {
            SecItemDelete(baseQuery(key, group: group) as CFDictionary)
            if group == nil { break }
        }
        guard let value, !value.isEmpty else { return true }
        for group in [accessGroup, nil] {
            var q = baseQuery(key, group: group)
            q[kSecValueData as String] = Data(value.utf8)
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            if SecItemAdd(q as CFDictionary, nil) == errSecSuccess {
                return true
            }
            if group == nil { break }
        }
        return false
    }
}

enum AppInfo {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    }

    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }

    static var shortVersion: String {
        version.split(separator: ".").prefix(2).joined(separator: ".")
    }
}

extension URL {
    /// Normaliseret oprindelse ("http://host:port" eller "https://host:443") til sikker sammenligning.
    var originKey: String? {
        guard let s = scheme?.lowercased(), s == "http" || s == "https",
              let h = host?.lowercased() else { return nil }
        let p = port ?? (s == "https" ? 443 : 80)
        return "\(s)://\(h):\(p)"
    }
}
