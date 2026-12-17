import AppKit
import AVFoundation
import Foundation
import TeamoraCore
import WebKit

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: TeamsWebSession?

    init(target: TeamsWebSession) {
        self.target = target
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        let body = message.body
        Task { @MainActor [weak target] in
            target?.handleBridgeMessage(body: body)
        }
    }
}

private final class WeakVideoScriptMessageHandler: NSObject, WKScriptMessageHandlerWithReply {
    weak var engine: VideoBackgroundEngine?

    init(engine: VideoBackgroundEngine) {
        self.engine = engine
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage,
        replyHandler: @escaping (Any?, String?) -> Void
    ) {
        guard let engine else {
            replyHandler([:], nil)
            return
        }
        engine.handleBridgeRequest(body: message.body) { response in
            DispatchQueue.main.async {
                replyHandler(response, nil)
            }
        }
    }
}

/// Manages the lifecycle of a single isolated Microsoft Teams tenant session (`WKWebView` + persistent
/// `WKWebsiteDataStore(forIdentifier:)` + JS bridge + pop-out windows + native downloads).
@MainActor
public final class TeamsWebSession: NSObject, ObservableObject {
    public let workspaceID: UUID
    public private(set) var workspace: WorkspaceAccount

    @Published public private(set) var webView: WKWebView?
    @Published public private(set) var isLoaded: Bool = false
    @Published public private(set) var isLoading: Bool = false
    @Published public private(set) var estimatedProgress: Double = 0
    @Published public private(set) var currentURL: URL?
    @Published public private(set) var pageTitle: String = ""
    @Published public private(set) var unreadCount: Int = 0
    @Published public private(set) var callState: ActiveCallState = ActiveCallState()
    @Published public private(set) var presence: PresenceStatus = .unknown
    @Published public private(set) var canGoBack: Bool = false
    @Published public private(set) var canGoForward: Bool = false
    @Published public private(set) var lastError: String?
    @Published public private(set) var isSleeping: Bool = false

    public var settingsProvider: () -> TeamoraSettings
    public let videoBackgroundEngine: VideoBackgroundEngine
    public var onUnreadChanged: ((UUID, Int) -> Void)?
    public var onCallStateChanged: ((UUID, ActiveCallState) -> Void)?
    public var onNotificationReceived: ((UUID, String, String, String?) -> Void)?
    public var onDownloadUpdated: ((DownloadRecord) -> Void)?
    public var onSessionLoaded: ((UUID) -> Void)?

    private var popoutWindows: [TeamsPopoutWindowController] = []
    private var activeDownloads: [ObjectIdentifier: (record: DownloadRecord, progressObs: NSKeyValueObservation?)] = [:]
    private var progressObservation: NSKeyValueObservation?
    private var loadingObservation: NSKeyValueObservation?
    private var urlObservation: NSKeyValueObservation?
    private var titleObservation: NSKeyValueObservation?
    private var canGoBackObservation: NSKeyValueObservation?
    private var canGoForwardObservation: NSKeyValueObservation?

    public init(
        workspace: WorkspaceAccount,
        videoBackgroundEngine: VideoBackgroundEngine,
        settingsProvider: @escaping () -> TeamoraSettings
    ) {
        self.workspaceID = workspace.id
        self.workspace = workspace
        self.videoBackgroundEngine = videoBackgroundEngine
        self.settingsProvider = settingsProvider
        super.init()
    }

    public func updateWorkspace(_ updated: WorkspaceAccount) {
        let oldKeepOnline = workspace.keepOnlineEnabled
        let oldZoom = workspace.zoomLevel
        self.workspace = updated

        if let webView {
            if abs(oldZoom - updated.zoomLevel) > 0.001 {
                webView.pageZoom = updated.zoomLevel
            }
            if oldKeepOnline != updated.keepOnlineEnabled {
                webView.evaluateJavaScript(TeamsBridgeScript.makeKeepOnlineScript(enabled: updated.keepOnlineEnabled))
            }
        }
    }

    public func applySettings(_ settings: TeamoraSettings) {
        guard let webView else { return }
        webView.isInspectable = settings.developerInspectorEnabled
        webView.customUserAgent = SafariUserAgentResolver.resolve(customOverride: settings.customUserAgent)
        webView.evaluateJavaScript(TeamsBridgeScript.makeUpdateCSSScript(tweaks: settings.appearanceTweaks))
        let snap = videoBackgroundEngine.currentSnapshot()
        syncVideoBackground(config: snap.config, version: snap.version)
    }

