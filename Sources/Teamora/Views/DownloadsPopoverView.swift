import AppKit
import SwiftUI
import TeamoraCore

struct DownloadsPopoverView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label("Downloads", systemImage: "arrow.down.circle.fill")
                    .font(.headline)
                Spacer()
                if !appState.downloads.isEmpty {
                    Button("Clear") {
                        appState.clearCompletedDownloads()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
                Button {
                    let folder = URL(fileURLWithPath: appState.settings.downloadsDirectoryPath, isDirectory: true)
                    NSWorkspace.shared.open(folder)
                } label: {
                    Image(systemName: "folder")
                }
                .buttonStyle(.borderless)
                .help("Open Downloads Folder")
            }
            .padding(12)

            Divider()

            if appState.downloads.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray")
                        .font(.system(size: 26))
                        .foregroundStyle(.secondary)
                    Text("No Teams downloads yet")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("Files downloaded from chats, channels, or SharePoint appear here.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(28)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(appState.downloads) { item in
                            DownloadRow(record: item)
                        }
                    }
                    .padding(10)
                }
                .frame(maxHeight: 300)
            }
        }
        .frame(width: 340)
    }
}

private struct DownloadRow: View {
    let record: DownloadRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: iconName)
                    .foregroundStyle(iconColor)
                    .font(.system(size: 14))

                VStack(alignment: .leading, spacing: 2) {
                    Text(record.filename)
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if record.status == .completed, let url = record.destinationURL {
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Image(systemName: "arrow.up.forward.square")
                    }
                    .buttonStyle(.borderless)
                    .help("Open File")

                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .buttonStyle(.borderless)
                    .help("Reveal in Finder")
                }
            }

            if record.status == .inProgress {
                ProgressView(value: record.fractionCompleted)
                    .progressViewStyle(.linear)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.secondary.opacity(0.08)))
    }

    private var iconName: String {
        switch record.status {
        case .inProgress: return "arrow.down.circle"
        case .completed: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        case .cancelled: return "xmark.circle.fill"
        }
    }

    private var iconColor: Color {
        switch record.status {
        case .inProgress: return .accentColor
        case .completed: return .green
        case .failed: return .red
        case .cancelled: return .secondary
        }
    }

    private var subtitle: String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        switch record.status {
        case .inProgress:
            if record.totalBytes > 0 {
                return "\(formatter.string(fromByteCount: record.receivedBytes)) / \(formatter.string(fromByteCount: record.totalBytes))"
            }
            return "\(formatter.string(fromByteCount: record.receivedBytes)) downloaded…"
        case .completed:
            return record.totalBytes > 0 ? "Completed • \(formatter.string(fromByteCount: record.totalBytes))" : "Completed"
        case .failed:
            return record.errorMessage ?? "Download failed"
        case .cancelled:
            return "Cancelled"
        }
    }
}
