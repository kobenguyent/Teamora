import Foundation

public struct QuietHoursConfig: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var startHour: Int
    public var startMinute: Int
    public var endHour: Int
    public var endMinute: Int

    public init(
        enabled: Bool = false,
        startHour: Int = 21,
        startMinute: Int = 0,
        endHour: Int = 8,
        endMinute: Int = 0
    ) {
        self.enabled = enabled
        self.startHour = startHour
        self.startMinute = startMinute
        self.endHour = endHour
        self.endMinute = endMinute
    }

    public func isActive(at date: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard enabled else { return false }
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        let current = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        let start = startHour * 60 + startMinute
        let end = endHour * 60 + endMinute

        if start == end { return false }
        if start < end {
            return current >= start && current < end
        } else {
            // Spans midnight (e.g. 21:00 -> 08:00)
            return current >= start || current < end
        }
    }
}

public struct AppearanceTweaks: Codable, Equatable, Sendable {
    public var hideDesktopUpsellBanners: Bool
    public var compactMode: Bool
    public var customCSS: String

    public init(
        hideDesktopUpsellBanners: Bool = true,
        compactMode: Bool = false,
        customCSS: String = ""
    ) {
        self.hideDesktopUpsellBanners = hideDesktopUpsellBanners
        self.compactMode = compactMode
        self.customCSS = customCSS
    }
}

public struct TeamoraSettings: Codable, Equatable, Sendable {
    public var githubRepository: String
    public var autoCheckUpdates: Bool
    public var includePrereleases: Bool
    public var skippedUpdateVersion: String?
    public var showMenuBarItem: Bool
    public var closeWindowToMenuBar: Bool
    public var showDockBadge: Bool
    public var notificationSoundEnabled: Bool
    public var fallbackNotificationOnUnreadIncrease: Bool
    public var quietHours: QuietHoursConfig
    public var keepAwakeDuringCalls: Bool
    public var openExternalLinksInDefaultBrowser: Bool
    public var additionalInAppDomains: [String]
    public var customUserAgent: String
    public var downloadsDirectoryPath: String
    public var developerInspectorEnabled: Bool
    public var sidebarVisible: Bool
    public var appearanceTweaks: AppearanceTweaks
    public var videoBackground: VideoBackgroundConfig

    public init(
        githubRepository: String = TeamoraSettings.defaultGitHubRepository(),
        autoCheckUpdates: Bool = true,
        includePrereleases: Bool = false,
        skippedUpdateVersion: String? = nil,
        showMenuBarItem: Bool = true,
        closeWindowToMenuBar: Bool = true,
        showDockBadge: Bool = true,
        notificationSoundEnabled: Bool = true,
        fallbackNotificationOnUnreadIncrease: Bool = true,
        quietHours: QuietHoursConfig = QuietHoursConfig(),
        keepAwakeDuringCalls: Bool = true,
        openExternalLinksInDefaultBrowser: Bool = true,
        additionalInAppDomains: [String] = [],
        customUserAgent: String = "",
        downloadsDirectoryPath: String = TeamoraSettings.defaultDownloadsPath(),
        developerInspectorEnabled: Bool = false,
        sidebarVisible: Bool = true,
        appearanceTweaks: AppearanceTweaks = AppearanceTweaks(),
        videoBackground: VideoBackgroundConfig = VideoBackgroundConfig()
    ) {
        self.githubRepository = githubRepository
        self.autoCheckUpdates = autoCheckUpdates
        self.includePrereleases = includePrereleases
        self.skippedUpdateVersion = skippedUpdateVersion
        self.showMenuBarItem = showMenuBarItem
        self.closeWindowToMenuBar = closeWindowToMenuBar
        self.showDockBadge = showDockBadge
        self.notificationSoundEnabled = notificationSoundEnabled
        self.fallbackNotificationOnUnreadIncrease = fallbackNotificationOnUnreadIncrease
        self.quietHours = quietHours
        self.keepAwakeDuringCalls = keepAwakeDuringCalls
        self.openExternalLinksInDefaultBrowser = openExternalLinksInDefaultBrowser
        self.additionalInAppDomains = additionalInAppDomains
        self.customUserAgent = customUserAgent
        self.downloadsDirectoryPath = downloadsDirectoryPath
        self.developerInspectorEnabled = developerInspectorEnabled
        self.sidebarVisible = sidebarVisible
        self.appearanceTweaks = appearanceTweaks
        self.videoBackground = videoBackground
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.githubRepository = try c.decodeIfPresent(String.self, forKey: .githubRepository) ?? TeamoraSettings.defaultGitHubRepository()
        self.autoCheckUpdates = try c.decodeIfPresent(Bool.self, forKey: .autoCheckUpdates) ?? true
        self.includePrereleases = try c.decodeIfPresent(Bool.self, forKey: .includePrereleases) ?? false
        self.skippedUpdateVersion = try c.decodeIfPresent(String.self, forKey: .skippedUpdateVersion)
        self.showMenuBarItem = try c.decodeIfPresent(Bool.self, forKey: .showMenuBarItem) ?? true
        self.closeWindowToMenuBar = try c.decodeIfPresent(Bool.self, forKey: .closeWindowToMenuBar) ?? true
        self.showDockBadge = try c.decodeIfPresent(Bool.self, forKey: .showDockBadge) ?? true
        self.notificationSoundEnabled = try c.decodeIfPresent(Bool.self, forKey: .notificationSoundEnabled) ?? true
        self.fallbackNotificationOnUnreadIncrease = try c.decodeIfPresent(Bool.self, forKey: .fallbackNotificationOnUnreadIncrease) ?? true
        self.quietHours = try c.decodeIfPresent(QuietHoursConfig.self, forKey: .quietHours) ?? QuietHoursConfig()
        self.keepAwakeDuringCalls = try c.decodeIfPresent(Bool.self, forKey: .keepAwakeDuringCalls) ?? true
        self.openExternalLinksInDefaultBrowser = try c.decodeIfPresent(Bool.self, forKey: .openExternalLinksInDefaultBrowser) ?? true
        self.additionalInAppDomains = try c.decodeIfPresent([String].self, forKey: .additionalInAppDomains) ?? []
        self.customUserAgent = try c.decodeIfPresent(String.self, forKey: .customUserAgent) ?? ""
        self.downloadsDirectoryPath = try c.decodeIfPresent(String.self, forKey: .downloadsDirectoryPath) ?? TeamoraSettings.defaultDownloadsPath()
        self.developerInspectorEnabled = try c.decodeIfPresent(Bool.self, forKey: .developerInspectorEnabled) ?? false
        self.sidebarVisible = try c.decodeIfPresent(Bool.self, forKey: .sidebarVisible) ?? true
        self.appearanceTweaks = try c.decodeIfPresent(AppearanceTweaks.self, forKey: .appearanceTweaks) ?? AppearanceTweaks()
        self.videoBackground = try c.decodeIfPresent(VideoBackgroundConfig.self, forKey: .videoBackground) ?? VideoBackgroundConfig()
    }

