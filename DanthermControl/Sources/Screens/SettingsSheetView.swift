import SwiftUI

struct SettingsSheetView: View {
    @Environment(\.dismiss) private var dismiss
    let model: AppModel

    @State private var homeURL: String = ""
    @State private var outsideURL: String = ""
    @State private var connectionMode: ConnectionMode = .auto
    @State private var chromeStyle: ChromeStyle = .pill
    @State private var faceIDLock: Bool = false
    @State private var hideInSwitcher: Bool = true
    @State private var lockAfterSeconds: Int = 0
    @State private var showOnLockScreen: Bool = true

    @State private var testing = false
    @State private var syncing = false
    @State private var statusText: String?
    @State private var statusIsError = false

    private let lockOptions: [(Int, String)] = [
        (0, "Straks"),
        (60, "Efter 1 minut"),
        (300, "Efter 5 minutter"),
        (900, "Efter 15 minutter"),
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("Forbindelse") {
                    LabeledContent("Hjemme") {
                        TextField("http://dantherm.local:8080", text: $homeURL)
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                    }
                    LabeledContent("Udefra") {
                        TextField("https://dantherm.example.ts.net", text: $outsideURL)
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                    }
                    Picker("Skift mellem adresser", selection: $connectionMode) {
                        ForEach(ConnectionMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    Text(connectionMode.hint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button {
                        Task { await testConnection() }
                    } label: {
                        HStack {
                            Label(testing ? "Tester…" : "Test forbindelse", systemImage: "checkmark.shield")
                            Spacer()
                            if testing { ProgressView() }
                        }
                    }
                    .disabled(testing)
                }

                Section {
                    LabeledContent("Status", value: model.settings.widgetAuthSummary)

                    Toggle("Vis målinger på låseskærm og i StandBy", isOn: $showOnLockScreen)

                    Button {
                        Task {
                            syncing = true
                            defer { syncing = false }
                            let msg = await model.resyncWidgetAccess()
                            statusIsError = msg.contains("Log ind") || msg.contains("Kunne ikke") || msg.contains("udløb") || msg.contains("Ingen Dantherm")
                            statusText = msg
                        }
                    } label: {
                        HStack {
                            Label(syncing ? "Synkroniserer…" : "Opdatér og synkronisér widgets nu", systemImage: "arrow.clockwise")
                            Spacer()
                            if syncing { ProgressView() }
                        }
                    }
                    .disabled(syncing)

                    DisclosureGroup("Avanceret (nulstil nøgle)") {
                        Button(role: .destructive) {
                            model.settings.resetWidgetAuth()
                            statusIsError = false
                            statusText = "Gemt adgang nulstillet – den genskabes automatisk ved næste login."
                        } label: {
                            Label("Nulstil gemt adgang (genskabes ved næste login)", systemImage: "key.slash")
                        }
                    }

                    if let statusText {
                        Text(statusText)
                            .font(.caption)
                            .foregroundStyle(statusIsError ? .red : .green)
                    }
                } header: {
                    Text("Widgets, Kontrolcenter & Siri")
                } footer: {
                    Text("Widgets, Kontrolcenter og Siri aktiveres automatisk ud fra dit login i Dantherm Control – du behøver ikke oprette eller kopiere nøgler manuelt.")
                }

                Section("Sikkerhed") {
                    Toggle("Lås med \(BiometryInfo.name)", isOn: $faceIDLock)
                    if faceIDLock {
                        Picker("Lås efter", selection: $lockAfterSeconds) {
                            ForEach(lockOptions, id: \.0) { item in
                                Text(item.1).tag(item.0)
                            }
                        }
                    }
                    Toggle("Skjul indhold i app-skifteren", isOn: $hideInSwitcher)
                }

                Section {
                    Picker("App-knap på skærmen", selection: $chromeStyle) {
                        ForEach(ChromeStyle.allCases) { style in
                            Text(style.label).tag(style)
                        }
                    }
                    Text(chromeStyle.hint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Visning")
                }

                Section("Vedligeholdelse & om") {
                    Button("Ryd web-cache (beholder login)") {
                        Task {
                            await model.web.clearWebsiteCache()
                            model.web.reload()
                            statusIsError = false
                            statusText = "Cache ryddet og siden genindlæst."
                        }
                    }
                    LabeledContent("Version", value: "\(AppInfo.version) (\(AppInfo.build))")
                    LabeledContent("App Group", value: DTShared.hasAppGroup ? "Aktiv" : "Keychain-reserve")
                    LabeledContent("Keychain-deling", value: KeychainStore.isSharedGroupAvailable ? "Aktiv" : "Privat")
                    if let kind = model.activeKind {
                        LabeledContent("Aktiv forbindelse", value: kind.rawValue)
                    }
                }
            }
            .navigationTitle("App-indstillinger")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Luk") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Gem") {
                        saveChanges()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                homeURL = model.settings.homeURL
                outsideURL = model.settings.outsideURL
                connectionMode = model.settings.connectionMode
                chromeStyle = model.settings.chromeStyle
                faceIDLock = model.settings.faceIDLock
                hideInSwitcher = model.settings.hideInSwitcher
                lockAfterSeconds = model.settings.lockAfterSeconds
                showOnLockScreen = model.settings.showOnLockScreen
                model.settings.refreshAuthState()
            }
        }
    }

    private func saveChanges() {
        model.settings.homeURL = URLNormalization.normalize(homeURL, defaultHTTPS: false) ?? ""
        model.settings.outsideURL = URLNormalization.normalize(outsideURL, defaultHTTPS: true) ?? ""
        model.settings.connectionMode = connectionMode
        model.settings.chromeStyle = chromeStyle
        model.settings.faceIDLock = faceIDLock
        model.settings.hideInSwitcher = hideInSwitcher
        model.settings.lockAfterSeconds = lockAfterSeconds
        model.settings.showOnLockScreen = showOnLockScreen
        model.applySettingsChanges()
    }

    private func testConnection() async {
        testing = true
        defer { testing = false }
        let normHome = URLNormalization.normalize(homeURL, defaultHTTPS: false)
        let normOut = URLNormalization.normalize(outsideURL, defaultHTTPS: true)
        var parts: [String] = []
        var anyOK = false

        if let normHome {
            let r = await HealthChecker.check(normHome, timeout: 4)
            parts.append("Hjemme: \(r.message)")
            if r.ok { anyOK = true }
        }
        if let normOut {
            let r = await HealthChecker.check(normOut, timeout: 6)
            parts.append("Udefra: \(r.message)")
            if r.ok { anyOK = true }
        }
        statusIsError = !anyOK
        statusText = parts.isEmpty ? "Indtast mindst én adresse." : parts.joined(separator: " · ")
    }
}
