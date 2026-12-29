import SwiftUI

extension Notification.Name {
    static let forgeOpenWorkspace = Notification.Name("forge.openWorkspace")
    /// userInfo key "sourceID": UUID — open workspace and select this source
    static let forgeOpenWorkspaceSource = Notification.Name("forge.openWorkspaceSource")
    /// userInfo key "sourceID": UUID — select this source inside the workspace shell
    static let forgeSelectSource = Notification.Name("forge.selectSource")
}

// MARK: - RailHostView
// A self-contained SwiftUI view that owns AccountStore and a per-source
// NativeCommunicatorStore. Used by the floating rail panel on macOS and as the
// conversation list on iPhone/iPad; each platform decides what "open a
// conversation" means via `onOpenConversation`.

struct RailHostView: View {
    /// Called when the user taps a conversation. Receives the live store so the
    /// host can show a chat for it (floating window on Mac, pushed screen on iOS).
    var onOpenConversation: @MainActor (NativeCommunicatorStore, CommunicatorConversation) -> Void
    /// Called once a communicator store exists, so the host can build chat
    /// screens against the same store the list is using.
    var onStoreReady: ((NativeCommunicatorStore) -> Void)? = nil
    /// Bump to make the list re-read sources from disk (e.g. after the user
    /// added one on another screen).
    var reloadToken: Int = 0

    @StateObject private var accountStore = AccountStore.shared
    @State private var communicatorStore: NativeCommunicatorStore?

    var body: some View {
        Group {
            if let store = communicatorStore {
                RailStoreView(
                    store: store,
                    accountStore: accountStore,
                    onOpenConversation: { onOpenConversation(store, $0) },
                    onOpenSettings: {
                        NotificationCenter.default.post(name: .forgeOpenWorkspace, object: nil)
                    }
                )
            } else {
                // No communicator source at all — prompt to open settings to add one
                VStack(spacing: 14) {
                    ForgeLogoIcon(size: 36)
                    Text("No Forge server")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(ForgeTheme.white)
                    Text("Add a Forge Communicator source in Settings.")
                        .font(.system(size: 11))
                        .foregroundStyle(ForgeTheme.silver.opacity(0.55))
                        .multilineTextAlignment(.center)
                    Button("Open Settings") {
                        NotificationCenter.default.post(name: .forgeOpenWorkspace, object: nil)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ForgeTheme.primary)
                }
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear { accountStore.load() }
        .onChange(of: reloadToken) { _ in accountStore.load() }
        .onReceive(accountStore.$accounts) { accounts in
            guard communicatorStore == nil else { return }
            if let source = accounts.first(where: { $0.type == .communicator }) {
                startStore(for: source)
            }
        }
        .onChange(of: accountStore.selectedAccountID) { _ in
            guard let source = accountStore.accounts.first(where: { $0.type == .communicator }),
                  communicatorStore == nil else { return }
            startStore(for: source)
        }
    }

    private func startStore(for source: Source) {
        // Without this the session token is never saved and every launch asks to sign in.
        let s = NativeCommunicatorStore(source: source) { [accountStore] config in
            accountStore.updateSourceProviderConfig(id: source.id, providerConfig: config)
        }
        communicatorStore = s
        s.onAppear()
        onStoreReady?(s)
    }
}

/// Holds a live NativeCommunicatorStore as @ObservedObject so SwiftUI re-renders on changes.
private struct RailStoreView: View {
    @ObservedObject var store: NativeCommunicatorStore
    @ObservedObject var accountStore: AccountStore
    var onOpenConversation: (CommunicatorConversation) -> Void
    var onOpenSettings: () -> Void

    private var selectedSourceBinding: Binding<UUID?> {
        Binding(
            get: { accountStore.selectedAccountID },
            set: { id in
                if let id { accountStore.selectAccount(id: id) }
            }
        )
    }

    var body: some View {
        if store.token != nil {
            ConversationRailView(
                store: store,
                accountStore: accountStore,
                selectedSourceID: selectedSourceBinding,
                onOpenConversation: onOpenConversation,
                onOpenSettings: onOpenSettings,
                onCompose: onOpenSettings
            )
        } else {
            RailLoginView(store: store, onOpenSettings: onOpenSettings)
        }
    }
}
