import SwiftUI
import TeamoraCore

struct WorkspaceSidebarView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(spacing: 12) {
            // App monogram header
            VStack(spacing: 4) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(TeamoraTheme.brandGradient)
                        .frame(width: 38, height: 38)
                        .shadow(color: TeamoraTheme.brandPrimary.opacity(0.35), radius: 6, y: 2)
                    Image(systemName: "bubble.left.and.bubble.right.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                }
                Text("Teamora")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 10)

            Divider()
                .padding(.horizontal, 10)

            // Isolated Multi-Tenant Workspaces
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 10) {
                    ForEach(Array(appState.workspaces.enumerated()), id: \.element.id) { index, workspace in
                        WorkspaceRailButton(
                            workspace: workspace,
                            session: appState.sessions[workspace.id],
                            isActive: workspace.id == appState.activeWorkspaceID,
                            shortcutIndex: index < 9 ? index + 1 : nil
                        )
                    }

                    Button {
                        appState.showingAddWorkspaceSheet = true
                    } label: {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                                .frame(width: 40, height: 40)
                            Image(systemName: "plus")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .help("Add Microsoft Teams Workspace (Isolated Tenant)")
                }
                .padding(.vertical, 2)
            }

            Spacer(minLength: 8)

            Divider()
                .padding(.horizontal, 10)

            // Bottom utility rail
            VStack(spacing: 10) {
                // Join Meeting Link
                SidebarIconButton(
                    systemName: "video.badge.plus",
                    help: "Join Meeting Link (⇧⌘J)",
                    isHighlighted: false
                ) {
                    appState.showingJoinMeetingSheet = true
                }

                // Hardware & Permissions Diagnostics
                SidebarIconButton(
                    systemName: "checkmark.shield",
                    help: "Camera, Mic & Screen Permissions",
                    isHighlighted: false
                ) {
                    appState.showingDiagnosticsSheet = true
                    Task { await appState.refreshPermissions() }
                }

                // Auto-Update Status Button
                Button {
                    appState.showingUpdateSheet = true
                    if case .idle = appState.updateState {
                        Task { await appState.checkForUpdates(userInitiated: true) }
                    }
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: appState.updateState.hasAvailableUpdate ? "arrow.down.circle.fill" : "arrow.triangle.2.circlepath")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(appState.updateState.hasAvailableUpdate ? Color.accentColor : Color.secondary)
                            .frame(width: 34, height: 34)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(appState.updateState.hasAvailableUpdate ? Color.accentColor.opacity(0.14) : Color.clear)
                            )

                        if appState.updateState.hasAvailableUpdate {
                            Circle()
                                .fill(TeamoraTheme.callActive)
                                .frame(width: 8, height: 8)
                                .offset(x: -2, y: 2)
                        }
                    }
                }
                .buttonStyle(.plain)
                .help(appState.updateState.hasAvailableUpdate ? "Update Available — Click to Install" : "Check for Updates")

                // Settings
                SettingsLink {
                    Image(systemName: "gearshape")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                .help("Settings (⌘,)")
            }
            .padding(.bottom, 12)
        }
        .frame(width: 66)
        .background(.ultraThinMaterial)
    }
}

private struct WorkspaceRailButton: View {
    @EnvironmentObject private var appState: AppState
    let workspace: WorkspaceAccount
    let session: TeamsWebSession?
    let isActive: Bool
    let shortcutIndex: Int?

    @State private var isHovering = false

    private var unreadCount: Int {
        session?.unreadCount ?? 0
    }

    private var inCall: Bool {
        session?.callState.inCall ?? false
    }

    private var isSleeping: Bool {
        session?.isSleeping ?? false
    }

    var body: some View {
        Button {
            appState.selectWorkspace(id: workspace.id)
        } label: {
            ZStack(alignment: .leading) {
                // Active indicator bar
                Capsule()
                    .fill(isActive ? workspace.accent.color : Color.clear)
                    .frame(width: 3.5, height: isActive ? 24 : 0)
                    .offset(x: -9)
                    .animation(.spring(response: 0.25, dampingFraction: 0.78), value: isActive)

                ZStack(alignment: .topTrailing) {
                    RoundedRectangle(cornerRadius: isActive ? 13 : 11, style: .continuous)
                        .fill(workspace.accent.gradient)
                        .opacity(isSleeping ? 0.45 : (isActive || isHovering ? 1.0 : 0.82))
                        .frame(width: 40, height: 40)
                        .overlay(
                            RoundedRectangle(cornerRadius: isActive ? 13 : 11, style: .continuous)
                                .strokeBorder(.white.opacity(isActive ? 0.55 : 0.12), lineWidth: isActive ? 1.5 : 1)
                        )
                        .shadow(color: isActive ? workspace.accent.color.opacity(0.35) : .clear, radius: 6, y: 2)
                        .overlay(
                            Text(workspace.monogram)
                                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                        )

                    if inCall {
                        Circle()
                            .fill(TeamoraTheme.callActive)
                            .frame(width: 11, height: 11)
                            .overlay(Circle().strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5))
                            .offset(x: 3, y: -3)
                    } else if unreadCount > 0 {
                        Text(unreadCount > 99 ? "99+" : "\(unreadCount)")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(TeamoraTheme.callDanger))
                            .overlay(Capsule().strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 1.2))
                            .offset(x: 6, y: -5)
                    } else if isSleeping {
                        Image(systemName: "moon.zzz.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(.white)
                            .padding(3)
                            .background(Circle().fill(Color.black.opacity(0.65)))
                            .offset(x: 4, y: -4)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(tooltipText)
        .contextMenu {
            Button("Reload Workspace") {
                appState.sessions[workspace.id]?.reload(hard: false)
            }
            Button("Hard Reload (Bypass Cache)") {
                appState.sessions[workspace.id]?.reload(hard: true)
            }
            Divider()
            if isSleeping {
                Button("Wake Up Workspace") {
                    appState.wakeWorkspace(id: workspace.id)
                }
            } else {
                Button("Put to Sleep (Free Memory)") {
                    appState.putWorkspaceToSleep(id: workspace.id)
                }
            }
            Button("Edit Workspace…") {
                appState.editingWorkspace = workspace
            }
            Divider()
            Button("Clear Cookies & Sign Out") {
                appState.clearWorkspaceData(id: workspace.id)
            }
            if appState.workspaces.count > 1 {
                Button("Remove Workspace", role: .destructive) {
                    appState.deleteWorkspace(id: workspace.id)
                }
            }
        }
    }

    private var tooltipText: String {
        var parts = [workspace.name, "(\(workspace.endpoint.shortLabel))"]
        if let shortcutIndex {
            parts.append("• ⌥⌘\(shortcutIndex)")
        }
        if isSleeping {
            parts.append("• Sleeping")
        }
        return parts.joined(separator: " ")
    }
}

private struct SidebarIconButton: View {
    let systemName: String
    let help: String
    let isHighlighted: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 15.5, weight: .medium))
                .foregroundStyle(isHighlighted ? Color.accentColor : Color.secondary)
                .frame(width: 34, height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(isHighlighted ? Color.accentColor.opacity(0.14) : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
