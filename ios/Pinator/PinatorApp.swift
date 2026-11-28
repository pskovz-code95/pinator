import SwiftUI
import UIKit
import UserNotifications

extension Notification.Name {
    static let pinatorOpenDate = Notification.Name("pinatorOpenDate")
}

@main
struct PinatorApp: App {
    @UIApplicationDelegateAdaptor(PinatorDelegate.self) private var delegate
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            MainScreen()
                .environment(model)
        }
    }
}

final class PinatorDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard let date = response.notification.request.content.userInfo["date"] as? String else { return }
        NotificationCenter.default.post(name: .pinatorOpenDate, object: date)
    }
}
