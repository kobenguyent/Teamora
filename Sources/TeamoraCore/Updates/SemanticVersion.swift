import Foundation

public struct SemanticVersion: Comparable, Hashable, CustomStringConvertible, Sendable {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: String?

    public init(major: Int, minor: Int, patch: Int, prerelease: String? = nil) {
        self.major = major
        self.minor = minor
        self.patch = patch
        self.prerelease = prerelease?.isEmpty == true ? nil : prerelease
    }

    public init?(_ raw: String) {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("v") || cleaned.hasPrefix("V") {
            cleaned.removeFirst()
        }
        // Strip build metadata (+build.123)
        if let plusIdx = cleaned.firstIndex(of: "+") {
            cleaned = String(cleaned[..<plusIdx])
        }

        let corePart: String
        let prereleasePart: String?
        if let dashIdx = cleaned.firstIndex(of: "-") {
            corePart = String(cleaned[..<dashIdx])
            prereleasePart = String(cleaned[cleaned.index(after: dashIdx)...])
        } else {
            corePart = cleaned
            prereleasePart = nil
        }

        let parts = corePart.split(separator: ".")
        guard parts.count >= 2 && parts.count <= 3,
              let maj = Int(parts[0]), maj >= 0,
              let min = Int(parts[1]), min >= 0 else {
            return nil
        }
        let pat: Int
        if parts.count == 3 {
            guard let parsedPatch = Int(parts[2]), parsedPatch >= 0 else { return nil }
            pat = parsedPatch
        } else {
            pat = 0
        }

        self.major = maj
        self.minor = min
        self.patch = pat
        self.prerelease = prereleasePart?.isEmpty == true ? nil : prereleasePart
    }

    public var description: String {
        if let prerelease {
            return "\(major).\(minor).\(patch)-\(prerelease)"
        }
        return "\(major).\(minor).\(patch)"
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }

        switch (lhs.prerelease, rhs.prerelease) {
        case (nil, nil):
            return false
        case (nil, .some):
            // Stable release > prerelease of same version
            return false
        case (.some, nil):
            return true
        case (.some(let l), .some(let r)):
            return comparePrerelease(l, r) < 0
        }
    }

    private static func comparePrerelease(_ lhs: String, _ rhs: String) -> Int {
        let lParts = lhs.split(separator: ".").map(String.init)
        let rParts = rhs.split(separator: ".").map(String.init)
        let count = max(lParts.count, rParts.count)
        for i in 0..<count {
            if i >= lParts.count { return -1 }
            if i >= rParts.count { return 1 }
            let lp = lParts[i]
            let rp = rParts[i]
            if lp == rp { continue }
            if let li = Int(lp), let ri = Int(rp) {
                return li < ri ? -1 : 1
            }
            if Int(lp) != nil { return -1 }
            if Int(rp) != nil { return 1 }
            return lp < rp ? -1 : 1
        }
        return 0
    }
}