    public func syncVideoBackground(config: VideoBackgroundConfig, version: Int) {
        let js = VideoBackgroundBridgeScript.makeUpdateConfigScript(config: config, version: version)
        webView?.evaluateJavaScript(js)
        for popout in popoutWindows {
            popout.webView.evaluateJavaScript(js)
        }
    }

    @discardableResult
    public func ensureLoaded() -> WKWebView {
        if let existing = webView {
            isSleeping = false
            return existing
        }

        let settings = settingsProvider()
        let config = WKWebViewConfiguration()
        // Dedicated isolated persistent WKWebsiteDataStore per workspace (macOS 14+)
        config.websiteDataStore = WKWebsiteDataStore(forIdentifier: workspaceID)
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.isElementFullscreenEnabled = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.applicationNameForUserAgent = "Version/\(SafariUserAgentResolver.detectInstalledSafariVersion() ?? SafariUserAgentResolver.fallbackSafariVersion) Safari/605.1.15"

        let controller = WKUserContentController()
        let weakHandler = WeakScriptMessageHandler(target: self)
        controller.add(weakHandler, name: TeamsBridgeParser.handlerName)

        let weakVideoHandler = WeakVideoScriptMessageHandler(engine: videoBackgroundEngine)
        controller.addScriptMessageHandler(weakVideoHandler, contentWorld: .page, name: VideoBackgroundBridgeScript.handlerName)

        let bootstrapJS = TeamsBridgeScript.makeBootstrapScript(
            tweaks: settings.appearanceTweaks,
            keepOnlineEnabled: workspace.keepOnlineEnabled
        )
        let userScript = WKUserScript(source: bootstrapJS, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        controller.addUserScript(userScript)

        let videoSnap = videoBackgroundEngine.currentSnapshot()
        let videoBootstrapJS = VideoBackgroundBridgeScript.makeBootstrapScript(
            initialConfig: videoSnap.config,
            version: videoSnap.version
        )
        let videoScript = WKUserScript(source: videoBootstrapJS, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        controller.addUserScript(videoScript)

        config.userContentController = controller

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.customUserAgent = SafariUserAgentResolver.resolve(customOverride: settings.customUserAgent)
        wv.navigationDelegate = self
        wv.uiDelegate = self
        wv.allowsBackForwardNavigationGestures = true
        wv.allowsMagnification = true
        wv.pageZoom = workspace.zoomLevel
        wv.isInspectable = settings.developerInspectorEnabled

        self.webView = wv
        self.isLoaded = true
        self.isSleeping = false
        self.lastError = nil

        observeWebView(wv)
        onSessionLoaded?(workspaceID)
        wv.load(URLRequest(url: workspace.initialURL))
        return wv
    }

    /// Suspends the WebView to free RAM while keeping the isolated `WKWebsiteDataStore` login intact.
    public func putToSleep() {
        closeAllPopouts()
        clearObservations()
        if let wv = webView {
            wv.configuration.userContentController.removeScriptMessageHandler(forName: TeamsBridgeParser.handlerName)
            wv.configuration.userContentController.removeScriptMessageHandler(forName: VideoBackgroundBridgeScript.handlerName, contentWorld: .page)
            wv.navigationDelegate = nil
            wv.uiDelegate = nil
            wv.stopLoading()
            wv.removeFromSuperview()
        }
        webView = nil
        isLoaded = false
        isLoading = false
        isSleeping = true
        if callState.inCall {
            callState = ActiveCallState()
            onCallStateChanged?(workspaceID, callState)
        }
    }

    public func reload(hard: Bool = false) {
        guard let wv = webView else {
            _ = ensureLoaded()
            return
        }
        lastError = nil
        onSessionLoaded?(workspaceID)
        if hard {
            wv.reloadFromOrigin()
        } else {
            wv.reload()
        }
    }

    public func load(url: URL) {
        let wv = ensureLoaded()
        lastError = nil
        wv.load(URLRequest(url: url))
    }

    public func goBack() {
        webView?.goBack()
    }

    public func goForward() {
        webView?.goForward()
    }

    public func setZoom(_ zoom: Double) {
        let clamped = min(max(zoom, 0.6), 2.0)
        workspace.zoomLevel = clamped
        webView?.pageZoom = clamped
    }

    public func navigate(to section: TeamsSection) {
        let wv = ensureLoaded()
        wv.evaluateJavaScript(TeamsBridgeScript.makeNavigateSectionScript(section))
    }

    public func sendCallCommand(_ command: TeamsCallCommand) {
        let js = TeamsBridgeScript.makeCallCommandScript(command)
        // Dispatch to active pop-out meeting window first if present, otherwise main workspace WebView
        if let meetingPopout = popoutWindows.last {
            meetingPopout.webView.evaluateJavaScript(js)
        }
        webView?.evaluateJavaScript(js)
    }

    public func clearWebsiteData() async {
        let store = WKWebsiteDataStore(forIdentifier: workspaceID)
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        await store.removeData(ofTypes: types, modifiedSince: .distantPast)
        reload(hard: true)
    }

    public func closeAllPopouts() {
        let windows = popoutWindows
        popoutWindows.removeAll()
        for win in windows {
            win.close()
        }
    }

    fileprivate func handleBridgeMessage(body: Any) {
        guard let event = TeamsBridgeParser.parse(body: body) else { return }
        switch event {
        case .unreadCount(let count):
            if unreadCount != count {
                unreadCount = count
                onUnreadChanged?(workspaceID, count)
            }
        case .notification(let title, let msgBody, let tag):
            onNotificationReceived?(workspaceID, title, msgBody, tag)
        case .callState(let state):
            if callState != state {
                callState = state
                onCallStateChanged?(workspaceID, state)
            }
        case .presence(let status):
            presence = status
        case .pageTitle(let title):
            handleObservedTitle(title)
        }
    }

    private func handleObservedTitle(_ title: String) {
        let previousTitleHadUnread = TeamsBridgeParser.extractUnreadCountFromTitle(pageTitle) > 0
        pageTitle = title
        let inferredUnread = TeamsBridgeParser.extractUnreadCountFromTitle(title)
        if (inferredUnread > 0 || previousTitleHadUnread) && inferredUnread != unreadCount {
            unreadCount = inferredUnread
            onUnreadChanged?(workspaceID, inferredUnread)
        }
    }

    private func observeWebView(_ wv: WKWebView) {
        clearObservations()
        progressObservation = wv.observe(\.estimatedProgress, options: [.new]) { [weak self] view, _ in
            let progress = view.estimatedProgress
            Task { @MainActor [weak self] in
                self?.estimatedProgress = progress
            }
        }
        loadingObservation = wv.observe(\.isLoading, options: [.new]) { [weak self] view, _ in
            let loading = view.isLoading
            Task { @MainActor [weak self] in
                self?.isLoading = loading
            }
        }
        urlObservation = wv.observe(\.url, options: [.new]) { [weak self] view, _ in
            let url = view.url
            Task { @MainActor [weak self] in
                self?.currentURL = url
            }
        }
        // Native KVO on WKWebView.title catches Teams "(N) ..." unread title updates
        // immediately even when WebKit throttles JS timers in minimized/occluded windows.
        titleObservation = wv.observe(\.title, options: [.new]) { [weak self] view, _ in
            let title = view.title ?? ""
            Task { @MainActor [weak self] in
                guard let self, !title.isEmpty else { return }
                self.handleObservedTitle(title)
            }
        }
        canGoBackObservation = wv.observe(\.canGoBack, options: [.new]) { [weak self] view, _ in
            let flag = view.canGoBack
            Task { @MainActor [weak self] in
                self?.canGoBack = flag
            }
        }
        canGoForwardObservation = wv.observe(\.canGoForward, options: [.new]) { [weak self] view, _ in
            let flag = view.canGoForward
            Task { @MainActor [weak self] in
                self?.canGoForward = flag
            }
        }
    }

    private func clearObservations() {
        progressObservation = nil
        loadingObservation = nil
        urlObservation = nil
        titleObservation = nil
        canGoBackObservation = nil
        canGoForwardObservation = nil
    }
}

// MARK: - WKNavigationDelegate

extension TeamsWebSession: WKNavigationDelegate {
    public func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }

        if navigationAction.shouldPerformDownload {
            decisionHandler(.download)
            return
        }

        // Only apply external routing on user-activated links or top-frame navigations
        let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? false
        let isNewWindow = navigationAction.targetFrame == nil
        let settings = settingsProvider()

        if isNewWindow || (isMainFrame && navigationAction.navigationType == .linkActivated) {
            let decision = TeamsURLPolicy.classifyNavigation(
                url: url,
                isNewWindow: isNewWindow,
                openExternalInBrowser: settings.openExternalLinksInDefaultBrowser,
                additionalDomains: settings.additionalInAppDomains
            )
            switch decision {
            case .allowInApp:
                decisionHandler(.allow)
            case .openPopout:
                if isNewWindow {
                    decisionHandler(.allow)
                } else {
                    decisionHandler(.allow)
                }
            case .openExternalBrowser:
                NSWorkspace.shared.open(url)
                decisionHandler(.cancel)
            }
            return
        }

        decisionHandler(.allow)
    }

