import SwiftUI

struct SetupWizardView: View {
    let model: AppModel

    @State private var homeInput: String = ""
    @State private var outsideInput: String = ""
    @State private var apiKeyInput: String = ""
    @State private var enableFaceID: Bool = false

    @State private var testing = false
    @State private var homeResult: HealthResult?
    @State private var outsideResult: HealthResult?
    @State private var apiTestStatus: String?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.086, green: 0.196, blue: 0.290), Color(red: 0.027, green: 0.059, blue: 0.106)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 22) {
                        headerSection
                        addressCard
                        apiKeyCard
                        securityCard

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(Color(red: 1.0, green: 0.56, blue: 0.52))
                                .multilineTextAlignment(.center)
                                .padding(.horizontal)
                        }

                        VStack(spacing: 10) {
                            Button {
                                Task { await runTest() }
                            } label: {
                                HStack(spacing: 8) {
                                    if testing { ProgressView().tint(.white) }
                                    Text(testing ? "Tester forbindelse…" : "Test forbindelse")
                                        .font(.subheadline.weight(.semibold))
                                }
                                .frame(maxWidth: .infinity, minHeight: 46)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.white)
                            .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .disabled(testing || !hasValidAddress)

                            Button {
                                saveAndContinue()
                            } label: {
                                Text("Åbn Dantherm Control")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity, minHeight: 52)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.white)
                            .background(
                                LinearGradient(
                                    colors: [Color(red: 0.13, green: 0.65, blue: 1.0), Color(red: 0.09, green: 0.45, blue: 0.90)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                            )
                            .disabled(!hasValidAddress)
                            .opacity(hasValidAddress ? 1 : 0.45)
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: 520)
                }
            }
            .preferredColorScheme(.dark)
            .onAppear {
                homeInput = model.settings.homeURL
                outsideInput = model.settings.outsideURL
                apiKeyInput = model.settings.readAPIKey()
                enableFaceID = model.settings.faceIDLock
            }
        }
    }

    private var headerSection: some View {
        VStack(spacing: 12) {
            Image("LaunchGlyph")
                .resizable()
                .scaledToFit()
                .frame(width: 82, height: 82)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: .black.opacity(0.45), radius: 14, y: 6)

            Text("Dantherm Control")
                .font(.title.bold())
                .foregroundStyle(.white)

            Text("Forbind til din lokale Dantherm-gateway på hjemmenetværket og eventuelt over Tailscale, når du er ude.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)
        }
        .padding(.top, 10)
    }

    private var addressCard: some View {
        cardContainer(title: "1. Adresser til din Pi", symbol: "network") {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Hjemme (lokalt netværk)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.75))
                    TextField("http://dantherm.local:8080", text: $homeInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .padding(12)
                        .background(.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(.white)
                    if let r = homeResult {
                        resultBadge(r)
                    }
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text("Udefra (valgfri, fx Tailscale HTTPS)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.75))
                    TextField("https://dantherm.example.ts.net", text: $outsideInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .padding(12)
                        .background(.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(.white)
                    if let r = outsideResult {
                        resultBadge(r)
                    }
                }
            }
        }
    }

    private var apiKeyCard: some View {
        cardContainer(title: "2. Widgets, Siri & Kontrolcenter (valgfri)", symbol: "key.fill") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Indsæt en API-nøgle fra Dantherm Control → Adgang → Adgang for programmer (rettighed: Styring). Kan også tilføjes senere.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.72))

                SecureField("API-nøgle (valgfri)", text: $apiKeyInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(12)
                    .background(.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundStyle(.white)

                if let apiTestStatus {
                    Text(apiTestStatus)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color(red: 0.45, green: 0.90, blue: 0.72))
                }
            }
        }
    }

    private var securityCard: some View {
        cardContainer(title: "3. Sikkerhed", symbol: BiometryInfo.symbol) {
            Toggle(isOn: $enableFaceID) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Lås appen med \(BiometryInfo.name)")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                    Text("Dækker også indholdet i app-skifteren.")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.68))
                }
            }
            .tint(Color(red: 0.24, green: 0.75, blue: 1.0))
        }
    }

    @ViewBuilder
    private func cardContainer<Content: View>(title: String, symbol: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(.white.opacity(0.12), lineWidth: 1)
        )
    }

    private func resultBadge(_ r: HealthResult) -> some View {
        Label(r.message, systemImage: r.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            .font(.caption.weight(.medium))
            .foregroundStyle(r.ok ? Color(red: 0.42, green: 0.90, blue: 0.65) : Color(red: 1.0, green: 0.68, blue: 0.36))
    }

    private var hasValidAddress: Bool {
        URLNormalization.normalize(homeInput, defaultHTTPS: false) != nil
            || URLNormalization.normalize(outsideInput, defaultHTTPS: true) != nil
    }

    private func runTest() async {
        testing = true
        errorMessage = nil
        apiTestStatus = nil
        defer { testing = false }

        if let h = URLNormalization.normalize(homeInput, defaultHTTPS: false) {
            homeResult = await HealthChecker.check(h, timeout: 4)
        } else {
            homeResult = nil
        }

        if let o = URLNormalization.normalize(outsideInput, defaultHTTPS: true) {
            outsideResult = await HealthChecker.check(o, timeout: 6)
        } else {
            outsideResult = nil
        }

        let trimmedKey = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedKey.isEmpty {
            model.settings.homeURL = URLNormalization.normalize(homeInput, defaultHTTPS: false) ?? ""
            model.settings.outsideURL = URLNormalization.normalize(outsideInput, defaultHTTPS: true) ?? ""
            do {
                let snap = try await DanthermAPIClient().fetchState(apiKey: trimmedKey)
                apiTestStatus = "API-nøgle OK · \(snap.levelHeadline) · Indblæsning \(DanthermSnapshot.fmtTemp(snap.displayedSupplyTemp))"
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func saveAndContinue() {
        model.settings.homeURL = URLNormalization.normalize(homeInput, defaultHTTPS: false) ?? ""
        model.settings.outsideURL = URLNormalization.normalize(outsideInput, defaultHTTPS: true) ?? ""
        model.settings.saveAPIKey(apiKeyInput)
        model.settings.faceIDLock = enableFaceID
        model.lock.reloadSettings()
        model.completeSetup()
    }
}
