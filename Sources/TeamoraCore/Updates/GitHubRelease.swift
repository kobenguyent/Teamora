import Foundation

public struct GitHubReleaseAsset: Codable, Equatable, Identifiable, Sendable {
    public let id: Int
    public let name: String
    public let size: Int64
    public let browserDownloadURL: URL
    public let contentType: String?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case size
        case browserDownloadURL = "browser_download_url"
        case contentType = "content_type"
    }

    public init(id: Int, name: String, size: Int64, browserDownloadURL: URL, contentType: String? = nil) {
        self.id = id
        self.name = name
        self.size = size
        self.browserDownloadURL = browserDownloadURL
        self.contentType = contentType
    }
}

public struct GitHubRelease: Codable, Equatable, Identifiable, Sendable {
    public let id: Int
    public let tagName: String
    public let name: String?
    public let body: String?
    public let htmlURL: URL
    public let draft: Bool
    public let prerelease: Bool
    public let publishedAt: Date?
    public let assets: [GitHubReleaseAsset]

    enum CodingKeys: String, CodingKey {
        case id
        case tagName = "tag_name"
        case name
        case body
        case htmlURL = "html_url"
        case draft
        case prerelease
        case publishedAt = "published_at"
        case assets
    }

    public init(
        id: Int,
        tagName: String,
        name: String? = nil,
        body: String? = nil,
        htmlURL: URL,
        draft: Bool = false,
        prerelease: Bool = false,
        publishedAt: Date? = nil,
        assets: [GitHubReleaseAsset] = []
    ) {
        self.id = id
        self.tagName = tagName
        self.name = name
        self.body = body
        self.htmlURL = htmlURL
        self.draft = draft
        self.prerelease = prerelease
        self.publishedAt = publishedAt
        self.assets = assets
    }

    public var semanticVersion: SemanticVersion? {
        SemanticVersion(tagName)
    }

    public var displayTitle: String {
        if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return name
        }
        return tagName
    }

    public var checksumAsset: GitHubReleaseAsset? {
        assets.first {
            let lower = $0.name.lowercased()
            return lower == "sha256sums.txt" || lower.hasSuffix("sha256sums.txt") || lower.hasSuffix(".sha256")
        }
    }

    /// Picks the best macOS release asset for in-app updates:
    /// prefers `.zip` (fastest silent extraction) over `.dmg`, and `universal` or host-architecture matches.
    public func preferredMacOSAsset(hostArch: String = GitHubRelease.currentHostArch) -> GitHubReleaseAsset? {
        let candidates = assets.filter { asset in
            let lower = asset.name.lowercased()
            return lower.hasSuffix(".zip") || lower.hasSuffix(".dmg")
        }
        guard !candidates.isEmpty else { return nil }

        let archLower = hostArch.lowercased()
        let otherArch = (archLower == "arm64") ? "x86_64" : "arm64"

        func score(_ asset: GitHubReleaseAsset) -> Int {
            let lower = asset.name.lowercased()
            // Reject wrong single-architecture binaries if explicitly labeled
            if lower.contains(otherArch) && !lower.contains("universal") && !lower.contains(archLower) {
                return -100
            }
            var points = 0
            if lower.hasSuffix(".zip") { points += 40 }
            else if lower.hasSuffix(".dmg") { points += 20 }

            if lower.contains("universal") { points += 30 }
            else if lower.contains(archLower) { points += 25 }
            else { points += 10 }

            if lower.contains("macos") || lower.contains("darwin") || lower.contains("osx") {
                points += 10
            }
            return points
        }

        let sorted = candidates.sorted { score($0) > score($1) }
        guard let best = sorted.first, score(best) > 0 else { return nil }
        return best
    }

    public static var currentHostArch: String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "arm64"
        #endif
    }
}

public enum ChecksumParser {
    /// Parses `shasum -a 256` output (`<hex>  <filename>`) into `[filename: lowercaseHex]`.
    public static func parseSHA256Sums(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
            let parts = trimmed.split(maxSplits: 1, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
            guard parts.count == 2 else { continue }
            let hash = String(parts[0]).lowercased()
            var filename = String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines)
            if filename.hasPrefix("*") {
                filename.removeFirst()
            }
            let baseName = URL(fileURLWithPath: filename).lastPathComponent
            if hash.count == 64 {
                result[baseName] = hash
            }
        }
        return result
    }
}
