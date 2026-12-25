import Foundation
import Observation
import SwiftUI
import UIKit
import WidgetKit

@MainActor
@Observable
final class AppModel {
    enum Phase: Equatable {
        case setup
        case connecting
        case ready(kind: ConnectionKind, url: String)
        case offline(message: String)
    }

    let settings: AppSettings
    let connection: ConnectionManager
    let lock: LockController
    let web: WebShellController

    private(set) var phase: Phase = .connecting
    var showSettings = false
    var activeURL: String?
    var activeKind: ConnectionKind?

    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private var pendingSection: String?
    @ObservationIgnored private var isSyncingAuth = false

    init() {
        let s = AppSettings()
        self.settings = s
        self.connection = ConnectionManager()
        self.lock = LockController(settings: s)
        self.web = WebShellController()

        web.allowedOrigins = { [weak s] in s?.allowedOrigins ?? [] }
        web.onOpenSettings = { [weak self] in self?.showSettings = true }
        web.onSessionReady = { [weak self] origin, cookieHeader in
            Task { @MainActor in
                await self?.syncWidgetAuth(baseURL: origin, cookieHeader: cookieHeader)
            }
        }
        web.onNavigationError = { [weak self] err in
            Task { @MainActor in self?.handleWebError(err) }
        }
        web.onProcessTerminated = { [weak self] in
            Task { @MainActor in self?.connect(force: true) }
        }
        connection.onPathChange = { [weak self] in
            Task { @MainActor in self?.handleNetworkOrForegroundChange() }
        }

        if !s.setupCompleted || !s.hasAnyAddress {
            phase = .setup
        }
    }

    func onAppLaunch() {
        SharedSettings.syncToSharedStores()
        lock.start()
        consumePendingDeepLink()
        if settings.setupCompleted && settings.hasAnyAddress {
            connect(force: true)
        } else {
            phase = .setup
        }
    }

    func onScenePhase(_ newPhase: ScenePhase) {
        lock.scenePhase(newPhase)
        if newPhase == .active {
            consumePendingDeepLink()
            if settings.setupCompleted && settings.hasAnyAddress {
                handleNetworkOrForegroundChange()
            }
            refreshWidgetsInBackground()
        }
    }

    func completeSetup() {
        settings.setupCompleted = true
        connect(force: true)
        refreshWidgetsInBackground()
    }

    func applySettingsChanges() {
        lock.reloadSettings()
        if settings.hasAnyAddress {
            connect(force: true)
        } else {
            phase = .setup
        }
        refreshWidgetsInBackground()
    }

    func handleDeepLink(_ url: URL) {
        guard let target = URLNormalization.deepLinkSection(from: url) else { return }
        if target == "settings" {
            showSettings = true
            return
        }
        pendingSection = target
        if case .ready = phase {
            web.navigateToSection(target)
            pendingSection = nil
        } else if settings.setupCompleted && settings.hasAnyAddress {
            connect(force: false)
        }
    }

    private func consumePendingDeepLink() {
        guard let raw = SharedSettings.pendingDeepLink, let url = URL(string: raw) else { return }
        SharedSettings.pendingDeepLink = nil
        handleDeepLink(url)
    }

    func connect(force: Bool = false) {
        retryTask?.cancel()
        guard settings.hasAnyAddress else {
            phase = .setup
            return
        }
        if force || !web.hasLoadedOnce {
            phase = .connecting
        }
        Task { @MainActor in
            let choice = await connection.choose(
                home: settings.normalizedHomeURL,
                outside: settings.normalizedOutsideURL,
                mode: settings.connectionMode,
                lateHome: { [weak self] homeChoice in
                    self?.switchQuietly(to: homeChoice)
                }
            )
            if let choice {
                applyChoice(choice)
            } else {
                let reason = connection.checks.last?.message ?? "Ingen adresse svarede"
                phase = .offline(message: reason)
                scheduleRetry()
            }
        }
    }

    private func applyChoice(_ choice: ConnectionManager.Choice) {
        activeURL = choice.url
        activeKind = choice.kind
        phase = .ready(kind: choice.kind, url: choice.url)
        web.load(baseURL: choice.url, section: pendingSection)
        pendingSection = nil
    }

    private func switchQuietly(to choice: ConnectionManager.Choice) {
        guard activeKind != .home else { return }
        applyChoice(choice)
    }

    private func handleNetworkOrForegroundChange() {
        guard settings.setupCompleted && settings.hasAnyAddress else { return }
        if let current = activeURL, case .ready = phase {
            Task { @MainActor in
                // Hvis vi sidst var udefra og mode == auto, tjek om hjemme nu er kommet inden for rækkevidde
                if activeKind == .outside, settings.connectionMode == .auto, let home = settings.normalizedHomeURL {
                    let h = await HealthChecker.check(home, timeout: 1.8)
                    if h.ok {
                        applyChoice(ConnectionManager.Choice(url: home, kind: .home, result: h))
                        return
                    }
                }
                let res = await connection.stillReachable(current)
                if res.ok {
                    web.notifyResume()
                } else {
                    connect(force: false)
                }
            }
        } else {
            connect(force: false)
        }
    }

    private func handleWebError(_ error: Error) {
        // Hvis vi allerede har vist en fungerende side, tjek om adressen reelt er nede før vi viser offline-skærm
        if let current = activeURL {
            Task { @MainActor in
                let check = await connection.stillReachable(current)
                if !check.ok {
                    connect(force: false)
                }
            }
        } else {
            phase = .offline(message: error.localizedDescription)
            scheduleRetry()
        }
    }

    private func scheduleRetry() {
        retryTask?.cancel()
        let delay = connection.nextRetryDelay()
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.connect(force: false)
        }
    }

    func refreshWidgetsInBackground() {
        guard settings.hasAnyAddress else { return }
        Task.detached(priority: .utility) {
            let api = DanthermAPIClient()
            _ = try? await api.fetchState()
            api.reloadAllSystemSurfaces()
        }
    }

    func syncWidgetAuth(baseURL: String, cookieHeader: String) async {
        guard !isSyncingAuth else { return }
        isSyncingAuth = true
        defer { isSyncingAuth = false }
        let deviceName = UIDevice.current.name
        let ok = await DanthermAPIClient().autoProvisionFromWebSession(
            baseURL: baseURL,
            cookieHeader: cookieHeader,
            deviceName: deviceName
        )
        settings.refreshAuthState()
        if ok {
            DanthermAPIClient().reloadAllSystemSurfaces()
        }
    }

    func resyncWidgetAccess() async -> String {
        await web.extractCookiesAndSync()
        do {
            let snap = try await DanthermAPIClient().fetchState()
            settings.refreshAuthState()
            DanthermAPIClient().reloadAllSystemSurfaces()
            return "Widgets opdateret · \(snap.levelHeadline) · Indblæsning \(DanthermSnapshot.fmtTemp(snap.displayedSupplyTemp))"
        } catch {
            settings.refreshAuthState()
            return error.localizedDescription
        }
    }
}
