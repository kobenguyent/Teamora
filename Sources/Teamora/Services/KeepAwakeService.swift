import Foundation

/// Manages macOS `ProcessInfo` activity assertions for Teamora:
/// 1. Background notifications activity (`.userInitiatedAllowingIdleSystemSleep`) prevents
///    macOS App Nap from throttling Teams WebSockets/notifications when minimized or hidden,
///    while still allowing normal Mac display and idle system sleep.
/// 2. Call / manual Keep Awake activity prevents display and idle system sleep during meetings.
@MainActor
public final class KeepAwakeService {
    private var activityToken: NSObjectProtocol?
    private var backgroundActivityToken: NSObjectProtocol?

    public private(set) var isActive: Bool = false
    public private(set) var isBackgroundActivityActive: Bool = false

    public init() {}

    public func setActive(_ active: Bool, reason: String = "Teamora active Microsoft Teams call") {
        if active == isActive { return }
        if active {
            activityToken = ProcessInfo.processInfo.beginActivity(
                options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled, .userInitiatedAllowingIdleSystemSleep],
                reason: reason
            )
            isActive = true
        } else {
            if let token = activityToken {
                ProcessInfo.processInfo.endActivity(token)
                activityToken = nil
            }
            isActive = false
        }
    }

    public func setBackgroundNotificationsActive(
        _ active: Bool,
        reason: String = "Teamora background Microsoft Teams notifications and unread sync"
    ) {
        if active == isBackgroundActivityActive { return }
        if active {
            backgroundActivityToken = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep],
                reason: reason
            )
            isBackgroundActivityActive = true
        } else {
            if let token = backgroundActivityToken {
                ProcessInfo.processInfo.endActivity(token)
                backgroundActivityToken = nil
            }
            isBackgroundActivityActive = false
        }
    }

    public func endAll() {
        setActive(false)
        setBackgroundNotificationsActive(false)
    }
}
