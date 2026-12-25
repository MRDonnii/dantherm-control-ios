import SwiftUI

struct SettingsSheetView: View {
    @Environment(\.dismiss) private var dismiss
    let model: AppModel

    @State private var homeURL: String = ""
    @State private var outsideURL: String = ""
    @State private var connectionMode: ConnectionMode = .auto
    @State private var chromeStyle: ChromeStyle = .pill
    @State private var apiKey: String = ""
    @State private var faceIDLock: Bool = false
    @State private var hideInSwitcher: Bool = true
    @State private var lockAfterSeconds: Int = 0
    @State private var showOnLockScreen: Bool = true

    @State private var testing = false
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
                }

                Section {
                    SecureField("Indsæt API-nøgle fra Dantherm Control", text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    if apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("Ingen API-nøgle gemt endnu – widgets kræver en nøgle fra Adgang → Adgang for programmer (rettighed: Styring).")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }

                    Toggle("Vis målinger på låseskærm og i StandBy", isOn: $showOnLockScreen)

                    Button {
                        Task { await testConnectionAndAPI() }
                    } label: {
                        HStack {
                            Label(testing ? "Tester…" : "Test adresser og API-nøgle", systemImage: "checkmark.shield")
                            Spacer()
                            if testing { ProgressView() }
                        }
                    }
                    .disabled(testing)

                    Button {
                        model.refreshWidgetsInBackground()
                        statusIsError = false
                        statusText = "Widgets og Kontrolcenter opdateres nu."
                    } label: {
                        Label("Opdatér alle widgets nu", systemImage: "arrow.clockwise")
                    }

                    Button {
                        saveChanges()
                        dismiss()
                        model.web.navigateToSection("access")
                    } label: {
                        Label("Åbn Adgang i Dantherm Control", systemImage: "key.fill")
                    }

                    if let statusText {
                        Text(statusText)
                            .font(.caption)
                            .foregroundStyle(statusIsError ? .red : .green)
                    }
                } header: {
                    Text("Widgets, Kontrolcenter & Siri")
                } footer: {
                    Text("Opret en nøgle med rettigheden 'Styring' under Adgang → Adgang for programmer i Dantherm Control. Nøglen gemmes kun i enhedens nøglering.")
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
                apiKey = model.settings.readAPIKey()
                faceIDLock = model.settings.faceIDLock
                hideInSwitcher = model.settings.hideInSwitcher
                lockAfterSeconds = model.settings.lockAfterSeconds
                showOnLockScreen = model.settings.showOnLockScreen
            }
        }
    }

    private func saveChanges() {
        model.settings.homeURL = URLNormalization.normalize(homeURL, defaultHTTPS: false) ?? ""
        model.settings.outsideURL = URLNormalization.normalize(outsideURL, defaultHTTPS: true) ?? ""
        model.settings.connectionMode = connectionMode
        model.settings.chromeStyle = chromeStyle
        model.settings.saveAPIKey(apiKey)
        model.settings.faceIDLock = faceIDLock
        model.settings.hideInSwitcher = hideInSwitcher
        model.settings.lockAfterSeconds = lockAfterSeconds
        model.settings.showOnLockScreen = showOnLockScreen
        model.applySettingsChanges()
    }

    private func testConnectionAndAPI() async {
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
        if !anyOK {
            statusIsError = true
            statusText = parts.isEmpty ? "Indtast mindst én adresse." : parts.joined(separator: " · ")
            return
        }

        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            model.settings.homeURL = normHome ?? ""
            model.settings.outsideURL = normOut ?? ""
            do {
                let snap = try await DanthermAPIClient().fetchState(apiKey: trimmed)
                parts.append("API OK (\(snap.levelHeadline), \(DanthermSnapshot.fmtTemp(snap.displayedSupplyTemp)))")
                statusIsError = false
            } catch {
                parts.append("API: \(error.localizedDescription)")
                statusIsError = true
            }
        } else {
            statusIsError = false
        }
        statusText = parts.joined(separator: " · ")
    }
}