    public func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        if !navigationResponse.canShowMIMEType {
            decisionHandler(.download)
            return
        }
        if let http = navigationResponse.response as? HTTPURLResponse,
           let disposition = http.value(forHTTPHeaderField: "Content-Disposition")?.lowercased(),
           disposition.contains("attachment") {
            decisionHandler(.download)
            return
        }
        decisionHandler(.allow)
    }

    public func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    public func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let nsError = error as NSError
        // Ignore benign WebKit cancellations (e.g. fast redirects or download handoffs)
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
        if nsError.domain == "WebKitErrorDomain" && (nsError.code == 102 || nsError.code == 204) { return }
        lastError = error.localizedDescription
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        lastError = nil
        let settings = settingsProvider()
        webView.evaluateJavaScript(TeamsBridgeScript.makeUpdateCSSScript(tweaks: settings.appearanceTweaks))
        let snap = videoBackgroundEngine.currentSnapshot()
        webView.evaluateJavaScript(VideoBackgroundBridgeScript.makeUpdateConfigScript(config: snap.config, version: snap.version))
    }

    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        lastError = "Web content process restarted automatically."
        onSessionLoaded?(workspaceID)
        webView.reload()
    }
}

// MARK: - WKUIDelegate

extension TeamsWebSession: WKUIDelegate {
    public func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        let settings = settingsProvider()
        if let url = navigationAction.request.url,
           url.scheme?.lowercased() != "about" {
            let decision = TeamsURLPolicy.classifyNavigation(
                url: url,
                isNewWindow: true,
                openExternalInBrowser: settings.openExternalLinksInDefaultBrowser,
                additionalDomains: settings.additionalInAppDomains
            )
            if decision == .openExternalBrowser {
                NSWorkspace.shared.open(url)
                return nil
            }
        }