    public static func defaultGitHubRepository(bundle: Bundle = .main) -> String {
        if let repo = bundle.object(forInfoDictionaryKey: "TeamoraGitHubRepo") as? String,
           !repo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return repo.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return "kobenguyent/Teamora"
    }

    public static func defaultDownloadsPath() -> String {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?.path
            ?? (NSHomeDirectory() + "/Downloads")
    }

    public static func currentAppVersion(bundle: Bundle = .main) -> String {
        (bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0.0"
    }

    public static func currentBuildNumber(bundle: Bundle = .main) -> String {
        (bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "1"
    }
}

public struct PersistedAppState: Codable, Equatable, Sendable {
    public var settings: TeamoraSettings
    public var workspaces: [WorkspaceAccount]
    public var activeWorkspaceID: UUID?

    public init(
        settings: TeamoraSettings = TeamoraSettings(),
        workspaces: [WorkspaceAccount] = [
            WorkspaceAccount(name: "Work Teams", endpoint: .workV2, accent: .indigo)
        ],
        activeWorkspaceID: UUID? = nil
    ) {
        self.settings = settings
        self.workspaces = workspaces
        self.activeWorkspaceID = activeWorkspaceID ?? workspaces.first?.id
    }
}

public final class TeamoraStorage: Sendable {
    public let baseDirectory: URL
    public let stateFileURL: URL
    public let backgroundsDirectoryURL: URL

    public init(baseDirectory: URL? = nil) {
        let dir: URL
        if let baseDirectory {
            dir = baseDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
            dir = appSupport.appendingPathComponent("Teamora", isDirectory: true)
        }
        self.baseDirectory = dir
        self.stateFileURL = dir.appendingPathComponent("state.json", isDirectory: false)
        self.backgroundsDirectoryURL = dir.appendingPathComponent("Backgrounds", isDirectory: true)
    }

    public func load() -> PersistedAppState {
        let fm = FileManager.default
        guard fm.fileExists(atPath: stateFileURL.path),
              let data = try? Data(contentsOf: stateFileURL) else {
            return PersistedAppState()
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if var decoded = try? decoder.decode(PersistedAppState.self, from: data) {
            if decoded.workspaces.isEmpty {
                let fallback = WorkspaceAccount(name: "Work Teams", endpoint: .workV2, accent: .indigo)
                decoded.workspaces = [fallback]
                decoded.activeWorkspaceID = fallback.id
            }
            return decoded
        }
        return PersistedAppState()
    }

    public func save(_ state: PersistedAppState) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(state)
        try data.write(to: stateFileURL, options: [.atomic])
    }
}
