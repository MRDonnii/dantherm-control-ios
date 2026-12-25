import Foundation
import WidgetKit

struct HealthResult: Equatable, Sendable {
    let ok: Bool
    let latencyMs: Int
    let message: String
    let url: String
    let authEnabled: Bool?
}

enum DanthermAPIError: LocalizedError, Equatable {
    case notConfigured
    case missingAPIKey
    case unauthorized
    case forbidden(String)
    case unreachable(String)
    case invalidResponse(String)
    case serverError(Int, String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Ingen Dantherm-adresse gemt endnu. Åbn appen og indtast din Pi-adresse."
        case .missingAPIKey:
            return "Mangler API-nøgle til widgets og Siri. Opret en nøgle under Adgang → Adgang for programmer i Dantherm Control."
        case .unauthorized:
            return "API-nøglen blev afvist (401). Tjek nøglen i appens indstillinger."
        case .forbidden(let msg):
            return msg.isEmpty ? "API-nøglen har ikke rettighed til styring (kræver scope 'control')." : msg
        case .unreachable(let msg):
            return "Kunne ikke nå Dantherm Control: \(msg)"
        case .invalidResponse(let msg):
            return msg
        case .serverError(let code, let msg):
            return msg.isEmpty ? "Fejl fra Dantherm Control (HTTP \(code))." : msg
        }
    }
}

enum URLNormalization {
    /// Renser en indtastet adresse som "192.168.1.50:8080" eller "dantherm.example.ts.net".
    static func normalize(_ raw: String, defaultHTTPS: Bool = false) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if !s.contains("://") {
            s = (defaultHTTPS ? "https://" : "http://") + s
        }
        guard var comps = URLComponents(string: s),
              let scheme = comps.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = comps.host, !host.isEmpty else {
            return nil
        }
        comps.scheme = scheme
        comps.query = nil
        comps.fragment = nil
        while comps.path.hasSuffix("/") {
            comps.path.removeLast()
        }
        return comps.string
    }

    static func deepLinkSection(from url: URL) -> String? {
        guard url.scheme?.lowercased() == "dantherm" else { return nil }
        let host = (url.host ?? "").lowercased()
        let parts = url.pathComponents.filter { $0 != "/" }
        if host == "tab" || host == "view" {
            return parts.first?.lowercased()
        }
        if !host.isEmpty {
            return host
        }
        return parts.first?.lowercased()
    }
}

/// Hurtigt sundhedstjek mod `/api/auth/status` (kræver ikke login, bekræfter at værten er en rigtig Dantherm Control-gateway).
enum HealthChecker {
    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.waitsForConnectivity = false
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }()

    static func check(_ baseURL: String, timeout: TimeInterval = 4) async -> HealthResult {
        guard let normalized = URLNormalization.normalize(baseURL),
              let url = URL(string: normalized + "/api/auth/status") else {
            return HealthResult(ok: false, latencyMs: 0, message: "Ugyldig adresse", url: baseURL, authEnabled: nil)
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        req.httpMethod = "GET"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let started = Date()
        do {
            let (data, resp) = try await session.data(for: req)
            let ms = max(1, Int(Date().timeIntervalSince(started) * 1000))
            guard let http = resp as? HTTPURLResponse else {
                return HealthResult(ok: false, latencyMs: ms, message: "Intet HTTP-svar", url: normalized, authEnabled: nil)
            }
            guard (200...299).contains(http.statusCode) else {
                return HealthResult(ok: false, latencyMs: ms, message: "HTTP \(http.statusCode)", url: normalized, authEnabled: nil)
            }
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               obj["configured"] != nil {
                let authEnabled = obj["enabled"] as? Bool
                return HealthResult(ok: true, latencyMs: ms, message: "OK (\(ms) ms)", url: normalized, authEnabled: authEnabled)
            }
            return HealthResult(ok: false, latencyMs: ms, message: "Svaret ligner ikke Dantherm Control", url: normalized, authEnabled: nil)
        } catch let e as URLError {
            let ms = max(1, Int(Date().timeIntervalSince(started) * 1000))
            return HealthResult(ok: false, latencyMs: ms, message: describe(e), url: normalized, authEnabled: nil)
        } catch {
            let ms = max(1, Int(Date().timeIntervalSince(started) * 1000))
            return HealthResult(ok: false, latencyMs: ms, message: error.localizedDescription, url: normalized, authEnabled: nil)
        }
    }

    static func describe(_ error: URLError) -> String {
        switch error.code {
        case .timedOut: return "Svarede ikke i tide"
        case .cannotFindHost, .dnsLookupFailed: return "Adressen kunne ikke findes"
        case .cannotConnectToHost: return "Kunne ikke oprette forbindelse"
        case .notConnectedToInternet: return "Ingen netværksforbindelse"
        case .networkConnectionLost: return "Forbindelsen blev afbrudt"
        case .serverCertificateUntrusted, .secureConnectionFailed: return "HTTPS-certifikat blev ikke godkendt"
        case .appTransportSecurityRequiresSecureConnection: return "Kræver HTTPS uden for lokalt netværk"
        default: return error.localizedDescription
        }
    }
}

