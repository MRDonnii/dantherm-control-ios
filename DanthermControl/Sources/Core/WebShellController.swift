import Foundation
import Observation
import SafariServices
import SwiftUI
import UIKit
import WebKit

/// WKWebView-motor til Dantherm Control Studio v3:
/// - Bevarer login/cookies permanent (`WKWebsiteDataStore.default()`).
/// - Respekterer Studio v3's egne safe-area-insets (Dynamic Island & bundbjælke fra v1.14.0-beta.55+).
/// - Åbner eksterne links i `SFSafariViewController`, håndterer JS-dialoger og fildownloads (diagnostik/rapporter).
@MainActor
@Observable
final class WebShellController: NSObject {
    private(set) var isLoading = false
    private(set) var hasLoadedOnce = false
    private(set) var currentURL: URL?
    private(set) var webTheme: String = SharedSettings.webTheme
    var downloadShareURL: URL?
    var externalSafariURL: URL?

    @ObservationIgnored var allowedOrigins: () -> Set<String> = { [] }
    @ObservationIgnored var onOpenSettings: (() -> Void)?
    @ObservationIgnored var onSessionReady: ((String, String) -> Void)?
    @ObservationIgnored var onNavigationError: ((Error) -> Void)?
    @ObservationIgnored var onProcessTerminated: (() -> Void)?

    @ObservationIgnored lazy var webView: WKWebView = makeWebView()
    @ObservationIgnored private var pendingDownloads: [ObjectIdentifier: URL] = [:]

    private func makeWebView() -> WKWebView {
        let contentController = WKUserContentController()
        contentController.add(WeakMessageHandler(target: self), name: "danthermApp")
        if let bridgeURL = Bundle.main.url(forResource: "app-bridge", withExtension: "js"),
           let scriptSource = try? String(contentsOf: bridgeURL, encoding: .utf8) {
            let script = WKUserScript(source: scriptSource, injectionTime: .atDocumentStart, forMainFrameOnly: true)
            contentController.addUserScript(script)
        }

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.userContentController = contentController
        config.allowsInlineMediaPlayback = true
        config.applicationNameForUserAgent = "DanthermControlApp/\(AppInfo.shortVersion) (iOS)"

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.navigationDelegate = self
        wv.uiDelegate = self
        wv.isOpaque = false
        wv.backgroundColor = UIColor(red: 0.043, green: 0.059, blue: 0.086, alpha: 1.0)
        wv.scrollView.backgroundColor = wv.backgroundColor
        wv.scrollView.contentInsetAdjustmentBehavior = .never
        wv.allowsBackForwardNavigationGestures = true
        #if DEBUG
        wv.isInspectable = true
        #endif
        return wv
    }

    func load(baseURL: String, section: String? = nil) {
        var urlString = baseURL
        if let section, !section.isEmpty {
            urlString += "/#\(section)"
        }
        guard let url = URL(string: urlString) else { return }
        if currentURL?.originKey == url.originKey, hasLoadedOnce {
            if let section, !section.isEmpty {
                navigateToSection(section)
            }
            return
        }
        isLoading = true
        var req = URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 20)
        req.setValue("DanthermControlApp/\(AppInfo.shortVersion)", forHTTPHeaderField: "X-Dantherm-App")
        webView.load(req)
    }

    func navigateToSection(_ section: String) {
        let safe = section.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        guard !safe.isEmpty else { return }
        webView.evaluateJavaScript("window.location.hash = '#\(safe)';", completionHandler: nil)
    }

    func reload() {
        isLoading = true
        webView.reload()
    }

    func notifyResume() {
        webView.evaluateJavaScript(
            "window.dispatchEvent(new CustomEvent('dantherm-resume'));",
            completionHandler: nil
        )
    }

    func clearWebsiteCache() async {
        let types = Set([WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache])
        await WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast)
    }

    func extractCookiesAndSync() async {
        guard let url = webView.url ?? currentURL,
              let origin = url.originKey,
              let host = url.host?.lowercased() else {
            return
        }
        let allCookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
        let matching = allCookies.filter { cookie in
            let domain = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            guard !domain.isEmpty else { return false }
            return host == domain || host.hasSuffix(".\(domain)")
        }
        let header = matching.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
        onSessionReady?(origin, header)
    }

    fileprivate func handleScriptMessage(_ message: WKScriptMessage) {
        guard let dict = message.body as? [String: Any],
              let type = dict["type"] as? String else { return }
        switch type {
        case "theme":
            if let v = dict["value"] as? String, v == "light" || v == "dark" {
                webTheme = v
                SharedSettings.webTheme = v
            }
        case "pageReady":
            Task { await extractCookiesAndSync() }
        case "openSettings":
            onOpenSettings?()
        default:
            break
        }
    }
}

