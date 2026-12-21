import Foundation
#if os(iOS)
import UIKit
#endif

extension Notification.Name {
    /// The OS handed the app a new APNs device token (or it was first received).
    static let forgePushTokenUpdated = Notification.Name("forge.pushTokenUpdated")
    /// userInfo "channelID": Int — open this conversation (posted when a push notification is tapped).
    static let forgeOpenConversation = Notification.Name("forge.openConversation")
}

/// Holds this install's APNs device token and the details the server needs to
/// route pushes to it. The token comes from the iOS app delegate; the store
/// registers it with the server once the user is signed in.
final class PushRegistration {
    static let shared = PushRegistration()
    private init() {}

    private let tokenKey = "forge.apnsDeviceToken"

    var deviceToken: String? {
        get { UserDefaults.standard.string(forKey: tokenKey) }
        set { UserDefaults.standard.set(newValue, forKey: tokenKey) }
    }

    var platform: String {
        #if os(iOS)
        "ios"
        #else
        "macos"
        #endif
    }

    /// Xcode-run (Debug) builds get sandbox tokens; TestFlight/App Store builds get production ones.
    var environment: String {
        #if DEBUG
        "sandbox"
        #else
        "production"
        #endif
    }

    var deviceName: String {
        #if os(iOS)
        UIDevice.current.name
        #else
        Host.current().localizedName ?? "Mac"
        #endif
    }

    func didReceive(deviceToken data: Data) {
        deviceToken = data.map { String(format: "%02x", $0) }.joined()
        NotificationCenter.default.post(name: .forgePushTokenUpdated, object: nil)
    }
}
