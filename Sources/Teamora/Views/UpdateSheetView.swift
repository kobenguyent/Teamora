import AppKit
import SwiftUI
import TeamoraCore

struct UpdateSheetView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Header
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(TeamoraTheme.brandGradient)
                        .frame(width: 48, height: 48)
                    Image(systemName: "arrow.down.app.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Teamora Software Update")
                        .font(.title3.weight(.bold))
                    Text("Current version: v\(appState.currentVersionString) (build \(appState.currentBuildString)) • \(appState.settings.githubRepository)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Divider()

            contentBody

            Divider()

            footerButtons
        }
        .padding(22)
        .frame(width: 540)
    }

    @ViewBuilder
    private var contentBody: some View {
        switch appState.updateState {
        case .idle:
            VStack(alignment: .leading, spacing: 8) {
                Text("Check GitHub Releases for the latest native macOS build of Teamora.")
                    .font(.subheadline)
                Text("Once downloaded and verified with SHA-256, Teamora cleanly closes itself, swaps in the updated app bundle, and relaunches automatically.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 8)

        case .checking:
            HStack(spacing: 12) {
                ProgressView()
                    .controlSize(.small)
                Text("Checking GitHub Releases for \(appState.settings.githubRepository)…")
                    .font(.subheadline)
            }
            .padding(.vertical, 16)

        case .upToDate(let current, let checkedAt):
            HStack(spacing: 12) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Teamora is up to date!")
                        .font(.headline)
                    Text("Version v\(current) is the newest published release. Checked \(checkedAt.formatted(date: .omitted, time: .shortened)).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 12)

        case .available(let result):
            releaseDetailsBlock(result: result)

        case .downloading(let result, let progress, let received, let total):
            VStack(alignment: .leading, spacing: 12) {
                releaseHeaderPills(result: result)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Downloading \(result.preferredAsset?.name ?? "update")…")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Text("\(Int((progress * 100).rounded()))%")
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                    }
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                    Text(formatBytesProgress(received: received, total: total))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.08)))
            }

        case .readyToInstall(let result, let downloaded):
            VStack(alignment: .leading, spacing: 12) {
                releaseHeaderPills(result: result)

                HStack(spacing: 10) {
                    Image(systemName: downloaded.checksumVerified ? "checkmark.shield.fill" : "checkmark.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Update Ready to Install")
                            .font(.subheadline.weight(.semibold))
                        Text(downloaded.checksumVerified
                             ? "SHA-256 verified (\(downloaded.sha256Hex.prefix(12))…). Teamora will close, replace the app, and relaunch."
                             : "Downloaded \(downloaded.asset.name). Teamora will close, replace the app, and relaunch.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.green.opacity(0.10)))
            }

        case .installing(let version):
            HStack(spacing: 12) {
                ProgressView()
                Text("Closing Teamora and installing \(version)…")
                    .font(.subheadline.weight(.medium))
            }
            .padding(.vertical, 16)

        case .error(let message):
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Update Check / Download Error")
                        .font(.headline)
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.10)))
        }
    }

    @ViewBuilder
    private func releaseHeaderPills(result: UpdateCheckResult) -> some View {
        HStack(spacing: 8) {
            Text("v\(result.currentVersion.description)")
                .font(.caption.monospaced().weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.secondary.opacity(0.14)))

            Image(systemName: "arrow.right")
                .font(.caption)
                .foregroundStyle(.secondary)

            Text("v\(result.latestVersion.description)")
                .font(.caption.monospaced().weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(Capsule().fill(TeamoraTheme.brandGradient))

            if let asset = result.preferredAsset {
                Spacer()
                Text(ByteCountFormatter.string(fromByteCount: asset.size, countStyle: .file))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func releaseDetailsBlock(result: UpdateCheckResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            releaseHeaderPills(result: result)

            Text(result.release.displayTitle)
                .font(.headline)

            ScrollView {
                Text(result.release.body?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                     ? result.release.body!
                     : "No release notes provided for this release.")
                    .font(.system(size: 12.5))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 190)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.07)))
        }
    }

    @ViewBuilder
    private var footerButtons: some View {
        HStack {
            switch appState.updateState {
            case .available(let result):
                Button("Skip Version") {
                    appState.skipUpdateVersion(result.release.tagName)
                }
                Button("View on GitHub") {
                    NSWorkspace.shared.open(result.release.htmlURL)
                }
                Spacer()
                Button("Later") { dismiss() }
                Button("Download Update") {
                    Task { await appState.downloadAvailableUpdate() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(result.preferredAsset == nil)

            case .readyToInstall(let result, _):
                Button("View on GitHub") {
                    NSWorkspace.shared.open(result.release.htmlURL)
                }
                Spacer()
                Button("Later") { dismiss() }
                Button("Quit & Install Update") {
                    appState.installDownloadedUpdateAndQuit()
                }
                .buttonStyle(.borderedProminent)

            case .downloading:
                Spacer()
                Button("Hide") { dismiss() }

            case .checking:
                Spacer()
                Button("Close") { dismiss() }

            case .installing:
                Spacer()
                Button("Quit Now") {
                    appState.requestTerminate(forceFallbackForUpdate: true)
                }
                .buttonStyle(.borderedProminent)

            case .idle, .upToDate, .error:
                Button("Check Now") {
                    Task { await appState.checkForUpdates(userInitiated: true) }
                }
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    private func formatBytesProgress(received: Int64, total: Int64) -> String {
        let fmt = ByteCountFormatter()
        fmt.countStyle = .file
        if total > 0 {
            return "\(fmt.string(fromByteCount: received)) of \(fmt.string(fromByteCount: total))"
        }
        return "\(fmt.string(fromByteCount: received)) downloaded"
    }
}
