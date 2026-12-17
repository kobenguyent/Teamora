import Foundation

/// Prevents macOS display and idle system sleep while the user is in a Teams meeting/call
/// (or when Keep Awake is explicitly enabled from the toolbar / menu bar).
@MainActor
public final class KeepAwakeService {
    private var activityToken: NSObjectProtocol?

    public private(set) var isActive: Bool = false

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
}
