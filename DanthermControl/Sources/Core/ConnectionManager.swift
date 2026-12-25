import Foundation
import Network
import Observation

enum ConnectionKind: String, Sendable {
    case home = "Hjemme"
    case outside = "Udefra"
}

/// Vælger automatisk mellem hjemmeadresse (LAN) og udeadresse (fx Tailscale HTTPS),
/// overvåger netværksskift med `NWPathMonitor` og genforsøger med eksponentiel backoff.
@MainActor
@Observable
final class ConnectionManager {
    struct Choice: Sendable {
        let url: String
        let kind: ConnectionKind
        let result: HealthResult
    }

    private(set) var checks: [HealthResult] = []
    private(set) var latencyMs: Int?
    private(set) var pathName: String = ""
    private(set) var pathOK: Bool = true
    var retryAt: Date?

    var onPathChange: (() -> Void)?

    private let monitor = NWPathMonitor()
    private var lastSignature = ""
    private var debounceTask: Task<Void, Never>?
    private let backoffSteps: [TimeInterval] = [2, 5, 10, 30]
    private var failures = 0

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let sig = Self.signature(path)
            let name = Self.describePath(path)
            let ok = path.status == .satisfied
            Task { @MainActor in
                self?.handlePathUpdate(sig: sig, name: name, ok: ok)
            }
        }
        monitor.start(queue: DispatchQueue(label: "dk.danthermcontrol.netpath"))
    }

    private nonisolated static func signature(_ path: NWPath) -> String {
        let ifs = path.availableInterfaces.map { "\($0.type)" }.joined(separator: ",")
        let gws = path.gateways.map { "\($0)" }.joined(separator: ",")
        return "\(path.status)|\(ifs)|\(gws)|\(path.isExpensive)"
    }

    private nonisolated static func describePath(_ path: NWPath) -> String {
        if path.status != .satisfied { return "Ingen forbindelse" }
        if path.usesInterfaceType(.wifi) { return "Wi-Fi" }
        if path.usesInterfaceType(.cellular) { return "Mobildata" }
        if path.usesInterfaceType(.wiredEthernet) { return "Kabel" }
        return "Netværk"
    }

    private func handlePathUpdate(sig: String, name: String, ok: Bool) {
        pathName = name
        pathOK = ok
        let isFirst = lastSignature.isEmpty
        guard sig != lastSignature else { return }
        lastSignature = sig
        if isFirst { return }
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            self?.failures = 0
            self?.onPathChange?()
        }
    }

    /// Finder den hurtigste tilgængelige Dantherm-adresse.
    /// I `auto`: hjemme og udefra prøves samtidigt; svarer hjemme inden 2 s, vælges hjemme.
    /// Hvis udefra vinder mens hjemme stadig vågner på Wi-Fi (op til 6 s), kaldes `lateHome`.
    func choose(
        home: String?,
        outside: String?,
        mode: ConnectionMode,
        lateHome: (@MainActor (Choice) -> Void)? = nil
    ) async -> Choice? {
        checks = []
        switch mode {
        case .home:
            guard let home else { return fail() }
            let h = await HealthChecker.check(home, timeout: 6)
            checks = [h]
            return h.ok ? succeed(Choice(url: home, kind: .home, result: h)) : fail()
        case .outside:
            guard let outside else { return fail() }
            let o = await HealthChecker.check(outside, timeout: 8)
            checks = [o]
            return o.ok ? succeed(Choice(url: outside, kind: .outside, result: o)) : fail()
        case .auto:
            break
        }

        guard let home else {
            guard let outside else { return fail() }
            let o = await HealthChecker.check(outside, timeout: 8)
            checks = [o]
            return o.ok ? succeed(Choice(url: outside, kind: .outside, result: o)) : fail()
        }

        let homeTask = Task { await HealthChecker.check(home, timeout: 6) }
        let outTask: Task<HealthResult, Never>? = outside.map { o in
            Task { await HealthChecker.check(o, timeout: 8) }
        }

        let quickHome = await withTaskGroup(of: HealthResult?.self) { group -> HealthResult? in
            group.addTask { await homeTask.value }
            group.addTask {
                try? await Task.sleep(for: .seconds(2))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }

        if let h = quickHome, h.ok {
            outTask?.cancel()
            checks = [h]
            return succeed(Choice(url: home, kind: .home, result: h))
        }

        if let outTask, let outside {
            let o = await outTask.value
            if o.ok {
                checks = [
                    quickHome ?? HealthResult(ok: false, latencyMs: 2000, message: "Svarede ikke inden 2 s", url: home, authEnabled: nil),
                    o,
                ]
                if quickHome == nil, let lateHome {
                    Task { @MainActor [weak self] in
                        let h = await homeTask.value
                        guard h.ok else { return }
                        self?.checks = [h]
                        lateHome(Choice(url: home, kind: .home, result: h))
                    }
                }
                return succeed(Choice(url: outside, kind: .outside, result: o))
            }
            let h = await homeTask.value
            checks = [h, o]
            if h.ok { return succeed(Choice(url: home, kind: .home, result: h)) }
            return fail()
        }

        let h = await homeTask.value
        checks = [h]
        return h.ok ? succeed(Choice(url: home, kind: .home, result: h)) : fail()
    }

    func stillReachable(_ url: String) async -> HealthResult {
        let res = await HealthChecker.check(url, timeout: 3)
        if res.ok { latencyMs = res.latencyMs }
        return res
    }

    func nextRetryDelay() -> TimeInterval {
        let delay = backoffSteps[min(failures, backoffSteps.count - 1)]
        failures += 1
        retryAt = Date().addingTimeInterval(delay)
        return delay
    }

    func resetBackoff() {
        failures = 0
        retryAt = nil
    }

    private func succeed(_ choice: Choice) -> Choice {
        failures = 0
        retryAt = nil
        latencyMs = choice.result.latencyMs
        SharedSettings.lastGoodEndpoint = (choice.kind == .home) ? "home" : "outside"
        return choice
    }

    private func fail() -> Choice? {
        latencyMs = nil
        return nil
    }
}
