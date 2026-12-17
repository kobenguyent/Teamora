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

/// Curated visual categories for built-in virtual background scenes.
public enum VideoBackgroundCategory: String, Codable, Equatable, CaseIterable, Identifiable, Sendable {
    case studio
    case city
    case nature
    case abstract

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .studio: return "Studio"
        case .city: return "City & Golden"
        case .nature: return "Nature & Cosmic"
        case .abstract: return "Abstract & Glow"
        }
    }

    public var symbolName: String {
        switch self {
        case .studio: return "lamp.desk.fill"
        case .city: return "building.2.fill"
        case .nature: return "sparkles"
        case .abstract: return "wand.and.stars"
        }
    }
}

/// Built-in designer virtual background scenes rendered natively via CoreGraphics/CoreImage.
public enum VideoBackgroundPreset: String, Codable, Equatable, CaseIterable, Identifiable, Sendable {
    // Showcase / Studio & Architectural
    case walnutAcoustic
    case podcastNeonStudio
    case marbleGallery
    case warmStudio
    case modernOffice
    case nordicLoft
    case cleanCharcoal

    // City & Golden Hour
    case manhattanPenthouse
    case tokyoCyberNeon
    case parisGoldenHour

    // Nature & Cosmic
    case solarAurora
    case deepSpaceNebula
    case sunsetLagoon
    case sakuraBreeze
    case midnightAurora
    case emeraldCanopy

    // Abstract, Liquid Glass & Luxury Glow
    case liquidIridescent
    case frostedGlass
    case obsidianGold
    case retroSynthwave

    public var id: String { rawValue }

    public var category: VideoBackgroundCategory {
        switch self {
        case .walnutAcoustic, .podcastNeonStudio, .marbleGallery, .warmStudio, .modernOffice, .nordicLoft, .cleanCharcoal:
            return .studio
        case .manhattanPenthouse, .tokyoCyberNeon, .parisGoldenHour:
            return .city
        case .solarAurora, .deepSpaceNebula, .sunsetLagoon, .sakuraBreeze, .midnightAurora, .emeraldCanopy:
            return .nature
        case .liquidIridescent, .frostedGlass, .obsidianGold, .retroSynthwave:
            return .abstract
        }
    }

    public var displayName: String {
        switch self {
        case .walnutAcoustic: return "Walnut Slat Studio"
        case .podcastNeonStudio: return "Creator Neon Studio"
        case .marbleGallery: return "Marble & Brass Atelier"
        case .warmStudio: return "Warm Studio"
        case .modernOffice: return "Modern Office"
        case .nordicLoft: return "Nordic Loft"
        case .cleanCharcoal: return "Clean Charcoal"
        case .manhattanPenthouse: return "Skyline Penthouse"
        case .tokyoCyberNeon: return "Tokyo After Rain"
        case .parisGoldenHour: return "Golden Terrace"
        case .solarAurora: return "Northern Lights"
        case .deepSpaceNebula: return "Cosmic Nebula"
        case .sunsetLagoon: return "Tropical Sunset"
        case .sakuraBreeze: return "Kyoto Blossom"
        case .midnightAurora: return "Midnight Aurora"
        case .emeraldCanopy: return "Emerald Canopy"
        case .liquidIridescent: return "Liquid Prism"
        case .frostedGlass: return "Frosted Glass"
        case .obsidianGold: return "Obsidian & Gold"
        case .retroSynthwave: return "Retro Synthwave"
        }
    }

    public var subtitle: String {
        switch self {
        case .walnutAcoustic: return "Fluted walnut wood slats & warm LED cove glow"
        case .podcastNeonStudio: return "Dark acoustic studio with cyan & magenta light tubes"
        case .marbleGallery: return "Travertine arches, brushed champagne gold & soft light"
        case .warmStudio: return "Sunlit architectural plaster & warm glow"
        case .modernOffice: return "Minimal studio depth with soft glass bokeh"
        case .nordicLoft: return "Calm cool daylight & airy studio tones"
        case .cleanCharcoal: return "Neutral executive studio backdrop"
        case .manhattanPenthouse: return "Twilight floor-to-ceiling glass & skyline bokeh"
        case .tokyoCyberNeon: return "Electric neon bokeh, cyan mist & midnight magenta"
        case .parisGoldenHour: return "Amber sunset glow, warm haze & cinematic lens flare"
        case .solarAurora: return "Emerald & violet aurora curtains over alpine peaks"
        case .deepSpaceNebula: return "Luminous sapphire, coral & gold stardust clouds"
        case .sunsetLagoon: return "Coral-tangerine twilight over shimmering calm water"
        case .sakuraBreeze: return "Dreamy pastel sakura petals & soft spring sunlight"
        case .midnightAurora: return "Deep obsidian with indigo-violet aurora"
        case .emeraldCanopy: return "Soft botanical sage & sunlit greenery"
        case .liquidIridescent: return "Glossy iridescent silk waves in cobalt, rose & pearl"
        case .frostedGlass: return "Luminous refractive glass panels & pastel caustics"
        case .obsidianGold: return "Sculpted liquid gold ribbons on matte obsidian velvet"
        case .retroSynthwave: return "Glowing sunset orb, neon grid & starlit twilight"
        }
    }

    public static func presets(in category: VideoBackgroundCategory?) -> [VideoBackgroundPreset] {
        guard let category else { return allCases }
        return allCases.filter { $0.category == category }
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
