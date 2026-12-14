import SwiftUI
import WebKit

final class WebSessionManager {
    private var webViews: [UUID: WKWebView] = [:]
    private var delegates: [UUID: SessionNavigationDelegate] = [:]
    private let desktopSafariUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15"

    func webView(for account: Account) -> WKWebView {
        if let existing = webViews[account.id] {
            return existing
        }

        let config = WKWebViewConfiguration()
        config.websiteDataStore = websiteDataStore(for: account)
        config.defaultWebpagePreferences.preferredContentMode = .desktop
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        config.preferences.isTextInteractionEnabled = true
        config.allowsAirPlayForMediaPlayback = false
        config.mediaTypesRequiringUserActionForPlayback = []

        let view = WKWebView(frame: .zero, configuration: config)
        view.allowsBackForwardNavigationGestures = true
        view.allowsMagnification = true
        view.customUserAgent = desktopSafariUserAgent
        view.setValue(true, forKey: "drawsBackground")

        if #unavailable(macOS 14.0) {
            let delegate = SessionNavigationDelegate(account: account)
            view.navigationDelegate = delegate
            delegates[account.id] = delegate
            delegate.restoreCookies(to: view)
        }

        webViews[account.id] = view
        return view
    }

    func removeWebsiteData(for account: Account, completion: (() -> Void)? = nil) {
        webViews.removeValue(forKey: account.id)
        delegates.removeValue(forKey: account.id)

        if #available(macOS 14.0, *) {
            let dataStore = WKWebsiteDataStore(forIdentifier: account.id)
            dataStore.removeData(
                ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                modifiedSince: Date.distantPast
            ) {
                completion?()
            }
        } else {
            let cookieFile = URL(fileURLWithPath: account.profilePath).appendingPathComponent("cookies.json")
            try? FileManager.default.removeItem(at: cookieFile)
            completion?()
        }
    }

    private func websiteDataStore(for account: Account) -> WKWebsiteDataStore {
        if #available(macOS 14.0, *) {
            // macOS 14+ supports persistent, isolated stores keyed by UUID.
            return WKWebsiteDataStore(forIdentifier: account.id)
        }

        // macOS 13 lacks persistent isolated stores, so use an isolated in-memory store
        // and restore account-specific cookies manually.
        return .nonPersistent()
    }
}

private final class SessionNavigationDelegate: NSObject, WKNavigationDelegate {
    private let account: Account

    init(account: Account) {
        self.account = account
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        persistCookies(from: webView)
    }

    func restoreCookies(to webView: WKWebView) {
        let cookieFile = URL(fileURLWithPath: account.profilePath).appendingPathComponent("cookies.json")
        guard
            let data = try? Data(contentsOf: cookieFile),
            let records = try? JSONDecoder().decode([CodableCookie].self, from: data)
        else {
            return
        }

        let cookieStore = webView.configuration.websiteDataStore.httpCookieStore
        records
            .compactMap { $0.httpCookie }
            .forEach { cookieStore.setCookie($0) }
    }

    private func persistCookies(from webView: WKWebView) {
        let cookieStore = webView.configuration.websiteDataStore.httpCookieStore
        cookieStore.getAllCookies { cookies in
            let records = cookies.map(CodableCookie.init(cookie:))
            let fileURL = URL(fileURLWithPath: self.account.profilePath).appendingPathComponent("cookies.json")

            do {
                let data = try JSONEncoder().encode(records)
                try data.write(to: fileURL, options: .atomic)
            } catch {
                print("Failed to persist cookies for \(self.account.displayName): \(error)")
            }
        }
    }
}

private struct CodableCookie: Codable {
    let properties: [String: String]

    init(cookie: HTTPCookie) {
        var values: [String: String] = [:]
        values[HTTPCookiePropertyKey.name.rawValue] = cookie.name
        values[HTTPCookiePropertyKey.value.rawValue] = cookie.value
        values[HTTPCookiePropertyKey.domain.rawValue] = cookie.domain
        values[HTTPCookiePropertyKey.path.rawValue] = cookie.path
        if let expires = cookie.expiresDate {
            values[HTTPCookiePropertyKey.expires.rawValue] = ISO8601DateFormatter().string(from: expires)
        }
        values[HTTPCookiePropertyKey.secure.rawValue] = cookie.isSecure ? "TRUE" : "FALSE"
        properties = values
    }

    var httpCookie: HTTPCookie? {
        var casted: [HTTPCookiePropertyKey: Any] = [:]
        let formatter = ISO8601DateFormatter()

        for (key, value) in properties {
            let propertyKey = HTTPCookiePropertyKey(rawValue: key)

            if propertyKey == .expires, let date = formatter.date(from: value) {
                casted[propertyKey] = date
            } else if propertyKey == .secure {
                casted[propertyKey] = (value.uppercased() == "TRUE")
            } else {
                casted[propertyKey] = value
            }
        }

        return HTTPCookie(properties: casted)
    }
}



struct AccountWebContainerView: NSViewRepresentable {
    let webView: WKWebView

    func makeNSView(context: Context) -> WKWebView {
        webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        // The session manager owns lifecycle and navigation state.
    }
}
