import Foundation
import TeamoraCore
import XCTest

final class TeamsBridgeAndSettingsTests: XCTestCase {

    func testBridgeParserEvents() {
        let unread = TeamsBridgeParser.parse(body: ["type": "unread", "count": 7])
        XCTAssertEqual(unread, .unreadCount(7))

        let notif = TeamsBridgeParser.parse(body: [
            "type": "notification",
            "title": "Sarah Chen",
            "body": "Are we ready for the iOS release?",
            "tag": "msg-42"
        ])
        XCTAssertEqual(notif, .notification(title: "Sarah Chen", body: "Are we ready for the iOS release?", tag: "msg-42"))

        let call = TeamsBridgeParser.parse(body: [
            "type": "callState",
            "inCall": true,
            "isMuted": true,
            "isCameraOn": false,
            "title": "Sprint Standup"
        ])
        XCTAssertEqual(call, .callState(ActiveCallState(inCall: true, isMuted: true, isCameraOn: false, title: "Sprint Standup")))

        let presence = TeamsBridgeParser.parse(body: ["type": "presence", "status": "Do Not Disturb"])
        XCTAssertEqual(presence, .presence(.doNotDisturb))
    }

    func testUnreadCountExtractionFromTitle() {
        XCTAssertEqual(TeamsBridgeParser.extractUnreadCountFromTitle("(5) Chat | Microsoft Teams"), 5)
        XCTAssertEqual(TeamsBridgeParser.extractUnreadCountFromTitle("(99+) Activity | Microsoft Teams"), 99)
        XCTAssertEqual(TeamsBridgeParser.extractUnreadCountFromTitle("Calendar | Microsoft Teams"), 0)
    }

    func testBridgeScriptsContainExpectedHandlers() {
        let tweaks = AppearanceTweaks(hideDesktopUpsellBanners: true, compactMode: true, customCSS: ".demo { color: red; }")
        let bootstrap = TeamsBridgeScript.makeBootstrapScript(tweaks: tweaks, keepOnlineEnabled: true)
        XCTAssertTrue(bootstrap.contains("Object.defineProperty(window, 'Notification'"))
        XCTAssertTrue(bootstrap.contains("NativeNotification.prototype.addEventListener"))
        XCTAssertTrue(bootstrap.contains("navigator.permissions.query"))
        XCTAssertTrue(bootstrap.contains("ServiceWorkerRegistration.prototype.showNotification"))
        XCTAssertTrue(bootstrap.contains("MutationObserver"))
        XCTAssertTrue(bootstrap.contains("isTopFrame"))
        XCTAssertTrue(bootstrap.contains(TeamsBridgeParser.handlerName))
        XCTAssertTrue(bootstrap.contains("window.__teamoraKeepOnline = true"))
        XCTAssertTrue(bootstrap.contains("get-desktop-app-banner"))

        let navJS = TeamsBridgeScript.makeNavigateSectionScript(.calendar)
        XCTAssertTrue(navJS.contains("calendar"))

        let muteJS = TeamsBridgeScript.makeCallCommandScript(.toggleMute)
        XCTAssertTrue(muteJS.contains("microphone-button"))
    }

