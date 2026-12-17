import AppKit
import Foundation
import TeamoraCore
import UserNotifications

@MainActor
public final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    public var onNotificationActivated: ((UUID) -> Void)?

    private var isBundledApp: Bool {
        Bundle.main.bundleURL.pathExtension.lowercased() == "app"
    }

    public override init() {
        super.init()
        if isBundledApp {
            UNUserNotificationCenter.current().delegate = self
        }
    }

    public func requestAuthorization() async -> Bool {
        guard isBundledApp else { return false }
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    public func authorizationStatus() async -> UNAuthorizationStatus {
        guard isBundledApp else { return .notDetermined }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus
    }

    public func deliver(
        title: String,
        body: String,
        workspace: WorkspaceAccount,
        tag: String?,
        settings: TeamoraSettings
    ) {
        guard workspace.notificationsEnabled else { return }
        guard !settings.quietHours.isActive() else { return }
        guard isBundledApp else { return }

        let content = UNMutableNotificationContent()
        content.title = title
        content.subtitle = workspace.name
        content.body = body
        if settings.notificationSoundEnabled {
            content.sound = .default
        }
        content.userInfo = [
            "workspaceID": workspace.id.uuidString
        ]
        content.threadIdentifier = workspace.id.uuidString

        let identifier = (tag?.isEmpty == false)
            ? "\(workspace.id.uuidString)-\(tag!)"
            : "\(workspace.id.uuidString)-\(UUID().uuidString)"
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        return [.banner, .sound, .list]
    }

    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let userInfo = response.notification.request.content.userInfo
        if let rawID = userInfo["workspaceID"] as? String,
           let uuid = UUID(uuidString: rawID) {
            await MainActor.run {
                NSApp.activate(ignoringOtherApps: true)
                self.onNotificationActivated?(uuid)
            }
        }
    }
}
