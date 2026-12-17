import Foundation
import TeamoraCore
import XCTest

final class VideoBackgroundAndLegalTests: XCTestCase {

    func testVideoBackgroundConfigDefaultsAndSummaryLabels() {
        var config = VideoBackgroundConfig()
        XCTAssertFalse(config.isActive)
        XCTAssertEqual(config.summaryLabel, "Off")

        config.mode = .blur
        config.blurIntensity = 0.48
        XCTAssertTrue(config.isActive)
        XCTAssertEqual(config.summaryLabel, "Soft Blur")

        config.blurIntensity = 0.88
        XCTAssertEqual(config.summaryLabel, "Strong Blur")

        config.mode = .preset
        config.preset = .midnightAurora
        XCTAssertEqual(config.summaryLabel, "Midnight Aurora")

        let custom = CustomBackgroundItem(name: "Studio Loft", filename: "loft.jpg")
        config.customBackgrounds = [custom]
        config.selectedCustomBackgroundID = custom.id
        config.mode = .customImage
        XCTAssertEqual(config.selectedCustomBackground, custom)
        XCTAssertEqual(config.summaryLabel, "Studio Loft")
    }

    func testVideoBackgroundConfigClampingAndStorageRoundTrip() throws {
        let clamped = VideoBackgroundConfig(blurIntensity: 5.0, edgeSoftness: -2.0)
        XCTAssertEqual(clamped.blurIntensity, 1.0)
        XCTAssertEqual(clamped.edgeSoftness, 0.0)

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("teamora-vb-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fixedDate = Date(timeIntervalSince1970: 1_765_954_800)
        let custom = CustomBackgroundItem(name: "Office", filename: "office.jpg", createdAt: fixedDate)
        var settings = TeamoraSettings()
        settings.videoBackground = VideoBackgroundConfig(
            mode: .customImage,
            preset: .emeraldCanopy,
            selectedCustomBackgroundID: custom.id,
            customBackgrounds: [custom],
            blurIntensity: 0.72,
            edgeSoftness: 0.6,
            segmentationQuality: .fast,
            mirrorBackgroundImage: true
        )

        let storage = TeamoraStorage(baseDirectory: tempDir)
        let persisted = PersistedAppState(settings: settings)
        try storage.save(persisted)

        let loaded = storage.load()
        XCTAssertEqual(loaded.settings.videoBackground, settings.videoBackground)
        XCTAssertEqual(storage.backgroundsDirectoryURL.lastPathComponent, "Backgrounds")
    }

    func testLegacySettingsJSONDecodesCleanlyWithDefaultVideoBackground() throws {
        // Simulates a pre-v1.1.0 state.json that did not contain `videoBackground`
        let legacyJSON = """
        {
          "githubRepository": "kobenguyent/Teamora",
          "autoCheckUpdates": true,
          "includePrereleases": false,
          "showMenuBarItem": true,
          "closeWindowToMenuBar": true,
          "showDockBadge": true,
          "notificationSoundEnabled": true,
          "quietHours": { "enabled": false, "startHour": 21, "startMinute": 0, "endHour": 8, "endMinute": 0 },
          "keepAwakeDuringCalls": true,
          "openExternalLinksInDefaultBrowser": true,
          "additionalInAppDomains": ["sso.example.com"],
          "customUserAgent": "",
          "downloadsDirectoryPath": "/tmp",
          "developerInspectorEnabled": false,
          "sidebarVisible": true,
          "appearanceTweaks": { "hideDesktopUpsellBanners": true, "compactMode": false, "customCSS": "" }
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(TeamoraSettings.self, from: legacyJSON)
        XCTAssertEqual(decoded.additionalInAppDomains, ["sso.example.com"])
        XCTAssertEqual(decoded.videoBackground, VideoBackgroundConfig())
        XCTAssertEqual(decoded.videoBackground.mode, .none)
    }

    func testVideoBackgroundBridgeScriptContainsExpectedHooks() {
        let cfg = VideoBackgroundConfig(mode: .preset, preset: .warmStudio, segmentationQuality: .balanced)
        let bootstrap = VideoBackgroundBridgeScript.makeBootstrapScript(initialConfig: cfg, version: 3)

        XCTAssertTrue(bootstrap.contains("teamoraVideo"))
        XCTAssertTrue(bootstrap.contains("navigator.mediaDevices.getUserMedia"))
        XCTAssertTrue(bootstrap.contains("isScreenShareConstraint"))
        XCTAssertTrue(bootstrap.contains("captureStream(30)"))
        XCTAssertTrue(bootstrap.contains("createImageBitmap"))
        XCTAssertTrue(bootstrap.contains("getBackgroundPixels"))
        XCTAssertTrue(bootstrap.contains("\"mode\":\"preset\""))
        XCTAssertTrue(bootstrap.contains("\"version\":3"))
        XCTAssertFalse(bootstrap.contains("getDisplayMedia ="))

        let update = VideoBackgroundBridgeScript.makeUpdateConfigScript(config: cfg, version: 4)
        XCTAssertTrue(update.contains("window.__teamoraSetVideoBackground"))
        XCTAssertTrue(update.contains("\"version\":4"))
    }

    func testPresetCategoriesAndCatalogCompleteness() throws {
        XCTAssertEqual(VideoBackgroundPreset.allCases.count, 20)
        XCTAssertEqual(VideoBackgroundPreset.presets(in: nil).count, 20)

        var categorizedCount = 0
        for category in VideoBackgroundCategory.allCases {
            let items = VideoBackgroundPreset.presets(in: category)
            XCTAssertFalse(items.isEmpty, "Category \(category.rawValue) should contain presets")
            XCTAssertFalse(category.displayName.isEmpty)
            XCTAssertFalse(category.symbolName.isEmpty)
            for preset in items {
                XCTAssertEqual(preset.category, category)
                XCTAssertFalse(preset.displayName.isEmpty)
                XCTAssertFalse(preset.subtitle.isEmpty)
            }
            categorizedCount += items.count
        }
        XCTAssertEqual(categorizedCount, VideoBackgroundPreset.allCases.count)

        // Verify new showcase presets encode & decode cleanly
        let sampleNewPresets: [VideoBackgroundPreset] = [
            .walnutAcoustic, .podcastNeonStudio, .marbleGallery,
            .manhattanPenthouse, .tokyoCyberNeon, .parisGoldenHour,
            .solarAurora, .deepSpaceNebula, .sunsetLagoon, .sakuraBreeze,
            .liquidIridescent, .frostedGlass, .obsidianGold, .retroSynthwave
        ]
        for preset in sampleNewPresets {
            let cfg = VideoBackgroundConfig(mode: .preset, preset: preset)
            let data = try JSONEncoder().encode(cfg)
            let decoded = try JSONDecoder().decode(VideoBackgroundConfig.self, from: data)
            XCTAssertEqual(decoded.preset, preset)
            XCTAssertEqual(decoded.summaryLabel, preset.displayName)
        }
    }

    func testLegalDisclaimerStatesNonAffiliationWithMicrosoft() {
        let combined = [
            TeamoraLegalNotice.shortNotice,
            TeamoraLegalNotice.fullDisclaimer,
            TeamoraLegalNotice.trademarkNotice
        ].joined(separator: " ").lowercased()

        XCTAssertTrue(combined.contains("not affiliated"))
        XCTAssertTrue(combined.contains("microsoft corporation"))
        XCTAssertTrue(combined.contains("trademark"))
    }
}
