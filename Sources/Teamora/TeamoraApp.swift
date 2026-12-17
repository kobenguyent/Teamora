import AppKit
import SwiftUI
import TeamoraCore

@MainActor
final class TeamoraAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    weak var appState: AppState?
    var menuBarController: MenuBarController?
    private weak var mainWindow: NSWindow?
    private var isTerminating = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        configureMainWindowSoon()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag || (mainWindow?.isMiniaturized == true) {
            focusMainWindow()
        }
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        prepareForTermination()
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        isTerminating = true
        appState?.keepAwakeService.endAll()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let appState else { return }
        for url in urls {
            _ = appState.openDeepLink(url.absoluteString)
        }
        focusMainWindow()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if isTerminating { return true }
        guard let appState else { return true }
        if appState.settings.closeWindowToMenuBar && appState.settings.showMenuBarItem {
            sender.orderOut(nil)
            return false
        }
        return true
    }

    func prepareForTermination() {
        isTerminating = true
        appState?.dismissAllPresentedSheets()
        appState?.keepAwakeService.endAll()
        Self.endAllAttachedSheets()
    }

    func requestCleanQuit(forceFallbackDelay: TimeInterval? = nil) {
        prepareForTermination()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            Self.endAllAttachedSheets()
            for win in NSApp.windows {
                win.orderOut(nil)
            }
            NSApp.terminate(nil)
        }
        if let forceFallbackDelay {
            DispatchQueue.main.asyncAfter(deadline: .now() + forceFallbackDelay) {
                exit(0)
            }
        }
    }

    private static func endAllAttachedSheets() {
        for win in NSApp.windows {
            for sheet in win.sheets {
                win.endSheet(sheet, returnCode: .cancel)
                sheet.orderOut(nil)
            }
        }
    }

    func attach(appState: AppState) {
        self.appState = appState
        appState.onFocusMainWindowRequested = { [weak self] in
            self?.focusMainWindow()
        }
        appState.onTerminateRequested = { [weak self] forceFallbackForUpdate in
            self?.requestCleanQuit(forceFallbackDelay: forceFallbackForUpdate ? 1.0 : nil)
        }
        if menuBarController == nil {
            menuBarController = MenuBarController(
                appState: appState,
                onShowMainWindow: { [weak self] in
                    self?.focusMainWindow()
                },
                onOpenSettings: {
                    NSApp.activate(ignoringOtherApps: true)
                    NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
                },
                onQuit: { [weak self] in
                    self?.requestCleanQuit(forceFallbackDelay: nil)
                }
            )
            appState.onMenuBarStateChanged = { [weak self] in
                self?.menuBarController?.refresh()
            }
        }
        configureMainWindowSoon()
    }

    func focusMainWindow() {
        if NSApp.isHidden {
            NSApp.unhide(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
        if let win = mainWindow ?? NSApp.windows.first(where: { $0.canBecomeMain && !$0.title.contains("Settings") }) {
            if win.isMiniaturized {
                win.deminiaturize(nil)
            }
            win.makeKeyAndOrderFront(nil)
        }
    }

    private func configureMainWindowSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self else { return }
            if let win = NSApp.windows.first(where: { $0.canBecomeMain && !$0.title.contains("Settings") }) {
                self.mainWindow = win
                win.delegate = self
                win.tabbingMode = .disallowed
            }
        }
    }
}

@main
struct TeamoraApp: App {
    @NSApplicationDelegateAdaptor(TeamoraAppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup("Teamora") {
            RootView()
                .environmentObject(appState)
                .onAppear {
                    appDelegate.attach(appState: appState)
                }
        }
        .defaultSize(width: 1320, height: 860)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Teamora") {
                    appDelegate.focusMainWindow()
                    appState.showingAboutSheet = true
                }
            }

            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") {
                    Task { await appState.checkForUpdates(userInitiated: true) }
                }
                Button("Camera, Mic & Screen Permissions…") {
                    appState.showingDiagnosticsSheet = true
                    Task { await appState.refreshPermissions() }
                }
            }

            CommandMenu("Teams") {
                Button("Command Palette…") {
                    appState.showingCommandPalette.toggle()
                }
                .keyboardShortcut("k", modifiers: .command)

                Button("Join Meeting Link…") {
                    appState.showingJoinMeetingSheet = true
                }
                .keyboardShortcut("j", modifiers: [.command, .shift])

                Divider()

                ForEach(TeamsSection.allCases) { section in
                    Button("Go to \(section.title)") {
                        appState.navigateActiveWorkspace(to: section)
                    }
                    .keyboardShortcut(KeyEquivalent(Character(section.shortcutDigit)), modifiers: .command)
                }

                Divider()

                Button("Toggle Mute") {
                    appState.sendCallCommand(.toggleMute)
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])

                Button("Toggle Camera") {
                    appState.sendCallCommand(.toggleCamera)
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])

                Button("Video Call Backgrounds…") {
                    appDelegate.focusMainWindow()
                    appState.showingVideoBackgroundSheet = true
                }
                .keyboardShortcut("b", modifiers: [.command, .shift])

                Button("Raise / Lower Hand") {
                    appState.sendCallCommand(.toggleRaiseHand)
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])

                Button("Leave Call") {
                    appState.sendCallCommand(.leaveCall)
                }
                .keyboardShortcut("h", modifiers: [.command, .shift])
            }

            CommandMenu("Workspaces") {
                Button("Add New Workspace…") {
                    appState.showingAddWorkspaceSheet = true
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])

                Button(appState.settings.sidebarVisible ? "Hide Workspace Rail (Focus Mode)" : "Show Workspace Rail") {
                    appState.settings.sidebarVisible.toggle()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])

                Divider()

                ForEach(Array(appState.workspaces.prefix(9).enumerated()), id: \.element.id) { idx, ws in
                    Button(ws.name) {
                        appState.selectWorkspace(id: ws.id)
                    }
                    .keyboardShortcut(KeyEquivalent(Character("\(idx + 1)")), modifiers: [.command, .option])
                }

                Divider()

                Button("Reload Workspace") {
                    appState.activeSession.reload(hard: false)
                }
                .keyboardShortcut("r", modifiers: .command)

                Button("Hard Reload (Bypass Cache)") {
                    appState.activeSession.reload(hard: true)
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])

                Button("Back") {
                    appState.activeSession.goBack()
                }
                .keyboardShortcut("[", modifiers: .command)

                Button("Forward") {
                    appState.activeSession.goForward()
                }
                .keyboardShortcut("]", modifiers: .command)

                Divider()

                Button("Zoom In") {
                    appState.adjustZoom(delta: 0.1)
                }
                .keyboardShortcut("+", modifiers: .command)

                Button("Zoom Out") {
                    appState.adjustZoom(delta: -0.1)
                }
                .keyboardShortcut("-", modifiers: .command)

                Button("Actual Size") {
                    appState.resetZoom()
                }
                .keyboardShortcut("0", modifiers: .command)
            }
        }

        Settings {
            SettingsView()
                .environmentObject(appState)
        }
    }
}