        let popout = TeamsPopoutWindowController(
            configuration: configuration,
            userAgent: SafariUserAgentResolver.resolve(customOverride: settings.customUserAgent),
            windowFeatures: windowFeatures,
            title: "\(workspace.name) — Teams",
            uiDelegate: self,
            navigationDelegate: self,
            isInspectable: settings.developerInspectorEnabled
        )
        popout.onWindowClosed = { [weak self] closed in
            self?.popoutWindows.removeAll { $0 === closed }
        }
        popoutWindows.append(popout)
        popout.present()
        return popout.webView
    }

    public func webViewDidClose(_ webView: WKWebView) {
        if let popout = popoutWindows.first(where: { $0.webView === webView }) {
            popout.close()
            popoutWindows.removeAll { $0 === popout }
        }
    }

    public func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
        let settings = settingsProvider()
        let trusted = TeamsURLPolicy.isTrustedMediaOrigin(
            host: origin.host,
            additionalDomains: settings.additionalInAppDomains
        )
        guard trusted else {
            decisionHandler(.prompt)
            return
        }

        // Proactively ensure native macOS TCC Camera/Microphone permissions are requested
        Task {
            switch type {
            case .camera:
                if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
                    _ = await AVCaptureDevice.requestAccess(for: .video)
                }
            case .microphone:
                if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
                    _ = await AVCaptureDevice.requestAccess(for: .audio)
                }
            case .cameraAndMicrophone:
                if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
                    _ = await AVCaptureDevice.requestAccess(for: .video)
                }
                if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
                    _ = await AVCaptureDevice.requestAccess(for: .audio)
                }
            @unknown default:
                break
            }
            decisionHandler(.grant)
        }
    }

    public func webView(
        _ webView: WKWebView,
        runOpenPanelWith parameters: WKOpenPanelParameters,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping ([URL]?) -> Void
    ) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.resolvesAliases = true

        if let window = webView.window {
            panel.beginSheetModal(for: window) { response in
                completionHandler(response == .OK ? panel.urls : nil)
            }
        } else {
            let response = panel.runModal()
            completionHandler(response == .OK ? panel.urls : nil)
        }
    }

    public func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        let alert = NSAlert()
        alert.messageText = workspace.name
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
        completionHandler()
    }

    public func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        let alert = NSAlert()
        alert.messageText = workspace.name
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        let response = alert.runModal()
        completionHandler(response == .alertFirstButtonReturn)
    }

    public func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (String?) -> Void
    ) {
        let alert = NSAlert()
        alert.messageText = workspace.name
        alert.informativeText = prompt
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        input.stringValue = defaultText ?? ""
        alert.accessoryView = input
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        let response = alert.runModal()
        completionHandler(response == .alertFirstButtonReturn ? input.stringValue : nil)
    }
}

