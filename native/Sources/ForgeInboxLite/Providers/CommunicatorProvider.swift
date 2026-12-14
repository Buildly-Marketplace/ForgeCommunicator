import SwiftUI
import WebKit

struct CommunicatorProvider: SourceProvider {
    let type: SourceType = .communicator
    let displayName: String = "Communicator"

    private let manager = CommunicatorWebSessionManager.shared

    func makeMainView(for source: Source, onProviderConfigUpdate: ((Data?) -> Void)? = nil) -> AnyView {
        AnyView(CommunicatorSourceView(source: source, manager: manager, onProviderConfigUpdate: onProviderConfigUpdate))
    }
}

private struct CommunicatorSourceView: View {
    let source: Source
    let manager: CommunicatorWebSessionManager
    let onProviderConfigUpdate: ((Data?) -> Void)?

    @State private var serverURLText: String

    init(source: Source, manager: CommunicatorWebSessionManager, onProviderConfigUpdate: ((Data?) -> Void)?) {
        self.source = source
        self.manager = manager
        self.onProviderConfigUpdate = onProviderConfigUpdate
        _serverURLText = State(initialValue: source.communicatorConfig().serverURL)
    }

    var body: some View {
        let webView = manager.webView(for: source)

        VStack(spacing: 10) {
            HStack(spacing: 10) {
                TextField("https://comms.buildly.io", text: $serverURLText)
                    .textFieldStyle(.roundedBorder)

                Button("Connect") {
                    let trimmed = serverURLText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard let target = workspaceURL(from: trimmed) else { return }
                    let encoded = try? JSONEncoder().encode(CommunicatorSourceConfig(serverURL: trimmed))
                    onProviderConfigUpdate?(encoded)
                    webView.load(URLRequest(url: target))
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(12)
            .forgeGlassSurface()

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    ForgeBadgeIcon(size: 22)
                    Text("Communicator Workspace")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Spacer()
                    Text("Source-configured session")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                Divider()

                CommunicatorWebContainerView(webView: webView)
            }
            .forgeGlassSurface()
        }
        .onAppear {
            if webView.url == nil, let target = workspaceURL(from: source.communicatorConfig().serverURL) {
                webView.load(URLRequest(url: target))
            }
        }
    }

    private func workspaceURL(from value: String) -> URL? {
        var base = value
        if !base.hasPrefix("http://") && !base.hasPrefix("https://") {
            base = "https://\(base)"
        }

        guard var components = URLComponents(string: base) else {
            return nil
        }

        if components.path.isEmpty || components.path == "/" {
            components.path = "/workspaces"
        }

        return components.url
    }
}

private final class CommunicatorWebSessionManager {
    static let shared = CommunicatorWebSessionManager()

    private var webViews: [UUID: WKWebView] = [:]

    func webView(for source: Source) -> WKWebView {
        if let existing = webViews[source.id] {
            return existing
        }

        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.preferredContentMode = .desktop
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        configuration.preferences.isTextInteractionEnabled = true

        let view = WKWebView(frame: .zero, configuration: configuration)
        view.allowsBackForwardNavigationGestures = true
        view.allowsMagnification = true

        webViews[source.id] = view
        return view
    }
}

private struct CommunicatorWebContainerView: NSViewRepresentable {
    let webView: WKWebView

    func makeNSView(context: Context) -> WKWebView {
        webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        // Session manager owns webview lifecycle and navigation state.
    }
}