private final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WebShellController?
    init(target: WebShellController) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        Task { @MainActor in target?.handleScriptMessage(message) }
    }
}

extension WebShellController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url else { return .allow }
        let scheme = (url.scheme ?? "").lowercased()
        if scheme == "about" || scheme == "data" || scheme == "blob" { return .allow }
        if scheme == "mailto" || scheme == "tel" {
            await UIApplication.shared.open(url)
            return .cancel
        }
        if scheme != "http" && scheme != "https" {
            return .cancel
        }
        // Tillad navigation inden for de godkendte Dantherm-adresser (hjemme/udefra)
        if let origin = url.originKey, allowedOrigins().contains(origin) {
            if navigationAction.shouldPerformDownload { return .download }
            return .allow
        }
        // Eksterne links (fx GitHub-udgivelser eller dokumentation) åbnes pænt i Safari-sheet
        if navigationAction.targetFrame?.isMainFrame != false {
            externalSafariURL = url
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        if !navigationResponse.canShowMIMEType {
            return .download
        }
        if let http = navigationResponse.response as? HTTPURLResponse,
           let disp = http.value(forHTTPHeaderField: "Content-Disposition")?.lowercased(),
           disp.contains("attachment") {
            return .download
        }
        return .allow
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        isLoading = true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
        hasLoadedOnce = true
        currentURL = webView.url
        Task { await extractCookiesAndSync() }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        isLoading = false
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        if ns.domain == "WebKitErrorDomain" && ns.code == 102 { return } // afbrudt pga. download
        onNavigationError?(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        isLoading = false
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        onNavigationError?(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        isLoading = false
        onProcessTerminated?()
    }
}

extension WebShellController: WKDownloadDelegate {
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dantherm-downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let safeName = suggestedFilename.isEmpty ? "dantherm-fil.txt" : suggestedFilename
        let dest = dir.appendingPathComponent("\(Int(Date().timeIntervalSince1970))-\(safeName)")
        pendingDownloads[ObjectIdentifier(download)] = dest
        return dest
    }

    func downloadDidFinish(_ download: WKDownload) {
        if let dest = pendingDownloads.removeValue(forKey: ObjectIdentifier(download)) {
            downloadShareURL = dest
        }
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        pendingDownloads.removeValue(forKey: ObjectIdentifier(download))
    }
}

extension WebShellController: WKUIDelegate {
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url {
            if let origin = url.originKey, allowedOrigins().contains(origin) {
                webView.load(navigationAction.request)
            } else {
                externalSafariURL = url
            }
        }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async {
        _ = await presentAlert(title: "Dantherm Control", message: message, cancel: nil, confirm: "OK")
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await presentAlert(title: "Dantherm Control", message: message, cancel: "Annullér", confirm: "OK")
    }

    private func presentAlert(title: String, message: String, cancel: String?, confirm: String) async -> Bool {
        await withCheckedContinuation { cont in
            guard let top = topViewController() else {
                cont.resume(returning: false)
                return
            }
            let ac = UIAlertController(title: title, message: message, preferredStyle: .alert)
            if let cancel {
                ac.addAction(UIAlertAction(title: cancel, style: .cancel) { _ in cont.resume(returning: false) })
            }
            ac.addAction(UIAlertAction(title: confirm, style: .default) { _ in cont.resume(returning: true) })
            top.present(ac, animated: true)
        }
    }

    private func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let root = scenes.first { $0.activationState == .foregroundActive }?.windows.first { $0.isKeyWindow }?.rootViewController
        var current = root
        while let presented = current?.presentedViewController {
            current = presented
        }
        return current
    }
}

struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct SafariSheetView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }
    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

struct ShareSheetView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
