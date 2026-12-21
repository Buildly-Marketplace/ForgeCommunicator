#if os(iOS)
import SwiftUI
import UIKit
import UserNotifications

/// Receives the APNs device token (SwiftUI has no hook for it).
final class IOSAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        application.registerForRemoteNotifications()
        return true
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        PushRegistration.shared.didReceive(deviceToken: deviceToken)
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        // Expected until the app is signed with a team that has Push Notifications enabled.
        print("[Push] remote notification registration failed: \(error.localizedDescription)")
    }
}

@main
struct ForgeCommunicatorIOSApp: App {
    @UIApplicationDelegateAdaptor(IOSAppDelegate.self) private var appDelegate

    init() {
        NotificationService.configure()
        NotificationService.requestAuthorization()
    }

    var body: some Scene {
        WindowGroup {
            IOSRootView()
                .preferredColorScheme(.dark)
        }
    }
}
#endif
