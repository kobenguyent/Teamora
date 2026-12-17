import AppKit
import Combine
import Foundation
import SwiftUI
import TeamoraCore
import WebKit

public enum UpdateUIState: Equatable {
    case idle
    case checking
    case upToDate(current: String, checkedAt: Date)
    case available(UpdateCheckResult)
    case downloading(result: UpdateCheckResult, progress: Double, receivedBytes: Int64, totalBytes: Int64)
    case readyToInstall(result: UpdateCheckResult, downloaded: DownloadedUpdate)
    case installing(version: String)
    case error(String)

    public var hasAvailableUpdate: Bool {
        switch self {
        case .available, .downloading, .readyToInstall:
            return true
        default:
            return false
        }
    }

    public var latestVersionLabel: String? {
        switch self {
        case .available(let r), .downloading(let r, _, _, _), .readyToInstall(let r, _):
            return "v\(r.latestVersion.description)"
        case .installing(let v):
            return v
        default:
            return nil
        }
    }
}

@MainActor
public final class AppState: ObservableObject {
    public let storage: TeamoraStorage
    public let notificationManager = NotificationManager()
    public let permissionService = PermissionService()
    public let keepAwakeService = KeepAwakeService()
    public let updateService = UpdateService()
    public let videoBackgroundEngine: VideoBackgroundEngine

    @Published public var settings: TeamoraSettings {
        didSet {
            persist()
            let version = videoBackgroundEngine.updateConfig(settings.videoBackground)
            applySettingsToSessions(videoBackgroundVersion: version)
            syncDockAndMenuBar()
            syncKeepAwake()
        }
    }

    @Published public var workspaces: [WorkspaceAccount] {
        didSet {
            persist()
            syncMenuBar()
            syncKeepAwake()
        }
    }

    @Published public var activeWorkspaceID: UUID {
        didSet {
            persist()
            ensureActiveSessionLoaded()
            syncMenuBar()
        }
    }

    @Published public private(set) var sessions: [UUID: TeamsWebSession] = [:]
    @Published public private(set) var totalUnreadCount: Int = 0
    @Published public private(set) var anyWorkspaceInCall: Bool = false
    @Published public var manualKeepAwake: Bool = false {
        didSet { syncKeepAwake() }
    }
    @Published public private(set) var downloads: [DownloadRecord] = []
    @Published public private(set) var permissions: PermissionDiagnostics = PermissionDiagnostics()
    @Published public var updateState: UpdateUIState = .idle

    // Modal & UI Presentation State
    @Published public var showingCommandPalette: Bool = false
    @Published public var showingJoinMeetingSheet: Bool = false
    @Published public var showingDiagnosticsSheet: Bool = false
    @Published public var showingUpdateSheet: Bool = false
    @Published public var showingVideoBackgroundSheet: Bool = false
    @Published public var showingAboutSheet: Bool = false
    @Published public var showingDownloadsPopover: Bool = false
    @Published public var editingWorkspace: WorkspaceAccount? = nil
    @Published public var showingAddWorkspaceSheet: Bool = false

    public var onMenuBarStateChanged: (() -> Void)?
    public var onFocusMainWindowRequested: (() -> Void)?
    public var onTerminateRequested: ((_ forceFallbackForUpdate: Bool) -> Void)?

    private var isBootstrapping = true
    private var cancellables: Set<AnyCancellable> = []
    private var unreadFallbackTracker = UnreadFallbackNotificationTracker()
    private var unreadFallbackTasks: [UUID: Task<Void, Never>] = [:]

    public init(storage: TeamoraStorage = TeamoraStorage()) {
        self.storage = storage
        let loaded = storage.load()
        self.videoBackgroundEngine = VideoBackgroundEngine(
            initialConfig: loaded.settings.videoBackground,
            backgroundsDirectory: storage.backgroundsDirectoryURL
        )
        self.settings = loaded.settings
        self.workspaces = loaded.workspaces
        self.activeWorkspaceID = loaded.activeWorkspaceID ?? loaded.workspaces.first!.id
        self.isBootstrapping = false

        notificationManager.onNotificationActivated = { [weak self] workspaceID in
            self?.selectWorkspace(id: workspaceID)
            self?.onFocusMainWindowRequested?()
        }

        // Pre-create session wrappers and load the active workspace immediately
        for ws in workspaces {
            _ = getOrCreateSession(for: ws)
        }
        ensureActiveSessionLoaded()
        syncKeepAwake()

        Task {
            _ = await notificationManager.requestAuthorization()
            await refreshPermissions()
            if settings.autoCheckUpdates {
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                await checkForUpdates(userInitiated: false)
            }
        }
    }

