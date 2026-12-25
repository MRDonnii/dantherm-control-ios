import LocalAuthentication
import Observation
import SwiftUI
import UIKit

/// Face ID / Touch ID / kode-lås og privatlivsdæk i et selvstændigt UIWindow over hele appen (`.alert + 1`).
@MainActor
@Observable
final class LockController {
    private(set) var machine: LockMachine
    var message: String?

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var window: UIWindow?

    init(settings: AppSettings) {
        self.settings = settings
        self.machine = LockMachine(
            enabled: settings.faceIDLock,
            hideInSwitcher: settings.hideInSwitcher,
            lockAfter: TimeInterval(settings.lockAfterSeconds)
        )
    }

    var locked: Bool { machine.locked }
    var authenticating: Bool { machine.authenticating }
    var lockEnabled: Bool { machine.enabled }

    func reloadSettings() {
        machine.hideInSwitcher = settings.hideInSwitcher
        machine.lockAfter = TimeInterval(settings.lockAfterSeconds)
        if settings.faceIDLock {
            machine.enabled = true
        } else {
            machine.disable()
        }
        updateWindow()
    }

    func start() {
        machine.launch()
        updateWindow()
        promptIfNeeded()
    }

    func scenePhase(_ phase: ScenePhase) {
        switch phase {
        case .inactive: machine.scene(.inactive)
        case .background: machine.scene(.background)
        case .active: machine.scene(.active)
        @unknown default: return
        }
        updateWindow()
        promptIfNeeded()
    }

    func lockNow() {
        machine.lockNow()
        updateWindow()
    }

    private func promptIfNeeded() {
        guard machine.shouldPrompt, UIApplication.shared.applicationState == .active else { return }
        machine.promptHandled()
        Task { await unlock() }
    }

    func unlock() async {
        let ctx = LAContext()
        ctx.localizedCancelTitle = "Annullér"
        ctx.localizedFallbackTitle = "Brug kode"
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else {
            message = "Enheden har ingen adgangskode slået til, så låsen er deaktiveret."
            settings.faceIDLock = false
            machine.disable()
            updateWindow()
            return
        }
        machine.beginAuth()
        updateWindow()
        var ok = false
        do {
            ok = try await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Lås Dantherm Control op")
            message = nil
        } catch let e as LAError {
            message = Self.describe(e)
        } catch {
            message = error.localizedDescription
        }
        machine.endAuth(success: ok)
        updateWindow()
    }

    static func describe(_ e: LAError) -> String? {
        switch e.code {
        case .userCancel, .appCancel, .systemCancel, .userFallback:
            return nil
        case .biometryLockout:
            return "\(BiometryInfo.name) er midlertidigt låst – brug adgangskoden."
        case .biometryNotEnrolled, .biometryNotAvailable:
            return "\(BiometryInfo.name) er ikke tilgængelig – brug adgangskoden."
        case .passcodeNotSet:
            return "Enheden har ingen adgangskode."
        case .authenticationFailed:
            return "Godkendelsen lykkedes ikke – prøv igen."
        default:
            return e.localizedDescription
        }
    }

    private func updateWindow() {
        if machine.showsWindow {
            if window == nil, let scene = Self.activeScene() {
                let w = UIWindow(windowScene: scene)
                w.windowLevel = .alert + 1
                let host = UIHostingController(rootView: LockOverlayView(lock: self))
                host.view.backgroundColor = .clear
                host.view.accessibilityViewIsModal = true
                w.rootViewController = host
                window = w
            }
            window?.isHidden = false
            if machine.locked { window?.makeKey() }
        } else if let w = window {
            w.isHidden = true
            window = nil
            Self.activeScene()?.windows.first { $0.windowLevel == .normal }?.makeKey()
        }
    }

    private static func activeScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }
}

enum BiometryInfo {
    private static var kind: LABiometryType {
        let ctx = LAContext()
        _ = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return ctx.biometryType
    }

    static var hasBiometry: Bool { kind != .none }

    static var name: String {
        switch kind {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "kode"
        }
    }

    static var symbol: String {
        switch kind {
        case .faceID: return "faceid"
        case .touchID: return "touchid"
        case .opticID: return "opticid"
        default: return "lock.fill"
        }
    }
}

private struct LockOverlayView: View {
    let lock: LockController

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.086, green: 0.196, blue: 0.290), Color(red: 0.027, green: 0.059, blue: 0.106)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 20) {
                Spacer()
                Image("LaunchGlyph")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 92, height: 92)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .shadow(color: .black.opacity(0.4), radius: 16, y: 8)

                if lock.locked {
                    VStack(spacing: 14) {
                        VStack(spacing: 4) {
                            Text("Dantherm Control er låst")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.white)
                            Text("Lås op for at styre ventilationen")
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.68))
                        }

                        Button {
                            Task { await lock.unlock() }
                        } label: {
                            Label("Lås op med \(BiometryInfo.name)", systemImage: BiometryInfo.symbol)
                                .font(.headline)
                                .frame(maxWidth: 280, minHeight: 50)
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
                        .disabled(lock.authenticating)

                        if let msg = lock.message {
                            Text(msg)
                                .font(.footnote)
                                .foregroundStyle(.white.opacity(0.75))
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: 280)
                        }
                    }
                    .padding(24)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .stroke(.white.opacity(0.14), lineWidth: 1)
                    )
                }
                Spacer()
                Spacer()
            }
            .padding(.horizontal, 24)
        }
        .preferredColorScheme(.dark)
    }
}
