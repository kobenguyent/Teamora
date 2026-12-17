import Foundation

public enum TeamsEndpoint: String, Codable, CaseIterable, Identifiable, Sendable {
    case workV2 = "work_v2"
    case workClassic = "work_classic"
    case personal = "personal"
    case gcc = "gcc"
    case gccHigh = "gcc_high"
    case dod = "dod"
    case custom = "custom"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .workV2: return "Work / School (Teams v2)"
        case .workClassic: return "Work / School (Classic)"
        case .personal: return "Personal (Microsoft Account)"
        case .gcc: return "US Gov GCC"
        case .gccHigh: return "US Gov GCC High"
        case .dod: return "US Gov DoD"
        case .custom: return "Custom Endpoint"
        }
    }

    public var shortLabel: String {
        switch self {
        case .workV2: return "Work"
        case .workClassic: return "Classic"
        case .personal: return "Personal"
        case .gcc: return "GCC"
        case .gccHigh: return "GCC High"
        case .dod: return "DoD"
        case .custom: return "Custom"
        }
    }

    public var defaultURLString: String {
        switch self {
        case .workV2: return "https://teams.cloud.microsoft"
        case .workClassic: return "https://teams.microsoft.com"
        case .personal: return "https://teams.live.com/v2/"
        case .gcc: return "https://gov.teams.microsoft.us"
        case .gccHigh: return "https://gov.teams.microsoft.us"
        case .dod: return "https://dod.teams.microsoft.us"
        case .custom: return "https://teams.cloud.microsoft"
        }
    }
}

public enum WorkspaceAccent: String, Codable, CaseIterable, Identifiable, Sendable {
    case indigo
    case violet
    case blue
    case teal
    case emerald
    case amber
    case rose

    public var id: String { rawValue }

    public var displayName: String {
        rawValue.capitalized
    }

    public var hexColor: String {
        switch self {
        case .indigo: return "#5B5FC7"
        case .violet: return "#7C3AED"
        case .blue: return "#2563EB"
        case .teal: return "#0D9488"
        case .emerald: return "#059669"
        case .amber: return "#D97706"
        case .rose: return "#E11D48"
        }
    }
}

public struct WorkspaceAccount: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var endpoint: TeamsEndpoint
    public var customURLString: String?
    public var accent: WorkspaceAccent
    public var zoomLevel: Double
    public var notificationsEnabled: Bool
    public var keepOnlineEnabled: Bool
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        endpoint: TeamsEndpoint = .workV2,
        customURLString: String? = nil,
        accent: WorkspaceAccent = .indigo,
        zoomLevel: Double = 1.0,
        notificationsEnabled: Bool = true,
        keepOnlineEnabled: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.endpoint = endpoint
        self.customURLString = customURLString
        self.accent = accent
        self.zoomLevel = zoomLevel
        self.notificationsEnabled = notificationsEnabled
        self.keepOnlineEnabled = keepOnlineEnabled
        self.createdAt = createdAt
    }

    public var initialURL: URL {
        if endpoint == .custom,
           let custom = customURLString?.trimmingCharacters(in: .whitespacesAndNewlines),
           let parsed = URL(string: custom),
           let scheme = parsed.scheme?.lowercased(),
           (scheme == "https" || scheme == "http") {
            return parsed
        }
        return URL(string: endpoint.defaultURLString)!
    }

    public var monogram: String {
        let words = name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace || $0 == "-" || $0 == "_" })
        if words.count >= 2 {
            let first = words[0].prefix(1)
            let second = words[1].prefix(1)
            return (String(first) + String(second)).uppercased()
        }
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(cleaned.prefix(2)).uppercased().isEmpty ? "TM" : String(cleaned.prefix(2)).uppercased()
    }
}

public enum TeamsSection: String, CaseIterable, Identifiable, Sendable {
    case activity
    case chat
    case teams
    case calendar
    case calls
    case files

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .activity: return "Activity"
        case .chat: return "Chat"
        case .teams: return "Teams"
        case .calendar: return "Calendar"
        case .calls: return "Calls"
        case .files: return "OneDrive & Files"
        }
    }

    public var symbolName: String {
        switch self {
        case .activity: return "bell.fill"
        case .chat: return "bubble.left.and.bubble.right.fill"
        case .teams: return "person.3.fill"
        case .calendar: return "calendar"
        case .calls: return "phone.fill"
        case .files: return "folder.fill"
        }
    }

    public var shortcutDigit: String {
        switch self {
        case .activity: return "1"
        case .chat: return "2"
        case .teams: return "3"
        case .calendar: return "4"
        case .calls: return "5"
        case .files: return "6"
        }
    }

    /// Labels & partial selectors matched inside Teams v2 / Classic left rail.
    public var ariaKeywords: [String] {
        switch self {
        case .activity: return ["activity", "feed"]
        case .chat: return ["chat"]
        case .teams: return ["teams", "channels"]
        case .calendar: return ["calendar"]
        case .calls: return ["calls", "calling"]
        case .files: return ["onedrive", "files"]
        }
    }
}

public enum TeamsCallCommand: String, Sendable {
    case toggleMute
    case toggleCamera
    case toggleRaiseHand
    case leaveCall
}

public enum PresenceStatus: String, Codable, Sendable {
    case available
    case busy
    case doNotDisturb
    case away
    case offline
    case unknown

    public var label: String {
        switch self {
        case .available: return "Available"
        case .busy: return "Busy / In a call"
        case .doNotDisturb: return "Do Not Disturb"
        case .away: return "Away"
        case .offline: return "Offline"
        case .unknown: return "Connected"
        }
    }
}

public struct ActiveCallState: Equatable, Sendable {
    public var inCall: Bool
    public var isMuted: Bool
    public var isCameraOn: Bool
    public var title: String

    public init(inCall: Bool = false, isMuted: Bool = false, isCameraOn: Bool = false, title: String = "") {
        self.inCall = inCall
        self.isMuted = isMuted
        self.isCameraOn = isCameraOn
        self.title = title
    }
}

public enum DownloadStatus: String, Codable, Sendable {
    case inProgress
    case completed
    case failed
    case cancelled
}

public struct DownloadRecord: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var filename: String
    public var sourceURL: URL?
    public var destinationURL: URL?
    public var totalBytes: Int64
    public var receivedBytes: Int64
    public var status: DownloadStatus
    public var errorMessage: String?
    public var startedAt: Date
    public var completedAt: Date?

    public init(
        id: UUID = UUID(),
        filename: String,
        sourceURL: URL? = nil,
        destinationURL: URL? = nil,
        totalBytes: Int64 = -1,
        receivedBytes: Int64 = 0,
        status: DownloadStatus = .inProgress,
        errorMessage: String? = nil,
        startedAt: Date = Date(),
        completedAt: Date? = nil
    ) {
        self.id = id
        self.filename = filename
        self.sourceURL = sourceURL
        self.destinationURL = destinationURL
        self.totalBytes = totalBytes
        self.receivedBytes = receivedBytes
        self.status = status
        self.errorMessage = errorMessage
        self.startedAt = startedAt
        self.completedAt = completedAt
    }

    public var fractionCompleted: Double {
        guard totalBytes > 0 else { return status == .completed ? 1.0 : 0.0 }
        return min(max(Double(receivedBytes) / Double(totalBytes), 0.0), 1.0)
    }
}
