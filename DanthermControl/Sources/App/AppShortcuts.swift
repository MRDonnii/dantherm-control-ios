import AppIntents

/// Færdige danske Siri-kommandoer og Genveje ud af boksen.
struct DanthermShortcutsProvider: AppShortcutsProvider {
    static var shortcutTileColor: ShortcutTileColor { .navy }

    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: GetDanthermStatusIntent(),
            phrases: [
                "Status på \(.applicationName)",
                "Hvordan har \(.applicationName) det",
                "Tjek ventilationen i \(.applicationName)",
            ],
            shortTitle: "Status på ventilation",
            systemImageName: "wind"
        )
        AppShortcut(
            intent: ToggleQuickBoostIntent(),
            phrases: [
                "Start Quick Boost i \(.applicationName)",
                "Boost ventilationen i \(.applicationName)",
            ],
            shortTitle: "Quick Boost",
            systemImageName: "bolt.fill"
        )
        AppShortcut(
            intent: ToggleFireplaceIntent(),
            phrases: [
                "Start pejs i \(.applicationName)",
                "Pejsefunktion i \(.applicationName)",
            ],
            shortTitle: "Pejsefunktion",
            systemImageName: "flame.fill"
        )
        AppShortcut(
            intent: ToggleBonfireIntent(),
            phrases: [
                "Bål i haven i \(.applicationName)",
                "Stop ventilationen i \(.applicationName)",
            ],
            shortTitle: "Bål i haven",
            systemImageName: "smoke.fill"
        )
        AppShortcut(
            intent: ToggleCoolBoostIntent(),
            phrases: [
                "Start køling i \(.applicationName)",
                "Køl huset med \(.applicationName)",
            ],
            shortTitle: "Køl (Bypass)",
            systemImageName: "snowflake"
        )
        AppShortcut(
            intent: SetAutoModeIntent(),
            phrases: [
                "Sæt \(.applicationName) på auto",
                "Automatisk drift i \(.applicationName)",
            ],
            shortTitle: "Sæt på Auto",
            systemImageName: "sparkles"
        )
    }
}
