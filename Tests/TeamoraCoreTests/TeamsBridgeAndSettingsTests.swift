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
    }
}
