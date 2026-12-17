import AppKit
import Foundation
import TeamoraCore

/// Manages the native macOS Menu Bar Status Item (`NSStatusItem`) with live unread count,
/// active call indicator & call controls, workspace switching, and quick update checks.
@MainActor
public final class MenuBarController: NSObject {
    private var statusItem: NSStatusItem?
    private weak var appState: AppState?
    private let onShowMainWindow: () -> Void
    private let onOpenSettings: () -> Void
    private let onQuit: () -> Void

    public init(
        appState: AppState,
        onShowMainWindow: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.appState = appState
        self.onShowMainWindow = onShowMainWindow
        self.onOpenSettings = onOpenSettings
        self.onQuit = onQuit
        super.init()
        refresh()
    }

    public func refresh() {
        guard let appState else { return }

        if !appState.settings.showMenuBarItem {
            if let item = statusItem {
                NSStatusBar.system.removeStatusItem(item)
                statusItem = nil
            }
            return
        }

        if statusItem == nil {
            statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        }

        guard let button = statusItem?.button else { return }

        let symbolName: String
        if appState.anyWorkspaceInCall {
            symbolName = "video.fill"
        } else if appState.totalUnreadCount > 0 {
            symbolName = "bubble.left.and.bubble.right.fill"
        } else {
            symbolName = "bubble.left.and.bubble.right"
        }

        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Teamora")
        image?.isTemplate = !appState.anyWorkspaceInCall
        button.image = image

        if appState.anyWorkspaceInCall {
            button.title = " Live"
        } else if appState.totalUnreadCount > 0 {
            button.title = " \(appState.totalUnreadCount > 99 ? "99+" : "\(appState.totalUnreadCount)")"
        } else {
            button.title = ""
        }

        statusItem?.menu = buildMenu(appState: appState)
    }

