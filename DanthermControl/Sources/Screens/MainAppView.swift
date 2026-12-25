import SwiftUI

struct MainAppView: View {
    @Bindable var model: AppModel

    var body: some View {
        ZStack {
            Color(red: 0.043, green: 0.059, blue: 0.086)
                .ignoresSafeArea()

            switch model.phase {
            case .setup:
                SetupWizardView(model: model)

            case .connecting:
                if model.web.hasLoadedOnce {
                    webLayer
                } else {
                    connectingOverlay
                }

            case .ready:
                webLayer

            case .offline(let message):
                if model.web.hasLoadedOnce {
                    webLayer
                        .opacity(0.35)
                        .allowsHitTesting(false)
                }
                offlineOverlay(message: message)
            }
        }
        .preferredColorScheme(model.web.webTheme == "light" ? .light : .dark)
        .sheet(isPresented: $model.showSettings) {
            SettingsSheetView(model: model)
        }
        .sheet(item: Binding(
            get: { model.web.externalSafariURL.map(IdentifiableURL.init) },
            set: { if $0 == nil { model.web.externalSafariURL = nil } }
        )) { item in
            SafariSheetView(url: item.url)
                .ignoresSafeArea()
        }
        .sheet(item: Binding(
            get: { model.web.downloadShareURL.map(IdentifiableURL.init) },
            set: { if $0 == nil { model.web.downloadShareURL = nil } }
        )) { item in
            ShareSheetView(url: item.url)
        }
    }

    private var webLayer: some View {
        ZStack(alignment: .bottomTrailing) {
            WebViewContainer(webView: model.web.webView)
                .ignoresSafeArea()
                .simultaneousGesture(
                    TapGesture(count: 3)
                        .onEnded {
                            if model.settings.chromeStyle == .clean {
                                model.showSettings = true
                            }
                        }
                )

            if model.settings.chromeStyle == .pill {
                floatingStatusPill
                    .padding(.trailing, 14)
                    .padding(.bottom, 86)
            }
        }
    }

    private var floatingStatusPill: some View {
        Menu {
            if let kind = model.activeKind {
                Label(
                    model.connection.latencyMs.map { "\(kind.rawValue) · \($0) ms" } ?? kind.rawValue,
                    systemImage: kind == .home ? "wifi" : "globe"
                )
            }
            Divider()
            Button {
                model.web.reload()
                model.refreshWidgetsInBackground()
            } label: {
                Label("Genindlæs", systemImage: "arrow.clockwise")
            }
            Button {
                model.connect(force: true)
            } label: {
                Label("Skift netværk / prøv igen", systemImage: "antenna.radiowaves.left.and.right")
            }
            if model.lock.lockEnabled {
                Button {
                    model.lock.lockNow()
                } label: {
                    Label("Lås nu", systemImage: BiometryInfo.symbol)
                }
            }
            Divider()
            Button {
                model.showSettings = true
            } label: {
                Label("App-indstillinger", systemImage: "gearshape")
            }
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(model.activeKind == .home ? Color(red: 0.25, green: 0.85, blue: 0.58) : Color(red: 0.24, green: 0.75, blue: 1.0))
                    .frame(width: 7, height: 7)
                Image(systemName: "slider.horizontal.3")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 1))
            .shadow(color: .black.opacity(0.32), radius: 10, y: 4)
        }
        .accessibilityLabel("Dantherm app-menu")
    }

    private var connectingOverlay: some View {
        VStack(spacing: 16) {
            Image("LaunchGlyph")
                .resizable()
                .scaledToFit()
                .frame(width: 82, height: 82)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            ProgressView()
                .tint(.white)
            Text("Forbinder til Dantherm Control…")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white.opacity(0.8))
            Button("Indstillinger") {
                model.showSettings = true
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color(red: 0.30, green: 0.76, blue: 1.0))
            .padding(.top, 6)
        }
        .padding(24)
    }

    private func offlineOverlay(message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 38, weight: .semibold))
                .foregroundStyle(Color(red: 1.0, green: 0.65, blue: 0.30))

            Text("Kan ikke nå Dantherm Control")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)

            Text(message)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)

            if !model.connection.checks.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(model.connection.checks, id: \.url) { item in
                        HStack(spacing: 8) {
                            Image(systemName: item.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(item.ok ? .green : .orange)
                            Text("\(item.url): \(item.message)")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.8))
                                .lineLimit(2)
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            if let retryAt = model.connection.retryAt {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    let left = max(0, Int(retryAt.timeIntervalSince(ctx.date).rounded(.up)))
                    Text(left > 0 ? "Prøver igen om \(left) s…" : "Prøver igen…")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                }
            }

            HStack(spacing: 12) {
                Button {
                    model.connection.resetBackoff()
                    model.connect(force: true)
                } label: {
                    Text("Prøv nu")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
                .background(Color(red: 0.13, green: 0.56, blue: 0.96), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                Button {
                    model.showSettings = true
                } label: {
                    Text("Indstillinger")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
                .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(24)
        .frame(maxWidth: 380)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(.white.opacity(0.14), lineWidth: 1)
        )
        .padding(20)
    }
}

private struct IdentifiableURL: Identifiable {
    let id = UUID()
    let url: URL
}
