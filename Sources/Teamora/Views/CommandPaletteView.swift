import SwiftUI
import TeamoraCore

private struct PaletteCommand: Identifiable {
    let id = UUID()
    let title: String
    let subtitle: String
    let icon: String
    let shortcut: String
    let keywords: String
    let action: () -> Void
}

struct CommandPaletteView: View {
    @EnvironmentObject private var appState: AppState
    @State private var query: String = ""
    @State private var selectedIndex: Int = 0
    @FocusState private var isFocused: Bool

    private var allCommands: [PaletteCommand] {
        var items: [PaletteCommand] = []

        // Workspace switch commands
        for (idx, ws) in appState.workspaces.enumerated() {
            items.append(PaletteCommand(
                title: "Switch to \(ws.name)",
                subtitle: "Workspace • \(ws.endpoint.displayName)",
                icon: "person.crop.rectangle.stack.fill",
                shortcut: idx < 9 ? "⌥⌘\(idx + 1)" : "",
                keywords: "workspace account switch tenant \(ws.name) \(ws.endpoint.displayName)",
                action: { appState.selectWorkspace(id: ws.id) }
            ))
        }

        // Teams Sections
        for section in TeamsSection.allCases {
            items.append(PaletteCommand(
                title: "Go to \(section.title)",
                subtitle: "Jump inside active Teams workspace",
                icon: section.symbolName,
                shortcut: "⌘\(section.shortcutDigit)",
                keywords: "navigate jump \(section.title)",
                action: { appState.navigateActiveWorkspace(to: section) }
            ))
        }

        // Meeting & Call Actions
        items.append(PaletteCommand(
            title: "Join Meeting Link…",
            subtitle: "Open a Teams meeting URL or msteams:// link",
            icon: "video.badge.plus",
            shortcut: "⇧⌘J",
            keywords: "join meeting call url link msteams",
            action: { appState.showingJoinMeetingSheet = true }
        ))
        items.append(PaletteCommand(
            title: "Toggle Microphone Mute",
            subtitle: "Mute or unmute active Teams call",
            icon: "mic.slash.fill",
            shortcut: "⇧⌘M",
            keywords: "mute unmute microphone audio call",
            action: { appState.sendCallCommand(.toggleMute) }
        ))
        items.append(PaletteCommand(
            title: "Toggle Camera",
            subtitle: "Turn camera on or off in active call",
            icon: "video.fill",
            shortcut: "⇧⌘O",
            keywords: "camera video webcam call",
            action: { appState.sendCallCommand(.toggleCamera) }
        ))
        items.append(PaletteCommand(
            title: "Video Call Backgrounds…",
            subtitle: "Blur, Studio Scenes, or Custom Photo (Current: \(appState.settings.videoBackground.summaryLabel))",
            icon: "person.and.background.dotted",
            shortcut: "⇧⌘B",
            keywords: "background virtual blur camera video studio photo effects",
            action: { appState.showingVideoBackgroundSheet = true }
        ))
        items.append(PaletteCommand(
            title: appState.settings.videoBackground.mode == .blur ? "Turn Off Video Background" : "Enable Background Blur",
            subtitle: appState.settings.videoBackground.mode == .blur ? "Restore original camera background" : "Instantly blur your background in video calls",
            icon: "sparkles",
            shortcut: "",
            keywords: "blur background off privacy camera video",
            action: {
                if appState.settings.videoBackground.mode == .blur {
                    appState.setVideoBackgroundNone()
                } else {
                    appState.setVideoBackgroundBlur(intensity: 0.65)
                }
            }
        ))
        items.append(PaletteCommand(
            title: "Raise / Lower Hand",
            subtitle: "Toggle raised hand in active meeting",
            icon: "hand.raised.fill",
            shortcut: "⇧⌘E",
            keywords: "hand raise lower meeting",
            action: { appState.sendCallCommand(.toggleRaiseHand) }
        ))
        items.append(PaletteCommand(
            title: "Leave Active Call",
            subtitle: "Hang up current Teams meeting",
            icon: "phone.down.fill",
            shortcut: "⇧⌘H",
            keywords: "leave hangup end call meeting",
            action: { appState.sendCallCommand(.leaveCall) }
        ))

        // App & Native Superpowers
        items.append(PaletteCommand(
            title: appState.settings.sidebarVisible ? "Enter Focus Mode (Hide Rail)" : "Exit Focus Mode (Show Rail)",
            subtitle: "Toggle the left multi-workspace sidebar",
            icon: "sidebar.left",
            shortcut: "⇧⌘S",
            keywords: "sidebar focus mode hide show rail",
            action: { appState.settings.sidebarVisible.toggle() }
        ))
        items.append(PaletteCommand(
            title: appState.manualKeepAwake ? "Disable Keep Awake" : "Enable Keep Awake",
            subtitle: "Prevent MacBook display sleep",
            icon: "cup.and.saucer.fill",
            shortcut: "",
            keywords: "awake sleep caffeine presentation",
            action: { appState.manualKeepAwake.toggle() }
        ))
        items.append(PaletteCommand(
            title: "Add New Teams Workspace…",
            subtitle: "Sign into another tenant or personal account in isolation",
            icon: "plus.circle.fill",
            shortcut: "",
            keywords: "add new account workspace tenant personal",
            action: { appState.showingAddWorkspaceSheet = true }
        ))
        items.append(PaletteCommand(
            title: "Reload Current Workspace",
            subtitle: "Refresh Microsoft Teams",
            icon: "arrow.clockwise",
            shortcut: "⌘R",
            keywords: "reload refresh",
            action: { appState.activeSession.reload(hard: false) }
        ))
        items.append(PaletteCommand(
            title: "Hardware & Permissions Diagnostics",
            subtitle: "Check Camera, Microphone, Screen Recording & Notifications",
            icon: "checkmark.shield.fill",
            shortcut: "",
            keywords: "camera mic microphone screen recording permissions diagnostics",
            action: {
                appState.showingDiagnosticsSheet = true
                Task { await appState.refreshPermissions() }
            }
        ))
        items.append(PaletteCommand(
            title: "Check for Updates…",
            subtitle: "Check GitHub Releases for newer Teamora builds",
            icon: "arrow.down.circle.fill",
            shortcut: "",
            keywords: "update upgrade release github version",
            action: {
                Task { await appState.checkForUpdates(userInitiated: true) }
            }
        ))
        items.append(PaletteCommand(
            title: "About Teamora & Legal Notice",
            subtitle: "Version info, MIT license & independent client disclaimer",
            icon: "info.circle.fill",
            shortcut: "",
            keywords: "about legal disclaimer microsoft affiliate license version",
            action: { appState.showingAboutSheet = true }
        ))

        return items
    }

