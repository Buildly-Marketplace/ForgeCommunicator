#if os(iOS)
import SwiftUI

/// iPhone/iPad root: a Messages tab (conversation list + chat) and a Sources
/// tab (WhatsApp, Telegram, Signal, IRC and the Forge web view).
///
/// iPad (regular width) shows the list and the open chat side by side;
/// iPhone (compact width) pushes the chat full-screen with a back button.
struct IOSRootView: View {
    private enum Tab { case messages, sources }

    @State private var tab: Tab = .messages
    @State private var reloadToken = 0
    @State private var store: NativeCommunicatorStore?
    @State private var selected: CommunicatorConversation?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// A tapped push can arrive before the conversation list has loaded (cold start);
    /// remember it and keep trying briefly.
    @State private var pendingChannelID: Int?

    var body: some View {
        TabView(selection: $tab) {
            messagesTab
                .tabItem { Label("Messages", systemImage: "bubble.left.and.bubble.right.fill") }
                .tag(Tab.messages)

            ForgeCommunicatorShellView()
                .tabItem { Label("Sources", systemImage: "square.stack.3d.up.fill") }
                .tag(Tab.sources)
        }
        .tint(ForgeTheme.primary)
        .onChange(of: tab) { newTab in
            // Sources may have been added on the other tab; re-read them.
            if newTab == .messages { reloadToken += 1 }
        }
        .onReceive(NotificationCenter.default.publisher(for: .forgeOpenConversation)) { note in
            guard let channelID = note.userInfo?["channelID"] as? Int else { return }
            pendingChannelID = channelID
            tab = .messages
            Task { await openPendingConversation() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .forgeOpenWorkspace)) { _ in
            tab = .sources
        }
        .onReceive(NotificationCenter.default.publisher(for: .forgeOpenWorkspaceSource)) { note in
            tab = .sources
            guard let id = note.userInfo?["sourceID"] as? UUID else { return }
            // Give the Sources tab a moment to appear before telling it which source to show.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                NotificationCenter.default.post(
                    name: .forgeSelectSource,
                    object: nil,
                    userInfo: ["sourceID": id]
                )
            }
        }
    }

    @MainActor
    private func openPendingConversation() async {
        for _ in 0..<20 {  // up to ~10s for the list to load after a cold start
            guard let channelID = pendingChannelID else { return }
            if let store, let conversation = store.conversations.first(where: { $0.channelID == channelID }) {
                selected = conversation
                pendingChannelID = nil
                return
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        pendingChannelID = nil
    }

    // MARK: - Messages

    private var railHost: some View {
        RailHostView(
            onOpenConversation: { openedStore, conversation in
                store = openedStore
                selected = conversation
            },
            onStoreReady: { store = $0 },
            reloadToken: reloadToken
        )
        .background(ForgeTheme.dark900.ignoresSafeArea())
    }

    @ViewBuilder
    private var messagesTab: some View {
        if horizontalSizeClass == .regular {
            HStack(spacing: 0) {
                railHost
                    .frame(width: 340)

                Rectangle()
                    .fill(Color.white.opacity(0.10))
                    .frame(width: 1)

                chatDetail(showBack: false)
            }
            .background(ForgeTheme.dark900.ignoresSafeArea())
        } else {
            NavigationStack {
                railHost
                    .toolbar(.hidden, for: .navigationBar)
                    .navigationDestination(
                        isPresented: Binding(
                            get: { selected != nil },
                            set: { if !$0 { selected = nil } }
                        )
                    ) {
                        chatDetail(showBack: true)
                            .toolbar(.hidden, for: .navigationBar)
                    }
            }
        }
    }

    @ViewBuilder
    private func chatDetail(showBack: Bool) -> some View {
        if let store, let conversation = selected {
            FloatingChatWindowView(
                conversation: conversation,
                store: store,
                onBack: showBack ? { selected = nil } : nil
            )
            .id(conversation.channelID)
        } else {
            VStack(spacing: 10) {
                ForgeLogoIcon(size: 40)
                Text("Select a conversation")
                    .font(.system(size: 14))
                    .foregroundStyle(ForgeTheme.silver.opacity(0.5))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(ForgeTheme.dark900.ignoresSafeArea())
        }
    }
}
#endif
