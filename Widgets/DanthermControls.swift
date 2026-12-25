import AppIntents
import SwiftUI
import WidgetKit

// MARK: - iOS 18+ Kontrolcenter, låseskærmsknapper & Action Button

@available(iOS 18.0, *)
struct SetQuickBoostControlIntent: SetValueIntent {
    static var title: LocalizedStringResource { "Quick Boost" }
    static var isDiscoverable: Bool { false }

    @Parameter(title: "Aktiv")
    var value: Bool

    init() {}

    func perform() async throws -> some IntentResult {
        _ = try await DanthermAPIClient().send(.quickBoost(minutes: value ? 15 : 0))
        return .result()
    }
}

@available(iOS 18.0, *)
struct SetFireplaceControlIntent: SetValueIntent {
    static var title: LocalizedStringResource { "Pejs / Brændeovn" }
    static var isDiscoverable: Bool { false }

    @Parameter(title: "Aktiv")
    var value: Bool

    init() {}

    func perform() async throws -> some IntentResult {
        _ = try await DanthermAPIClient().send(.fireplace(active: value, minutes: value ? 30 : 0))
        return .result()
    }
}

@available(iOS 18.0, *)
struct SetBonfireControlIntent: SetValueIntent {
    static var title: LocalizedStringResource { "Bål i haven" }
    static var isDiscoverable: Bool { false }

    @Parameter(title: "Aktiv")
    var value: Bool

    init() {}

    func perform() async throws -> some IntentResult {
        _ = try await DanthermAPIClient().send(.bonfire(minutes: value ? 60 : 0))
        return .result()
    }
}

@available(iOS 18.0, *)
struct QuickBoostControlProvider: ControlValueProvider {
    var previewValue: Bool { false }
    func currentValue() async throws -> Bool {
        let snap = try? await DanthermAPIClient().fetchState()
        return snap?.quickBoostActive ?? SnapshotCache.load()?.quickBoostActive ?? false
    }
}

@available(iOS 18.0, *)
struct FireplaceControlProvider: ControlValueProvider {
    var previewValue: Bool { false }
    func currentValue() async throws -> Bool {
        let snap = try? await DanthermAPIClient().fetchState()
        return snap?.fireplaceActive ?? SnapshotCache.load()?.fireplaceActive ?? false
    }
}

@available(iOS 18.0, *)
struct BonfireControlProvider: ControlValueProvider {
    var previewValue: Bool { false }
    func currentValue() async throws -> Bool {
        let snap = try? await DanthermAPIClient().fetchState()
        return snap?.bonfireActive ?? SnapshotCache.load()?.bonfireActive ?? false
    }
}

@available(iOS 18.0, *)
struct SelectDanthermSectionIntent: ControlConfigurationIntent {
    static var title: LocalizedStringResource { "Vælg side i Dantherm Control" }
    @Parameter(title: "Side", default: .overview)
    var section: DanthermSection
    init() {}
}

@available(iOS 18.0, *)
struct DanthermQuickBoostControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "dk.danthermcontrol.control.quickboost", provider: QuickBoostControlProvider()) { isOn in
            ControlWidgetToggle("Quick Boost", isOn: isOn, action: SetQuickBoostControlIntent()) { active in
                Label(active ? "Boost aktiv" : "Quick Boost", systemImage: "bolt.fill")
            }
            .tint(.orange)
        }
        .displayName("Dantherm · Quick Boost")
        .description("Start eller stop Quick Boost (15 min) direkte fra Kontrolcenter.")
    }
}

@available(iOS 18.0, *)
struct DanthermFireplaceControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "dk.danthermcontrol.control.fireplace", provider: FireplaceControlProvider()) { isOn in
            ControlWidgetToggle("Pejs", isOn: isOn, action: SetFireplaceControlIntent()) { active in
                Label(active ? "Pejs aktiv" : "Pejs", systemImage: "flame.fill")
            }
            .tint(.orange)
        }
        .displayName("Dantherm · Pejs")
        .description("Start eller stop pejsefunktionen (30 min) direkte fra Kontrolcenter.")
    }
}

@available(iOS 18.0, *)
struct DanthermBonfireControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "dk.danthermcontrol.control.bonfire", provider: BonfireControlProvider()) { isOn in
            ControlWidgetToggle("Bål i haven", isOn: isOn, action: SetBonfireControlIntent()) { active in
                Label(active ? "Stoppet (bål)" : "Bål i haven", systemImage: "smoke.fill")
            }
            .tint(.orange)
        }
        .displayName("Dantherm · Bål i haven")
        .description("Sæt ventilationen på pause i 60 min mod røg udefra.")
    }
}

@available(iOS 18.0, *)
struct DanthermOpenSectionControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(kind: "dk.danthermcontrol.control.open", intent: SelectDanthermSectionIntent.self) { config in
            ControlWidgetButton(action: OpenDanthermSectionIntent(section: config.section)) {
                Label("Dantherm · \(config.section.title)", systemImage: config.section.symbol)
            }
        }
        .displayName("Åbn Dantherm Control")
        .description("Åbner appen direkte på Overblik, Historik, Komfort eller Beskeder.")
    }
}