    private var filteredCommands: [PaletteCommand] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return allCommands }
        return allCommands.filter {
            $0.title.lowercased().contains(q)
                || $0.subtitle.lowercased().contains(q)
                || $0.keywords.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.secondary)

                TextField("Search Teamora commands, workspaces, or sections…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($isFocused)
                    .onSubmit {
                        runSelected()
                    }

                Button("Esc") {
                    appState.showingCommandPalette = false
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(14)

            Divider()

            ScrollView {
                LazyVStack(spacing: 4) {
                    if filteredCommands.isEmpty {
                        Text("No matching commands")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 28)
                    } else {
                        ForEach(Array(filteredCommands.enumerated()), id: \.element.id) { idx, cmd in
                            Button {
                                execute(cmd)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: cmd.icon)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(idx == selectedIndex ? .white : TeamoraTheme.brandPrimary)
                                        .frame(width: 24)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(cmd.title)
                                            .font(.system(size: 13.5, weight: .medium))
                                            .foregroundStyle(idx == selectedIndex ? .white : .primary)
                                        Text(cmd.subtitle)
                                            .font(.system(size: 11))
                                            .foregroundStyle(idx == selectedIndex ? .white.opacity(0.85) : .secondary)
                                    }

                                    Spacer()

                                    if !cmd.shortcut.isEmpty {
                                        Text(cmd.shortcut)
                                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                                            .foregroundStyle(idx == selectedIndex ? .white.opacity(0.9) : .secondary)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(
                                                RoundedRectangle(cornerRadius: 5)
                                                    .fill(idx == selectedIndex ? .white.opacity(0.18) : Color.secondary.opacity(0.12))
                                            )
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(idx == selectedIndex ? TeamoraTheme.brandPrimary : Color.clear)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(8)
            }
            .frame(maxHeight: 340)
        }
        .frame(width: 540)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.28), radius: 28, y: 14)
        .onAppear {
            isFocused = true
            selectedIndex = 0
        }
        .onChange(of: query) { _, _ in
            selectedIndex = 0
        }
        .onKeyPress(.upArrow) {
            if !filteredCommands.isEmpty {
                selectedIndex = (selectedIndex - 1 + filteredCommands.count) % filteredCommands.count
            }
            return .handled
        }
        .onKeyPress(.downArrow) {
            if !filteredCommands.isEmpty {
                selectedIndex = (selectedIndex + 1) % filteredCommands.count
            }
            return .handled
        }
        .onKeyPress(.escape) {
            appState.showingCommandPalette = false
            return .handled
        }
    }

    private func runSelected() {
        guard !filteredCommands.isEmpty else { return }
        let idx = min(selectedIndex, filteredCommands.count - 1)
        execute(filteredCommands[idx])
    }

    private func execute(_ command: PaletteCommand) {
        appState.showingCommandPalette = false
        command.action()
    }
}
