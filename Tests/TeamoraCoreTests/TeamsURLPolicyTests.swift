import Foundation
import TeamoraCore
import XCTest

final class TeamsURLPolicyTests: XCTestCase {

    func testInAppTeamsAndSSODomains() {
        let inAppURLs = [
            "https://teams.cloud.microsoft",
            "https://teams.microsoft.com/v2/",
            "https://teams.live.com/v2/",
            "https://login.microsoftonline.com/common/oauth2/v2.0/authorize",
            "https://company.okta.com/app/office365/sso",
            "https://api-1234.duosecurity.com/frame/v4/auth",
            "https://sts.enterprise.local/adfs/ls",
            "https://contoso.sharepoint.com/sites/eng",
            "https://loop.microsoft.com/p/123"
        ]

        for raw in inAppURLs {
            let url = URL(string: raw)!
            XCTAssertEqual(
                TeamsURLPolicy.classifyNavigation(url: url, isNewWindow: false, openExternalInBrowser: true),
                .allowInApp,
                "Expected in-app for \(raw)"
            )
            XCTAssertEqual(
                TeamsURLPolicy.classifyNavigation(url: url, isNewWindow: true, openExternalInBrowser: true),
                .openPopout,
                "Expected pop-out window for new-window Teams/SSO URL \(raw)"
            )
        }
    }

    func testExternalDomainsOpenInDefaultBrowser() {
        let externalURL = URL(string: "https://github.com/kobenguyent/Teamora")!
        XCTAssertEqual(
            TeamsURLPolicy.classifyNavigation(url: externalURL, isNewWindow: true, openExternalInBrowser: true),
            .openExternalBrowser
        )
        XCTAssertEqual(
            TeamsURLPolicy.classifyNavigation(url: externalURL, isNewWindow: false, openExternalInBrowser: true),
            .openExternalBrowser
        )
        // When user adds custom domain to allowlist, keep it in-app
        XCTAssertEqual(
            TeamsURLPolicy.classifyNavigation(
                url: externalURL,
                isNewWindow: false,
                openExternalInBrowser: true,
                additionalDomains: ["github.com"]
            ),
            .allowInApp
        )
    }

    func testSafeLinksUnwrapping() {
        let wrapped = URL(string: "https://nam12.safelinks.protection.outlook.com/?url=https%3A%2F%2Fexample.org%2Fdocs&data=abc")!
        XCTAssertEqual(TeamsURLPolicy.unwrapSafeLink(wrapped)?.absoluteString, "https://example.org/docs")
        XCTAssertEqual(
            TeamsURLPolicy.classifyNavigation(url: wrapped, isNewWindow: true, openExternalInBrowser: true),
            .openExternalBrowser
        )

        let wrappedTeams = URL(string: "https://nam12.safelinks.protection.outlook.com/?url=https%3A%2F%2Fteams.cloud.microsoft%2Fl%2Fmeetup-join%2F123")!
        XCTAssertEqual(
            TeamsURLPolicy.classifyNavigation(url: wrappedTeams, isNewWindow: false, openExternalInBrowser: true),
            .allowInApp
        )
    }

    func testDeepLinkNormalization() {
        let fromMsTeams = TeamsURLPolicy.normalizeDeepLink("msteams:/l/meetup-join/19%3ameeting_abc/0")
        XCTAssertEqual(fromMsTeams?.absoluteString, "https://teams.microsoft.com/l/meetup-join/19%3ameeting_abc/0")

        let fromMsTeamsHost = TeamsURLPolicy.normalizeDeepLink("msteams://teams.cloud.microsoft/l/chat/0/0?users=a@b.com")
        XCTAssertEqual(fromMsTeamsHost?.absoluteString, "https://teams.cloud.microsoft/l/chat/0/0?users=a@b.com")

        let fromTeamora = TeamsURLPolicy.normalizeDeepLink("teamora://open?url=https%3A%2F%2Fteams.microsoft.com%2Fl%2Fmeetup-join%2Fxyz")
        XCTAssertEqual(fromTeamora?.absoluteString, "https://teams.microsoft.com/l/meetup-join/xyz")

        let fromBareDomain = TeamsURLPolicy.normalizeDeepLink("teams.cloud.microsoft/v2/")
        XCTAssertEqual(fromBareDomain?.absoluteString, "https://teams.cloud.microsoft/v2/")

        XCTAssertNil(TeamsURLPolicy.normalizeDeepLink("   "))
    }

    func testTrustedMediaOriginsAndSafariUA() {
        XCTAssertTrue(TeamsURLPolicy.isTrustedMediaOrigin(host: "teams.cloud.microsoft"))
        XCTAssertTrue(TeamsURLPolicy.isTrustedMediaOrigin(host: "teams.microsoft.com"))
        XCTAssertTrue(TeamsURLPolicy.isTrustedMediaOrigin(host: "teams.live.com"))
        XCTAssertFalse(TeamsURLPolicy.isTrustedMediaOrigin(host: "evil.example.com"))

        let resolved = SafariUserAgentResolver.resolve(customOverride: "")
        XCTAssertTrue(resolved.contains("AppleWebKit/605.1.15"))
        XCTAssertTrue(resolved.contains("Safari/605.1.15"))

        let custom = SafariUserAgentResolver.resolve(customOverride: "CustomAgent/1.0")
        XCTAssertEqual(custom, "CustomAgent/1.0")
    }
}
