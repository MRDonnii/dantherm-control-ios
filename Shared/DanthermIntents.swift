import AppIntents
import Foundation
import WidgetKit

// MARK: - Sektioner til hurtig åbning

enum DanthermSection: String, AppEnum {
    case overview
    case history
    case schedule
    case comfort
    case messages
    case access

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Side i Dantherm Control" }

    static var caseDisplayRepresentations: [DanthermSection: DisplayRepresentation] {
        [
            .overview: "Overblik",
            .history: "Historik",
            .schedule: "Ugeplan",
            .comfort: "Komfort",
            .messages: "Beskeder",
            .access: "Adgang",
        ]
    }

    var title: String {
        switch self {
        case .overview: return "Overblik"
        case .history: return "Historik"
        case .schedule: return "Ugeplan"
        case .comfort: return "Komfort"
        case .messages: return "Beskeder"
        case .access: return "Adgang"
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "house.fill"
        case .history: return "chart.xyaxis.line"
        case .schedule: return "calendar"
        case .comfort: return "wind"
        case .messages: return "bell.badge"
        case .access: return "key.fill"
        }
    }
}

// MARK: - Siri, Genveje og interaktive Widget-intents

struct ToggleQuickBoostIntent: AppIntent {
    static var title: LocalizedStringResource { "Quick Boost på Dantherm" }
    static var description: IntentDescription {
        IntentDescription("Starter eller stopper Quick Boost på ventilationsanlægget.")
    }
    static var openAppWhenRun: Bool { false }

    @Parameter(title: "Varighed (minutter)", default: 15)
    var minutes: Int

    init() {}
    init(minutes: Int) { self.minutes = minutes }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let api = DanthermAPIClient()
        let current = try? await api.fetchState()
        let turnOff = current?.quickBoostActive == true
        let snap = try await api.send(.quickBoost(minutes: turnOff ? 0 : max(5, min(120, minutes))))
        let msg = snap.quickBoostActive
            ? "Quick Boost er startet i \(minutes) minutter."
            : "Quick Boost er stoppet."
        return .result(dialog: IntentDialog(stringLiteral: msg))
    }
}

struct ToggleFireplaceIntent: AppIntent {
    static var title: LocalizedStringResource { "Pejsefunktion på Dantherm" }
    static var description: IntentDescription {
        IntentDescription("Starter eller stopper pejsefunktionen med svagt overtryk.")
    }
    static var openAppWhenRun: Bool { false }

    @Parameter(title: "Varighed (minutter)", default: 30)
    var minutes: Int

    init() {}
    init(minutes: Int) { self.minutes = minutes }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let api = DanthermAPIClient()
        let current = try? await api.fetchState()
        let nextActive = !(current?.fireplaceActive == true)
        let snap = try await api.send(.fireplace(active: nextActive, minutes: nextActive ? max(5, min(180, minutes)) : 0))
        let msg = snap.fireplaceActive
            ? "Pejsefunktion er slået til i \(minutes) minutter."
            : "Pejsefunktion er slået fra."
        return .result(dialog: IntentDialog(stringLiteral: msg))
    }
}

struct ToggleBonfireIntent: AppIntent {
    static var title: LocalizedStringResource { "Bål i haven på Dantherm" }
    static var description: IntentDescription {
        IntentDescription("Pauser ventilationen mod røg udefra, eller starter den igen.")
    }
    static var openAppWhenRun: Bool { false }

    @Parameter(title: "Varighed (minutter)", default: 60)
    var minutes: Int

    init() {}
    init(minutes: Int) { self.minutes = minutes }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let api = DanthermAPIClient()
        let current = try? await api.fetchState()
        let turnOff = current?.bonfireActive == true
        let snap = try await api.send(.bonfire(minutes: turnOff ? 0 : max(10, min(240, minutes))))
        let msg = snap.bonfireActive
            ? "Bål i haven er aktiv – ventilationen er sat på pause i \(minutes) minutter."
            : "Bål i haven er afsluttet."
        return .result(dialog: IntentDialog(stringLiteral: msg))
    }
}

