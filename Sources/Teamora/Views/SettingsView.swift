import AppKit
import SwiftUI
import TeamoraCore

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var additionalDomainsText: String = ""

    var body: some View {
        TabView {
            generalTab
                .tabItem { Label("General", systemImage: "gearshape") }

            notificationsTab
                .tabItem { Label("Notifications", systemImage: "bell.badge") }

            appearanceTab
                .tabItem { Label("Appearance", systemImage: "paintbrush") }

            updatesTab
                .tabItem { Label("Updates", systemImage: "arrow.down.circle") }

            advancedTab
                .tabItem { Label("Advanced", systemImage: "wrench.and.screwdriver") }

            aboutTab
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 590, height: 450)
        .onAppear {
            additionalDomainsText = appState.settings.additionalInAppDomains.joined(separator: ", ")
        }
    }

    private var generalTab: some View {
        Form {
            Section("Window & Menu Bar") {
                Toggle("Show Teamora in macOS Menu Bar", isOn: $appState.settings.showMenuBarItem)
                Toggle("Keep running in Menu Bar when closing main window", isOn: $appState.settings.closeWindowToMenuBar)
                Toggle("Show unread badge on Dock icon", isOn: $appState.settings.showDockBadge)
                Toggle("Show multi-workspace sidebar rail", isOn: $appState.settings.sidebarVisible)
            }

            Section("Meetings & Links") {
                Toggle("Keep MacBook awake automatically during Teams calls", isOn: $appState.settings.keepAwakeDuringCalls)
                Toggle("Open external non-Microsoft links in default macOS browser", isOn: $appState.settings.openExternalLinksInDefaultBrowser)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Video Call Virtual Background")
                        Text("Current effect: \(appState.settings.videoBackground.summaryLabel)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Configure Backgrounds…") {
                        appState.onFocusMainWindowRequested?()
                        appState.showingVideoBackgroundSheet = true
                    }
                }
            }

            Section("Downloads Folder") {
                HStack {
                    Text(appState.settings.downloadsDirectoryPath)
                        .font(.caption.monospaced())
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button("Choose…") {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = false
                        panel.canChooseDirectories = true
                        panel.allowsMultipleSelection = false
                        if panel.runModal() == .OK, let url = panel.url {
                            appState.settings.downloadsDirectoryPath = url.path
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding(8)
    }

    private var notificationsTab: some View {
        Form {
            Section("macOS Notification Center") {
                Toggle("Play notification sound", isOn: $appState.settings.notificationSoundEnabled)
                Toggle("Fallback alert when unread count rises in background", isOn: $appState.settings.fallbackNotificationOnUnreadIncrease)
                Text("Keeps Teamora awake from App Nap while minimized or in the Dock so Teams messages still notify you (Mac display and idle sleep still work normally).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Text("System permission:")
                    Spacer()
                    Text(appState.permissions.notifications.rawValue)
                        .foregroundStyle(.secondary)
                    Button("Open System Settings") {
                        appState.permissionService.openSystemSettings(.notifications)
                    }
                }
            }

            Section("Quiet Hours (Do Not Disturb)") {
                Toggle("Silence Teams notifications during Quiet Hours", isOn: $appState.settings.quietHours.enabled)

                if appState.settings.quietHours.enabled {
                    HStack {
                        Stepper("Start Hour: \(String(format: "%02d:00", appState.settings.quietHours.startHour))", value: $appState.settings.quietHours.startHour, in: 0...23)
                    }
                    HStack {
                        Stepper("End Hour: \(String(format: "%02d:00", appState.settings.quietHours.endHour))", value: $appState.settings.quietHours.endHour, in: 0...23)
                    }
                }
            }

            Section("Per-Workspace Notification Controls") {
                ForEach($appState.workspaces) { $workspace in
                    Toggle(workspace.name, isOn: $workspace.notificationsEnabled)
                }
            }
        }
        .formStyle(.grouped)
        .padding(8)
    }

    private var appearanceTab: some View {
        Form {
            Section("Teams Web Polish") {
                Toggle("Hide 'Get the Teams desktop app' web banners", isOn: $appState.settings.appearanceTweaks.hideDesktopUpsellBanners)
                Toggle("Compact chat list density", isOn: $appState.settings.appearanceTweaks.compactMode)
            }

            Section("Custom CSS Injection (Applied Live)") {
                TextEditor(text: $appState.settings.appearanceTweaks.customCSS)
                    .font(.system(size: 11.5, design: .monospaced))
                    .frame(height: 150)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.25)))
            }
        }
        .formStyle(.grouped)
        .padding(8)
    }

    private var updatesTab: some View {
        Form {
            Section("GitHub Releases Auto-Update") {
                Toggle("Automatically check for updates on launch", isOn: $appState.settings.autoCheckUpdates)
                Toggle("Include pre-release builds", isOn: $appState.settings.includePrereleases)
                TextField("GitHub Repository (owner/repo)", text: $appState.settings.githubRepository)
                    .font(.system(.body, design: .monospaced))
            }

            Section("Installed Build") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Teamora v\(appState.currentVersionString) (build \(appState.currentBuildString))")
                            .font(.subheadline.weight(.medium))
                        Text("Verifies SHA256SUMS.txt, closes the app, swaps the bundle, and relaunches.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Check Now…") {
                        Task { await appState.checkForUpdates(userInitiated: true) }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .formStyle(.grouped)
        .padding(8)
    }

    private var advancedTab: some View {
        Form {
            Section("Enterprise SSO & Trusted In-App Domains") {
                TextField("Comma-separated hostnames (e.g. sso.company.com, intranet.corp)", text: $additionalDomainsText)
                    .onChange(of: additionalDomainsText) { _, newVal in
                        appState.settings.additionalInAppDomains = newVal
                            .split(separator: ",")
                            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                            .filter { !$0.isEmpty }
                    }
                Text("Microsoft Teams, Entra ID, Okta, Duo, Ping, SharePoint, Loop, and Whiteboard are allowed automatically.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("WebKit User-Agent & Developer Tools") {
                TextField("Custom Safari User-Agent (leave blank for auto-detected macOS Safari)", text: $appState.settings.customUserAgent)
                    .font(.system(size: 11.5, design: .monospaced))
                Toggle("Enable WebKit Web Inspector (Safari → Develop menu)", isOn: $appState.settings.developerInspectorEnabled)
            }

            Section("Diagnostics") {
                Button("Open Camera, Mic & Screen Permissions Diagnostics…") {
                    appState.showingDiagnosticsSheet = true
                    Task { await appState.refreshPermissions() }
                }
            }
        }
        .formStyle(.grouped)
        .padding(8)
    }

    private var aboutTab: some View {
        Form {
            Section("Teamora") {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Teamora v\(appState.currentVersionString) (build \(appState.currentBuildString))")
                            .font(.headline)
                        Text("MIT Licensed Open-Source macOS Client")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("About Window…") {
                        appState.onFocusMainWindowRequested?()
                        appState.showingAboutSheet = true
                    }
                }
            }

            Section("Independence & Non-Affiliation Disclaimer") {
                VStack(alignment: .leading, spacing: 8) {
                    Text(TeamoraLegalNotice.fullDisclaimer)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(TeamoraLegalNotice.trademarkNotice)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)
            }
        }
        .formStyle(.grouped)
        .padding(8)
    }
}
