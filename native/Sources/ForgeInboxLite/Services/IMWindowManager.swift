#if os(macOS)
import SwiftUI
import AppKit

@MainActor
final class IMWindowManager: ObservableObject {

    static let shared = IMWindowManager()

    /// One chat window, reused: picking another conversation switches it.
    private var panel: NSPanel?
    private var channelID: Int?

    private init() {}

    func openConversation(_ conversation: CommunicatorConversation, store: NativeCommunicatorStore) {
        let chat = panel ?? makePanel()
        if channelID != conversation.channelID {
            channelID = conversation.channelID
            chat.title = conversation.name
            chat.contentView = NSHostingView(
                rootView: FloatingChatWindowView(conversation: conversation, store: store)
                    .id(conversation.channelID)
            )
        }
        chat.makeKeyAndOrderFront(nil)
    }

    func closeConversation(channelID: Int) {
        if self.channelID == channelID { panel?.close() }
    }

    private func makePanel() -> NSPanel {
        let chat = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 600),
            styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        chat.isFloatingPanel = true
        chat.hidesOnDeactivate = false
        chat.becomesKeyOnlyIfNeeded = true
        chat.isReleasedWhenClosed = false
        chat.minSize = NSSize(width: 340, height: 480)
        chat.center()
        chat.setFrameAutosaveName("ForgeChatPanel")

        let delegate = WindowCloseDelegate(manager: self)
        chat.delegate = delegate
        // Retain the delegate on the panel so ARC doesn't release it.
        objc_setAssociatedObject(chat, &AssociatedKeys.delegateKey, delegate, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)

        panel = chat
        return chat
    }

    // Called by WindowCloseDelegate when the window is about to close.
    fileprivate func windowDidClose() {
        panel?.contentView = nil
        panel = nil
        channelID = nil
    }
}

// MARK: - Associated Object Keys

private enum AssociatedKeys {
    static var delegateKey: UInt8 = 0
}

// MARK: - Window Close Delegate

private final class WindowCloseDelegate: NSObject, NSWindowDelegate {

    private weak var manager: IMWindowManager?

    init(manager: IMWindowManager) {
        self.manager = manager
    }

    func windowWillClose(_ notification: Notification) {
        Task { @MainActor in
            self.manager?.windowDidClose()
        }
    }
}
#endif
