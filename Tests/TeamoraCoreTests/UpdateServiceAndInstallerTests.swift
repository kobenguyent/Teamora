import Foundation
import TeamoraCore
import XCTest

private struct MockHTTPFetcher: HTTPDataFetcher {
    let statusCode: Int
    let payload: Data

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let resp = HTTPURLResponse(
            url: request.url!,
            statusCode: statusCode,
            httpVersion: nil,
            headerFields: nil
        )!
        return (payload, resp)
    }
}

final class UpdateServiceAndInstallerTests: XCTestCase {

    func testSemanticVersionParsingAndComparison() {
        let v1 = SemanticVersion("v1.0.0")!
        let v11 = SemanticVersion("1.1.0")!
        let v11Beta = SemanticVersion("v1.1.0-beta.1")!
        let v11Beta2 = SemanticVersion("v1.1.0-beta.2")!
        let v2 = SemanticVersion("2.0")!

        XCTAssertTrue(v1 < v11Beta)
        XCTAssertTrue(v11Beta < v11Beta2)
        XCTAssertTrue(v11Beta2 < v11)
        XCTAssertTrue(v11 < v2)
        XCTAssertNil(SemanticVersion("not-a-version"))
    }

    func testPreferredMacOSAssetSelection() {
        let release = GitHubRelease(
            id: 1,
            tagName: "v1.4.0",
            htmlURL: URL(string: "https://github.com/kobenguyent/Teamora/releases/tag/v1.4.0")!,
            assets: [
                GitHubReleaseAsset(id: 1, name: "SHA256SUMS.txt", size: 256, browserDownloadURL: URL(string: "https://example.com/SHA256SUMS.txt")!),
                GitHubReleaseAsset(id: 2, name: "Teamora-1.4.0-macOS-x86_64.zip", size: 15_000_000, browserDownloadURL: URL(string: "https://example.com/x86.zip")!),
                GitHubReleaseAsset(id: 3, name: "Teamora-1.4.0-macOS-universal.dmg", size: 16_000_000, browserDownloadURL: URL(string: "https://example.com/uni.dmg")!),
                GitHubReleaseAsset(id: 4, name: "Teamora-1.4.0-macOS-universal.zip", size: 15_500_000, browserDownloadURL: URL(string: "https://example.com/uni.zip")!)
            ]
        )

        XCTAssertEqual(release.preferredMacOSAsset(hostArch: "arm64")?.name, "Teamora-1.4.0-macOS-universal.zip")
        XCTAssertEqual(release.checksumAsset?.name, "SHA256SUMS.txt")
    }

    func testChecksumParsingAndSHA256() throws {
        let sample = """
        e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855  Teamora-1.2.0-macOS-universal.zip
        0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef *./Teamora-1.2.0-macOS-universal.dmg
        """
        let map = ChecksumParser.parseSHA256Sums(sample)
        XCTAssertEqual(map["Teamora-1.2.0-macOS-universal.zip"], "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(map["Teamora-1.2.0-macOS-universal.dmg"], "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef")

        // Verify empty file SHA-256 matches canonical empty digest
        let emptyFile = FileManager.default.temporaryDirectory.appendingPathComponent("teamora-empty-\(UUID().uuidString)")
        FileManager.default.createFile(atPath: emptyFile.path, contents: Data())
        defer { try? FileManager.default.removeItem(at: emptyFile) }
        XCTAssertEqual(try UpdateService.sha256Hex(of: emptyFile), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    }

    func testUpdateServiceDetectsNewerRelease() async throws {
        let json = """
        {
          "id": 42,
          "tag_name": "v1.3.0",
          "name": "Teamora v1.3.0",
          "body": "### Highlights\\n- Multi-tenant memory saver",
          "html_url": "https://github.com/kobenguyent/Teamora/releases/tag/v1.3.0",
          "draft": false,
          "prerelease": false,
          "assets": [
            {
              "id": 9,
              "name": "Teamora-1.3.0-macOS-universal.zip",
              "size": 12345678,
              "browser_download_url": "https://github.com/kobenguyent/Teamora/releases/download/v1.3.0/Teamora-1.3.0-macOS-universal.zip"
            }
          ]
        }
        """.data(using: .utf8)!

        let service = UpdateService(fetcher: MockHTTPFetcher(statusCode: 200, payload: json))
        let result = try await service.checkForUpdate(
            repository: "kobenguyent/Teamora",
            currentVersionString: "1.0.0",
            includePrereleases: false,
            hostArch: "arm64"
        )
        XCTAssertTrue(result.isUpdateAvailable)
        XCTAssertEqual(result.latestVersion, SemanticVersion("1.3.0"))
        XCTAssertEqual(result.preferredAsset?.name, "Teamora-1.3.0-macOS-universal.zip")
    }

    func testUpdateInstallerGeneratesZipAndDmgScripts() throws {
        let zipPlan = UpdateInstallPlan(
            downloadedAssetURL: URL(fileURLWithPath: "/tmp/Teamora-1.3.0-macOS-universal.zip"),
            currentPID: 99999,
            mode: .replaceAndRelaunch(targetAppURL: URL(fileURLWithPath: "/Applications/Teamora.app"))
        )
        let zipScript = try UpdateInstaller.buildInstallScript(plan: zipPlan, selfScriptPath: "/tmp/helper.sh")
        XCTAssertTrue(zipScript.contains("PID=99999"))
        XCTAssertTrue(zipScript.contains("ditto -xk"))
        XCTAssertTrue(zipScript.contains("/Applications/Teamora.app"))
        XCTAssertTrue(zipScript.contains("open -n \"$TARGET_APP\""))

        let dmgPlan = UpdateInstallPlan(
            downloadedAssetURL: URL(fileURLWithPath: "/tmp/Teamora-1.3.0-macOS-universal.dmg"),
            currentPID: 88888,
            mode: .replaceAndRelaunch(targetAppURL: URL(fileURLWithPath: "/Applications/Teamora.app"))
        )
        let dmgScript = try UpdateInstaller.buildInstallScript(plan: dmgPlan, selfScriptPath: "/tmp/helper.sh")
        XCTAssertTrue(dmgScript.contains("hdiutil attach"))
        XCTAssertTrue(dmgScript.contains("hdiutil detach"))

        let unsupportedPlan = UpdateInstallPlan(
            downloadedAssetURL: URL(fileURLWithPath: "/tmp/Teamora.tar.gz"),
            mode: .openArtifactAndQuit
        )
        XCTAssertThrowsError(try UpdateInstaller.buildInstallScript(plan: unsupportedPlan, selfScriptPath: "/tmp/helper.sh"))
    }
}