    func testQuietHoursEvaluation() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        func makeDate(hour: Int, minute: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: hour, minute: minute))!
        }

        // Midnight-spanning quiet hours (21:00 -> 08:00)
        let overnight = QuietHoursConfig(enabled: true, startHour: 21, startMinute: 0, endHour: 8, endMinute: 0)
        XCTAssertTrue(overnight.isActive(at: makeDate(hour: 22, minute: 30), calendar: calendar))
        XCTAssertTrue(overnight.isActive(at: makeDate(hour: 6, minute: 15), calendar: calendar))
        XCTAssertFalse(overnight.isActive(at: makeDate(hour: 14, minute: 0), calendar: calendar))

        // Disabled quiet hours
        let disabled = QuietHoursConfig(enabled: false, startHour: 0, startMinute: 0, endHour: 23, endMinute: 59)
        XCTAssertFalse(disabled.isActive(at: makeDate(hour: 12, minute: 0), calendar: calendar))
    }

    func testWorkspaceModelAndStorageRoundTrip() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("teamora-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let ws1 = WorkspaceAccount(name: "Acme Engineering", endpoint: .workV2, accent: .indigo)
        let ws2 = WorkspaceAccount(name: "Personal", endpoint: .personal, accent: .teal)
        XCTAssertEqual(ws1.monogram, "AE")
        XCTAssertEqual(ws2.monogram, "PE")
        XCTAssertEqual(ws2.initialURL.absoluteString, "https://teams.live.com/v2/")

        var settings = TeamoraSettings()
        settings.githubRepository = "kobenguyent/Teamora"
        settings.keepAwakeDuringCalls = true

        let storage = TeamoraStorage(baseDirectory: tempDir)
        let original = PersistedAppState(settings: settings, workspaces: [ws1, ws2], activeWorkspaceID: ws2.id)
        try storage.save(original)

        let loaded = storage.load()
        XCTAssertEqual(loaded.workspaces.count, 2)
        XCTAssertEqual(loaded.activeWorkspaceID, ws2.id)
        XCTAssertEqual(loaded.settings.githubRepository, "kobenguyent/Teamora")
        XCTAssertTrue(loaded.settings.fallbackNotificationOnUnreadIncrease)
    }

    func testLegacySettingsDecodeDefaultsFallbackNotificationOn() throws {
        let legacyJSON = """
        {
          "showDockBadge": true,
          "notificationSoundEnabled": true
        }
        """
        let decoded = try JSONDecoder().decode(TeamoraSettings.self, from: Data(legacyJSON.utf8))
        XCTAssertTrue(decoded.fallbackNotificationOnUnreadIncrease)
    }

    func testUnreadFallbackTrackerSuppressesHydrationAndDuplicates() {
        var tracker = UnreadFallbackNotificationTracker(
            hydrationGraceInterval: 10.0,
            explicitNotificationSuppressionWindow: 5.0
        )
        let wsID = UUID()
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        // 1. Initial load hydration (0 -> 5 within 10s grace window) should NOT schedule fallback
        tracker.markSessionLoaded(workspaceID: wsID, at: t0)
        XCTAssertNil(
            tracker.recordUnreadChange(
                workspaceID: wsID,
                newCount: 5,
                isWorkspaceVisiblyFocused: false,
                at: t0.addingTimeInterval(3)
            )
        )

        // 2. After grace period, unread increase while focused should NOT schedule fallback
        XCTAssertNil(
            tracker.recordUnreadChange(
                workspaceID: wsID,
                newCount: 6,
                isWorkspaceVisiblyFocused: true,
                at: t0.addingTimeInterval(30)
            )
        )

        // 3. Explicit notification arrives just BEFORE unread increase -> suppress fallback
        tracker.recordExplicitNotification(workspaceID: wsID, at: t0.addingTimeInterval(60))
        XCTAssertNil(
            tracker.recordUnreadChange(
                workspaceID: wsID,
                newCount: 7,
                isWorkspaceVisiblyFocused: false,
                at: t0.addingTimeInterval(61.5)
            )
        )

        // 4. Unread increase followed by explicit notification DURING debounce -> cancels fallback
        let triggerCancelledByExplicit = tracker.recordUnreadChange(
            workspaceID: wsID,
            newCount: 8,
            isWorkspaceVisiblyFocused: false,
            at: t0.addingTimeInterval(120)
        )
        XCTAssertNotNil(triggerCancelledByExplicit)
        tracker.recordExplicitNotification(workspaceID: wsID, at: t0.addingTimeInterval(121))
        XCTAssertNil(
            tracker.resolvePendingFallback(
                workspaceID: wsID,
                workspaceName: "Work Teams",
                triggerID: triggerCancelledByExplicit!,
                isWorkspaceVisiblyFocused: false,
                at: t0.addingTimeInterval(122.5)
            )
        )

        // 5. Burst unread increase (8 -> 9 -> 11) in background with NO explicit notification -> coalesces into one alert
        let tBurst1 = tracker.recordUnreadChange(
            workspaceID: wsID,
            newCount: 9,
            isWorkspaceVisiblyFocused: false,
            at: t0.addingTimeInterval(180)
        )
        let tBurst2 = tracker.recordUnreadChange(
            workspaceID: wsID,
            newCount: 11,
            isWorkspaceVisiblyFocused: false,
            at: t0.addingTimeInterval(180.8)
        )
        XCTAssertNotNil(tBurst1)
        XCTAssertNotNil(tBurst2)
        // Stale trigger is ignored
        XCTAssertNil(
            tracker.resolvePendingFallback(
                workspaceID: wsID,
                workspaceName: "Work Teams",
                triggerID: tBurst1!,
                isWorkspaceVisiblyFocused: false,
                at: t0.addingTimeInterval(182.5)
            )
        )
        // Latest trigger delivers coalesced delta (11 - 8 = 3)
        let decision = tracker.resolvePendingFallback(
            workspaceID: wsID,
            workspaceName: "Work Teams",
            triggerID: tBurst2!,
            isWorkspaceVisiblyFocused: false,
            at: t0.addingTimeInterval(183.3)
        )
        XCTAssertEqual(
            decision,
            UnreadFallbackDecision(
                workspaceID: wsID,
                delta: 3,
                totalUnread: 11,
                title: "3 New Teams Messages",
                body: "You have 11 unread items in Work Teams.",
                tag: "unread-fallback"
            )
        )

        // 6. Unread increases while minimized, then user brings window to front during debounce -> suppressed
        let tFocusCancel = tracker.recordUnreadChange(
            workspaceID: wsID,
            newCount: 12,
            isWorkspaceVisiblyFocused: false,
            at: t0.addingTimeInterval(240)
        )
        XCTAssertNotNil(tFocusCancel)
        XCTAssertNil(
            tracker.resolvePendingFallback(
                workspaceID: wsID,
                workspaceName: "Work Teams",
                triggerID: tFocusCancel!,
                isWorkspaceVisiblyFocused: true,
                at: t0.addingTimeInterval(242.5)
            )
        )

        // 7. Unread drops back to baseline during debounce (e.g. read on mobile) -> cancelled
        let tReadElsewhere = tracker.recordUnreadChange(
            workspaceID: wsID,
            newCount: 13,
            isWorkspaceVisiblyFocused: false,
            at: t0.addingTimeInterval(300)
        )
        XCTAssertNotNil(tReadElsewhere)
        XCTAssertNil(
            tracker.recordUnreadChange(
                workspaceID: wsID,
                newCount: 12,
                isWorkspaceVisiblyFocused: false,
                at: t0.addingTimeInterval(301)
            )
        )
        XCTAssertNil(
            tracker.resolvePendingFallback(
                workspaceID: wsID,
                workspaceName: "Work Teams",
                triggerID: tReadElsewhere!,
                isWorkspaceVisiblyFocused: false,
                at: t0.addingTimeInterval(302.5)
            )
        )
    }
}
