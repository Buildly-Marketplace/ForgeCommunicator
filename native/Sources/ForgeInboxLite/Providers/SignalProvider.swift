import SwiftUI

// Signal's web app (app.signal.org) requires WebRTC, SharedArrayBuffer, and
// Cross-Origin-Opener-Policy — browser APIs that WKWebView does not support.
// The only reliable options are Signal Desktop (if installed) or the system browser.
struct SignalProvider: SourceProvider {
    let type: SourceType = .signal
    let displayName: String = "Signal"

    init(sessionManager: WebSessionManager) {}

    func makeMainView(for source: Source, onProviderConfigUpdate: ((Data?) -> Void)? = nil) -> AnyView {
        AnyView(SignalLaunchView(source: source))
    }
}

private struct SignalLaunchView: View {
    let source: Source

    private let signalDesktopPath = "/Applications/Signal.app"
    private let signalWebURL = URL(string: "https://www.signal.org")!

    private var signalDesktopInstalled: Bool {
        #if os(macOS)
        FileManager.default.fileExists(atPath: signalDesktopPath)
        #else
        false
        #endif
    }

    private var signalExplainer: String {
        #if os(macOS)
        "Signal requires a native desktop app — there's no usable web client. Launch Signal Desktop if installed, or download it from signal.org."
        #else
        "Signal has no usable web client — use the Signal app on this device, or get it from signal.org."
        #endif
    }

    var body: some View {
        VStack(spacing: 28) {
            // Icon
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 52))
                .foregroundStyle(.white.opacity(0.85))

            VStack(spacing: 8) {
                Text("Signal")
                    .font(.title2.bold())
                    .foregroundStyle(.white)

                Text(signalExplainer)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 380)
            }

            VStack(spacing: 12) {
                if signalDesktopInstalled {
                    Button {
                        launchSignalDesktop()
                    } label: {
                        Label("Open Signal Desktop", systemImage: "arrow.up.forward.app.fill")
                            .frame(maxWidth: 260)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Button {
                        PlatformURLOpener.open(URL(string: "https://signal.org/download/")!)
                    } label: {
                        Label("signal.org", systemImage: "safari")
                            .frame(maxWidth: 260)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                } else {
                    Button {
                        PlatformURLOpener.open(URL(string: "https://signal.org/download/")!)
                    } label: {
                        Label(signalDownloadLabel, systemImage: "arrow.down.circle")
                            .frame(maxWidth: 260)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Link("Learn more at signal.org", destination: URL(string: "https://www.signal.org")!)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var signalDownloadLabel: String {
        #if os(macOS)
        "Download Signal Desktop"
        #else
        "Get Signal"
        #endif
    }

    private func launchSignalDesktop() {
        switch SignalLauncher.launch(account: source) {
        case .launched: break
        case .signalNotInstalled:
            PlatformURLOpener.open(URL(string: "https://signal.org/download/")!)
        case .failed(let error):
            print("[SignalProvider] Failed to launch Signal Desktop: \(error)")
        }
    }
}