struct ToggleCoolBoostIntent: AppIntent {
    static var title: LocalizedStringResource { "Køl (Bypass) på Dantherm" }
    static var description: IntentDescription {
        IntentDescription("Starter eller stopper tvungen køling med åben bypass.")
    }
    static var openAppWhenRun: Bool { false }

    @Parameter(title: "Varighed (minutter)", default: 60)
    var minutes: Int

    init() {}
    init(minutes: Int) { self.minutes = minutes }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let api = DanthermAPIClient()
        let current = try? await api.fetchState()
        if current?.frostLockActive == true {
            return .result(dialog: "Køling er spærret, fordi eftervarmens frostlås er aktiv.")
        }
        let turnOff = current?.coolBoostActive == true
        let snap = try await api.send(.coolBoost(minutes: turnOff ? 0 : max(15, min(240, minutes))))
        let msg = snap.coolBoostActive
            ? "Køling med bypass er startet i \(minutes) minutter."
            : "Køling er stoppet."
        return .result(dialog: IntentDialog(stringLiteral: msg))
    }
}

struct SetAutoModeIntent: AppIntent {
    static var title: LocalizedStringResource { "Sæt Dantherm på Auto" }
    static var description: IntentDescription {
        IntentDescription("Sætter ventilationsanlægget tilbage i automatisk drift.")
    }
    static var openAppWhenRun: Bool { false }

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let api = DanthermAPIClient()
        let current = try? await api.fetchState()
        let smart = current?.smartInputsOnline ?? true
        let snap = try await api.send(.setAuto(smart: smart))
        return .result(dialog: IntentDialog(stringLiteral: "Dantherm er sat tilbage på Auto (\(snap.levelHeadline))."))
    }
}

struct SetFanLevelIntent: AppIntent {
    static var title: LocalizedStringResource { "Sæt Dantherm blæsertrin" }
    static var description: IntentDescription {
        IntentDescription("Sætter ventilationen manuelt til et bestemt blæsertrin (1–6).")
    }
    static var openAppWhenRun: Bool { false }

    @Parameter(title: "Trin", default: 2, inclusiveRange: (1, 6))
    var level: Int

    init() {}
    init(level: Int) { self.level = level }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let api = DanthermAPIClient()
        let clamped = max(1, min(6, level))
        let snap = try await api.send(.setManualLevel(clamped))
        return .result(dialog: IntentDialog(stringLiteral: "Dantherm er sat til manuelt \(snap.levelHeadline)."))
    }
}

struct GetDanthermStatusIntent: AppIntent {
    static var title: LocalizedStringResource { "Status på Dantherm" }
    static var description: IntentDescription {
        IntentDescription("Læser aktivt trin, temperaturer, varmegenvinding og eventuelle advarsler.")
    }
    static var openAppWhenRun: Bool { false }

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let snap = try await DanthermAPIClient().fetchState()
        return .result(dialog: IntentDialog(stringLiteral: snap.siriSummary))
    }
}

struct RefreshDanthermWidgetIntent: AppIntent {
    static var title: LocalizedStringResource { "Opdatér Dantherm-widget" }
    static var isDiscoverable: Bool { false }
    static var openAppWhenRun: Bool { false }

    init() {}

    func perform() async throws -> some IntentResult {
        let api = DanthermAPIClient()
        _ = try? await api.fetchState()
        api.reloadAllSystemSurfaces()
        return .result()
    }
}

struct OpenDanthermSectionIntent: AppIntent {
    static var title: LocalizedStringResource { "Åbn side i Dantherm Control" }
    static var description: IntentDescription {
        IntentDescription("Åbner Dantherm Control direkte på den valgte fane.")
    }
    static var openAppWhenRun: Bool { true }

    @Parameter(title: "Side", default: .overview)
    var section: DanthermSection

    init() {}
    init(section: DanthermSection) { self.section = section }

    func perform() async throws -> some IntentResult {
        SharedSettings.pendingDeepLink = "dantherm://tab/\(section.rawValue)"
        return .result()
    }
}
