import SwiftUI

@main
struct DanthermControlApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            MainAppView(model: model)
                .onAppear {
                    model.onAppLaunch()
                }
                .onChange(of: scenePhase) { _, newPhase in
                    model.onScenePhase(newPhase)
                }
                .onOpenURL { url in
                    model.handleDeepLink(url)
                }
        }
        .commands {
            CommandGroup(after: .appSettings) {
                Button("App-indstillinger…") {
                    model.showSettings = true
                }
                .keyboardShortcut(",", modifiers: .command)

                Button("Genindlæs") {
                    model.web.reload()
                }
                .keyboardShortcut("r", modifiers: .command)

                if model.lock.lockEnabled {
                    Button("Lås nu") {
                        model.lock.lockNow()
                    }
                    .keyboardShortcut("l", modifiers: .command)
                }
            }
            CommandMenu("Dantherm") {
                Button("Overblik") { model.web.navigateToSection("overview") }
                    .keyboardShortcut("1", modifiers: .command)
                Button("Historik") { model.web.navigateToSection("history") }
                    .keyboardShortcut("2", modifiers: .command)
                Button("Ugeplan") { model.web.navigateToSection("schedule") }
                    .keyboardShortcut("3", modifiers: .command)
                Button("Komfort") { model.web.navigateToSection("comfort") }
                    .keyboardShortcut("4", modifiers: .command)
                Button("Beskeder") { model.web.navigateToSection("messages") }
                    .keyboardShortcut("5", modifiers: .command)
            }
        }
    }
}