/// API-klient til Widgets, Kontrolcenter, Siri/Genveje og forbindelsestest.
struct DanthermAPIClient: Sendable {
    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.waitsForConnectivity = false
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }()

    private struct Candidate: Sendable {
        let url: String
        let kind: String
        let label: String
        let timeout: TimeInterval
    }

    private func candidates() -> [Candidate] {
        let home = URLNormalization.normalize(SharedSettings.homeURL, defaultHTTPS: false)
        let outside = URLNormalization.normalize(SharedSettings.outsideURL, defaultHTTPS: true)
        switch SharedSettings.connectionMode {
        case .home:
            return home.map { [Candidate(url: $0, kind: "home", label: "Hjemme", timeout: 4)] } ?? []
        case .outside:
            return outside.map { [Candidate(url: $0, kind: "outside", label: "Udefra", timeout: 6)] } ?? []
        case .auto:
            var list: [Candidate] = []
            if let h = home { list.append(Candidate(url: h, kind: "home", label: "Hjemme", timeout: 2.2)) }
            if let o = outside { list.append(Candidate(url: o, kind: "outside", label: "Udefra", timeout: 5.5)) }
            if SharedSettings.lastGoodEndpoint == "outside", list.count == 2 {
                // Prøv ude først kun hvis vi sidst var ude, men prøv stadig hjemme hurtigt bagefter.
                list.reverse()
            }
            return list
        }
    }

    func fetchState(apiKey overrideKey: String? = nil) async throws -> DanthermSnapshot {
        let targets = candidates()
        guard !targets.isEmpty else { throw DanthermAPIError.notConfigured }
        let token = overrideKey ?? KeychainStore.get(.apiKey)
        var lastError: Error = DanthermAPIError.unreachable("Ingen adresser svarede")

        for target in targets {
            do {
                let snap = try await fetchState(from: target, token: token)
                SharedSettings.lastGoodEndpoint = target.kind
                SnapshotCache.save(snap)
                return snap
            } catch let err as DanthermAPIError {
                if case .unauthorized = err { throw err }
                if case .forbidden = err { throw err }
                lastError = err
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private func fetchState(from target: Candidate, token: String?) async throws -> DanthermSnapshot {
        guard let url = URL(string: target.url + "/api/controller/state?compact=1") else {
            throw DanthermAPIError.invalidResponse("Ugyldig URL")
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: target.timeout)
        req.httpMethod = "GET"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token, !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let (data, resp): (Data, URLResponse)
        do {
            (data, resp) = try await Self.session.data(for: req)
        } catch let e as URLError {
            throw DanthermAPIError.unreachable(HealthChecker.describe(e))
        }
        guard let http = resp as? HTTPURLResponse else {
            throw DanthermAPIError.invalidResponse("Intet HTTP-svar")
        }
        if http.statusCode == 401 {
            throw (token?.isEmpty ?? true) ? DanthermAPIError.missingAPIKey : DanthermAPIError.unauthorized
        }
        if http.statusCode == 403 {
            throw DanthermAPIError.forbidden(extractErrorMessage(from: data))
        }
        guard (200...299).contains(http.statusCode) else {
            throw DanthermAPIError.serverError(http.statusCode, extractErrorMessage(from: data))
        }
        return try DanthermSnapshot.parse(jsonData: data, sourceLabel: target.label)
    }

    @discardableResult
    func send(_ command: DanthermCommand) async throws -> DanthermSnapshot {
        let targets = candidates()
        guard !targets.isEmpty else { throw DanthermAPIError.notConfigured }
        guard let token = KeychainStore.get(.apiKey), !token.isEmpty else {
            throw DanthermAPIError.missingAPIKey
        }
        let body = try JSONSerialization.data(withJSONObject: command.payload)
        var lastError: Error = DanthermAPIError.unreachable("Ingen adresser svarede")

        for target in targets {
            guard let url = URL(string: target.url + "/api/controller/command") else { continue }
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: max(target.timeout, 4.0))
            req.httpMethod = "POST"
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

            do {
                let (data, resp) = try await Self.session.data(for: req)
                guard let http = resp as? HTTPURLResponse else {
                    throw DanthermAPIError.invalidResponse("Intet HTTP-svar")
                }
                if http.statusCode == 401 { throw DanthermAPIError.unauthorized }
                if http.statusCode == 403 { throw DanthermAPIError.forbidden(extractErrorMessage(from: data)) }
                guard (200...299).contains(http.statusCode) else {
                    throw DanthermAPIError.serverError(http.statusCode, extractErrorMessage(from: data))
                }
                SharedSettings.lastGoodEndpoint = target.kind
                let snap = try DanthermSnapshot.parse(jsonData: data, sourceLabel: target.label)
                SnapshotCache.save(snap)
                reloadAllSystemSurfaces()
                return snap
            } catch let err as DanthermAPIError {
                if case .unauthorized = err { throw err }
                if case .forbidden = err { throw err }
                if case .serverError(let code, _) = err, (400...499).contains(code) { throw err }
                lastError = err
            } catch let e as URLError {
                lastError = DanthermAPIError.unreachable(HealthChecker.describe(e))
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    func reloadAllSystemSurfaces() {
        WidgetCenter.shared.reloadAllTimelines()
        if #available(iOS 18.0, *) {
            ControlCenter.shared.reloadAllControls()
        }
    }

    private func extractErrorMessage(from data: Data) -> String {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return "" }
        return (obj["error"] as? String) ?? (obj["message"] as? String) ?? ""
    }
}