// MARK: - WKDownloadDelegate

extension TeamsWebSession: WKDownloadDelegate {
    public func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String,
        completionHandler: @escaping (URL?) -> Void
    ) {
        let settings = settingsProvider()
        let folder = URL(fileURLWithPath: settings.downloadsDirectoryPath, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let destination = uniqueDestinationURL(in: folder, filename: suggestedFilename)
        let record = DownloadRecord(
            filename: destination.lastPathComponent,
            sourceURL: response.url,
            destinationURL: destination,
            totalBytes: response.expectedContentLength,
            receivedBytes: 0,
            status: .inProgress
        )

        let key = ObjectIdentifier(download)
        let obs = download.progress.observe(\.completedUnitCount, options: [.new]) { [weak self, weak download] progress, _ in
            guard let download else { return }
            let completed = progress.completedUnitCount
            let total = progress.totalUnitCount
            Task { @MainActor [weak self] in
                guard let self, var entry = self.activeDownloads[ObjectIdentifier(download)] else { return }
                entry.record.receivedBytes = completed
                if total > 0 { entry.record.totalBytes = total }
                self.activeDownloads[ObjectIdentifier(download)] = entry
                self.onDownloadUpdated?(entry.record)
            }
        }

        activeDownloads[key] = (record, obs)
        onDownloadUpdated?(record)
        completionHandler(destination)
    }

    public func downloadDidFinish(_ download: WKDownload) {
        let key = ObjectIdentifier(download)
        guard var entry = activeDownloads.removeValue(forKey: key) else { return }
        entry.progressObs = nil
        entry.record.status = .completed
        entry.record.completedAt = Date()
        if entry.record.totalBytes > 0 {
            entry.record.receivedBytes = entry.record.totalBytes
        }
        onDownloadUpdated?(entry.record)
    }

    public func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        let key = ObjectIdentifier(download)
        guard var entry = activeDownloads.removeValue(forKey: key) else { return }
        entry.progressObs = nil
        entry.record.status = .failed
        entry.record.errorMessage = error.localizedDescription
        entry.record.completedAt = Date()
        onDownloadUpdated?(entry.record)
    }

    private func uniqueDestinationURL(in folder: URL, filename: String) -> URL {
        let fm = FileManager.default
        let candidate = folder.appendingPathComponent(filename)
        if !fm.fileExists(atPath: candidate.path) {
            return candidate
        }
        let base = candidate.deletingPathExtension().lastPathComponent
        let ext = candidate.pathExtension
        for idx in 2...999 {
            let name = ext.isEmpty ? "\(base) (\(idx))" : "\(base) (\(idx)).\(ext)"
            let next = folder.appendingPathComponent(name)
            if !fm.fileExists(atPath: next.path) {
                return next
            }
        }
        return folder.appendingPathComponent("\(UUID().uuidString)-\(filename)")
    }
}
