import Foundation

/// Payload produced when a workspace's unread counter increases in the background
/// without a corresponding bridged Web Notification arriving from Microsoft Teams.
public struct UnreadFallbackDecision: Equatable, Sendable {
    public let workspaceID: UUID
    public let delta: Int
    public let totalUnread: Int
    public let title: String
    public let body: String
    public let tag: String

    public init(
        workspaceID: UUID,
        delta: Int,
        totalUnread: Int,
        title: String,
        body: String,
        tag: String = "unread-fallback"
    ) {
        self.workspaceID = workspaceID
        self.delta = delta
        self.totalUnread = totalUnread
        self.title = title
        self.body = body
        self.tag = tag
    }
}

/// Coordinates unread-increase fallback notifications per workspace while avoiding:
/// 1. Startup/reload noise while Teams hydrates existing unread badges.
/// 2. Duplicate notifications when Teams also fires a real `window.Notification`
///    or `ServiceWorkerRegistration.showNotification` right before or after the badge updates.
/// 3. Alerts while the user is already actively focused on that workspace window.
public struct UnreadFallbackNotificationTracker: Sendable {
    private struct WorkspaceState: Sendable {
        var sessionLoadedAt: Date
        var lastUnreadCount: Int
        var lastExplicitNotificationAt: Date?
        var pendingBaselineCount: Int?
        var pendingTriggerID: UUID?
    }

    public let hydrationGraceInterval: TimeInterval
    public let explicitNotificationSuppressionWindow: TimeInterval

    private var states: [UUID: WorkspaceState] = [:]

    public init(
        hydrationGraceInterval: TimeInterval = 10.0,
        explicitNotificationSuppressionWindow: TimeInterval = 5.0
    ) {
        self.hydrationGraceInterval = hydrationGraceInterval
        self.explicitNotificationSuppressionWindow = explicitNotificationSuppressionWindow
    }

    /// Resets hydration tracking when a workspace loads, reloads, or wakes from sleep.
    public mutating func markSessionLoaded(workspaceID: UUID, at now: Date = Date()) {
        states[workspaceID] = WorkspaceState(
            sessionLoadedAt: now,
            lastUnreadCount: 0,
            lastExplicitNotificationAt: nil,
            pendingBaselineCount: nil,
            pendingTriggerID: nil
        )
    }

    /// Clears state when a workspace is put to sleep or deleted.
    public mutating func markSessionCleared(workspaceID: UUID) {
        states.removeValue(forKey: workspaceID)
    }

    /// Records a real bridged Teams notification, cancelling any pending fallback for that workspace.
    public mutating func recordExplicitNotification(workspaceID: UUID, at now: Date = Date()) {
        var state = states[workspaceID] ?? WorkspaceState(
            sessionLoadedAt: now.addingTimeInterval(-hydrationGraceInterval),
            lastUnreadCount: 0
        )
        state.lastExplicitNotificationAt = now
        state.pendingBaselineCount = nil
        state.pendingTriggerID = nil
        states[workspaceID] = state
    }

    /// Records an unread counter update. Returns a non-nil `UUID` trigger token when the caller
    /// should wait for the short debounce window and then call `resolvePendingFallback(...)`.
    public mutating func recordUnreadChange(
        workspaceID: UUID,
        newCount: Int,
        isWorkspaceVisiblyFocused: Bool,
        at now: Date = Date()
    ) -> UUID? {
        let clampedCount = max(0, newCount)
        guard var state = states[workspaceID] else {
            states[workspaceID] = WorkspaceState(
                sessionLoadedAt: now,
                lastUnreadCount: clampedCount
            )
            return nil
        }

        let previousCount = state.lastUnreadCount
        state.lastUnreadCount = clampedCount

        // Unread dropped or stayed the same — cancel pending fallback if back at/below baseline
        if clampedCount <= previousCount {
            if let baseline = state.pendingBaselineCount, clampedCount <= baseline {
                state.pendingBaselineCount = nil
                state.pendingTriggerID = nil
            } else if clampedCount == 0 {
                state.pendingBaselineCount = nil
                state.pendingTriggerID = nil
            }
            states[workspaceID] = state
            return nil
        }

        // Ignore increases while user is actively viewing this workspace
        if isWorkspaceVisiblyFocused {
            state.pendingBaselineCount = nil
            state.pendingTriggerID = nil
            states[workspaceID] = state
            return nil
        }

        // Ignore initial unread hydration right after launch / reload
        if now.timeIntervalSince(state.sessionLoadedAt) < hydrationGraceInterval {
            states[workspaceID] = state
            return nil
        }

        // Suppress if Teams already emitted a rich notification moments ago
        if let lastExplicit = state.lastExplicitNotificationAt,
           now.timeIntervalSince(lastExplicit) < explicitNotificationSuppressionWindow {
            states[workspaceID] = state
            return nil
        }

        if state.pendingBaselineCount == nil {
            state.pendingBaselineCount = previousCount
        }
        let triggerID = UUID()
        state.pendingTriggerID = triggerID
        states[workspaceID] = state
        return triggerID
    }

    /// Evaluates whether a debounced fallback notification should now be delivered.
    public mutating func resolvePendingFallback(
        workspaceID: UUID,
        workspaceName: String,
        triggerID: UUID,
        isWorkspaceVisiblyFocused: Bool,
        at now: Date = Date()
    ) -> UnreadFallbackDecision? {
        guard var state = states[workspaceID],
              state.pendingTriggerID == triggerID else {
            return nil
        }

        let baseline = state.pendingBaselineCount
        state.pendingTriggerID = nil
        state.pendingBaselineCount = nil
        states[workspaceID] = state

        guard !isWorkspaceVisiblyFocused else { return nil }

        if let lastExplicit = state.lastExplicitNotificationAt,
           now.timeIntervalSince(lastExplicit) < explicitNotificationSuppressionWindow {
            return nil
        }

        guard let baseline, state.lastUnreadCount > baseline else {
            return nil
        }

        let delta = state.lastUnreadCount - baseline
        let title = delta == 1 ? "New Teams Message" : "\(delta) New Teams Messages"
        let itemWord = state.lastUnreadCount == 1 ? "item" : "items"
        let body = "You have \(state.lastUnreadCount) unread \(itemWord) in \(workspaceName)."

        return UnreadFallbackDecision(
            workspaceID: workspaceID,
            delta: delta,
            totalUnread: state.lastUnreadCount,
            title: title,
            body: body,
            tag: "unread-fallback"
        )
    }
}