    private func buildMenu(appState: AppState) -> NSMenu {
        let menu = NSMenu()

        // Header item
        let openItem = NSMenuItem(title: "Open Teamora", action: #selector(handleOpenMainWindow), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        // Active Call Quick Controls
        if let callSession = appState.activeCallSession {
            menu.addItem(.separator())
            let header = NSMenuItem(title: "In Call: \(callSession.callState.title.isEmpty ? callSession.workspace.name : callSession.callState.title)", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)

            let muteItem = NSMenuItem(
                title: callSession.callState.isMuted ? "Unmute Microphone" : "Mute Microphone",
                action: #selector(handleToggleMute),
                keyEquivalent: ""
            )
            muteItem.target = self
            menu.addItem(muteItem)

            let camItem = NSMenuItem(
                title: callSession.callState.isCameraOn ? "Turn Camera Off" : "Turn Camera On",
                action: #selector(handleToggleCamera),
                keyEquivalent: ""
            )
            camItem.target = self
            menu.addItem(camItem)

            let bgCallItem = NSMenuItem(
                title: "Video Background (\(appState.settings.videoBackground.summaryLabel))…",
                action: #selector(handleOpenVideoBackgrounds),
                keyEquivalent: ""
            )
            bgCallItem.target = self
            menu.addItem(bgCallItem)

            let leaveItem = NSMenuItem(title: "Leave Call", action: #selector(handleLeaveCall), keyEquivalent: "")
            leaveItem.target = self
            menu.addItem(leaveItem)
        }

        // Workspaces Switcher
        menu.addItem(.separator())
        let wsHeader = NSMenuItem(title: "Workspaces", action: nil, keyEquivalent: "")
        wsHeader.isEnabled = false
        menu.addItem(wsHeader)

        for workspace in appState.workspaces {
            let session = appState.sessions[workspace.id]
            let unread = session?.unreadCount ?? 0
            let badge = unread > 0 ? " (\(unread))" : ""
            let callTag = (session?.callState.inCall == true) ? " • Live" : ""
            let item = NSMenuItem(
                title: "\(workspace.name)\(badge)\(callTag)",
                action: #selector(handleSelectWorkspace(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = workspace.id
            item.state = (workspace.id == appState.activeWorkspaceID) ? .on : .off
            menu.addItem(item)
        }

        // Quick Jump
        menu.addItem(.separator())
        let jumpMenu = NSMenu()
        for section in TeamsSection.allCases {
            let sItem = NSMenuItem(title: section.title, action: #selector(handleJumpSection(_:)), keyEquivalent: "")
            sItem.target = self
            sItem.representedObject = section.rawValue
            jumpMenu.addItem(sItem)
        }
        let jumpParent = NSMenuItem(title: "Jump to Section", action: nil, keyEquivalent: "")
        jumpParent.submenu = jumpMenu
        menu.addItem(jumpParent)

        let joinItem = NSMenuItem(title: "Join Meeting Link…", action: #selector(handleJoinMeeting), keyEquivalent: "")
        joinItem.target = self
        menu.addItem(joinItem)

        let bgItem = NSMenuItem(
            title: "Video Call Backgrounds (\(appState.settings.videoBackground.summaryLabel))…",
            action: #selector(handleOpenVideoBackgrounds),
            keyEquivalent: ""
        )
        bgItem.target = self
        menu.addItem(bgItem)

        let keepAwakeItem = NSMenuItem(title: "Keep Mac Awake", action: #selector(handleToggleKeepAwake), keyEquivalent: "")
        keepAwakeItem.target = self
        keepAwakeItem.state = appState.manualKeepAwake ? .on : .off
        menu.addItem(keepAwakeItem)

        // Updates & Preferences
        menu.addItem(.separator())
        let updateTitle: String
        if let ver = appState.updateState.latestVersionLabel {
            updateTitle = "Update Available (\(ver))…"
        } else {
            updateTitle = "Check for Updates…"
        }
        let updateItem = NSMenuItem(title: updateTitle, action: #selector(handleCheckUpdates), keyEquivalent: "")
        updateItem.target = self
        menu.addItem(updateItem)

        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(handleOpenSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let aboutItem = NSMenuItem(title: "About Teamora…", action: #selector(handleOpenAbout), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)

        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "Quit Teamora", action: #selector(handleQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    @objc private func handleOpenMainWindow() {
        onShowMainWindow()
    }

    @objc private func handleSelectWorkspace(_ sender: NSMenuItem) {
        guard let uuid = sender.representedObject as? UUID else { return }
        appState?.selectWorkspace(id: uuid)
        onShowMainWindow()
    }

    @objc private func handleJumpSection(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let section = TeamsSection(rawValue: raw) else { return }
        onShowMainWindow()
        appState?.navigateActiveWorkspace(to: section)
    }

    @objc private func handleJoinMeeting() {
        onShowMainWindow()
        appState?.showingJoinMeetingSheet = true
    }

    @objc private func handleOpenVideoBackgrounds() {
        onShowMainWindow()
        appState?.showingVideoBackgroundSheet = true
    }

    @objc private func handleOpenAbout() {
        onShowMainWindow()
        appState?.showingAboutSheet = true
    }

    @objc private func handleToggleKeepAwake() {
        appState?.manualKeepAwake.toggle()
        refresh()
    }

    @objc private func handleToggleMute() {
        appState?.sendCallCommand(.toggleMute)
    }

    @objc private func handleToggleCamera() {
        appState?.sendCallCommand(.toggleCamera)
    }

    @objc private func handleLeaveCall() {
        appState?.sendCallCommand(.leaveCall)
    }

    @objc private func handleCheckUpdates() {
        onShowMainWindow()
        Task {
            await appState?.checkForUpdates(userInitiated: true)
        }
    }

    @objc private func handleOpenSettings() {
        onShowMainWindow()
        onOpenSettings()
    }

    @objc private func handleQuit() {
        onQuit()
    }
}
