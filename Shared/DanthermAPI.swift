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
            return "Åbn Dantherm Control og log ind – så aktiveres widgets, Kontrolcenter og Siri automatisk."
        case .unauthorized:
            return "Login udløb. Åbn Dantherm Control og log ind igen."
        case .forbidden(let msg):
            return msg.isEmpty ? "Din bruger har ikke rettighed til at styre anlægget." : msg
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
/// Bruger automatisk enhedens nøgle oprettet fra app-login – med sømløst fallback til session-cookie + CSRF.
struct DanthermAPIClient: Sendable {
    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.waitsForConnectivity = false
        cfg.httpShouldSetCookies = false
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

    /// Bruges automatisk fra appen, når brugeren er logget ind i WebView:
    /// gemmer cookie/CSRF til fallback og opretter én enkelt enhedsnøgle (scope: control) uden brugerindgriben.
    @discardableResult
    func autoProvisionFromWebSession(baseURL: String, cookieHeader: String, deviceName: String) async -> Bool {
        guard let normalized = URLNormalization.normalize(baseURL),
              let statusURL = URL(string: normalized + "/api/auth/status") else {
            return false
        }
        let cleanedCookie = cookieHeader.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanedCookie.isEmpty {
            KeychainStore.set(cleanedCookie, for: .sessionCookie)
        }

        var req = URLRequest(url: statusURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
        req.httpMethod = "GET"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if !cleanedCookie.isEmpty {
            req.setValue(cleanedCookie, forHTTPHeaderField: "Cookie")
        }

        guard let (data, resp) = try? await Self.session.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let status = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return false
        }

        let csrf = (status["csrf"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !csrf.isEmpty {
            KeychainStore.set(csrf, for: .sessionCSRF)
        }

        let authEnabled = status["enabled"] as? Bool ?? true
        if !authEnabled {
            _ = try? await fetchState()
            reloadAllSystemSurfaces()
            return true
        }

        let authenticated = status["authenticated"] as? Bool ?? false
        guard authenticated else {
            return false
        }

        // Genbrug eksisterende auto-nøgle hvis den stadig virker – opret aldrig duplikater.
        if let existingKey = KeychainStore.get(.apiKey), !existingKey.isEmpty {
            do {
                _ = try await fetchState(apiKey: existingKey)
                reloadAllSystemSurfaces()
                return true
            } catch DanthermAPIError.unauthorized {
                KeychainStore.set(nil, for: .apiKey)
                KeychainStore.set(nil, for: .autoKeyCreated)
            } catch {
                // Midlertidig netværksfejl – behold nøglen
                return true
            }
        }

        let role = (status["role"] as? String)?.lowercased() ?? ""
        let perms = (status["permissions"] as? [String]) ?? []
        let canManageKeys = (role == "admin" || perms.contains("users"))

        if canManageKeys, !csrf.isEmpty, let createURL = URL(string: normalized + "/api/access/keys/create") {
            let safeName = Self.sanitizedKeyName(deviceName: deviceName)
            let bodyObj: [String: Any] = [
                "name": safeName,
                "scope": "control",
                "lan_only": false,
                "expires_days": 0,
            ]
            if let body = try? JSONSerialization.data(withJSONObject: bodyObj) {
                var createReq = URLRequest(url: createURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
                createReq.httpMethod = "POST"
                createReq.httpBody = body
                createReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
                createReq.setValue("application/json", forHTTPHeaderField: "Accept")
                createReq.setValue(csrf, forHTTPHeaderField: "X-CSRF-Token")
                if !cleanedCookie.isEmpty {
                    createReq.setValue(cleanedCookie, forHTTPHeaderField: "Cookie")
                }
                if let (kData, kResp) = try? await Self.session.data(for: createReq),
                   let kHttp = kResp as? HTTPURLResponse,
                   (200...299).contains(kHttp.statusCode),
                   let kObj = try? JSONSerialization.jsonObject(with: kData) as? [String: Any],
                   let createdKey = (kObj["key"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !createdKey.isEmpty {
                    KeychainStore.set(createdKey, for: .apiKey)
                    KeychainStore.set(normalized, for: .autoKeyCreated)
                }
            }
        }

        _ = try? await fetchState()
        reloadAllSystemSurfaces()
        return true
    }

    static func sanitizedKeyName(deviceName: String) -> String {
        let trimmed = deviceName
            .replacingOccurrences(of: "\"", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let label = trimmed.isEmpty ? "iPhone" : String(trimmed.prefix(30))
        return "Dantherm iOS (\(label))"
    }

    func fetchState(apiKey overrideKey: String? = nil) async throws -> DanthermSnapshot {
        let targets = candidates()
        guard !targets.isEmpty else { throw DanthermAPIError.notConfigured }
        var apiKey = overrideKey ?? KeychainStore.get(.apiKey)
        let cookie = KeychainStore.get(.sessionCookie)
        var lastError: Error = DanthermAPIError.unreachable("Ingen adresser svarede")

        for target in targets {
            do {
                let snap = try await fetchState(from: target, apiKey: apiKey, cookie: cookie)
                SharedSettings.lastGoodEndpoint = target.kind
                SnapshotCache.save(snap)
                return snap
            } catch DanthermAPIError.unauthorized {
                // Hvis den gemte API-nøgle blev afvist, ryd den og prøv straks med session-cookien i stedet.
                if overrideKey == nil, let k = apiKey, !k.isEmpty, let c = cookie, !c.isEmpty {
                    KeychainStore.set(nil, for: .apiKey)
                    KeychainStore.set(nil, for: .autoKeyCreated)
                    apiKey = nil
                    let snap = try await fetchState(from: target, apiKey: nil, cookie: c)
                    SharedSettings.lastGoodEndpoint = target.kind
                    SnapshotCache.save(snap)
                    return snap
                }
                throw DanthermAPIError.unauthorized
            } catch let err as DanthermAPIError {
                if case .forbidden = err { throw err }
                if case .missingAPIKey = err { throw err }
                lastError = err
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private func fetchState(from target: Candidate, apiKey: String?, cookie: String?) async throws -> DanthermSnapshot {
        guard let url = URL(string: target.url + "/api/controller/state?compact=1") else {
            throw DanthermAPIError.invalidResponse("Ugyldig URL")
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: target.timeout)
        req.httpMethod = "GET"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let hasKey = !(apiKey?.isEmpty ?? true)
        let hasCookie = !(cookie?.isEmpty ?? true)
        if let apiKey, !apiKey.isEmpty {
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        } else if let cookie, !cookie.isEmpty {
            req.setValue(cookie, forHTTPHeaderField: "Cookie")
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
            throw (hasKey || hasCookie) ? DanthermAPIError.unauthorized : DanthermAPIError.missingAPIKey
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
        var apiKey = KeychainStore.get(.apiKey)
        let cookie = KeychainStore.get(.sessionCookie)
        let csrf = KeychainStore.get(.sessionCSRF)
        let canUseCookie = !(cookie?.isEmpty ?? true) && !(csrf?.isEmpty ?? true)
        let body = try JSONSerialization.data(withJSONObject: command.payload)
        var lastError: Error = DanthermAPIError.unreachable("Ingen adresser svarede")

        for target in targets {
            if let k = apiKey, !k.isEmpty {
                do {
                    let snap = try await postJSON(
                        urlString: target.url + "/api/controller/command",
                        body: body,
                        timeout: max(target.timeout, 4.0),
                        label: target.label,
                        kind: target.kind,
                        apiKey: k,
                        cookie: nil,
                        csrf: nil
                    )
                    return snap
                } catch DanthermAPIError.unauthorized where canUseCookie {
                    KeychainStore.set(nil, for: .apiKey)
                    KeychainStore.set(nil, for: .autoKeyCreated)
                    apiKey = nil
                } catch let err as DanthermAPIError {
                    if case .unauthorized = err { throw err }
                    if case .forbidden = err { throw err }
                    if case .serverError(let code, _) = err, (400...499).contains(code) { throw err }
                    lastError = err
                    continue
                } catch {
                    lastError = error
                    continue
                }
            }

            if canUseCookie {
                do {
                    let snap = try await postJSON(
                        urlString: target.url + "/api/controller/config",
                        body: body,
                        timeout: max(target.timeout, 4.0),
                        label: target.label,
                        kind: target.kind,
                        apiKey: nil,
                        cookie: cookie,
                        csrf: csrf
                    )
                    return snap
                } catch let err as DanthermAPIError {
                    if case .unauthorized = err { throw err }
                    if case .forbidden = err { throw err }
                    if case .serverError(let code, _) = err, (400...499).contains(code) { throw err }
                    lastError = err
                    continue
                } catch {
                    lastError = error
                    continue
                }
            }

            // Hvis hverken API-nøgle eller session findes, prøv kun hvis login er slået fra (CSRF fra /api/auth/status).
            if let csrf, !csrf.isEmpty {
                do {
                    let snap = try await postJSON(
                        urlString: target.url + "/api/controller/config",
                        body: body,
                        timeout: max(target.timeout, 4.0),
                        label: target.label,
                        kind: target.kind,
                        apiKey: nil,
                        cookie: nil,
                        csrf: csrf
                    )
                    return snap
                } catch let err as DanthermAPIError {
                    if case .unauthorized = err { throw DanthermAPIError.missingAPIKey }
                    if case .missingAPIKey = err { throw err }
                    if case .forbidden = err { throw err }
                    lastError = err
                    continue
                } catch {
                    lastError = error
                    continue
                }
            }

            throw DanthermAPIError.missingAPIKey
        }
        throw lastError
    }

    private func postJSON(
        urlString: String,
        body: Data,
        timeout: TimeInterval,
        label: String,
        kind: String,
        apiKey: String?,
        cookie: String?,
        csrf: String?
    ) async throws -> DanthermSnapshot {
        guard let url = URL(string: urlString) else {
            throw DanthermAPIError.invalidResponse("Ugyldig URL")
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        req.httpMethod = "POST"
        req.httpBody = body
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let apiKey, !apiKey.isEmpty {
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        } else {
            if let cookie, !cookie.isEmpty {
                req.setValue(cookie, forHTTPHeaderField: "Cookie")
            }
            if let csrf, !csrf.isEmpty {
                req.setValue(csrf, forHTTPHeaderField: "X-CSRF-Token")
            }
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
            throw (apiKey != nil || cookie != nil) ? DanthermAPIError.unauthorized : DanthermAPIError.missingAPIKey
        }
        if http.statusCode == 403 {
            throw DanthermAPIError.forbidden(extractErrorMessage(from: data))
        }
        guard (200...299).contains(http.statusCode) else {
            throw DanthermAPIError.serverError(http.statusCode, extractErrorMessage(from: data))
        }
        SharedSettings.lastGoodEndpoint = kind
        let snap = try DanthermSnapshot.parse(jsonData: data, sourceLabel: label)
        SnapshotCache.save(snap)
        reloadAllSystemSurfaces()
        return snap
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