    // MARK: - Active Session & Workspaces

    public var activeWorkspace: WorkspaceAccount {
        workspaces.first(where: { $0.id == activeWorkspaceID }) ?? workspaces.first!
    }

    public var activeSession: TeamsWebSession {
        getOrCreateSession(for: activeWorkspace)
    }

    public var activeCallSession: TeamsWebSession? {
        if activeSession.callState.inCall { return activeSession }
        return sessions.values.first(where: { $0.callState.inCall })
    }

    public var loadedWorkspaceWebViews: [UUID: WKWebView] {
        var result: [UUID: WKWebView] = [:]
        for (id, session) in sessions where !session.isSleeping {
            if let webView = session.webView {
                result[id] = webView
            }
        }
        return result
    }

    public func getOrCreateSession(for workspace: WorkspaceAccount) -> TeamsWebSession {
        if let existing = sessions[workspace.id] {
            existing.updateWorkspace(workspace)
            return existing
        }
        let session = TeamsWebSession(
            workspace: workspace,
            videoBackgroundEngine: videoBackgroundEngine
        ) { [weak self] in
            self?.settings ?? TeamoraSettings()
        }
        session.onSessionLoaded = { [weak self] wsID in
            self?.unreadFallbackTasks[wsID]?.cancel()
            self?.unreadFallbackTasks.removeValue(forKey: wsID)
            self?.unreadFallbackTracker.markSessionLoaded(workspaceID: wsID)
            self?.syncKeepAwake()
        }
        session.onUnreadChanged = { [weak self] wsID, count in
            self?.recalculateUnreadAndCallState()
            self?.handleUnreadCountChanged(workspaceID: wsID, newCount: count)
        }
        session.onCallStateChanged = { [weak self] _, _ in
            self?.recalculateUnreadAndCallState()
        }
        session.onNotificationReceived = { [weak self] wsID, title, body, tag in
            guard let self, let ws = self.workspaces.first(where: { $0.id == wsID }) else { return }
            self.unreadFallbackTasks[wsID]?.cancel()
            self.unreadFallbackTasks.removeValue(forKey: wsID)
            self.unreadFallbackTracker.recordExplicitNotification(workspaceID: wsID)
            self.notificationManager.deliver(
                title: title,
                body: body,
                workspace: ws,
                tag: tag,
                settings: self.settings
            )
        }
        session.onDownloadUpdated = { [weak self] record in
            self?.upsertDownload(record)
        }
        sessions[workspace.id] = session
        return session
    }

    public func ensureActiveSessionLoaded() {
        let session = activeSession
        _ = session.ensureLoaded()
        syncKeepAwake()
        objectWillChange.send()
    }

    public func selectWorkspace(id: UUID) {
        guard workspaces.contains(where: { $0.id == id }) else { return }
        activeWorkspaceID = id
    }

    public func selectWorkspace(at index: Int) {
        guard index >= 0 && index < workspaces.count else { return }
        activeWorkspaceID = workspaces[index].id
    }

    public func addWorkspace(_ workspace: WorkspaceAccount) {
        workspaces.append(workspace)
        _ = getOrCreateSession(for: workspace)
        activeWorkspaceID = workspace.id
    }

    public func updateWorkspace(_ updated: WorkspaceAccount) {
        guard let idx = workspaces.firstIndex(where: { $0.id == updated.id }) else { return }
        let endpointChanged = workspaces[idx].initialURL != updated.initialURL
        workspaces[idx] = updated
        let session = getOrCreateSession(for: updated)
        session.updateWorkspace(updated)
        if endpointChanged && session.isLoaded {
            session.load(url: updated.initialURL)
        }
    }

    public func deleteWorkspace(id: UUID) {
        guard workspaces.count > 1 else { return }
        unreadFallbackTasks[id]?.cancel()
        unreadFallbackTasks.removeValue(forKey: id)
        unreadFallbackTracker.markSessionCleared(workspaceID: id)
        sessions[id]?.putToSleep()
        sessions.removeValue(forKey: id)
        workspaces.removeAll { $0.id == id }
        if activeWorkspaceID == id, let first = workspaces.first {
            activeWorkspaceID = first.id
        }
        recalculateUnreadAndCallState()
    }

