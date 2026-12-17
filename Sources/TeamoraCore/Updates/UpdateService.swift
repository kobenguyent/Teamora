import CryptoKit
import Foundation

public struct UpdateCheckResult: Equatable, Sendable {
    public let currentVersion: SemanticVersion
    public let latestVersion: SemanticVersion
    public let release: GitHubRelease
    public let preferredAsset: GitHubReleaseAsset?
    public let isUpdateAvailable: Bool

    public init(
        currentVersion: SemanticVersion,
        latestVersion: SemanticVersion,
        release: GitHubRelease,
        preferredAsset: GitHubReleaseAsset?,
        isUpdateAvailable: Bool
    ) {
        self.currentVersion = currentVersion
        self.latestVersion = latestVersion
        self.release = release
        self.preferredAsset = preferredAsset
        self.isUpdateAvailable = isUpdateAvailable
    }
}

public struct DownloadedUpdate: Equatable, Sendable {
    public let release: GitHubRelease
    public let asset: GitHubReleaseAsset
    public let localFileURL: URL
    public let sha256Hex: String
    public let checksumVerified: Bool

    public init(
        release: GitHubRelease,
        asset: GitHubReleaseAsset,
        localFileURL: URL,
        sha256Hex: String,
        checksumVerified: Bool
    ) {
        self.release = release
        self.asset = asset
        self.localFileURL = localFileURL
        self.sha256Hex = sha256Hex
        self.checksumVerified = checksumVerified
    }
}

public enum UpdateServiceError: LocalizedError, Sendable {
    case invalidRepository(String)
    case httpError(Int, String)
    case noReleaseFound
    case invalidVersionTag(String)
    case noCompatibleAsset
    case checksumMismatch(expected: String, actual: String)
    case downloadFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidRepository(let repo):
            return "Invalid GitHub repository format '\(repo)'. Expected 'owner/repo'."
        case .httpError(let code, let detail):
            return "GitHub API returned HTTP \(code): \(detail)"
        case .noReleaseFound:
            return "No published GitHub Releases were found for this repository yet."
        case .invalidVersionTag(let tag):
            return "Release tag '\(tag)' is not a valid semantic version."
        case .noCompatibleAsset:
            return "This GitHub Release does not contain a compatible macOS .zip or .dmg artifact."
        case .checksumMismatch(let expected, let actual):
            return "SHA-256 verification failed! Expected \(expected.prefix(12))..., got \(actual.prefix(12))...."
        case .downloadFailed(let reason):
            return "Download failed: \(reason)"
        }
    }
}

public protocol HTTPDataFetcher: Sendable {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionDataFetcher: HTTPDataFetcher {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UpdateServiceError.downloadFailed("Non-HTTP response received.")
        }
        return (data, http)
    }
}

/// Checks GitHub Releases for newer Teamora versions, downloads artifacts with progress,
/// and verifies SHA-256 digests against `SHA256SUMS.txt`.
public final class UpdateService: Sendable {
    private let fetcher: HTTPDataFetcher

    public init(fetcher: HTTPDataFetcher = URLSessionDataFetcher()) {
        self.fetcher = fetcher
    }

