import Foundation

/// Virtual background effect modes applied to Teams video calls.
public enum VideoBackgroundMode: String, Codable, Equatable, CaseIterable, Identifiable, Sendable {
    case none
    case blur
    case preset
    case customImage

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "None"
        case .blur: return "Blur"
        case .preset: return "Studio Scene"
        case .customImage: return "Custom Image"
        }
    }
}

/// Built-in designer virtual background scenes rendered natively via CoreGraphics/CoreImage.
public enum VideoBackgroundPreset: String, Codable, Equatable, CaseIterable, Identifiable, Sendable {
    case warmStudio
    case modernOffice
    case nordicLoft
    case midnightAurora
    case emeraldCanopy
    case cleanCharcoal

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .warmStudio: return "Warm Studio"
        case .modernOffice: return "Modern Office"
        case .nordicLoft: return "Nordic Loft"
        case .midnightAurora: return "Midnight Aurora"
        case .emeraldCanopy: return "Emerald Canopy"
        case .cleanCharcoal: return "Clean Charcoal"
        }
    }

    public var subtitle: String {
        switch self {
        case .warmStudio: return "Sunlit architectural plaster & warm glow"
        case .modernOffice: return "Minimal studio depth with soft glass bokeh"
        case .nordicLoft: return "Calm cool daylight & airy studio tones"
        case .midnightAurora: return "Deep obsidian with indigo-violet aurora"
        case .emeraldCanopy: return "Soft botanical sage & sunlit greenery"
        case .cleanCharcoal: return "Neutral executive studio backdrop"
        }
    }
}

/// Apple Vision person segmentation quality tier.
public enum SegmentationQuality: String, Codable, Equatable, CaseIterable, Identifiable, Sendable {
    case balanced
    case fast

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .balanced: return "Balanced (Neural Engine)"
        case .fast: return "Fast (Low Power)"
        }
    }

    public var maskDimensions: (width: Int, height: Int) {
        switch self {
        case .balanced: return (224, 126)
        case .fast: return (160, 90)
        }
    }
}

/// User-imported custom photo persisted in Application Support/Teamora/Backgrounds.
public struct CustomBackgroundItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var filename: String
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        filename: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.filename = filename
        self.createdAt = createdAt
    }
}

/// Persisted virtual background configuration applied live to video calls across workspaces.
public struct VideoBackgroundConfig: Codable, Equatable, Sendable {
    public var mode: VideoBackgroundMode
    public var preset: VideoBackgroundPreset
    public var selectedCustomBackgroundID: UUID?
    public var customBackgrounds: [CustomBackgroundItem]
    public var blurIntensity: Double
    public var edgeSoftness: Double
    public var segmentationQuality: SegmentationQuality
    public var mirrorBackgroundImage: Bool

    public init(
        mode: VideoBackgroundMode = .none,
        preset: VideoBackgroundPreset = .warmStudio,
        selectedCustomBackgroundID: UUID? = nil,
        customBackgrounds: [CustomBackgroundItem] = [],
        blurIntensity: Double = 0.65,
        edgeSoftness: Double = 0.45,
        segmentationQuality: SegmentationQuality = .balanced,
        mirrorBackgroundImage: Bool = false
    ) {
        self.mode = mode
        self.preset = preset
        self.selectedCustomBackgroundID = selectedCustomBackgroundID
        self.customBackgrounds = customBackgrounds
        self.blurIntensity = min(max(blurIntensity, 0.2), 1.0)
        self.edgeSoftness = min(max(edgeSoftness, 0.0), 1.0)
        self.segmentationQuality = segmentationQuality
        self.mirrorBackgroundImage = mirrorBackgroundImage
    }

    public var isActive: Bool {
        mode != .none
    }

    public var selectedCustomBackground: CustomBackgroundItem? {
        guard let selectedCustomBackgroundID else { return nil }
        return customBackgrounds.first(where: { $0.id == selectedCustomBackgroundID })
    }

    public var summaryLabel: String {
        switch mode {
        case .none:
            return "Off"
        case .blur:
            return blurIntensity >= 0.72 ? "Strong Blur" : "Soft Blur"
        case .preset:
            return preset.displayName
        case .customImage:
            return selectedCustomBackground?.name ?? "Custom Image"
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.mode = try c.decodeIfPresent(VideoBackgroundMode.self, forKey: .mode) ?? .none
        self.preset = try c.decodeIfPresent(VideoBackgroundPreset.self, forKey: .preset) ?? .warmStudio
        self.selectedCustomBackgroundID = try c.decodeIfPresent(UUID.self, forKey: .selectedCustomBackgroundID)
        self.customBackgrounds = try c.decodeIfPresent([CustomBackgroundItem].self, forKey: .customBackgrounds) ?? []
        let rawBlur = try c.decodeIfPresent(Double.self, forKey: .blurIntensity) ?? 0.65
        self.blurIntensity = min(max(rawBlur, 0.2), 1.0)
        let rawEdge = try c.decodeIfPresent(Double.self, forKey: .edgeSoftness) ?? 0.45
        self.edgeSoftness = min(max(rawEdge, 0.0), 1.0)
        self.segmentationQuality = try c.decodeIfPresent(SegmentationQuality.self, forKey: .segmentationQuality) ?? .balanced
        self.mirrorBackgroundImage = try c.decodeIfPresent(Bool.self, forKey: .mirrorBackgroundImage) ?? false
    }
}

/// Canonical independence and trademark disclaimer shared across Teamora's UI, bundle metadata, and docs.
public enum TeamoraLegalNotice {
    public static let headline = "Independent Open-Source Client"

    public static let shortNotice =
        "Teamora is an independent open-source project and is not affiliated with, endorsed by, or sponsored by Microsoft Corporation."

    public static let fullDisclaimer =
        "Teamora is an independent, community-developed open-source macOS application. It is not affiliated with, associated with, authorized, endorsed by, sponsored by, or in any way officially connected with Microsoft Corporation or any of its subsidiaries or affiliates."

    public static let trademarkNotice =
        "\"Microsoft\", \"Microsoft Teams\", and related product names, icons, and trademarks are the property of Microsoft Corporation. Teamora connects directly to Microsoft's official web application inside Apple's native WebKit engine."
}
