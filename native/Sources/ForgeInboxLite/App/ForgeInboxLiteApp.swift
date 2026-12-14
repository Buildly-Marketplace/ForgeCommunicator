import SwiftUI
import AppKit

private final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.activate(ignoringOtherApps: true)
    }
}

@main
struct ForgeInboxLiteApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        if Bundle.main.bundleIdentifier != nil {
            NotificationService.requestAuthorization()
        }
    }

    var body: some Scene {
        WindowGroup {
            ForgeCommunicatorShellView()
                .frame(minWidth: 980, minHeight: 620)
        }
    }
}