    public func putWorkspaceToSleep(id: UUID) {
        unreadFallbackTasks[id]?.cancel()
        unreadFallbackTasks.removeValue(forKey: id)
        unreadFallbackTracker.markSessionCleared(workspaceID: id)
        sessions[id]?.putToSleep()
        recalculateUnreadAndCallState()
        objectWillChange.send()
    }

    public func wakeWorkspace(id: UUID) {
        guard let ws = workspaces.first(where: { $0.id == id }) else { return }
        let session = getOrCreateSession(for: ws)
        _ = session.ensureLoaded()
        activeWorkspaceID = id
        syncKeepAwake()
        objectWillChange.send()
    }

    public func clearWorkspaceData(id: UUID) {
        Task {
            await sessions[id]?.clearWebsiteData()
        }
    }

    // MARK: - Teams Navigation, Calls & Deep Links

    public func navigateActiveWorkspace(to section: TeamsSection) {
        activeSession.navigate(to: section)
    }

    public func sendCallCommand(_ command: TeamsCallCommand) {
        let target = activeCallSession ?? activeSession
        target.sendCallCommand(command)
    }

    // MARK: - Video Call Virtual Backgrounds

    public func setVideoBackgroundNone() {
        settings.videoBackground.mode = .none
    }

    public func setVideoBackgroundBlur(intensity: Double? = nil) {
        if let intensity {
            settings.videoBackground.blurIntensity = min(max(intensity, 0.2), 1.0)
        }
        settings.videoBackground.mode = .blur
    }

    public func setVideoBackgroundPreset(_ preset: VideoBackgroundPreset) {
        settings.videoBackground.preset = preset
        settings.videoBackground.mode = .preset
    }

    public func selectCustomVideoBackground(_ item: CustomBackgroundItem) {
        settings.videoBackground.selectedCustomBackgroundID = item.id
        settings.videoBackground.mode = .customImage
    }

    @discardableResult
    public func importCustomVideoBackground(from url: URL) throws -> CustomBackgroundItem {
        let item = try videoBackgroundEngine.assetStore.importCustomImage(from: url)
        var bg = settings.videoBackground
        bg.customBackgrounds.insert(item, at: 0)
        bg.selectedCustomBackgroundID = item.id
        bg.mode = .customImage
        settings.videoBackground = bg
        return item
    }

    public func deleteCustomVideoBackground(_ item: CustomBackgroundItem) {
        videoBackgroundEngine.assetStore.deleteCustomImage(item)
        var bg = settings.videoBackground
        bg.customBackgrounds.removeAll { $0.id == item.id }
        if bg.selectedCustomBackgroundID == item.id {
            bg.selectedCustomBackgroundID = bg.customBackgrounds.first?.id
            if bg.mode == .customImage && bg.selectedCustomBackgroundID == nil {
                bg.mode = .none
            }
        }
        settings.videoBackground = bg
    }

    public func adjustZoom(delta: Double) {
        var ws = activeWorkspace
        let next = min(max(ws.zoomLevel + delta, 0.6), 2.0)
        ws.zoomLevel = (next * 100).rounded() / 100
        updateWorkspace(ws)
    }

    public func resetZoom() {
        var ws = activeWorkspace
        ws.zoomLevel = 1.0
        updateWorkspace(ws)
    }

    public func openDeepLink(_ rawString: String, inWorkspaceID targetID: UUID? = nil) -> Bool {
        let targetWorkspace = workspaces.first(where: { $0.id == (targetID ?? activeWorkspaceID) }) ?? activeWorkspace
        guard let normalized = TeamsURLPolicy.normalizeDeepLink(rawString, preferredEndpoint: targetWorkspace.endpoint) else {
            return false
        }
        activeWorkspaceID = targetWorkspace.id
        let session = getOrCreateSession(for: targetWorkspace)
        session.load(url: normalized)
        onFocusMainWindowRequested?()
        return true
    }

    // MARK: - Downloads & Permissions

    private func upsertDownload(_ record: DownloadRecord) {
        if let idx = downloads.firstIndex(where: { $0.id == record.id }) {
            downloads[idx] = record
        } else {
            downloads.insert(record, at: 0)
            if downloads.count > 40 {
                downloads.removeLast(downloads.count - 40)
            }
        }
    }

    public var activeDownloadCount: Int {
        downloads.filter { $0.status == .inProgress }.count
    }

    public func clearCompletedDownloads() {
        downloads.removeAll { $0.status != .inProgress }
    }

