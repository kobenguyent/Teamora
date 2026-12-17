import AppKit
import Foundation
import TeamoraCore
import WebKit

/// Hosts popped-out Microsoft Teams windows (meetings, calls, chats, OAuth SSO popups)
/// in a native macOS window sharing the exact `WKWebViewConfiguration` and isolated tenant session.
@MainActor
public final class TeamsPopoutWindowController: NSWindowController, NSWindowDelegate {
    public let webView: WKWebView
    public var onWindowClosed: ((TeamsPopoutWindowController) -> Void)?

    public init(
        configuration: WKWebViewConfiguration,
        userAgent: String,
        windowFeatures: WKWindowFeatures,
        title: String,
        uiDelegate: WKUIDelegate,
        navigationDelegate: WKNavigationDelegate,
        isInspectable: Bool
    ) {
        let width = windowFeatures.width?.doubleValue ?? 1080
        let height = windowFeatures.height?.doubleValue ?? 740
        let frame = NSRect(
            x: 0,
            y: 0,
            width: max(460, min(width, 1600)),
            height: max(380, min(height, 1080))
        )

        let window = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = title
        window.isReleasedWhenClosed = false
        window.center()

        let wv = WKWebView(frame: frame, configuration: configuration)
        wv.customUserAgent = userAgent
        wv.uiDelegate = uiDelegate
        wv.navigationDelegate = navigationDelegate
        wv.allowsBackForwardNavigationGestures = true
        wv.isInspectable = isInspectable
        wv.autoresizingMask = [.width, .height]

        self.webView = wv
        super.init(window: window)

        window.delegate = self
        window.contentView = wv
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func present() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    public func windowWillClose(_ notification: Notification) {
        webView.uiDelegate = nil
        webView.navigationDelegate = nil
        webView.stopLoading()
        onWindowClosed?(self)
    }
}
