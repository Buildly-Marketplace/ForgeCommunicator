import SwiftUI

struct ForgeCommunicatorShellView: View {
    @StateObject private var store = AccountStore()
    @State private var webSessionManager = WebSessionManager()
    @State private var showingAddSheet = false

    var body: some View {
        ZStack {
            ForgeBackgroundLayer()

            NavigationSplitView {
                List(selection: Binding(
                    get: { store.selectedSourceID },
                    set: { newValue in
                        guard let id = newValue else { return }
                        store.selectAccount(id: id)
                    }
                )) {
                    Section {
                        HStack(spacing: 10) {
                            ForgeBadgeIcon(size: 28)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("ForgeCommunicator")
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                Text("Connect. Collaborate. Create.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    ForEach(store.sources) { source in
                        HStack(spacing: 10) {
                            Image(systemName: iconName(for: source.type))
                                .foregroundStyle(iconColor(for: source.type))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(source.displayName)
                                Text(source.type.displayLabel)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .tag(source.id)
                        .contextMenu {
                            Button("Rename") {
                                // Rename flow lands in next pass.
                            }
                            Button("Remove", role: .destructive) {
                                store.removeAccount(id: source.id)
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .listStyle(.sidebar)
                .navigationTitle("ForgeCommunicator")
                .foregroundStyle(.white)
                .toolbar {
                    ToolbarItem {
                        Button {
                            showingAddSheet = true
                        } label: {
                            Label("Add Source", systemImage: "plus")
                        }
                    }
                }
            } detail: {
                Group {
                    if let source = store.selectedSource {
                        VStack(spacing: 10) {
                            ForgeHeaderBar(title: source.displayName, subtitle: source.type.displayLabel)
                            providerView(for: source)
                        }
                    } else {
                        VStack(spacing: 12) {
                            Image(systemName: "bubble.left.and.bubble.right")
                                .font(.system(size: 32, weight: .medium))
                                .foregroundStyle(.secondary)
                            Text("Select a source")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(10)
                .foregroundStyle(.white)
            }
            .tint(ForgeTheme.primary)
        }
        .sheet(isPresented: $showingAddSheet) {
            AddAccountSheet(mode: .add) { type, name in
                store.addSource(type: type, displayName: name)
            }
        }
        .onAppear {
            store.load()
        }
    }

    @ViewBuilder
    private func providerView(for source: Source) -> some View {
        switch source.type {
        case .communicator:
            CommunicatorProvider().makeMainView(
                for: source,
                onProviderConfigUpdate: { encoded in
                    store.updateSourceProviderConfig(id: source.id, providerConfig: encoded)
                }
            )
                .forgeGlassSurface()
        case .whatsapp:
            WhatsAppProvider(sessionManager: webSessionManager).makeMainView(for: source, onProviderConfigUpdate: nil)
                .forgeGlassSurface()
        case .signal:
            SignalProvider().makeMainView(for: source, onProviderConfigUpdate: nil)
                .forgeGlassSurface()
        }
    }

    private func iconName(for type: SourceType) -> String {
        switch type {
        case .communicator:
            return "bubble.left.and.bubble.right.fill"
        case .whatsapp:
            return "message.fill"
        case .signal:
            return "bolt.horizontal.fill"
        }
    }

    private func iconColor(for type: SourceType) -> Color {
        switch type {
        case .communicator:
            return ForgeTheme.cyan
        case .whatsapp:
            return .green
        case .signal:
            return .blue
        }
    }
}
