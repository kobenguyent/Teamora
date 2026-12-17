import Foundation

public enum URLNavigationDecision: Equatable, Sendable {
    case allowInApp
    case openPopout
    case openExternalBrowser
}

/// Classifies Microsoft Teams, Entra ID / corporate SSO, SharePoint/Loop embeds,
/// meeting deep links, and external URLs so authentication and Teams features
/// work seamlessly inside WebKit while third-party links open cleanly in the user's browser.
public enum TeamsURLPolicy {

    /// Core Microsoft Teams, identity/SSO, and first-party collaborative domains.
    public static let defaultInAppHostSuffixes: [String] = [
        // Microsoft Teams (v2, Classic, Personal, Gov)
        "teams.cloud.microsoft",
        "teams.microsoft.com",
        "teams.live.com",
        "teams.microsoft.us",
        "teams.cdn.office.net",
        "statics.teams.cdn.office.net",
        // Microsoft Identity / Entra ID / Auth / MFA
        "login.microsoftonline.com",
        "login.microsoft.com",
        "login.live.com",
        "login.windows.net",
        "account.live.com",
        "account.microsoft.com",
        "myaccount.microsoft.com",
        "mysignins.microsoft.com",
        "autologon.microsoftazuread-sso.com",
        "aadcdn.msauth.net",
        "aadcdn.msftauth.net",
        "msftauth.net",
        "msauth.net",
        "microsoftonline-p.com",
        "microsoftonline.us",
        "secure.aadcdn.microsoftonline-p.com",
        // Microsoft 365 Apps Embedded in Teams (Loop, Whiteboard, Planner, Forms, SharePoint, OneDrive, Stream)
        "cloud.microsoft",
        "office.com",
        "office365.com",
        "microsoft365.com",
        "sharepoint.com",
        "sharepoint-df.com",
        "sharepointonline.com",
        "onedrive.live.com",
        "onedrive.com",
        "onenote.com",
        "loop.microsoft.com",
        "whiteboard.microsoft.com",
        "tasks.office.com",
        "planner.cloud.microsoft",
        "forms.office.com",
        "stream.microsoft.com",
        "powerapps.com",
        "powerbi.com",
        "dynamics.com",
        "skype.com",
        "sfbassets.com",
        "msedge.net",
        "msecnd.net",
        // Enterprise SSO Identity Providers (so corporate MFA / SAML / OIDC flows never break!)
        "okta.com",
        "oktapreview.com",
        "okta-emea.com",
        "duosecurity.com",
        "pingidentity.com",
        "pingone.com",
        "onelogin.com",
        "auth0.com",
        "jumpcloud.com",
        "cloudflareaccess.com",
        "google.com",
        "accounts.google.com",
        "id.apple.com"
    ]

    /// Origins trusted for automatic camera/microphone/screen WebRTC media capture prompts.
    public static let trustedMediaHostSuffixes: [String] = [
        "teams.cloud.microsoft",
        "teams.microsoft.com",
        "teams.live.com",
        "teams.microsoft.us",
        "cloud.microsoft",
        "skype.com"
    ]

    public static func hostMatches(_ host: String, suffix: String) -> Bool {
        let h = host.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let s = suffix.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !h.isEmpty, !s.isEmpty else { return false }
        return h == s || h.hasSuffix("." + s)
    }

    public static func isTrustedMediaOrigin(host: String, additionalDomains: [String] = []) -> Bool {
        let all = trustedMediaHostSuffixes + additionalDomains
        return all.contains { hostMatches(host, suffix: $0) }
    }

    public static func isInAppHost(_ host: String, additionalDomains: [String] = []) -> Bool {
        let lower = host.lowercased()
        // Common corporate ADFS / SSO host naming conventions
        if lower.hasPrefix("sts.") || lower.hasPrefix("adfs.") || lower.hasPrefix("sso.") || lower.hasPrefix("idp.") || lower.hasPrefix("login.") || lower.hasPrefix("auth.") {
            return true
        }
        let all = defaultInAppHostSuffixes + additionalDomains
        return all.contains { hostMatches(lower, suffix: $0) }
    }

