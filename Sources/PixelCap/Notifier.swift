import CoreGraphics
import PixelCapCore
import UserNotifications

enum Notifier {
    /// Asks macOS for permission; it only prompts the first time.
    static func allow() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Macs wake briefly while asleep, when nobody would see a reminder.
    static var ownerCanSee: Bool { CGDisplayIsAsleep(CGMainDisplayID()) == 0 }

    static func send(_ reminder: Reminder) {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = reminder.body
        content.sound = .default
        // One identifier, so a new reminder replaces the last.
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "reminder", content: content, trigger: nil)) { error in
            if let error { NSLog("PixelCap: reminder failed: %@", String(describing: error)) }
        }
    }
}
