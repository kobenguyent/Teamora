import AppKit
import SwiftUI
import WebKit

/// Hosts all loaded workspaces' live `WKWebView` instances inside a single persistent AppKit
/// container so switching workspaces never detaches inactive `WKWebView`s from the window
/// (preventing WebKit from suspending background workspace notifications, WebSockets, or calls).
public struct TeamsWebViewContainer: NSViewRepresentable {
    public let loadedWebViews: [UUID: WKWebView]
    public let activeWorkspaceID: UUID
    public let isActiveWorkspaceSleeping: Bool

    public init(
        loadedWebViews: [UUID: WKWebView],
        activeWorkspaceID: UUID,
        isActiveWorkspaceSleeping: Bool
    ) {
        self.loadedWebViews = loadedWebViews
        self.activeWorkspaceID = activeWorkspaceID
        self.isActiveWorkspaceSleeping = isActiveWorkspaceSleeping
    }

    public func makeNSView(context: Context) -> TeamsMultiWorkspaceHostNSView {
        let host = TeamsMultiWorkspaceHostNSView(frame: .zero)
        host.sync(
            loadedWebViews: loadedWebViews,
            activeWorkspaceID: activeWorkspaceID,
            isActiveWorkspaceSleeping: isActiveWorkspaceSleeping
        )
        return host
    }

    public func updateNSView(_ host: TeamsMultiWorkspaceHostNSView, context: Context) {
        host.sync(
            loadedWebViews: loadedWebViews,
            activeWorkspaceID: activeWorkspaceID,
            isActiveWorkspaceSleeping: isActiveWorkspaceSleeping
        )
    }
}

/// Opaque layer-backed mask placed between inactive background `WKWebView`s and the active
/// `WKWebView` so background views never bleed through visually while remaining attached to the
/// window hierarchy (`window != nil`, `isHidden == false`).
private final class OpaqueWorkspaceCoverView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
    }
}

public final class TeamsMultiWorkspaceHostNSView: NSView {
    private let coverView = OpaqueWorkspaceCoverView(frame: .zero)
    private weak var activeWebView: WKWebView?
    private weak var lastActiveWebView: WKWebView?

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        coverView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(coverView)
        NSLayoutConstraint.activate([
            coverView.leadingAnchor.constraint(equalTo: leadingAnchor),
            coverView.trailingAnchor.constraint(equalTo: trailingAnchor),
            coverView.topAnchor.constraint(equalTo: topAnchor),
            coverView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func sync(
        loadedWebViews: [UUID: WKWebView],
        activeWorkspaceID: UUID,
        isActiveWorkspaceSleeping: Bool
    ) {
        let desiredActive: WKWebView? = isActiveWorkspaceSleeping ? nil : loadedWebViews[activeWorkspaceID]
        let liveSet = Set(loadedWebViews.values.map(ObjectIdentifier.init))

        // 1. Remove any WebView whose workspace was put to sleep or deleted
        for subview in subviews {
            guard let wv = subview as? WKWebView else { continue }
            if !liveSet.contains(ObjectIdentifier(wv)) {
                wv.removeFromSuperview()
            }
        }

        // 2. Attach newly loaded WebViews once, pinned to host bounds
        for wv in loadedWebViews.values {
            if wv.superview !== self {
                wv.removeFromSuperview()
                wv.translatesAutoresizingMaskIntoConstraints = false
                addSubview(wv, positioned: .below, relativeTo: coverView)
                NSLayoutConstraint.activate([
                    wv.leadingAnchor.constraint(equalTo: leadingAnchor),
                    wv.trailingAnchor.constraint(equalTo: trailingAnchor),
                    wv.topAnchor.constraint(equalTo: topAnchor),
                    wv.bottomAnchor.constraint(equalTo: bottomAnchor)
                ])
            }
            wv.isHidden = false
            wv.setAccessibilityHidden(wv !== desiredActive)
        }

        let previousActive = lastActiveWebView
        activeWebView = desiredActive
        lastActiveWebView = desiredActive

        // 3. Reorder subviews in-place without detaching any WKWebView from the window
        reorderSubviewsInPlace()

        // 4. Only move first responder when switching active workspaces while focus was inside the previous WebView
        if previousActive !== desiredActive,
           let win = window,
           let prev = previousActive,
           let responderView = win.firstResponder as? NSView,
           responderView.isDescendant(of: prev) {
            if let next = desiredActive {
                win.makeFirstResponder(next)
            } else {
                win.makeFirstResponder(nil)
            }
        }
    }

    public override func hitTest(_ point: NSPoint) -> NSView? {
        guard let active = activeWebView, active.superview === self else { return nil }
        let localPoint = convert(point, from: superview)
        guard bounds.contains(localPoint) else { return nil }
        return active.hitTest(localPoint)
    }

    private func zRank(for view: NSView) -> Int {
        if view === activeWebView { return 2 }
        if view === coverView { return 1 }
        return 0
    }

    private func reorderSubviewsInPlace() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        sortSubviews({ lhs, rhs, rawContext in
            guard let rawContext else { return .orderedSame }
            return MainActor.assumeIsolated {
                let host = Unmanaged<TeamsMultiWorkspaceHostNSView>.fromOpaque(rawContext).takeUnretainedValue()
                let leftRank = host.zRank(for: lhs)
                let rightRank = host.zRank(for: rhs)
                if leftRank < rightRank { return .orderedAscending }
                if leftRank > rightRank { return .orderedDescending }
                return .orderedSame
            }
        }, context: context)
    }
}
