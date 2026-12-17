import SwiftUI
import TeamoraCore

struct TopCommandBarView: View {
    @EnvironmentObject private var appState: AppState
    @ObservedObject var session: TeamsWebSession

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                // Sidebar toggle + Browser history controls
                HStack(spacing: 4) {
                    ToolbarIconButton(
                        systemName: "sidebar.left",
                        help: "Toggle Workspace Rail (⇧⌘S)",
                        isActive: appState.settings.sidebarVisible
                    ) {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            appState.settings.sidebarVisible.toggle()
                        }
                    }

                    ToolbarIconButton(systemName: "chevron.left", help: "Back (⌘[)", isDisabled: !session.canGoBack) {
                        session.goBack()
                    }
                    ToolbarIconButton(systemName: "chevron.right", help: "Forward (⌘])", isDisabled: !session.canGoForward) {
                        session.goForward()
                    }
                    ToolbarIconButton(systemName: "arrow.clockwise", help: "Reload (⌘R)") {
                        session.reload(hard: false)
                    }
                }

                Divider()
                    .frame(height: 16)

                // Workspace Identity Pill
                HStack(spacing: 6) {
                    Circle()
                        .fill(appState.activeWorkspace.accent.color)
                        .frame(width: 8, height: 8)
                    Text(appState.activeWorkspace.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                    Text(appState.activeWorkspace.endpoint.shortLabel)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.secondary.opacity(0.12)))
                }

                // Live In-Call Control Strip (when inside a Teams meeting/call)
                if let callSession = appState.activeCallSession {
                    Divider()
                        .frame(height: 16)

                    HStack(spacing: 6) {
                        Circle()
                            .fill(TeamoraTheme.callActive)
                            .frame(width: 7, height: 7)
                        Text("In Call")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(TeamoraTheme.callActive)

                        Button {
                            appState.sendCallCommand(.toggleMute)
                        } label: {
                            Image(systemName: callSession.callState.isMuted ? "mic.slash.fill" : "mic.fill")
                                .font(.system(size: 11.5))
                                .foregroundStyle(callSession.callState.isMuted ? TeamoraTheme.callDanger : .primary)
                        }
                        .buttonStyle(.plain)
                        .help("Toggle Mute (⇧⌘M)")

                        Button {
                            appState.sendCallCommand(.toggleCamera)
                        } label: {
                            Image(systemName: callSession.callState.isCameraOn ? "video.fill" : "video.slash.fill")
                                .font(.system(size: 11.5))
                                .foregroundStyle(callSession.callState.isCameraOn ? .primary : .secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Toggle Camera (⇧⌘O)")

                        Button {
                            appState.showingVideoBackgroundSheet = true
                        } label: {
                            Image(systemName: "person.and.background.dotted")
                                .font(.system(size: 11.5))
                                .foregroundStyle(appState.settings.videoBackground.isActive ? TeamoraTheme.brandPrimary : .secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Video Call Background: \(appState.settings.videoBackground.summaryLabel) (⇧⌘B)")

                        Button {
                            appState.sendCallCommand(.toggleRaiseHand)
                        } label: {
                            Image(systemName: "hand.raised.fill")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.orange)
                        }
                        .buttonStyle(.plain)
                        .help("Raise / Lower Hand (⇧⌘E)")

                        Button {
                            appState.sendCallCommand(.leaveCall)
                        } label: {
                            Image(systemName: "phone.down.fill")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(TeamoraTheme.callDanger))
                        }
                        .buttonStyle(.plain)
                        .help("Leave Call (⇧⌘H)")
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(TeamoraTheme.callActive.opacity(0.11))
                            .overlay(Capsule().strokeBorder(TeamoraTheme.callActive.opacity(0.32), lineWidth: 1))
                    )
                }

                Spacer()

                // Quick Jump Bar (Activity, Chat, Teams, Calendar, Calls, Files)
                HStack(spacing: 2) {
                    ForEach(TeamsSection.allCases) { section in
                        ToolbarIconButton(
                            systemName: section.symbolName,
                            help: "\(section.title) (⌘\(section.shortcutDigit))"
                        ) {
                            appState.navigateActiveWorkspace(to: section)
                        }
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.secondary.opacity(0.08)))

                // Update Ready Pill
                if let newVersion = appState.updateState.latestVersionLabel {
                    Button {
                        appState.showingUpdateSheet = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.system(size: 11))
                            Text("Update \(newVersion)")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(TeamoraTheme.brandGradient))
                    }
                    .buttonStyle(.plain)
                }

                // Video Call Virtual Background Studio Button
                ToolbarIconButton(
                    systemName: "person.and.background.dotted",
                    help: "Video Call Backgrounds — \(appState.settings.videoBackground.summaryLabel) (⇧⌘B)",
                    isActive: appState.settings.videoBackground.isActive
                ) {
                    appState.showingVideoBackgroundSheet = true
                }

                // Keep Awake Toggle
                ToolbarIconButton(
                    systemName: appState.keepAwakeService.isActive ? "cup.and.saucer.fill" : "cup.and.saucer",
                    help: appState.keepAwakeService.isActive ? "Keep Awake Active (Mac won't sleep)" : "Keep Mac Awake",
                    isActive: appState.keepAwakeService.isActive
                ) {
                    appState.manualKeepAwake.toggle()
                }

                // Downloads Popover Button
                Button {
                    appState.showingDownloadsPopover.toggle()
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: appState.activeDownloadCount > 0 ? "arrow.down.circle.fill" : "arrow.down.circle")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(appState.activeDownloadCount > 0 ? Color.accentColor : Color.secondary)
                            .frame(width: 26, height: 24)
                        if appState.activeDownloadCount > 0 {
                            Circle()
                                .fill(Color.accentColor)
                                .frame(width: 6, height: 6)
                                .offset(x: -2, y: 2)
                        }
                    }
                }
                .buttonStyle(.plain)
                .help("Teams File Downloads")
                .popover(isPresented: $appState.showingDownloadsPopover, arrowEdge: .bottom) {
                    DownloadsPopoverView()
                        .environmentObject(appState)
                }

                // Command Palette button
                Button {
                    appState.showingCommandPalette = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11))
                        Text("⌘K")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.secondary.opacity(0.11))
                    )
                }
                .buttonStyle(.plain)
                .help("Open Command Palette (⌘K)")
            }
            .padding(.horizontal, 10)
            .frame(height: 38)
            .background(.bar)

            // Crisp hairline loading progress indicator
            if session.isLoading && session.estimatedProgress < 1.0 {
                GeometryReader { proxy in
                    Rectangle()
                        .fill(TeamoraTheme.brandGradient)
                        .frame(width: max(24, proxy.size.width * session.estimatedProgress), height: 2)
                        .animation(.easeOut(duration: 0.2), value: session.estimatedProgress)
                }
                .frame(height: 2)
            } else {
                Divider()
            }
        }
    }
}

private struct ToolbarIconButton: View {
    let systemName: String
    let help: String
    var isActive: Bool = false
    var isDisabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(isDisabled ? Color.secondary.opacity(0.35) : (isActive ? Color.accentColor : Color.secondary))
                .frame(width: 26, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isActive ? Color.accentColor.opacity(0.14) : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .help(help)
    }
}
