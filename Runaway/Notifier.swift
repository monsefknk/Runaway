import Foundation
import RunawayKit
import UserNotifications

/// Posts "X is running hot" with Quit and Ignore buttons. Permission is asked the first time there is
/// something to say, not at launch.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    /// action ("quit" or "ignore"), pid, ignore key
    var onAction: ((String, Int32, String) -> Void)?

    func setUp() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let quit = UNNotificationAction(identifier: "quit", title: "Quit", options: [.destructive])
        let ignore = UNNotificationAction(identifier: "ignore", title: "Ignore This App", options: [])
        center.setNotificationCategories([UNNotificationCategory(identifier: "hog", actions: [quit, ignore], intentIdentifiers: [])])
    }

    func post(_ hog: Hog, onBattery: Bool) {
        Task {
            let center = UNUserNotificationCenter.current()
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            // Built here, inside the task, so the request never crosses from one actor to another.
            try? await center.add(Self.request(for: hog, onBattery: onBattery))
        }
    }

    nonisolated static func request(for hog: Hog, onBattery: Bool) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = "\(hog.name) is running hot"
        var body = "\(Words.percent(hog.percent)) CPU for \(Words.duration(hog.seconds))"
        if onBattery { body += " on battery" }
        body += "."
        if let app = hog.app, app != hog.name { body += " Part of \(app)." }
        content.body = body
        content.categoryIdentifier = "hog"
        content.userInfo = ["pid": Int(hog.pid), "key": Apps.key(name: hog.name, path: hog.path)]
        return UNNotificationRequest(identifier: "hog-\(hog.pid)", content: content, trigger: nil)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let action = response.actionIdentifier
        let info = response.notification.request.content.userInfo
        let pid = Int32(info["pid"] as? Int ?? 0)
        let key = info["key"] as? String ?? ""
        await MainActor.run { self.onAction?(action, pid, key) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
