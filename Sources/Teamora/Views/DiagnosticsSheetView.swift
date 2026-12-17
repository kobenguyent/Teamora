import SwiftUI
import TeamoraCore

struct DiagnosticsSheetView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(TeamoraTheme.brandGradient)
                        .frame(width: 42, height: 42)
                    Image(systemName: "checkmark.shield.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Calls, Media & System Permissions")
                        .font(.title3.weight(.semibold))
                    Text("Verify macOS privacy grants for Teams audio, video, screen sharing, and notifications.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(spacing: 10) {
                PermissionRow(
                    title: "Camera",
                    subtitle: "Required for Teams video calls and meetings",
                    icon: "video.fill",
                    status: appState.permissions.camera,
                    onRequest: {
                        Task {
                            _ = await appState.permissionService.requestCamera()
                            await appState.refreshPermissions()
                        }
                    },
                    onOpenSettings: {
                        appState.permissionService.openSystemSettings(.camera)
                    }
                )

                PermissionRow(
                    title: "Microphone",
                    subtitle: "Required for Teams voice & meeting audio",
                    icon: "mic.fill",
                    status: appState.permissions.microphone,
                    onRequest: {
                        Task {
                            _ = await appState.permissionService.requestMicrophone()
                            await appState.refreshPermissions()
                        }
                    },
                    onOpenSettings: {
                        appState.permissionService.openSystemSettings(.microphone)
                    }
                )

                PermissionRow(
                    title: "Screen Recording",
                    subtitle: "Required for presenting your screen or app window in meetings",
                    icon: "rectangle.inset.filled.and.person.filled",
                    status: appState.permissions.screenRecording,
                    onRequest: {
                        _ = appState.permissionService.requestScreenRecording()
                        Task { await appState.refreshPermissions() }
                    },
                    onOpenSettings: {
                        appState.permissionService.openSystemSettings(.screenRecording)
                    }
                )

                PermissionRow(
                    title: "Notifications",
                    subtitle: "Native macOS banners for chats, @mentions, and incoming calls",
                    icon: "bell.badge.fill",
                    status: appState.permissions.notifications,
                    onRequest: {
                        Task {
                            _ = await appState.notificationManager.requestAuthorization()
                            await appState.refreshPermissions()
                        }
                    },
                    onOpenSettings: {
                        appState.permissionService.openSystemSettings(.notifications)
                    }
                )
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("WebKit Engine Profile")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(SafariUserAgentResolver.resolve(customOverride: appState.settings.customUserAgent))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.08)))
            }

            HStack {
                Text("Tip: Run `make cert` before `make install` so macOS remembers these grants across local rebuilds without an Apple Developer account.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Refresh") {
                    Task { await appState.refreshPermissions() }
                }
                Button("Done") { dismiss() }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 560)
        .task {
            await appState.refreshPermissions()
        }
    }
}

private struct PermissionRow: View {
    let title: String
    let subtitle: String
    let icon: String
    let status: HardwarePermissionStatus
    let onRequest: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16))
                .foregroundStyle(TeamoraTheme.brandPrimary)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text(status.rawValue)
                .font(.caption.weight(.semibold))
                .foregroundStyle(statusColor)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(statusColor.opacity(0.14)))

            if status == .notDetermined {
                Button("Allow", action: onRequest)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            } else if status == .denied {
                Button("Settings", action: onOpenSettings)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            } else {
                Button {
                    onOpenSettings()
                } label: {
                    Image(systemName: "arrow.up.right.square")
                }
                .buttonStyle(.borderless)
                .help("Open in macOS System Settings")
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.secondary.opacity(0.07)))
    }

    private var statusColor: Color {
        switch status {
        case .granted: return .green
        case .denied: return .red
        case .notDetermined: return .orange
        case .unavailable: return .secondary
        }
    }
}