    public static func classifyNavigation(
        url: URL,
        isNewWindow: Bool,
        openExternalInBrowser: Bool,
        additionalDomains: [String] = []
    ) -> URLNavigationDecision {
        guard let scheme = url.scheme?.lowercased() else {
            return .allowInApp
        }

        // Special internal web schemes always stay in WebView
        if scheme == "about" || scheme == "blob" || scheme == "data" || scheme == "javascript" {
            return .allowInApp
        }

        // Non-HTTP external schemes (mailto:, tel:, slack:, zoommtg:, etc.)
        if scheme != "http" && scheme != "https" {
            return .openExternalBrowser
        }

        guard let host = url.host?.lowercased(), !host.isEmpty else {
            return .allowInApp
        }

        // Microsoft Safe Links wrapper — unwrap destination to decide properly
        if host.hasSuffix("safelinks.protection.outlook.com"),
           let unwrapped = unwrapSafeLink(url) {
            return classifyNavigation(
                url: unwrapped,
                isNewWindow: isNewWindow,
                openExternalInBrowser: openExternalInBrowser,
                additionalDomains: additionalDomains
            )
        }

        let inApp = isInAppHost(host, additionalDomains: additionalDomains)
        if inApp {
            return isNewWindow ? .openPopout : .allowInApp
        }

        if openExternalInBrowser {
            return .openExternalBrowser
        }
        return isNewWindow ? .openPopout : .allowInApp
    }

    public static func unwrapSafeLink(_ url: URL) -> URL? {
        guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let raw = comps.queryItems?.first(where: { $0.name.lowercased() == "url" })?.value,
              let target = URL(string: raw) else {
            return nil
        }
        return target
    }

    /// Normalizes `msteams://`, `teamora://`, or pasted Teams meeting/chat links into a web URL loadable by Teams.
    public static func normalizeDeepLink(_ rawInput: String, preferredEndpoint: TeamsEndpoint = .workV2) -> URL? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Handle msteams:// or msteams:/l/...
        if trimmed.lowercased().hasPrefix("msteams:") {
            let stripped = trimmed.dropFirst("msteams:".count)
            let cleanedPath: String
            if stripped.hasPrefix("//") {
                let afterSlashes = String(stripped.dropFirst(2))
                if afterSlashes.lowercased().hasPrefix("teams.microsoft.com")
                    || afterSlashes.lowercased().hasPrefix("teams.cloud.microsoft")
                    || afterSlashes.lowercased().hasPrefix("teams.live.com") {
                    return URL(string: "https://" + afterSlashes)
                }
                cleanedPath = afterSlashes.hasPrefix("/") ? afterSlashes : "/" + afterSlashes
            } else {
                cleanedPath = stripped.hasPrefix("/") ? String(stripped) : "/" + String(stripped)
            }
            let base = preferredEndpoint == .personal ? "https://teams.live.com" : "https://teams.microsoft.com"
            return URL(string: base + cleanedPath)
        }

        // Handle teamora://open?url=...
        if trimmed.lowercased().hasPrefix("teamora://"),
           let comps = URLComponents(string: trimmed),
           let targetParam = comps.queryItems?.first(where: { $0.name == "url" })?.value {
            return normalizeDeepLink(targetParam, preferredEndpoint: preferredEndpoint)
        }

        // Standard HTTPS meeting/chat/channel link
        if let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), (scheme == "https" || scheme == "http") {
            return url
        }

        // Bare domain without scheme (e.g. "teams.microsoft.com/l/meetup-join/...")
        if trimmed.contains(".") && !trimmed.contains(" ") {
            return URL(string: "https://" + trimmed)
        }

        return nil
    }
}

/// Resolves a modern desktop Safari User-Agent matching the installed macOS Safari version
/// so Microsoft Teams never triggers an "Unsupported Browser" screen inside WKWebView.
public enum SafariUserAgentResolver {
    public static let fallbackSafariVersion = "18.3"

    public static func resolve(customOverride: String = "", safariPlistPath: String = "/Applications/Safari.app/Contents/Info.plist") -> String {
        let trimmedOverride = customOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedOverride.isEmpty {
            return trimmedOverride
        }
        let version = detectInstalledSafariVersion(plistPath: safariPlistPath) ?? fallbackSafariVersion
        return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(version) Safari/605.1.15"
    }

    public static func detectInstalledSafariVersion(plistPath: String = "/Applications/Safari.app/Contents/Info.plist") -> String? {
        guard let dict = NSDictionary(contentsOfFile: plistPath) as? [String: Any],
              let version = dict["CFBundleShortVersionString"] as? String,
              !version.isEmpty else {
            return nil
        }
        return version
    }
}
