import AppKit
import SwiftUI
import TeamoraCore

struct AboutSheetView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    private var repoURL: URL? {
        URL(string: "https://github.com/\(appState.settings.githubRepository)")
    }

    private var docsURL: URL? {
        let parts = appState.settings.githubRepository.split(separator: "/")
        guard parts.count == 2 else { return nil }
        return URL(string: "https://\(parts[0]).github.io/\(parts[1])/")
    }

    var body: some View {
        VStack(spacing: 18) {
            // App Hero
            VStack(spacing: 10) {
                if let appIcon = NSApp.applicationIconImage {
                    Image(nsImage: appIcon)
                        .resizable()
                        .frame(width: 76, height: 76)
                        .shadow(color: .black.opacity(0.22), radius: 10, y: 5)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(TeamoraTheme.brandGradient)
                            .frame(width: 72, height: 72)
                        Image(systemName: "bubble.left.and.bubble.right.fill")
                            .font(.system(size: 30))
                            .foregroundStyle(.white)
                    }
                }

                VStack(spacing: 3) {
                    Text("Teamora")
                        .font(.title2.weight(.bold))
                    Text("Version \(appState.currentVersionString) (Build \(appState.currentBuildString))")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    Text("Native macOS SwiftUI + AppKit + WebKit client for Microsoft Teams")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }

            // Prominent Independence & Non-Affiliation Disclaimer
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(TeamoraTheme.brandPrimary)
                    Text(TeamoraLegalNotice.headline)
                        .font(.subheadline.weight(.semibold))
                }

                Text(TeamoraLegalNotice.fullDisclaimer)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)

                Text(TeamoraLegalNotice.trademarkNotice)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(TeamoraTheme.brandPrimary.opacity(0.08))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(TeamoraTheme.brandPrimary.opacity(0.22), lineWidth: 1)
                    )
            )

            // Action Links
            HStack(spacing: 10) {
                if let repoURL {
                    Link(destination: repoURL) {
                        Label("GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                    .buttonStyle(.bordered)
                }
                if let docsURL {
                    Link(destination: docsURL) {
                        Label("Docs", systemImage: "book")
                    }
                    .buttonStyle(.bordered)
                }
                Button("Check for Updates…") {
                    dismiss()
                    Task { await appState.checkForUpdates(userInitiated: true) }
                }
                .buttonStyle(.bordered)

                Spacer()

                Button("Close") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }

            Text("MIT License • Open Source • Built for macOS 14+")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(22)
        .frame(width: 500)
    }
}