    public static func apiURL(for repository: String, includePrereleases: Bool) throws -> URL {
        let trimmed = repository.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: "/")
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else {
            throw UpdateServiceError.invalidRepository(repository)
        }
        let path = includePrereleases ? "releases?per_page=10" : "releases/latest"
        guard let url = URL(string: "https://api.github.com/repos/\(parts[0])/\(parts[1])/\(path)") else {
            throw UpdateServiceError.invalidRepository(repository)
        }
        return url
    }

    public func checkForUpdate(
        repository: String,
        currentVersionString: String,
        includePrereleases: Bool = false,
        hostArch: String = GitHubRelease.currentHostArch
    ) async throws -> UpdateCheckResult {
        let currentVersion = SemanticVersion(currentVersionString) ?? SemanticVersion(major: 0, minor: 0, patch: 0)
        let url = try Self.apiURL(for: repository, includePrereleases: includePrereleases)

        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Teamora/\(currentVersion.description)", forHTTPHeaderField: "User-Agent")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 20

        let (data, response) = try await fetcher.data(for: request)
        if response.statusCode == 404 {
            throw UpdateServiceError.noReleaseFound
        }
        guard (200..<300).contains(response.statusCode) else {
            let msg = String(data: data.prefix(240), encoding: .utf8) ?? HTTPURLResponse.localizedString(forStatusCode: response.statusCode)
            throw UpdateServiceError.httpError(response.statusCode, msg)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let release: GitHubRelease
        if includePrereleases {
            let releases = try decoder.decode([GitHubRelease].self, from: data)
            let eligible = releases
                .filter { !$0.draft && $0.semanticVersion != nil }
                .sorted { ($0.semanticVersion ?? SemanticVersion(major: 0, minor: 0, patch: 0)) > ($1.semanticVersion ?? SemanticVersion(major: 0, minor: 0, patch: 0)) }
            guard let top = eligible.first else {
                throw UpdateServiceError.noReleaseFound
            }
            release = top
        } else {
            release = try decoder.decode(GitHubRelease.self, from: data)
        }

        guard let latestVersion = release.semanticVersion else {
            throw UpdateServiceError.invalidVersionTag(release.tagName)
        }

        let asset = release.preferredMacOSAsset(hostArch: hostArch)
        return UpdateCheckResult(
            currentVersion: currentVersion,
            latestVersion: latestVersion,
            release: release,
            preferredAsset: asset,
            isUpdateAvailable: latestVersion > currentVersion
        )
    }

    /// Downloads the preferred release artifact to a cache folder, reports live progress,
    /// and validates SHA-256 against `SHA256SUMS.txt` when attached to the release.
    public func downloadUpdate(
        release: GitHubRelease,
        asset: GitHubReleaseAsset,
        destinationDirectory: URL? = nil,
        onProgress: @escaping @Sendable (Double, Int64, Int64) -> Void
    ) async throws -> DownloadedUpdate {
        let cacheDir = destinationDirectory ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("TeamoraUpdates", isDirectory: true)
            .appendingPathComponent(release.tagName, isDirectory: true)
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)

        let destinationURL = cacheDir.appendingPathComponent(asset.name)
        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try? FileManager.default.removeItem(at: destinationURL)
        }

        let delegate = ProgressDownloadDelegate(onProgress: onProgress)
        let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        var request = URLRequest(url: asset.browserDownloadURL)
        request.setValue("Teamora-Updater", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 300

        let downloadedTempURL = try await delegate.download(request: request, using: session)
        try FileManager.default.moveItem(at: downloadedTempURL, to: destinationURL)

        let actualSHA256 = try Self.sha256Hex(of: destinationURL)
        var verified = false

        if let checksumAsset = release.checksumAsset {
            var sumReq = URLRequest(url: checksumAsset.browserDownloadURL)
            sumReq.setValue("Teamora-Updater", forHTTPHeaderField: "User-Agent")
            sumReq.timeoutInterval = 20
            if let (sumData, sumResp) = try? await fetcher.data(for: sumReq),
               (200..<300).contains(sumResp.statusCode),
               let sumText = String(data: sumData, encoding: .utf8) {
                let map = ChecksumParser.parseSHA256Sums(sumText)
                if let expected = map[asset.name] {
                    if expected != actualSHA256 {
                        try? FileManager.default.removeItem(at: destinationURL)
                        throw UpdateServiceError.checksumMismatch(expected: expected, actual: actualSHA256)
                    }
                    verified = true
                }
            }
        }

        return DownloadedUpdate(
            release: release,
            asset: asset,
            localFileURL: destinationURL,
            sha256Hex: actualSHA256,
            checksumVerified: verified
        )
    }

    public static func sha256Hex(of fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 65_536) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

private final class ProgressDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let onProgress: @Sendable (Double, Int64, Int64) -> Void
    private var continuation: CheckedContinuation<URL, Error>?
    private var downloadedFileURL: URL?

    init(onProgress: @escaping @Sendable (Double, Int64, Int64) -> Void) {
        self.onProgress = onProgress
    }

    func download(request: URLRequest, using session: URLSession) async throws -> URL {
        try await withCheckedThrowingContinuation { cont in
            self.continuation = cont
            let task = session.downloadTask(with: request)
            task.resume()
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let fraction: Double
        if totalBytesExpectedToWrite > 0 {
            fraction = min(max(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite), 0.0), 1.0)
        } else {
            fraction = 0.0
        }
        onProgress(fraction, totalBytesWritten, totalBytesExpectedToWrite)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // Move out of URLSession's ephemeral location before this delegate method returns!
        let staging = FileManager.default.temporaryDirectory
            .appendingPathComponent("teamora-dl-\(UUID().uuidString)")
        do {
            try FileManager.default.copyItem(at: location, to: staging)
            self.downloadedFileURL = staging
        } catch {
            continuation?.resume(throwing: UpdateServiceError.downloadFailed(error.localizedDescription))
            continuation = nil
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            continuation?.resume(throwing: UpdateServiceError.downloadFailed(error.localizedDescription))
            continuation = nil
            return
        }
        if let http = task.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            continuation?.resume(throwing: UpdateServiceError.httpError(http.statusCode, "Failed downloading release artifact"))
            continuation = nil
            return
        }
        if let url = downloadedFileURL {
            onProgress(1.0, task.countOfBytesReceived, max(task.countOfBytesExpectedToReceive, task.countOfBytesReceived))
            continuation?.resume(returning: url)
            continuation = nil
        } else {
            continuation?.resume(throwing: UpdateServiceError.downloadFailed("Download finished without a file."))
            continuation = nil
        }
    }
}