    public func refreshPermissions() async {
        permissions = await permissionService.refreshDiagnostics()
    }

    // MARK: - GitHub Releases Auto-Updater

    public var currentVersionString: String {
        TeamoraSettings.currentAppVersion()
    }

    public var currentBuildString: String {
        TeamoraSettings.currentBuildNumber()
    }

    public func checkForUpdates(userInitiated: Bool) async {
        if case .downloading = updateState { return }
        if case .installing = updateState { return }

        updateState = .checking
        if userInitiated {
            showingUpdateSheet = true
        }

        do {
            let result = try await updateService.checkForUpdate(
                repository: settings.githubRepository,
                currentVersionString: currentVersionString,
                includePrereleases: settings.includePrereleases
            )

            if result.isUpdateAvailable {
                let versionTag = result.release.tagName
                if !userInitiated && settings.skippedUpdateVersion == versionTag {
                    updateState = .idle
                    return
                }
                updateState = .available(result)
                syncMenuBar()
            } else {
                updateState = .upToDate(current: currentVersionString, checkedAt: Date())
            }
        } catch {
            if userInitiated {
                updateState = .error(error.localizedDescription)
            } else {
                // Silent background check failures should not disturb the user
                updateState = .idle
            }
        }
    }

    public func downloadAvailableUpdate() async {
        let checkResult: UpdateCheckResult
        switch updateState {
        case .available(let r):
            checkResult = r
        case .readyToInstall(let r, _):
            checkResult = r
        default:
            return
        }

        guard let asset = checkResult.preferredAsset else {
            updateState = .error(UpdateServiceError.noCompatibleAsset.localizedDescription)
            return
        }

        updateState = .downloading(result: checkResult, progress: 0, receivedBytes: 0, totalBytes: asset.size)

        do {
            let downloaded = try await updateService.downloadUpdate(
                release: checkResult.release,
                asset: asset
            ) { [weak self] fraction, received, total in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if case .downloading(let res, _, _, _) = self.updateState {
                        self.updateState = .downloading(
                            result: res,
                            progress: fraction,
                            receivedBytes: received,
                            totalBytes: total > 0 ? total : asset.size
                        )
                    }
                }
            }
            updateState = .readyToInstall(result: checkResult, downloaded: downloaded)
        } catch {
            updateState = .error(error.localizedDescription)
        }
    }

    /// Dismisses all SwiftUI modal sheets and secondary popouts before termination
    /// so AppKit never blocks `NSApp.terminate(nil)` due to an attached window sheet.
    public func dismissAllPresentedSheets() {
        showingCommandPalette = false
        showingJoinMeetingSheet = false
        showingDiagnosticsSheet = false
        showingUpdateSheet = false
        showingVideoBackgroundSheet = false
        showingAboutSheet = false
        showingDownloadsPopover = false
        editingWorkspace = nil
        showingAddWorkspaceSheet = false
        for session in sessions.values {
            session.closeAllPopouts()
        }
    }

    public func requestTerminate(forceFallbackForUpdate: Bool = false) {
        persist()
        keepAwakeService.endAll()
        dismissAllPresentedSheets()

        if let onTerminateRequested {
            onTerminateRequested(forceFallbackForUpdate)
            return
        }

        for win in NSApp.windows {
            for sheet in win.sheets {
                win.endSheet(sheet, returnCode: .cancel)
                sheet.orderOut(nil)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            for win in NSApp.windows {
                for sheet in win.sheets {
                    win.endSheet(sheet, returnCode: .cancel)
                    sheet.orderOut(nil)
                }
                win.orderOut(nil)
            }
            NSApp.terminate(nil)
        }
        if forceFallbackForUpdate {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                exit(0)
            }
        }
    }

    /// Launches the detached macOS update helper and closes the current Teamora app cleanly
    /// so the downloaded version can atomically replace the app bundle and relaunch.
    public func installDownloadedUpdateAndQuit() {
        guard case .readyToInstall(let result, let downloaded) = updateState else { return }
        let plan = UpdateInstaller.makeDefaultPlan(downloadedAssetURL: downloaded.localFileURL)
        do {
            updateState = .installing(version: result.release.tagName)
            _ = try UpdateInstaller.launchDetachedInstaller(plan: plan)
            // Dismiss attached update sheet first, then terminate cleanly so the detached updater
            // can atomically replace Teamora.app and relaunch without AppKit blocking quit.
            requestTerminate(forceFallbackForUpdate: true)
        } catch {
            updateState = .error(error.localizedDescription)
        }
    }

    public func skipUpdateVersion(_ tagName: String) {
        settings.skippedUpdateVersion = tagName
        updateState = .idle
        showingUpdateSheet = false
        syncMenuBar()
    }

    // MARK: - Internal State Synchronization

    private func recalculateUnreadAndCallState() {
        let total = sessions.values.reduce(0) { $0 + $1.unreadCount }
        let inCall = sessions.values.contains { $0.callState.inCall }
        totalUnreadCount = total
        anyWorkspaceInCall = inCall
        syncDockAndMenuBar()
        syncKeepAwake()
    }

    private func syncDockAndMenuBar() {
        if settings.showDockBadge && totalUnreadCount > 0 {
            NSApp.dockTile.badgeLabel = totalUnreadCount > 99 ? "99+" : "\(totalUnreadCount)"
        } else {
            NSApp.dockTile.badgeLabel = nil
        }
        syncMenuBar()
    }

    private func syncMenuBar() {
        onMenuBarStateChanged?()
    }

    private func syncKeepAwake() {
        let shouldStayAwake = manualKeepAwake || (settings.keepAwakeDuringCalls && anyWorkspaceInCall)
        let reason = anyWorkspaceInCall
            ? "Teamora active Microsoft Teams call"
            : "Teamora manual Keep Awake enabled"
        keepAwakeService.setActive(shouldStayAwake, reason: reason)

        let hasLoadedNotificationWorkspace = workspaces.contains { ws in
            ws.notificationsEnabled && (sessions[ws.id]?.isLoaded == true)
        }
        keepAwakeService.setBackgroundNotificationsActive(hasLoadedNotificationWorkspace)
    }

    private func isWorkspaceVisiblyFocused(_ workspaceID: UUID) -> Bool {
        guard workspaceID == activeWorkspaceID, NSApp.isActive, !NSApp.isHidden else {
            return false
        }
        return NSApp.windows.contains { win in
            win.isVisible && !win.isMiniaturized && win.isKeyWindow && !win.title.contains("Settings")
        }
    }

    private func handleUnreadCountChanged(workspaceID: UUID, newCount: Int) {
        let isFocused = isWorkspaceVisiblyFocused(workspaceID)
        let triggerID = unreadFallbackTracker.recordUnreadChange(
            workspaceID: workspaceID,
            newCount: newCount,
            isWorkspaceVisiblyFocused: isFocused
        )
        guard let triggerID,
              settings.fallbackNotificationOnUnreadIncrease,
              let ws = workspaces.first(where: { $0.id == workspaceID }),
              ws.notificationsEnabled,
              !settings.quietHours.isActive() else {
            return
        }

        unreadFallbackTasks[workspaceID]?.cancel()
        unreadFallbackTasks[workspaceID] = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled, let self else { return }
            self.unreadFallbackTasks.removeValue(forKey: workspaceID)
            self.fireFallbackNotificationIfNeeded(workspaceID: workspaceID, triggerID: triggerID)
        }
    }

    private func fireFallbackNotificationIfNeeded(workspaceID: UUID, triggerID: UUID) {
        guard settings.fallbackNotificationOnUnreadIncrease,
              let ws = workspaces.first(where: { $0.id == workspaceID }),
              ws.notificationsEnabled,
              !settings.quietHours.isActive() else {
            return
        }
        let isFocused = isWorkspaceVisiblyFocused(workspaceID)
        guard let decision = unreadFallbackTracker.resolvePendingFallback(
            workspaceID: workspaceID,
            workspaceName: ws.name,
            triggerID: triggerID,
            isWorkspaceVisiblyFocused: isFocused
        ) else {
            return
        }
        notificationManager.deliver(
            title: decision.title,
            body: decision.body,
            workspace: ws,
            tag: decision.tag,
            settings: settings
        )
    }

    private func applySettingsToSessions(videoBackgroundVersion: Int? = nil) {
        let snap = videoBackgroundEngine.currentSnapshot()
        let ver = videoBackgroundVersion ?? snap.version
        for session in sessions.values {
            session.applySettings(settings)
            session.syncVideoBackground(config: snap.config, version: ver)
        }
    }

    private func persist() {
        guard !isBootstrapping else { return }
        let snapshot = PersistedAppState(
            settings: settings,
            workspaces: workspaces,
            activeWorkspaceID: activeWorkspaceID
        )
        try? storage.save(snapshot)
    }
}
