import SwiftUI

struct SignalProvider: SourceProvider {
    let type: SourceType = .signal
    let displayName: String = "Signal"

    func makeMainView(for source: Source, onProviderConfigUpdate: ((Data?) -> Void)? = nil) -> AnyView {
        AnyView(SignalSourceView(source: source))
    }
}

private struct SignalSourceView: View {
    let source: Source
    @State private var statusMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(source.displayName)
                .font(.title3)

            Text("Signal sources are launched as isolated local Signal processes using source-specific profile directories when Signal.app is installed.")
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                Button("Launch Signal Session") {
                    switch SignalLauncher.launch(account: source) {
                    case .launched:
                        statusMessage = "Signal launched with profile: \(source.profilePath)"
                    case .signalNotInstalled:
                        statusMessage = "Signal.app was not found in /Applications."
                    case .failed(let error):
                        statusMessage = "Failed to launch Signal: \(error.localizedDescription)"
                    }
                }

                if let statusMessage {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()
        }
        .padding(20)
    }
}
